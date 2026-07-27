import AudioCore
import CoreAudio
import Foundation

// Simple CLI test harness for the AudioCore routing engine. Works today with only the
// Command Line Tools installed (no Xcode). The SwiftUI menu bar app reuses AudioCore.

setbuf(stdout, nil) // unbuffered so logs appear immediately even when piped

let args = Array(CommandLine.arguments.dropFirst())

func usage() -> Never {
    print("""
    appsound — per-app audio output router (test harness)

    USAGE:
      appsound list-devices
      appsound list-apps
      appsound route --app <bundle-id> --device <uid-or-name-substring>
      appsound run                      # apply saved config and keep routing

    EXAMPLES:
      appsound route --app com.spotify.client --device "MacBook Pro Speakers"
      appsound route --app com.microsoft.teams2 --device "USB"
    """)
    exit(1)
}

func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

guard let command = args.first else { usage() }

switch command {
case "list-devices":
    let devices = AudioInventory.outputDevices()
    let current = SystemOutput.defaultDevice()
    print("Output devices (\(devices.count)):")
    for d in devices {
        let marker = d.uid == current?.uid ? " (default)" : ""
        print("  • \(d.name)\(marker)\n      uid: \(d.uid)")
    }

case "list-apps":
    let procs = AudioInventory.audioProcesses()
    print("Audio processes (\(procs.count)):")
    for p in procs.sorted(by: { ($0.bundleID ?? "") < ($1.bundleID ?? "") }) {
        print("  • \(p.bundleID ?? "(no bundle id)")   pid \(p.pid)")
    }

case "route":
    guard let bundle = option("--app"), let deviceQuery = option("--device") else { usage() }
    guard let device = AudioInventory.findOutputDevice(matching: deviceQuery) else {
        print("No output device matching '\(deviceQuery)'. Try: appsound list-devices"); exit(1)
    }
    let procs = AudioInventory.audioProcesses(bundleID: bundle).map { $0.objectID }
    guard !procs.isEmpty else {
        print("No audio process for '\(bundle)'. Is the app running and making sound?")
        print("Tip: start playback first, then re-run. See: appsound list-apps")
        exit(1)
    }
    let router = AudioTapRouter(bundleID: bundle, outputUID: device.uid)
    do {
        try router.start(processObjectIDs: procs)
        print("Routing \(bundle) → \(device.name).")
        print("(First run prompts for Audio Recording permission — grant it, then re-run.)")
        print("Press Ctrl-C to stop.")
        withExtendedLifetime(router) { RunLoop.current.run() }
    } catch {
        print("Failed to route: \(error)")
        exit(1)
    }

case "run":
    let engine = RoutingEngine()
    print("Loaded config: default=\(engine.config.defaultOutput?.name ?? "none"), rules=\(engine.config.rules.count)")
    engine.start()
    print("Engine running. Press Ctrl-C to stop.")
    RunLoop.current.run()

default:
    usage()
}
