#!/bin/bash
# Builds Caffeine.app from Sources/main.swift — no Xcode required.
set -euo pipefail

APP_NAME="Caffeine"
DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$DIR/$APP_NAME.app"
BUNDLE_ID="nl.supervised.caffeine"
VERSION="2.0"

echo "Building $APP_NAME.app ..."

# Clean previous build
rm -rf "$APP"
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
        "$DIR/Sources/main.swift"
done
lipo -create "$BIN_TMP/arm64" "$BIN_TMP/x86_64" -output "$APP/Contents/MacOS/$APP_NAME"
rm -rf "$BIN_TMP"

# Info.plist — LSUIElement makes it a menu-bar-only agent (no Dock icon)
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
# (iCloud Drive adds extended attributes that make codesign refuse, so strip them first.)
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"

# Make Finder and Launch Services pick up the (new) app icon instead of a cached one.
touch "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" || true

echo "Done -> $APP"
echo "Run it with:  open \"$APP\""
