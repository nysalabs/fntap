#!/bin/bash
# Изолированные IT-проверки установки/удаления FnTap (IT-2…IT-6, IT-5b).
# Реальную настройку, реальный HOME и реальный LaunchAgent не трогает: HOME —
# каталог в $TMPDIR, defaults подменён стабом первым в PATH, системный вызов
# настройки выполняет stub-helper через FNTAP_FNUSAGE_HELPER (настоящий helper
# set не вызывается). Домен launchd gui/<uid> от HOME не изолируется, поэтому
# все тесты идут под тестовым LABEL через FNTAP_LABEL, а реальный
# dev.nysalabs.fntap драйвер не вызывает; trap снимает только тестовый сервис.
# Запуск: ./tests/it_driver.sh (собирает свой бандл под тестовый label сам)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${TMPDIR}opencode/fntap-it-$(date +%Y%m%d%H%M%S)-$$"
FAKE="${WORK}/home"
STUBBIN="${WORK}/bin"
STORE="${WORK}/fake-store"
CALLS="${STORE}.calls"
HCALLS="${STORE}.helper-calls"
SNAP="${FAKE}/Library/Application Support/FnTap/fn-usage-before"
LABEL="dev.nysalabs.fntap.it.$$"
PLIST="${FAKE}/Library/LaunchAgents/${LABEL}.plist"
DEST="${FAKE}/Applications/FnTap.app"
LINK="${FAKE}/.local/bin/fntap"
TARGET="${DEST}/Contents/MacOS/fntap"
LOGF="${FAKE}/Library/Logs/FnTap/agent.log"
PASS=0; FAIL=0

cleanup_it() {
  launchctl bootout "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 || true
  (cd "${ROOT}" && BUNDLE_ID="dev.nysalabs.fntap" ./build.sh >/dev/null 2>&1) || true
  case "${WORK:-}" in
    "${TMPDIR}opencode/"fntap-it-*) rm -rf "${WORK}" ;;
  esac
}
trap cleanup_it EXIT

real_pid() {
  launchctl print "gui/$(id -u)/dev.nysalabs.fntap" 2>/dev/null \
    | awk '/pid =/{print $3; exit}'
}

ok() { printf '%s ok\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '%s err %s\n' "$1" "$2"; FAIL=$((FAIL + 1)); }
chk() { if [ "$2" = 0 ]; then ok "$1"; else bad "$1" "$3"; fi }

run_install() {
  env HOME="${FAKE}" PATH="${STUBBIN}:${PATH}" FAKE_STORE="${STORE}" \
    FNTAP_LABEL="${LABEL}" \
    FAKE_HELPER_FAIL="${FAKE_HELPER_FAIL:-0}" \
    FNTAP_FNUSAGE_HELPER="${INSTALL_HELPER:-${WORK}/bin/fntap-fnusage-stub}" \
    "${ROOT}/install.sh" --no-build
}
run_uninstall() {
  env HOME="${FAKE}" PATH="${STUBBIN}:${PATH}" FAKE_STORE="${STORE}" \
    FNTAP_LABEL="${LABEL}" \
    FAKE_HELPER_FAIL="${FAKE_HELPER_FAIL:-0}" \
    FNTAP_FNUSAGE_HELPER="${UNINSTALL_HELPER:-${WORK}/bin/fntap-fnusage-stub}" \
    "${ROOT}/uninstall.sh" "$@"
}
proc_count() { pgrep -f "${TARGET}" 2>/dev/null | wc -l | tr -d ' '; }
helper_calls() { grep -c '^set ' "${HCALLS}" 2>/dev/null || true; }
helper_last() { tail -n 1 "${HCALLS}" 2>/dev/null || true; }
wait_procs() {
  local want="$1" i n
  for i in $(seq 1 25); do
    n="$(proc_count)"
    [ "${n}" = "${want}" ] && return 0
    sleep 1
  done
  return 1
}

rm -rf "${WORK}"
mkdir -p "${FAKE}" "${STUBBIN}"
REAL_BEFORE="$(/usr/bin/defaults read com.apple.HIToolbox AppleFnUsageType 2>/dev/null || printf 'unset')"
REAL_PID_BEFORE="$(real_pid)"
printf 'real-before=%s real-label-pid=%s test-label=%s\n' "${REAL_BEFORE}" "${REAL_PID_BEFORE:-absent}" "${LABEL}"

# Тестовый бандл со своим CFBundleIdentifier: install/uninstall сверяют его
# с BUNDLE_ID (= тестовый LABEL), бандл по умолчанию эту проверку не пройдёт.
if ! (cd "${ROOT}" && BUNDLE_ID="${LABEL}" ./build.sh >"${WORK}/test-build.log" 2>&1); then
  cat "${WORK}/test-build.log" >&2
  echo "it_driver: сборка тестового бандла не удалась" >&2
  exit 1
fi

cat > "${STUBBIN}/defaults" <<'STUB'
#!/bin/bash
store="${FAKE_STORE:?FAKE_STORE не задан}"
printf '%s\n' "$*" >> "${store}.calls"
case "${1:-}" in
  read)
    if [ -f "${store}" ]; then cat "${store}"; exit 0; fi
    echo "The domain/default pair of (com.apple.HIToolbox, AppleFnUsageType) does not exist" >&2
    exit 1
    ;;
  write)
    val=""; for a in "$@"; do val="${a}"; done
    printf '%s' "${val}" > "${store}"
    ;;
  delete)
    rm -f "${store}"
    ;;
  *)
    echo "stub defaults: неподдержанная команда ${1:-}" >&2
    exit 1
    ;;
