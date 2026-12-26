#!/bin/bash
# Универсальная сборка FnTap: агент и helper для arm64 и x86_64 (macOS 13),
# соединение lipo в build/fntap и build/fntap-fnusage, ad-hoc подпись,
# бандл FnTap.app из универсальных бинарей.
#   ./build.sh   -> build/fntap, build/fntap-fnusage, FnTap.app в корне
set -euo pipefail

cd "$(dirname "$0")"
APP="FnTap.app"
MIN_MACOS="13.0"
BUNDLE_ID="${BUNDLE_ID:-dev.nysalabs.fntap}"

# Дедлайн swiftc — общий хелпер scripts/swiftc_deadline.sh.
SWIFTC_TIMEOUT="${SWIFTC_TIMEOUT:-300}"
. ./scripts/swiftc_deadline.sh

mkdir -p build
TMPD="build/.tmp.$$"
mkdir -p "$TMPD"
trap 'rm -rf "$TMPD"' EXIT

build_arch() {
  local arch="$1"
  swiftc_with_deadline "$SWIFTC_TIMEOUT" swiftc -O \
    -target "${arch}-apple-macos${MIN_MACOS}" -o "$TMPD/fntap-${arch}" src/*.swift
  clang -O2 -target "${arch}-apple-macos${MIN_MACOS}" -o "$TMPD/fntap-fnusage-${arch}" \
    tools/fnusage.c -framework Carbon -framework CoreFoundation
}

for arch in arm64 x86_64; do
  build_arch "$arch"
done

lipo -create "$TMPD/fntap-arm64" "$TMPD/fntap-x86_64" -output build/fntap
lipo -create "$TMPD/fntap-fnusage-arm64" "$TMPD/fntap-fnusage-x86_64" -output build/fntap-fnusage
rm -rf "$TMPD"
trap - EXIT

chmod +x build/fntap build/fntap-fnusage
if ! codesign --force --sign - build/fntap 2>&1 >/dev/null; then
  echo "build.sh: codesign failed for build/fntap" >&2
  exit 1
fi
if ! codesign --force --sign - build/fntap-fnusage 2>&1 >/dev/null; then
  echo "build.sh: codesign failed for build/fntap-fnusage" >&2
  exit 1
fi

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
