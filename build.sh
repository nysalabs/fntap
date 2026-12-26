#!/bin/bash
# Сборка FnTap.app: swiftc без Xcode, затем бандл и ad-hoc подпись.
#   ./build.sh   -> FnTap.app в корне репозитория
set -euo pipefail

cd "$(dirname "$0")"
APP="FnTap.app"
MIN_MACOS="13.0"
BUNDLE_ID="${BUNDLE_ID:-dev.nysalabs.fntap}"
ARCH="$(uname -m)"

# Дедлайн сборки: swiftc без прогресса может висеть часами, `timeout` в macOS
# нет. swiftc запускается в своей группе процессов: по alarm группе идёт TERM,
# через 2 с — KILL. SWIFTC_TIMEOUT уменьшает границу для быстрой проверки.
SWIFTC_TIMEOUT="${SWIFTC_TIMEOUT:-300}"
swiftc_with_deadline() {
  local limit="$1"; shift
  local label rc=0
  if [ $((limit % 60)) -eq 0 ]; then label="$((limit / 60)) мин"; else label="${limit} с"; fi
  perl -e '
    use POSIX ();
    use Errno qw(EINTR);
    my $limit = shift @ARGV;
    my $pid = fork();
    exit 127 unless defined $pid;
    if ($pid == 0) { POSIX::setpgid(0, 0); exec @ARGV; exit 127; }
    POSIX::setpgid($pid, $pid);
    my $timed_out = 0;
    local $SIG{ALRM} = sub {
      $timed_out = 1;
      kill "TERM", -$pid;
      sleep 2;
      kill "KILL", -$pid;
    };
    alarm $limit;
    my $r;
    do { $r = waitpid($pid, 0); } while ($r == -1 && $! == EINTR);
    my $status = $?;
    alarm 0;
    exit 142 if $timed_out;
    exit($status >> 8) if (($status & 127) == 0);
    exit(128 + ($status & 127));
  ' -- "$limit" "$@" || rc=$?
  if [ "$rc" -eq 142 ]; then
    echo "сборка зависла: swiftc без прогресса ${label}" >&2
    return 1
  fi
  return "$rc"
}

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
