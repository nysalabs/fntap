#!/bin/bash
# Изолированные IT поиска helper и канонического пути (HS-1..HS-9):
# env, libexec, Helpers, соседний файл, Cellar и путь с пробелом.
# Среда и стабы — tests/lib.sh (it_setup).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "${ROOT}/tests/lib.sh"
it_setup hs
trap it_cleanup EXIT

# HS-1: env-stub побеждает Contents/Helpers.
reset_state 1
HSP="${WORK}/hs1/FnTap.app"
mkdir -p "${HSP}/Contents/MacOS"
cp "${BIN}" "${HSP}/Contents/MacOS/fntap"; chmod +x "${HSP}/Contents/MacOS/fntap"
JA="${WORK}/journals/hs1-a.log"; JB="${WORK}/journals/hs1-b.log"
make_layout_helper "${HSP}/Contents/Helpers/fntap-fnusage" AHELPER "${JA}"
make_layout_helper "${WORK}/hs1/env-stub" BHELPER "${JB}"
BIN_UNDER_TEST="${HSP}/Contents/MacOS/fntap"; HELPER_MODE=env; HELPER_PATH="${WORK}/hs1/env-stub"
run_fntap start >"${WORK}/hs1.out" 2>"${WORK}/hs1.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q '^BHELPER set 3' "${JB}" 2>/dev/null || C=1
[ ! -s "${JA}" ] || C=1
start_stdout_ok "${WORK}/hs1.out" "${HSP}/Contents/MacOS/fntap" "${PLIST}" || C=1
[ "$(plist_value "${PLIST}" ProgramArguments.0)" = "${HSP}/Contents/MacOS/fntap" ] || C=1
wait_proc_count "${HSP}/Contents/MacOS/fntap" 1 || C=1
chk HS-1 "${C}" "rc=${RC} err=$(cat "${WORK}/hs1.err")"

# HS-2: brew-раскладка bin+libexec без env; start ничего не копирует в fake HOME.
reset_state 1
P2="${WORK}/hs2prefix"
mkdir -p "${P2}/bin"; cp "${BIN}" "${P2}/bin/fntap"; chmod +x "${P2}/bin/fntap"
J2="${WORK}/journals/hs2.log"
make_layout_helper "${P2}/libexec/fntap-fnusage" LIBEXEC "${J2}"
BIN_UNDER_TEST="${P2}/bin/fntap"; HELPER_MODE=unset
run_fntap start >"${WORK}/hs2.out" 2>"${WORK}/hs2.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q '^LIBEXEC set 3' "${J2}" 2>/dev/null || C=1
start_stdout_ok "${WORK}/hs2.out" "${P2}/bin/fntap" "${PLIST}" || C=1
[ "$(plist_value "${PLIST}" ProgramArguments.0)" = "${P2}/bin/fntap" ] || C=1
[ ! -e "${FAKE}/Applications/FnTap.app" ] || C=1
[ ! -L "${FAKE}/.local/bin/fntap" ] || C=1
wait_proc_count "${P2}/bin/fntap" 1 || C=1
chk HS-2 "${C}" "rc=${RC} err=$(cat "${WORK}/hs2.err")"

# HS-3: app-раскладка без env — stub из Contents/Helpers.
reset_state 1
HSP="${WORK}/hs3/FnTap.app"
mkdir -p "${HSP}/Contents/MacOS"
cp "${BIN}" "${HSP}/Contents/MacOS/fntap"; chmod +x "${HSP}/Contents/MacOS/fntap"
J3="${WORK}/journals/hs3.log"
make_layout_helper "${HSP}/Contents/Helpers/fntap-fnusage" HELPERS "${J3}"
BIN_UNDER_TEST="${HSP}/Contents/MacOS/fntap"; HELPER_MODE=unset
run_fntap start >"${WORK}/hs3.out" 2>"${WORK}/hs3.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q '^HELPERS set 3' "${J3}" 2>/dev/null || C=1
wait_proc_count "${HSP}/Contents/MacOS/fntap" 1 || C=1
chk HS-3 "${C}" "rc=${RC} err=$(cat "${WORK}/hs3.err")"

# HS-4: плоская раскладка, env пустая = не задана — соседний stub.
reset_state 1
D4="${WORK}/hs4flat"
mkdir -p "${D4}"; cp "${BIN}" "${D4}/fntap"; chmod +x "${D4}/fntap"
J4="${WORK}/journals/hs4.log"
make_layout_helper "${D4}/fntap-fnusage" NEIGHBOR "${J4}"
BIN_UNDER_TEST="${D4}/fntap"; HELPER_MODE=empty
run_fntap start >"${WORK}/hs4.out" 2>"${WORK}/hs4.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q '^NEIGHBOR set 3' "${J4}" 2>/dev/null || C=1
chk HS-4 "${C}" "rc=${RC} err=$(cat "${WORK}/hs4.err")"

