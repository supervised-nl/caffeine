#!/bin/bash
# Builds Caffeine.app from Sources/*.swift. No Xcode required.
set -euo pipefail

APP_NAME="Caffeine"
DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$DIR/$APP_NAME.app"
# Assemble and sign outside iCloud Drive: it keeps adding extended attributes,
# which make codesign fail. The finished app is moved into place at the end.
STAGE_DIR="$(mktemp -d)"
APP="$STAGE_DIR/$APP_NAME.app"
BUNDLE_ID="nl.supervised.caffeine"
# Version = CAFFEINE_VERSION (set by the release workflow from the git tag),
# otherwise the latest local tag, e.g. v2.1 -> 2.1.
VERSION="${CAFFEINE_VERSION:-$(git -C "$DIR" describe --tags --abbrev=0 2>/dev/null || echo 0.0)}"
VERSION="${VERSION#v}"

echo "Building $APP_NAME.app $VERSION ..."

mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

# App icon: render the iconset with a tiny Swift script, then pack it as .icns
ICONSET="$(mktemp -d)/AppIcon.iconset"
swift "$DIR/Tools/make-icon.swift" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET")"

# Compile a universal binary (Apple Silicon + Intel)
BIN_TMP="$(mktemp -d)"
for ARCH in arm64 x86_64; do
    swiftc -O -target "$ARCH-apple-macos13.0" \
        -o "$BIN_TMP/$ARCH" \
        "$DIR"/Sources/*.swift
done
lipo -create "$BIN_TMP/arm64" "$BIN_TMP/x86_64" -output "$APP/Contents/MacOS/$APP_NAME"
rm -rf "$BIN_TMP"

# Info.plist. LSUIElement makes it a menu-bar-only agent (no Dock icon)
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>                 <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>          <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>           <string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key>           <string>$APP_NAME</string>
    <key>CFBundleVersion</key>              <string>$VERSION</string>
    <key>CFBundleShortVersionString</key>   <string>$VERSION</string>
    <key>CFBundleIconFile</key>             <string>AppIcon</string>
    <key>NSHumanReadableCopyright</key>     <string>Houdt je Mac wakker.</string>
    <key>CFBundlePackageType</key>          <string>APPL</string>
    <key>LSMinimumSystemVersion</key>       <string>13.0</string>
    <key>LSUIElement</key>                  <true/>
    <key>NSHighResolutionCapable</key>      <true/>
</dict>
</plist>
PLIST

# Ad-hoc code signature so login-item registration and Gatekeeper behave locally
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"

rm -rf "$OUT"
mv "$APP" "$OUT"
rmdir "$STAGE_DIR"
APP="$OUT"

# Make Finder and Launch Services pick up the (new) app icon instead of a cached one.
touch "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" || true

echo "Done -> $APP"
echo "Run it with:  open \"$APP\""
