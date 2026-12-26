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
TMP_HELPER="build/fntap-fnusage.tmp.$$"
trap 'rm -f "build/fntap.tmp.$$" "build/fntap-fnusage.tmp.$$"' EXIT
swiftc_with_deadline "$SWIFTC_TIMEOUT" swiftc -O \
  -target "${ARCH}-apple-macos${MIN_MACOS}" -o "$TMP_BIN" src/*.swift
mv "$TMP_BIN" build/fntap
clang -O2 -target "${ARCH}-apple-macos${MIN_MACOS}" -o "$TMP_HELPER" \
  tools/fnusage.c -framework Carbon -framework CoreFoundation
mv "$TMP_HELPER" build/fntap-fnusage
trap - EXIT

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers"
cp build/fntap "$APP/Contents/MacOS/fntap"
cp build/fntap-fnusage "$APP/Contents/Helpers/fntap-fnusage"
chmod +x "$APP/Contents/MacOS/fntap" "$APP/Contents/Helpers/fntap-fnusage"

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

# Helper в Contents/Helpers deep-подпись сама не подхватывает — подписываем
# его отдельно, затем весь бандл, и проверяем строгой верификацией.
codesign --force --sign - "$APP/Contents/Helpers/fntap-fnusage" >/dev/null 2>&1 || true
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
codesign --verify --deep --strict "$APP"
echo "собрано: $(pwd)/${APP}"
