#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="release"
if [[ "${1:-}" == "--debug" ]]; then
    CONFIG="debug"
fi

APP_VERSION="${APP_VERSION:-0.0.1}"

echo "Building darkroom ($CONFIG, v$APP_VERSION)..."
swift build --package-path "$ROOT_DIR" -c "$CONFIG" --product darkroom

BIN_DIR="$(swift build --package-path "$ROOT_DIR" -c "$CONFIG" --show-bin-path)"
APP_DIR="$ROOT_DIR/darkroom.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR"

cp "$BIN_DIR/darkroom" "$MACOS_DIR/darkroom"
cp "$ROOT_DIR/Sources/darkroom/Resources/AppIcon.icns" "$RES_DIR/AppIcon.icns"

# Copy SwiftPM resource bundles into Contents/Resources (standard macOS .app layout)
for BUNDLE_NAME in darkroom_darkroom.bundle darkroom_DarkroomCore.bundle; do
    if [[ -d "$BIN_DIR/$BUNDLE_NAME" ]]; then
        cp -R "$BIN_DIR/$BUNDLE_NAME" "$RES_DIR/"
    fi
done

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>darkroom</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.darkroom.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>darkroom</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
touch "$APP_DIR"
echo "Packaged $APP_DIR successfully."

# On local macOS machines (outside CI), also install release builds directly into /Applications
if [[ -z "${CI:-}" && "$CONFIG" == "release" && -w "/Applications" ]]; then
    INSTALL_DIR="/Applications/darkroom.app"
    rm -rf "$INSTALL_DIR"
    cp -R "$APP_DIR" "$INSTALL_DIR"
    touch "$INSTALL_DIR"
    echo "Installed $INSTALL_DIR successfully."
fi
