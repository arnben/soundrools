import CoreAudio
import Foundation
import OSLog

/// Owns one active route: taps a set of process audio streams (muted at source) and
/// replays them out of a chosen output device via a private aggregate device.
///
/// Lifecycle: `start()` builds tap → aggregate → IO proc and begins playback;
/// `stop()` tears it all down in reverse. One instance == one (app → device) route.
@available(macOS 14.2, *)
public final class AudioTapRouter {
    public enum RouterError: Error, CustomStringConvertible {
        case noProcesses
        case tapCreateFailed(OSStatus)
        case aggregateCreateFailed(OSStatus)
        case ioProcFailed(OSStatus)
        case startFailed(OSStatus)

        public var description: String {
            switch self {
            case .noProcesses: return "no audio processes to tap"
            case .tapCreateFailed(let s): return "AudioHardwareCreateProcessTap failed (\(s))"
            case .aggregateCreateFailed(let s): return "AudioHardwareCreateAggregateDevice failed (\(s))"
            case .ioProcFailed(let s): return "AudioDeviceCreateIOProcIDWithBlock failed (\(s))"
            case .startFailed(let s): return "AudioDeviceStart failed (\(s))"
            }
        }
    }

    public let bundleID: String
    public let outputUID: String
    /// The process object IDs this route was started with (so the engine can detect
    /// when the app relaunched under new process objects and restart the route).
    public private(set) var tappedProcesses: [AudioObjectID] = []

    private var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var running = false

    // Gain lives on the heap so the realtime IO block can read it lock-free without
    // capturing `self` (which would touch ARC on the audio thread).
    private let gainPtr = UnsafeMutablePointer<Float>.allocate(capacity: 1)

    private let log = Logger(subsystem: "com.appsound.core", category: "router")

    public init(bundleID: String, outputUID: String, volume: Float = 1.0) {
        self.bundleID = bundleID
        self.outputUID = outputUID
        gainPtr.initialize(to: max(0, volume))
    }

    /// Update this route's volume live; safe to call from any thread.
    public func setVolume(_ volume: Float) {
        gainPtr.pointee = max(0, volume)
    }

    public var isRunning: Bool { running }

    /// Build and start the route. `processObjectIDs` are the audio process objects to
    /// tap (all of them for a multi-process app, mixed down to stereo).
    public func start(processObjectIDs: [AudioObjectID]) throws {
        guard !processObjectIDs.isEmpty else { throw RouterError.noProcesses }
        guard !running else { return }

        // 1. Create a muted-when-tapped stereo mixdown tap of the app's processes.
        let desc = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        desc.name = "AppSound tap: \(bundleID)"
        desc.isPrivate = true
        desc.muteBehavior = .mutedWhenTapped
        let tapUUID = desc.uuid.uuidString

        var newTap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(desc, &newTap)
        guard tapStatus == noErr else { throw RouterError.tapCreateFailed(tapStatus) }
        tapID = newTap

        // 2. Create a private aggregate device: main sub-device is the target output,
        //    and the tap is attached as an input source with drift compensation.
        let aggUID = "com.appsound.agg.\(bundleID).\(tapUUID)"
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "AppSound → \(bundleID)",
            kAudioAggregateDeviceUIDKey: aggUID,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: outputUID]
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUUID,
                    kAudioSubTapDriftCompensationKey: true,
                ]
            ],
        ]

        var newAgg = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(description as CFDictionary, &newAgg)
        guard aggStatus == noErr else {
            destroyTap()
            throw RouterError.aggregateCreateFailed(aggStatus)
        }
        aggregateID = newAgg

        // Detect the tap's sample format: volume scaling only applies to 32-bit float
        // PCM (what process taps deliver in practice). Anything else is copied verbatim.
        let isFloat32 = tapFormatIsFloat32()

        // 3. IO proc: copy the tapped (input) audio into the output buffers, applying
        //    this route's gain. `gainPtr`/`isFloat32` are captured by value so the
        //    realtime block never touches `self` (and thus never ARC) on the audio thread.
        let gainPtr = self.gainPtr
        var newProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(
            &newProcID, aggregateID, nil
        ) { _, inInputData, _, outOutputData, _ in
            AudioTapRouter.render(input: inInputData, to: outOutputData,
                                  gain: gainPtr.pointee, isFloat32: isFloat32)
        }
        guard ioStatus == noErr, let procID = newProcID else {
            destroyAggregate()
            destroyTap()
            throw RouterError.ioProcFailed(ioStatus)
        }
        ioProcID = procID

        // 4. Go.
        let startStatus = AudioDeviceStart(aggregateID, procID)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(aggregateID, procID)
            ioProcID = nil
            destroyAggregate()
            destroyTap()
            throw RouterError.startFailed(startStatus)
        }

        running = true
        tappedProcesses = processObjectIDs
        log.info("routing \(self.bundleID, privacy: .public) → \(self.outputUID, privacy: .public)")
    }

    public func stop() {
        guard running || tapID != kAudioObjectUnknown || aggregateID != kAudioObjectUnknown else { return }
        if let procID = ioProcID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
            ioProcID = nil
        }
        destroyAggregate()
        destroyTap()
        running = false
        tappedProcesses = []
        log.info("stopped routing \(self.bundleID, privacy: .public)")
    }

    deinit {
        stop()
        gainPtr.deinitialize(count: 1)
        gainPtr.deallocate()
    }

    // MARK: - Tap format

    private func tapFormatIsFloat32() -> Bool {
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &asbd)
        guard status == noErr else { return false }
        return (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && asbd.mBitsPerChannel == 32
    }

    // MARK: - Teardown helpers

    private func destroyAggregate() {
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private func destroyTap() {
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    // MARK: - Render (audio realtime thread)

    /// Copy each input buffer to the matching output buffer, scaling by `gain`. When the
    /// tap is 32-bit float and gain != 1, samples are multiplied; otherwise bytes are
    /// copied verbatim. Assumes matching (stereo) layout for the MVP.
    private static func render(input: UnsafePointer<AudioBufferList>,
                               to output: UnsafeMutablePointer<AudioBufferList>,
                               gain: Float, isFloat32: Bool) {
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outList = UnsafeMutableAudioBufferListPointer(output)
        let pairs = min(inList.count, outList.count)
        let applyGain = isFloat32 && gain != 1.0

        for i in 0..<pairs {
            let inBuf = inList[i]
            let outBuf = outList[i]
            guard let src = inBuf.mData, let dst = outBuf.mData else {
                if let dst = outBuf.mData { memset(dst, 0, Int(outBuf.mDataByteSize)) }
                continue
            }
            let bytes = min(Int(inBuf.mDataByteSize), Int(outBuf.mDataByteSize))
            if applyGain {
                let count = bytes / MemoryLayout<Float>.size
                let s = src.assumingMemoryBound(to: Float.self)
                let d = dst.assumingMemoryBound(to: Float.self)
                for j in 0..<count { d[j] = s[j] * gain }
            } else {
                memcpy(dst, src, bytes)
            }
            if Int(outBuf.mDataByteSize) > bytes {
                memset(dst.advanced(by: bytes), 0, Int(outBuf.mDataByteSize) - bytes)
            }
        }
        if outList.count > pairs {
            for i in pairs..<outList.count {
                let outBuf = outList[i]
                if let dst = outBuf.mData { memset(dst, 0, Int(outBuf.mDataByteSize)) }
            }
        }
    }
}
