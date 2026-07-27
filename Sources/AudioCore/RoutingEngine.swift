import CoreAudio
import Foundation
import OSLog

/// Live status of a rule, for display in the UI.
public enum RuleStatus: Equatable {
    case routing            // actively tapping + playing to the target device
    case matchesDefault     // target == default device, so no tap needed
    case appNotRunning      // app isn't currently producing audio
    case deviceDisconnected // target device isn't connected right now
    case error(String)      // failed to start (often: permission not granted)
}

/// Owns the routing configuration and keeps a live `AudioTapRouter` per rule that
/// currently needs one. Reconciles whenever apps start/stop audio or devices come
/// and go. Thread-safe: all mutation happens on a private serial queue.
@available(macOS 14.2, *)
public final class RoutingEngine {
    public private(set) var config: RoutingConfig
    /// Called on the main queue after every reconcile so the UI can refresh.
    public var onChange: (() -> Void)?

    private var routers: [String: AudioTapRouter] = [:]
    private var statusByBundle: [String: RuleStatus] = [:]

    private let queue = DispatchQueue(label: "com.appsound.engine")
    private var pendingReconcile: DispatchWorkItem?
    private var listenersInstalled = false
    private let log = Logger(subsystem: "com.appsound.core", category: "engine")

    public init(config: RoutingConfig = ConfigStore.load()) {
        self.config = config
    }

    // MARK: - Public control

    /// Begin listening for system changes and apply the current config.
    public func start() {
        queue.async {
            self.installListeners()
            self.reconcileNow()
        }
    }

    /// Stop all routing and remove listeners.
    public func stop() {
        queue.sync {
            self.removeListeners()
            for (_, r) in self.routers { r.stop() }
            self.routers.removeAll()
        }
    }

    /// Replace the config, persist it, and re-apply.
    public func update(_ newConfig: RoutingConfig) {
        queue.async {
            self.config = newConfig
            ConfigStore.save(newConfig)
            self.reconcileNow()
        }
    }

    /// Snapshot of each rule's current status, keyed by bundle ID.
    public func statuses() -> [String: RuleStatus] {
        queue.sync { statusByBundle }
    }

    // MARK: - Listeners

    private var systemObject: AudioObjectID { AudioObjectID(kAudioObjectSystemObject) }

    private func installListeners() {
        guard !listenersInstalled else { return }
        addListener(kAudioHardwarePropertyProcessObjectList)
        addListener(kAudioHardwarePropertyDevices)
        listenersInstalled = true
    }

    private func addListener(_ selector: AudioObjectPropertySelector) {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(systemObject, &address, queue) { [weak self] _, _ in
            self?.scheduleReconcile()
        }
    }

    private func removeListeners() {
        // Property listener blocks are torn down with the process; explicit removal
        // would require retaining the exact blocks. For a long-lived engine this is
        // acceptable. Left as a no-op flag flip.
        listenersInstalled = false
    }

    // MARK: - Reconcile

    /// Debounce bursts of change notifications into a single reconcile.
    private func scheduleReconcile() {
        pendingReconcile?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reconcileNow() }
        pendingReconcile = work
        queue.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func reconcileNow() {
        // 1. Enforce the chosen default as the macOS system output (if connected).
        if let def = config.defaultOutput, AudioInventory.outputDevice(uid: def.uid) != nil {
            SystemOutput.setDefault(uid: def.uid)
        }

        let processes = AudioInventory.audioProcesses()
        var newStatus: [String: RuleStatus] = [:]
        var desired: [String: [AudioObjectID]] = [:]

        for rule in config.rules {
            let targetConnected = AudioInventory.outputDevice(uid: rule.target.uid) != nil
            guard targetConnected else {
                newStatus[rule.bundleID] = .deviceDisconnected
                continue
            }
            // If the rule points at the default device AND wants full volume, the app
            // already goes there untouched — no tap needed. If it wants a reduced
            // volume, we still tap (to apply gain) and play back to the default device.
            if let def = config.defaultOutput, def.uid == rule.target.uid, rule.volume >= 1.0 {
                newStatus[rule.bundleID] = .matchesDefault
                continue
            }
            let procs = processes
                .filter { AudioInventory.processMatches($0.bundleID, rule: rule.bundleID) }
                .map { $0.objectID }
            guard !procs.isEmpty else {
                newStatus[rule.bundleID] = .appNotRunning
                continue
            }
            desired[rule.bundleID] = procs
        }

        // 2. Tear down routers that are no longer desired.
        for (bundle, router) in routers where desired[bundle] == nil {
            router.stop()
            routers[bundle] = nil
        }

        // 3. Create or refresh routers for everything desired.
        for (bundle, procs) in desired {
            guard let rule = config.rules.first(where: {
                $0.bundleID.caseInsensitiveCompare(bundle) == .orderedSame
            }) else { continue }

            if let existing = routers[bundle] {
                let sameOutput = existing.outputUID == rule.target.uid
                let sameProcs = existing.tappedProcesses.sorted() == procs.sorted()
                if existing.isRunning && sameOutput && sameProcs {
                    existing.setVolume(rule.volume) // volume changes need no restart
                    newStatus[bundle] = .routing
                    continue
                }
                existing.stop()
                routers[bundle] = nil
            }

            let router = AudioTapRouter(bundleID: rule.bundleID, outputUID: rule.target.uid,
                                        volume: rule.volume)
            do {
                try router.start(processObjectIDs: procs)
                routers[bundle] = router
                newStatus[bundle] = .routing
            } catch {
                log.error("route \(bundle, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                newStatus[bundle] = .error(String(describing: error))
            }
        }

        statusByBundle = newStatus
        if let onChange {
            DispatchQueue.main.async { onChange() }
        }
    }
}
