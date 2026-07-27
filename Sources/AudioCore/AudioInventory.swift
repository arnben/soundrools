import CoreAudio
import Foundation

// MARK: - Output devices

public struct OutputDevice: Identifiable, Hashable {
    public let id: AudioObjectID
    public let uid: String
    public let name: String

    public init(id: AudioObjectID, uid: String, name: String) {
        self.id = id
        self.uid = uid
        self.name = name
    }
}

public enum AudioInventory {
    /// All devices that can play audio out (have output streams).
    public static func outputDevices() -> [OutputDevice] {
        let ids = CA.array(AudioObjectID(kAudioObjectSystemObject),
                           kAudioHardwarePropertyDevices, of: AudioObjectID.self)
        return ids.compactMap { id in
            guard CA.hasProperty(id, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
            else { return nil }
            let uid = CA.string(id, kAudioDevicePropertyDeviceUID) ?? "?"
            let name = CA.string(id, kAudioObjectPropertyName) ?? "Unknown"
            return OutputDevice(id: id, uid: uid, name: name)
        }
    }

    /// Resolve a device by exact UID first, then case-insensitive name substring.
    public static func findOutputDevice(matching query: String) -> OutputDevice? {
        let devices = outputDevices()
        if let byUID = devices.first(where: { $0.uid == query }) { return byUID }
        let lower = query.lowercased()
        return devices.first { $0.name.lowercased().contains(lower) }
    }

    /// Look up a still-connected device by its stored UID.
    public static func outputDevice(uid: String) -> OutputDevice? {
        outputDevices().first { $0.uid == uid }
    }
}

// MARK: - Audio processes

public struct AudioProcess: Identifiable, Hashable {
    public let objectID: AudioObjectID
    public let pid: pid_t
    public let bundleID: String?
    public let name: String

    public var id: AudioObjectID { objectID }

    public init(objectID: AudioObjectID, pid: pid_t, bundleID: String?, name: String) {
        self.objectID = objectID
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
    }
}

extension AudioInventory {
    /// Processes currently known to the audio system (running or recently active).
    public static func audioProcesses() -> [AudioProcess] {
        let ids = CA.array(AudioObjectID(kAudioObjectSystemObject),
                           kAudioHardwarePropertyProcessObjectList, of: AudioObjectID.self)
        return ids.map { id in
            let pid = CA.value(id, kAudioProcessPropertyPID, default: pid_t(-1))
            let bundleID = CA.string(id, kAudioProcessPropertyBundleID)
            let name = bundleID ?? "pid \(pid)"
            return AudioProcess(objectID: id, pid: pid, bundleID: bundleID, name: name)
        }
    }

    /// All audio process objects belonging to an app, matched by bundle ID.
    /// Matches the exact ID *and* helper processes whose bundle ID is prefixed by it
    /// (e.g. rule `com.microsoft.teams2` also captures `com.microsoft.teams2.helper`),
    /// which is how Electron/Chromium apps emit their audio.
    public static func audioProcesses(bundleID: String) -> [AudioProcess] {
        audioProcesses().filter { processMatches($0.bundleID, rule: bundleID) }
    }

    /// Does a process's bundle ID belong to the app identified by `rule`?
    public static func processMatches(_ processBundleID: String?, rule: String) -> Bool {
        guard let processBundleID else { return false }
        if processBundleID.caseInsensitiveCompare(rule) == .orderedSame { return true }
        return processBundleID.lowercased().hasPrefix(rule.lowercased() + ".")
    }
}
