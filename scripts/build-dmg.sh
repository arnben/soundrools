#!/bin/bash
# Packages build/AppSound.app into a drag-to-install DMG.
# Run scripts/build-app.sh first (this script will build it if missing).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/AppSound.app"
DMG="build/AppSound.dmg"
STAGE="build/dmg-stage"

[ -d "$APP" ] || ./scripts/build-app.sh

echo "==> staging"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"   # drag-target for install

echo "==> creating $DMG"
hdiutil create \
    -volname "AppSound" \
    -srcfolder "$STAGE" \
    -ov -format UDZO \
    "$DMG"

rm -rf "$STAGE"
echo "==> done: $DMG"
ls -lh "$DMG"