esac
STUB
cat > "${STUBBIN}/fntap-fnusage-stub" <<'STUB'
#!/bin/bash
store="${FAKE_STORE:?FAKE_STORE не задан}"
printf '%s\n' "$*" >> "${store}.helper-calls"
if [ "${FAKE_HELPER_FAIL:-0}" = 1 ]; then
  echo "stub helper: set failed" >&2
  exit 1
fi
val=""; for a in "$@"; do val="${a}"; done
printf '%s' "${val}" > "${store}"
STUB
chmod +x "${STUBBIN}/defaults" "${STUBBIN}/fntap-fnusage-stub"
printf '1' > "${STORE}"

# IT-2: install — снимок=1 до записи, helper set 3, стаб=3, app с helper, plist, симлинк, один процесс.
run_install >"${WORK}/install1.log" 2>&1; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
[ "$(cat "${SNAP}" 2>/dev/null)" = "1" ] || C=1
[ "$(cat "${STORE}" 2>/dev/null)" = "3" ] || C=1
[ "$(helper_last)" = "set 3" ] || C=1
[ -x "${TARGET}" ] || C=1
[ -x "${DEST}/Contents/Helpers/fntap-fnusage" ] || C=1
plutil -lint "${PLIST}" >/dev/null 2>&1 || C=1
launchctl print "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 || C=1
wait_procs 1 || C=1
[ "$(readlink "${LINK}" 2>/dev/null)" = "${TARGET}" ] || C=1
[ -f "${LOGF}" ] || C=1
grep -q 'AppleFnUsageType: 3' "${WORK}/install1.log" || C=1
chk IT-2 "${C}" "rc=${RC} snap=$(cat "${SNAP}" 2>/dev/null) store=$(cat "${STORE}" 2>/dev/null) helper=$(helper_last) procs=$(proc_count)"

# IT-6: вручную стаб=7 -> повторный install: снимок остался 1, helper снова set 3, процесс один.
printf '7' > "${STORE}"
run_install >"${WORK}/install2.log" 2>&1; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
[ "$(cat "${SNAP}" 2>/dev/null)" = "1" ] || C=1
[ "$(cat "${STORE}" 2>/dev/null)" = "3" ] || C=1
[ "$(helper_calls)" = "2" ] || C=1
wait_procs 1 || C=1
chk IT-6 "${C}" "rc=${RC} snap=$(cat "${SNAP}" 2>/dev/null) calls=$(helper_calls) procs=$(proc_count)"

