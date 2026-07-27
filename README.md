# AppSound — per-app audio output router for macOS

Send each app's audio to the output device you choose — e.g. Spotify to your
headphones, Teams to an external speaker, everything else to the built-in speakers —
with an independent volume per app. A menu bar app plus a CLI test harness.

Built on the modern **Core Audio Process Tap API** (macOS 14.2+): no kernel extension,
no virtual audio driver, no reboot.

## Requirements

- macOS **14.2 or newer** (Process Tap API); Apple Silicon or Intel
- Swift toolchain (full Xcode not required — Command Line Tools are enough)

## How it works

For each app that should play somewhere other than the default device, AppSound:

1. Finds the app's audio process(es) (`kAudioHardwarePropertyProcessObjectList`,
   matched by bundle ID incl. Electron helpers).
2. Creates a muted-at-source process tap (`CATapDescription` +
   `AudioHardwareCreateProcessTap`).
3. Builds a private aggregate device whose main sub-device is the chosen output and
   whose input is the tap.
4. Runs an IO proc (`AudioDeviceCreateIOProcIDWithBlock`) that copies the tapped audio
   to the output, applying the per-app volume.

Apps without a rule play to the macOS default output, which AppSound points at your
chosen default device.

## Project layout

| Path | What |
|------|------|
| `Sources/AudioCore/` | Engine: device/process enumeration, `AudioTapRouter`, `RoutingEngine`, config |
| `Sources/AppSoundApp/` | SwiftUI `MenuBarExtra` app + config window |
| `Sources/appsound/` | CLI test harness (`list-devices`, `list-apps`, `route`, `run`) |
| `Sources/appsoundprobe/` | Minimal bundled app for validating the tap + permission flow |
| `scripts/` | `build-app.sh`, `build-dmg.sh`, `build-probe.sh` |

## Build

```bash
# Menu bar app (.app bundle, ad-hoc signed)
./scripts/build-app.sh          # -> build/AppSound.app

# Drag-to-install disk image
./scripts/build-dmg.sh          # -> build/AppSound.dmg

# CLI harness
swift run appsound list-devices
swift run appsound list-apps
swift run appsound route --app com.spotify.client --device "MacBook Pro Speakers"
```

## Permissions

Routing requires the system **Audio Recording** permission. It must be a bundled,
code-signed app with `NSAudioCaptureUsageDescription` in its `Info.plist` (the build
scripts handle this) — a bare CLI is silently denied. On first route, macOS prompts;
grant it, then relaunch once for a clean tap.

## Distribution

The build scripts ad-hoc sign locally. For distribution to other Macs without a
Gatekeeper prompt, a paid Apple Developer ID + notarization is required.
