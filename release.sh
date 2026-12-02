#!/bin/bash
# Builds Caffeine.app and packs it for a GitHub release:
#   dist/Caffeine-<version>.dmg       for new installs (drag to Applications)
#   dist/Caffeine-<version>.zip       for the in-app updater
#   dist/Caffeine-<version>.zip.sig   Ed25519 signature of the zip
# The signing key comes from CAFFEINE_SIGNING_KEY, or ~/.config/caffeine/update-signing-key.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
"$DIR/build.sh"

APP="$DIR/Caffeine.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DIST="$DIR/dist"
DMG="$DIST/Caffeine-$VERSION.dmg"
ZIP="$DIST/Caffeine-$VERSION.zip"
mkdir -p "$DIST"
rm -f "$DMG" "$ZIP" "$ZIP.sig"

echo "Packing $DMG ..."
STAGE="$(mktemp -d)/Caffeine"
mkdir -p "$STAGE"
ditto --norsrc --noextattr "$APP" "$STAGE/Caffeine.app"
ln -s /Applications "$STAGE/Applications"
cp "$APP/Contents/Resources/AppIcon.icns" "$STAGE/.VolumeIcon.icns"
SetFile -c icnC "$STAGE/.VolumeIcon.icns" 2>/dev/null || true
SetFile -a C "$STAGE" 2>/dev/null || true
hdiutil create -volname "Caffeine" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$(dirname "$STAGE")"

echo "Packing $ZIP ..."
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"

if [ -z "${CAFFEINE_SIGNING_KEY:-}" ] && [ -f "$HOME/.config/caffeine/update-signing-key" ]; then
    CAFFEINE_SIGNING_KEY="$(cat "$HOME/.config/caffeine/update-signing-key")"
fi
if [ -n "${CAFFEINE_SIGNING_KEY:-}" ]; then
    CAFFEINE_SIGNING_KEY="$CAFFEINE_SIGNING_KEY" swift "$DIR/Tools/sign-update.swift" sign "$ZIP" > "$ZIP.sig"
    echo "Signed -> $ZIP.sig"
else
    echo "WARNING: no signing key; the in-app updater will ignore this release." >&2
fi

(cd "$DIST" && shasum -a 256 "Caffeine-$VERSION".*)
echo "Done -> $DIST"
