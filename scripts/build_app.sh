#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

BUILD_DIR="$REPO_ROOT/build"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
ICNS_PATH="$BUILD_DIR/AppIcon.icns"
APP_BUNDLE="$BUILD_DIR/MacStatus.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

CLANG_CACHE_DIR="${CLANG_MODULE_CACHE_PATH:-/tmp/mac-status-clang-cache}"
SWIFT_CACHE_DIR="${SWIFT_MODULE_CACHE_PATH:-/tmp/mac-status-module-cache}"
mkdir -p "$CLANG_CACHE_DIR" "$SWIFT_CACHE_DIR" "$BUILD_DIR"
export CLANG_MODULE_CACHE_PATH="$CLANG_CACHE_DIR"

echo "==> Building release binary (MacStatus)..."
swift build -c release --product MacStatus \
    --build-system native \
    --disable-sandbox \
    -Xswiftc -module-cache-path -Xswiftc "$SWIFT_CACHE_DIR"

BIN_DIR="$(swift build -c release --product MacStatus \
    --build-system native \
    --disable-sandbox \
    -Xswiftc -module-cache-path -Xswiftc "$SWIFT_CACHE_DIR" \
    --show-bin-path)"
RELEASE_BINARY="$BIN_DIR/MacStatus"

if [[ ! -x "$RELEASE_BINARY" ]]; then
    echo "Error: Built binary not found or not executable at $RELEASE_BINARY" >&2
    exit 1
fi

echo "==> Generating AppIcon.iconset..."
rm -rf "$ICONSET_DIR" "$ICNS_PATH"
swift -module-cache-path "$SWIFT_CACHE_DIR" "$SCRIPT_DIR/generate_icon.swift" "$ICONSET_DIR"

echo "==> Compiling AppIcon.icns..."
if iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH" 2>/dev/null; then
    echo "Compiled AppIcon.icns via iconutil."
else
    echo "iconutil unavailable in current environment (e.g. Seatbelt sandbox); assembling AppIcon.icns directly..."
    swift -module-cache-path "$SWIFT_CACHE_DIR" "$SCRIPT_DIR/generate_icon.swift" "$ICONSET_DIR" --icns "$ICNS_PATH"
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$RELEASE_BINARY" "$MACOS_DIR/MacStatus"
chmod +x "$MACOS_DIR/MacStatus"
cp "$ICNS_PATH" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>tr</string>
    <key>CFBundleDisplayName</key>
    <string>MacStatus</string>
    <key>CFBundleExecutable</key>
    <string>MacStatus</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.enginbolat.macstatus</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MacStatus</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Signing and verifying $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --verbose "$APP_BUNDLE"

echo "==> Running full Swift test suite (MACSTATUS_REQUIRE_BUNDLE=1)..."
MACSTATUS_REQUIRE_BUNDLE=1 swift test \
    --build-system native \
    --disable-sandbox \
    -Xswiftc -module-cache-path -Xswiftc "$SWIFT_CACHE_DIR"

echo "==> Successfully built, signed, and verified $APP_BUNDLE"
