import CoreAudio
import Foundation

/// Reads and sets the macOS system default output device. Apps without a routing
/// rule play to whatever this is, so the engine points it at the user's chosen
/// default device.
public enum SystemOutput {
    public static func defaultDeviceID() -> AudioObjectID {
        CA.value(AudioObjectID(kAudioObjectSystemObject),
                 kAudioHardwarePropertyDefaultOutputDevice,
                 default: AudioObjectID(kAudioObjectUnknown))
    }

    public static func defaultDevice() -> OutputDevice? {
        let id = defaultDeviceID()
        guard id != kAudioObjectUnknown else { return nil }
        let uid = CA.string(id, kAudioDevicePropertyDeviceUID) ?? "?"
        let name = CA.string(id, kAudioObjectPropertyName) ?? "Unknown"
        return OutputDevice(id: id, uid: uid, name: name)
    }

    /// Set the system default output device by UID. Returns false if the device
    /// isn't currently connected or the set failed.
    @discardableResult
    public static func setDefault(uid: String) -> Bool {
        guard let device = AudioInventory.outputDevice(uid: uid) else { return false }
        return setDefault(deviceID: device.id)
    }

    @discardableResult
    public static func setDefault(deviceID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var id = deviceID
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioObjectID>.size), &id)
        return status == noErr
    }
}
