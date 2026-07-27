#!/bin/bash
# Builds AppSound.app — the menu bar app — as an ad-hoc-signed bundle.
# Works with Command Line Tools only (no full Xcode required).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/AppSound.app"
BIN_NAME="AppSound"

echo "==> swift build (release)"
swift build -c release --product AppSoundApp

echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/AppSoundApp" "$APP/Contents/MacOS/$BIN_NAME"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>AppSound</string>
    <key>CFBundleDisplayName</key>       <string>AppSound</string>
    <key>CFBundleIdentifier</key>        <string>com.appsound.app</string>
    <key>CFBundleExecutable</key>        <string>AppSound</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key>           <string>1</string>
    <key>LSMinimumSystemVersion</key>    <string>14.2</string>
    <key>LSUIElement</key>               <true/>
    <key>NSAudioCaptureUsageDescription</key>
    <string>AppSound routes each app's audio to the output device you choose.</string>
</dict>
</plist>
PLIST

echo "==> ad-hoc code signing"
codesign --force --sign - --identifier com.appsound.app --timestamp=none "$APP"
codesign --verify --verbose=2 "$APP"

echo "==> done: $APP"