# HS-5: env несуществующая при рабочем соседе — код 1 до снимка, сосед не вызван.
reset_state 2
D5="${WORK}/hs5flat"
mkdir -p "${D5}"; cp "${BIN}" "${D5}/fntap"; chmod +x "${D5}/fntap"
J5="${WORK}/journals/hs5.log"
make_layout_helper "${D5}/fntap-fnusage" NEIGHBOR "${J5}"
BIN_UNDER_TEST="${D5}/fntap"; HELPER_MODE=env; HELPER_PATH="${WORK}/nonexistent-helper5"
run_fntap start >"${WORK}/hs5.out" 2>"${WORK}/hs5.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${J5}" ] || C=1
[ "$(snap_get)" = "absent" ] || C=1
[ "$(proc_count_exe "${D5}/fntap")" = "0" ] || C=1
chk HS-5 "${C}" "rc=${RC} err=$(cat "${WORK}/hs5.err")"

# HS-6: libexec раньше Helpers при обоих исполняемых.
reset_state 1
D6="${WORK}/hs6"; mkdir -p "${D6}/bin"
cp "${BIN}" "${D6}/bin/fntap"; chmod +x "${D6}/bin/fntap"
J6A="${WORK}/journals/hs6-a.log"; J6B="${WORK}/journals/hs6-b.log"
make_layout_helper "${D6}/libexec/fntap-fnusage" ALIBEXEC "${J6A}"
make_layout_helper "${D6}/Helpers/fntap-fnusage" BHELPERS "${J6B}"
BIN_UNDER_TEST="${D6}/bin/fntap"; HELPER_MODE=unset
run_fntap start >"${WORK}/hs6.out" 2>"${WORK}/hs6.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q '^ALIBEXEC set 3' "${J6A}" 2>/dev/null || C=1
[ ! -s "${J6B}" ] || C=1
chk HS-6 "${C}" "rc=${RC} err=$(cat "${WORK}/hs6.err")"

# HS-6b: libexec существует, но не исполняемый — пропущен к Helpers.
reset_state 1
D6="${WORK}/hs6b"; mkdir -p "${D6}/bin"
cp "${BIN}" "${D6}/bin/fntap"; chmod +x "${D6}/bin/fntap"
J6A="${WORK}/journals/hs6b-a.log"; J6B="${WORK}/journals/hs6b-b.log"
make_layout_helper "${D6}/libexec/fntap-fnusage" ALIBEXEC "${J6A}"
chmod 644 "${D6}/libexec/fntap-fnusage"
make_layout_helper "${D6}/Helpers/fntap-fnusage" BHELPERS "${J6B}"
BIN_UNDER_TEST="${D6}/bin/fntap"; HELPER_MODE=unset
run_fntap start >"${WORK}/hs6b.out" 2>"${WORK}/hs6b.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
[ ! -s "${J6A}" ] || C=1
grep -q '^BHELPERS set 3' "${J6B}" 2>/dev/null || C=1
chk HS-6b "${C}" "rc=${RC} err=$(cat "${WORK}/hs6b.err")"

# HS-6c: кандидат libexec — каталог с битом x: пропущен к Helpers, не «выбран».
reset_state 1
D6="${WORK}/hs6c"; mkdir -p "${D6}/bin" "${D6}/libexec/fntap-fnusage"
cp "${BIN}" "${D6}/bin/fntap"; chmod +x "${D6}/bin/fntap"
J6C="${WORK}/journals/hs6c.log"
make_layout_helper "${D6}/Helpers/fntap-fnusage" BHELPERS "${J6C}"
BIN_UNDER_TEST="${D6}/bin/fntap"; HELPER_MODE=unset
run_fntap start >"${WORK}/hs6c.out" 2>"${WORK}/hs6c.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q '^BHELPERS set 3' "${J6C}" 2>/dev/null || C=1
chk HS-6c "${C}" "rc=${RC} err=$(cat "${WORK}/hs6c.err")"

