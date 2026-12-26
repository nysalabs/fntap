#!/bin/bash
# Сборка FnTap.app: swiftc без Xcode, затем бандл и ad-hoc подпись.
#   ./build.sh   -> FnTap.app в корне репозитория
set -euo pipefail

cd "$(dirname "$0")"
APP="FnTap.app"
MIN_MACOS="13.0"
BUNDLE_ID="${BUNDLE_ID:-dev.nysalabs.fntap}"
ARCH="$(uname -m)"

# Дедлайн swiftc — общий хелпер scripts/swiftc_deadline.sh.
SWIFTC_TIMEOUT="${SWIFTC_TIMEOUT:-300}"
. ./scripts/swiftc_deadline.sh

mkdir -p build
TMP_BIN="build/fntap.tmp.$$"
trap 'rm -f "build/fntap.tmp.$$"' EXIT
swiftc_with_deadline "$SWIFTC_TIMEOUT" swiftc -O \
  -target "${ARCH}-apple-macos${MIN_MACOS}" -o "$TMP_BIN" src/*.swift
mv "$TMP_BIN" build/fntap
trap - EXIT

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp build/fntap "$APP/Contents/MacOS/fntap"
chmod +x "$APP/Contents/MacOS/fntap"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleName</key><string>FnTap</string>
  <key>CFBundleDisplayName</key><string>FnTap</string>
  <key>CFBundleExecutable</key><string>fntap</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>${MIN_MACOS}</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "собрано: $(pwd)/${APP}"