# IT-4: kickstart перезапускает; kill своего процесса — KeepAlive поднимает снова.
launchctl kickstart -k "gui/$(id -u)/${LABEL}" >/dev/null 2>&1
wait_procs 1; RC=$?
for pid in $(pgrep -f "${TARGET}" 2>/dev/null || true); do
  exe="$(/bin/ps -p "${pid}" -o command= 2>/dev/null | awk '{print $1}')"
  [ "${exe}" = "${TARGET}" ] && kill "${pid}" 2>/dev/null || true
done
wait_procs 1; RC2=$?
C=0; [ "${RC}" -eq 0 ] && [ "${RC2}" -eq 0 ] || C=1
chk IT-4 "${C}" "после kickstart+kill procs=$(proc_count)"

# IT-5b: helper падает на уже установленном агенте — rc=1,stderr,старое цело,процесс жив.
SUM_BIN_BEFORE="$(shasum -a 256 "${TARGET}" 2>/dev/null | awk '{print $1}')"
SUM_PLIST_BEFORE="$(shasum -a 256 "${PLIST}" 2>/dev/null | awk '{print $1}')"
FAKE_HELPER_FAIL=1
run_install >"${WORK}/install5b.log" 2>&1; RC=$?
FAKE_HELPER_FAIL=0
C=0
[ "${RC}" -eq 1 ] || C=1
grep -qi 'helper' "${WORK}/install5b.log" || C=1
[ "$(shasum -a 256 "${TARGET}" 2>/dev/null | awk '{print $1}')" = "${SUM_BIN_BEFORE}" ] || C=1
[ "$(shasum -a 256 "${PLIST}" 2>/dev/null | awk '{print $1}')" = "${SUM_PLIST_BEFORE}" ] || C=1
[ "$(cat "${SNAP}" 2>/dev/null)" = "1" ] || C=1
[ "$(proc_count)" = "1" ] || C=1
chk IT-5b "${C}" "rc=${RC} procs=$(proc_count)"

# IT-5c: падения helper'а при отсутствующем снимке — снимок создан (=текущему стабу 2), rc=1.
rm -f "${SNAP}"
printf '2' > "${STORE}"
FAKE_HELPER_FAIL=1
run_install >"${WORK}/install5c.log" 2>&1; RC=$?
FAKE_HELPER_FAIL=0
C=0
[ "${RC}" -eq 1 ] || C=1
[ "$(cat "${SNAP}" 2>/dev/null)" = "2" ] || C=1
[ "$(proc_count)" = "1" ] || C=1
chk IT-5c "${C}" "rc=${RC} snap=$(cat "${SNAP}" 2>/dev/null)"
printf '1\n' > "${SNAP}"
printf '3' > "${STORE}"

# IT-5d: helper отсутствует — rc=1 до снимка: снимок не создан, ничего не тронуто.
rm -f "${SNAP}"
INSTALL_HELPER="/nonexistent/fntap-fnusage"
run_install >"${WORK}/install5d.log" 2>&1; RC=$?
unset INSTALL_HELPER
C=0
[ "${RC}" -eq 1 ] || C=1
grep -qi 'helper' "${WORK}/install5d.log" || C=1
[ ! -e "${SNAP}" ] || C=1
[ "$(shasum -a 256 "${TARGET}" 2>/dev/null | awk '{print $1}')" = "${SUM_BIN_BEFORE}" ] || C=1
[ "$(proc_count)" = "1" ] || C=1
chk IT-5d "${C}" "rc=${RC}"
printf '1\n' > "${SNAP}"

# IT-5: битый plist — install rc=1 plutil, helper не вызывался.
printf 'мусор не plist\n' > "${PLIST}"
H_BEFORE="$(helper_calls)"
run_install >"${WORK}/install5.log" 2>&1; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -q 'plutil -lint' "${WORK}/install5.log" || C=1
[ "$(helper_calls)" = "${H_BEFORE}" ] || C=1
chk IT-5 "${C}" "rc=${RC}"