# HS-5dir: env указывает на каталог — эксклюзивный отказ до снимка, сосед не вызван.
reset_state 2
D5d="${WORK}/hs5dir"; mkdir -p "${D5d}"
cp "${BIN}" "${D5d}/fntap"; chmod +x "${D5d}/fntap"
J5d="${WORK}/journals/hs5dir.log"
make_layout_helper "${D5d}/fntap-fnusage" NEIGHBOR "${J5d}"
mkdir -p "${WORK}/hs5dir-envdir"
BIN_UNDER_TEST="${D5d}/fntap"; HELPER_MODE=env; HELPER_PATH="${WORK}/hs5dir-envdir"
run_fntap start >"${WORK}/hs5dir.out" 2>"${WORK}/hs5dir.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -qi 'helper' "${WORK}/hs5dir.err" || C=1
[ ! -s "${J5d}" ] || C=1
[ "$(snap_get)" = "absent" ] || C=1
chk HS-5dir "${C}" "rc=${RC} err=$(cat "${WORK}/hs5dir.err")"

# HS-7/HS-8/HS-9: Cellar — канонический <prefix>/bin/fntap.
make_cellar_layout() {
  # $1 prefix; создаёт Cellar/bin/fntap, libexec-stub и симлинк bin/fntap.
  local pfx="$1" cellar="$1/Cellar/fntap/0.1.0"
  mkdir -p "${cellar}/bin" "${pfx}/bin"
  cp "${BIN}" "${cellar}/bin/fntap"; chmod +x "${cellar}/bin/fntap"
  make_layout_helper "${cellar}/libexec/fntap-fnusage" CELLARLIB "$2"
  ln -sf "${cellar}/bin/fntap" "${pfx}/bin/fntap"
}
reset_state 1
P7="${WORK}/hs7prefix"; J7="${WORK}/journals/hs7.log"
make_cellar_layout "${P7}" "${J7}"
BIN_UNDER_TEST="${P7}/Cellar/fntap/0.1.0/bin/fntap"; HELPER_MODE=unset
run_fntap start >"${WORK}/hs7.out" 2>"${WORK}/hs7.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q '^CELLARLIB set 3' "${J7}" 2>/dev/null || C=1
start_stdout_ok "${WORK}/hs7.out" "${P7}/bin/fntap" "${PLIST}" || C=1
[ "$(plist_value "${PLIST}" ProgramArguments.0)" = "${P7}/bin/fntap" ] || C=1
wait_proc_count "${P7}/bin/fntap" 1 || C=1
chk HS-7 "${C}" "rc=${RC} err=$(cat "${WORK}/hs7.err")"

reset_state 1
P8="${WORK}/hs8prefix"; J8="${WORK}/journals/hs8.log"
make_cellar_layout "${P8}" "${J8}"
BIN_UNDER_TEST="fntap"; HELPER_MODE=unset
CASE_PATH="${P8}/bin:${STUBBIN}:${PATH}"
PATH="${CASE_PATH}" run_fntap start >"${WORK}/hs8.out" 2>"${WORK}/hs8.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q '^CELLARLIB set 3' "${J8}" 2>/dev/null || C=1
start_stdout_ok "${WORK}/hs8.out" "${P8}/bin/fntap" "${PLIST}" || C=1
[ "$(plist_value "${PLIST}" ProgramArguments.0)" = "${P8}/bin/fntap" ] || C=1
wait_proc_count "${P8}/bin/fntap" 1 || C=1
chk HS-8 "${C}" "rc=${RC} err=$(cat "${WORK}/hs8.err")"

reset_state 1
P9="${WORK}/hs9 prefix"; J9="${WORK}/journals/hs9.log"
make_cellar_layout "${P9}" "${J9}"
BIN_UNDER_TEST="${P9}/Cellar/fntap/0.1.0/bin/fntap"; HELPER_MODE=unset
run_fntap start >"${WORK}/hs9.out" 2>"${WORK}/hs9.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
grep -q '^CELLARLIB set 3' "${J9}" 2>/dev/null || C=1
/usr/bin/plutil -lint "${PLIST}" >/dev/null 2>&1 || C=1
[ "$(plist_value "${PLIST}" ProgramArguments.0)" = "${P9}/bin/fntap" ] || C=1
start_stdout_ok "${WORK}/hs9.out" "${P9}/bin/fntap" "${PLIST}" || C=1
wait_proc_count "${P9}/bin/fntap" 1 || C=1
chk HS-9 "${C}" "rc=${RC} err=$(cat "${WORK}/hs9.err")"


printf 'SUMMARY ok=%s err=%s work=%s\n' "${PASS}" "${FAIL}" "${WORK}"
[ "${FAIL}" -eq 0 ]
