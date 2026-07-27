#!/bin/bash
# Builds AppSoundProbe.app — a minimal, ad-hoc-signed bundle that validates the
# Core Audio tap with a real TCC audio-capture permission prompt.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/AppSoundProbe.app"
BIN_NAME="AppSoundProbe"

echo "==> swift build (release)"
swift build -c release --product appsoundprobe

echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp ".build/release/appsoundprobe" "$APP/Contents/MacOS/$BIN_NAME"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>AppSoundProbe</string>
    <key>CFBundleDisplayName</key>       <string>AppSound Probe</string>
    <key>CFBundleIdentifier</key>        <string>com.appsound.probe</string>
    <key>CFBundleExecutable</key>        <string>AppSoundProbe</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key>           <string>1</string>
    <key>LSMinimumSystemVersion</key>    <string>14.2</string>
    <key>LSUIElement</key>               <true/>
    <key>NSAudioCaptureUsageDescription</key>
    <string>AppSound routes an app's audio to the output device you choose.</string>
</dict>
</plist>
PLIST

echo "==> ad-hoc code signing"
codesign --force --sign - --identifier com.appsound.probe \
    --timestamp=none "$APP"
codesign --verify --verbose=2 "$APP"

echo "==> done: $APP"
