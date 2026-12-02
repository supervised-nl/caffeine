#!/bin/bash
# Builds Caffeine.app and packs it into dist/Caffeine-<version>.dmg
# (drag-to-Applications layout, with the app icon on the volume).
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
"$DIR/build.sh"

APP="$DIR/Caffeine.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$DIR/dist/Caffeine-$VERSION.dmg"

echo "Packing $DMG ..."
STAGE="$(mktemp -d)/Caffeine"
mkdir -p "$STAGE" "$DIR/dist"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "$APP/Contents/Resources/AppIcon.icns" "$STAGE/.VolumeIcon.icns"
SetFile -c icnC "$STAGE/.VolumeIcon.icns" 2>/dev/null || true
SetFile -a C "$STAGE" 2>/dev/null || true

rm -f "$DMG"
hdiutil create -volname "Caffeine" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$(dirname "$STAGE")"

shasum -a 256 "$DMG"
echo "Done -> $DMG"