# IT-3d: --restore-fn без снимка — rc=1, ничего не удалено, helper не вызывался.
rm -f "${SNAP}"
run_uninstall --restore-fn >"${WORK}/uninstall3d.log" 2>&1; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ -f "${PLIST}" ] && [ -d "${DEST}" ] && [ -L "${LINK}" ] || C=1
[ "$(cat "${STORE}")" = "3" ] || C=1
[ "$(helper_calls)" = "${H_BEFORE}" ] || C=1
chk IT-3d "${C}" "rc=${RC} store=$(cat "${STORE}")"

# IT-3b-err: helper падает при restore — rc=1, снимок и файлы на месте, агент НЕ погашен.
printf '1\n' > "${SNAP}"
FAKE_HELPER_FAIL=1
run_uninstall --restore-fn >"${WORK}/uninstall3berr.log" 2>&1; RC=$?
FAKE_HELPER_FAIL=0
C=0
[ "${RC}" -eq 1 ] || C=1
grep -qi 'helper' "${WORK}/uninstall3berr.log" || C=1
[ -f "${SNAP}" ] && [ -d "${DEST}" ] && [ -L "${LINK}" ] || C=1
[ "$(proc_count)" = "1" ] || C=1
chk IT-3b-err "${C}" "rc=${RC} procs=$(proc_count)"

# IT-3b: restore через helper set 1 — стаб=1, файлы/снимок удалены, процесс мёртв, лог остался.
run_uninstall --restore-fn >"${WORK}/uninstall3b.log" 2>&1; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
[ "$(helper_last)" = "set 1" ] || C=1
[ "$(cat "${STORE}" 2>/dev/null)" = "1" ] || C=1
[ ! -e "${PLIST}" ] && [ ! -e "${DEST}" ] && [ ! -L "${LINK}" ] && [ ! -e "${SNAP}" ] || C=1
[ -f "${LOGF}" ] || C=1
sleep 1; [ "$(proc_count)" = "0" ] || C=1
launchctl print "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 && C=1
chk IT-3b "${C}" "rc=${RC} store=$(cat "${STORE}" 2>/dev/null) helper=$(helper_last)"

# IT-3c: снимок unset — helper не вызывается, defaults delete, ключа в стабе нет.
rm -f "${STORE}"
run_install >"${WORK}/install3c.log" 2>&1; RC=$?
C=0; [ "${RC}" -eq 0 ] || C=1
[ "$(cat "${SNAP}" 2>/dev/null)" = "unset" ] || C=1
[ "$(cat "${STORE}" 2>/dev/null)" = "3" ] || C=1
printf '4' > "${STORE}"
H_BEFORE="$(helper_calls)"
run_uninstall --restore-fn >"${WORK}/uninstall3c.log" 2>&1; RC=$?
[ "${RC}" -eq 0 ] || C=1
[ "$(helper_calls)" = "${H_BEFORE}" ] || C=1
grep -q '^delete com.apple.HIToolbox AppleFnUsageType$' "${CALLS}" || C=1
[ ! -e "${STORE}" ] || C=1
[ ! -e "${SNAP}" ] && [ ! -e "${DEST}" ] || C=1
chk IT-3c "${C}" "rc=${RC} helper-calls=${H_BEFORE}/$(helper_calls)"

# IT-3a: install (снимок 8, стаб->3), uninstall без флага — helper не вызывался, стаб остался 3.
printf '8' > "${STORE}"
run_install >"${WORK}/install3a.log" 2>&1; RC=$?
C=0; [ "${RC}" -eq 0 ] || C=1
[ "$(cat "${SNAP}" 2>/dev/null)" = "8" ] || C=1
[ "$(cat "${STORE}" 2>/dev/null)" = "3" ] || C=1
H_BEFORE="$(helper_calls)"
run_uninstall >"${WORK}/uninstall3a.log" 2>&1; RC=$?
[ "${RC}" -eq 0 ] || C=1
[ "$(helper_calls)" = "${H_BEFORE}" ] || C=1
[ "$(cat "${STORE}" 2>/dev/null)" = "3" ] || C=1
[ ! -e "${PLIST}" ] && [ ! -e "${DEST}" ] && [ ! -L "${LINK}" ] && [ ! -e "${SNAP}" ] || C=1
[ -f "${LOGF}" ] || C=1
chk IT-3a "${C}" "rc=${RC} store=$(cat "${STORE}" 2>/dev/null)"

