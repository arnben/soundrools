import AppKit
import AudioCore
import Combine
import Foundation
import ServiceManagement

/// Bridges the AudioCore `RoutingEngine` to SwiftUI. Owns the live config, the list of
/// connected devices, and each rule's status; publishes changes to the views.
@MainActor
final class AppModel: ObservableObject {
    @Published var config: RoutingConfig
    @Published var devices: [OutputDevice]
    @Published var statuses: [String: RuleStatus] = [:]

    private let engine: RoutingEngine

    init() {
        let loaded = ConfigStore.load()
        config = loaded
        devices = AudioInventory.outputDevices()
        engine = RoutingEngine(config: loaded)
        engine.onChange = { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        engine.start()
        syncLaunchAtLogin()
    }

    /// Pull the latest live state from the engine and the audio system.
    func refresh() {
        devices = AudioInventory.outputDevices()
        statuses = engine.statuses()
        config = engine.config
    }

    // MARK: - Mutations (persist + re-apply via the engine)

    func setDefault(uid: String) {
        guard let device = devices.first(where: { $0.uid == uid }) else { return }
        config.defaultOutput = DeviceRef(device)
        commit()
    }

    func addRule(bundleID: String, displayName: String, deviceUID: String) {
        guard let device = devices.first(where: { $0.uid == deviceUID }) else { return }
        let rule = AppRule(bundleID: bundleID, displayName: displayName, target: DeviceRef(device))
        config.rules.removeAll { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
        config.rules.append(rule)
        config.rules.sort { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        commit()
    }

    func setRuleTarget(bundleID: String, deviceUID: String) {
        guard let device = devices.first(where: { $0.uid == deviceUID }),
              let idx = config.rules.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        config.rules[idx].target = DeviceRef(device)
        commit()
    }

    func setRuleVolume(bundleID: String, volume: Float) {
        guard let idx = config.rules.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        config.rules[idx].volume = min(1, max(0, volume))
        commit()
    }

    func removeRule(bundleID: String) {
        config.rules.removeAll { $0.bundleID == bundleID }
        commit()
    }

    private func commit() {
        engine.update(config)
        objectWillChange.send()
    }

    // MARK: - Status helpers for the UI

    func status(for rule: AppRule) -> RuleStatus {
        statuses[rule.bundleID] ?? .appNotRunning
    }

    var hasPermissionProblem: Bool {
        statuses.values.contains {
            if case .error = $0 { return true }
            return false
        }
    }

    // MARK: - Launch at login

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            config.launchAtLogin = enabled
            ConfigStore.save(config)
        } catch {
            NSLog("AppSound: launch-at-login toggle failed: \(error)")
        }
    }

    private func syncLaunchAtLogin() {
        config.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }
}
