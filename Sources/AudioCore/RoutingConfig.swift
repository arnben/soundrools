import Foundation

/// A reference to an output device. Stored by UID (stable across reconnects) with a
/// cached display name for the UI when the device is currently disconnected.
public struct DeviceRef: Codable, Hashable {
    public var uid: String
    public var name: String

    public init(uid: String, name: String) {
        self.uid = uid
        self.name = name
    }

    public init(_ device: OutputDevice) {
        self.uid = device.uid
        self.name = device.name
    }
}

/// "Send this app's audio to this device, at this volume."
public struct AppRule: Codable, Hashable, Identifiable {
    public var bundleID: String
    public var displayName: String
    public var target: DeviceRef
    /// Linear gain applied to this app's audio, 0.0...1.0 (1.0 = unchanged).
    public var volume: Float

    public var id: String { bundleID }

    public init(bundleID: String, displayName: String, target: DeviceRef, volume: Float = 1.0) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.target = target
        self.volume = volume
    }

    // Decode with a default so configs written before volume existed still load.
    enum CodingKeys: String, CodingKey { case bundleID, displayName, target, volume }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try c.decode(String.self, forKey: .bundleID)
        displayName = try c.decode(String.self, forKey: .displayName)
        target = try c.decode(DeviceRef.self, forKey: .target)
        volume = try c.decodeIfPresent(Float.self, forKey: .volume) ?? 1.0
    }
}

public struct RoutingConfig: Codable {
    public var defaultOutput: DeviceRef?
    public var rules: [AppRule]
    public var launchAtLogin: Bool

    public init(defaultOutput: DeviceRef? = nil, rules: [AppRule] = [], launchAtLogin: Bool = false) {
        self.defaultOutput = defaultOutput
        self.rules = rules
        self.launchAtLogin = launchAtLogin
    }

    public static let empty = RoutingConfig()
}

// MARK: - Persistence

public enum ConfigStore {
    public static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("AppSound/config.json")
    }

    public static func load() -> RoutingConfig {
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(RoutingConfig.self, from: data)
        else { return .empty }
        return config
    }

    public static func save(_ config: RoutingConfig) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