# IT-3e повтор: второй uninstall без флага — код 0 «нечего удалять».
run_uninstall >"${WORK}/uninstall3e2.log" 2>&1; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q 'нечего удалять' "${WORK}/uninstall3e2.log" || C=1
chk IT-3e-repeat "${C}" "rc=${RC}"

# IT-3f: decoy-процесс с TARGET в командной строке, но чужим exe, не убивается uninstall.
run_install >"${WORK}/install3f.log" 2>&1; RC0=$?
/bin/bash -c 'while :; do sleep 1; done' decoy "${TARGET}" &
DECOY=$!
sleep 1
run_uninstall >"${WORK}/uninstall3f.log" 2>&1; RC=$?
C=0
[ "${RC0}" -eq 0 ] && [ "${RC}" -eq 0 ] || C=1
kill -0 "${DECOY}" 2>/dev/null || C=1
[ ! -e "${DEST}" ] || C=1
chk IT-3f-decoy "${C}" "rc=${RC} decoy-alive=$(kill -0 "${DECOY}" 2>/dev/null && echo yes || echo no)"
kill "${DECOY}" 2>/dev/null || true
wait "${DECOY}" 2>/dev/null || true

# IT-3e чужой симлинк.
run_install >"${WORK}/install3e.log" 2>&1; RC0=$?
rm -f "${LINK}"; ln -s /bin/true "${LINK}"
run_uninstall >"${WORK}/uninstall3e.log" 2>&1; RC=$?
C=0
[ "${RC0}" -eq 0 ] && [ "${RC}" -eq 1 ] || C=1
[ "$(readlink "${LINK}")" = "/bin/true" ] || C=1
[ -d "${DEST}" ] && [ -f "${PLIST}" ] || C=1
chk IT-3e-foreign-link "${C}" "rc=${RC}"
rm -f "${LINK}"
run_uninstall >/dev/null 2>&1

# IT-3e чужое приложение.
mkdir -p "${DEST}/Contents"
cat > "${DEST}/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.example.other</string>
</dict>
</plist>
EOF
run_uninstall >"${WORK}/uninstall3eapp.log" 2>&1; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ -d "${DEST}" ] || C=1
chk IT-3e-foreign-app "${C}" "rc=${RC}"
rm -rf "${DEST}"

# Финал: тестового job нет; --check при мёртвом агенте работает; реальная настройка прежняя.
C=0
launchctl print "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 && C=1
OUT="$("${ROOT}/FnTap.app/Contents/MacOS/fntap" --check 2>/dev/null)"; RC=$?
printf '%s\n' "${OUT}" | grep -q '^ready: ' || C=1
{ [ "${RC}" -eq 0 ] || [ "${RC}" -eq 1 ]; } || C=1
chk IT-4-deadcheck "${C}" "rc=${RC}"
REAL_AFTER="$(/usr/bin/defaults read com.apple.HIToolbox AppleFnUsageType 2>/dev/null || printf 'unset')"
C=0; [ "${REAL_AFTER}" = "${REAL_BEFORE}" ] || C=1
chk IT-real-untouched "${C}" "real=${REAL_BEFORE}->${REAL_AFTER}"
C=0; [ "$(real_pid)" = "${REAL_PID_BEFORE}" ] || C=1
chk IT-real-label-untouched "${C}" "real-label-pid=${REAL_PID_BEFORE:-absent}->$(real_pid)"
printf 'IT-SUMMARY ok=%s err=%s work=%s\n' "${PASS}" "${FAIL}" "${WORK}"
[ "${FAIL}" -eq 0 ]
