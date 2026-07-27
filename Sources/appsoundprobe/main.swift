import AudioCore
import CoreAudio
import Foundation

// A minimal *bundled, signed* app used to validate the Core Audio tap end-to-end with
// a real TCC audio-capture permission prompt (which a bare CLI can't trigger).
//
// Launched via:  open AppSoundProbe.app --args <bundle-id> <device-query>
// Logs to:       ~/Library/Logs/AppSoundProbe.log   (no terminal stdout when bundled)

let logPath = ("~/Library/Logs/AppSoundProbe.log" as NSString).expandingTildeInPath
freopen(logPath, "a", stdout)
freopen(logPath, "a", stderr)
setbuf(stdout, nil)

func log(_ message: String) {
    let stamp = ISO8601DateFormatter().string(from: Date())
    print("[\(stamp)] \(message)")
}

log("---- AppSoundProbe launched ----")
let args = Array(CommandLine.arguments.dropFirst())
log("args: \(args)")

guard args.count >= 2 else {
    log("ERROR: expected <bundle-id> <device-query>")
    exit(1)
}
let bundle = args[0]
let deviceQuery = args[1]

guard let device = AudioInventory.findOutputDevice(matching: deviceQuery) else {
    log("ERROR: no output device matching '\(deviceQuery)'")
    exit(1)
}
log("target device: \(device.name) [\(device.uid)]")

let procs = AudioInventory.audioProcesses(bundleID: bundle).map { $0.objectID }
log("matched \(procs.count) audio process(es) for '\(bundle)'")
guard !procs.isEmpty else {
    log("ERROR: app not producing audio — start playback first")
    exit(1)
}

let router = AudioTapRouter(bundleID: bundle, outputUID: device.uid)
do {
    try router.start(processObjectIDs: procs)
    log("SUCCESS: routing \(bundle) → \(device.name). If audio is silent, the permission")
    log("was likely just granted — quit and relaunch to start the tap cleanly.")
    withExtendedLifetime(router) { RunLoop.current.run() }
} catch {
    log("ROUTE FAILED: \(error)")
    exit(1)
}
