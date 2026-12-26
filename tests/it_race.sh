#!/bin/bash
# Изолированные IT группы start: гонки lock, битые входы, незаписываемые
# каталоги и незапускающиеся команды (SS-13..SS-21). Среда и стабы —
# tests/lib.sh (it_setup).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "${ROOT}/tests/lib.sh"
it_setup race
trap it_cleanup EXIT

# SS-13: два start параллельно — проигравший код 1 already in progress до helper.
reset_state 1
HELPER_RELEASE_FILE="${WORK}/ss13.release"; rm -f "${HELPER_RELEASE_FILE}"
FAKE_HELPER_MODE=block
run_fntap start >"${WORK}/ss13a.out" 2>"${WORK}/ss13a.err" &
FPID=$!; TRAP_PIDS="${TRAP_PIDS} ${FPID}"
for i in $(seq 1 100); do grep -q '^set ' "${HCALLS}" 2>/dev/null && break; sleep 0.1; done
FAKE_HELPER_MODE=ok
run_fntap start >"${WORK}/ss13b.out" 2>"${WORK}/ss13b.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/ss13b.out" ] || C=1
grep -q 'already in progress' "${WORK}/ss13b.err" || C=1
[ "$(helper_calls)" = "1" ] || C=1
touch "${HELPER_RELEASE_FILE}"
wait "${FPID}" 2>/dev/null; RC1=$?
TRAP_PIDS=""
[ "${RC1}" -eq 0 ] || C=1
start_stdout_ok "${WORK}/ss13a.out" "${BIN}" "${PLIST}" || C=1
[ "$(snap_get)" = "1" ] || C=1
wait_proc_count "${BIN}" 1 || C=1
chk SS-13 "${C}" "rc=${RC}/${RC1} err=$(cat "${WORK}/ss13b.err")"

# SS-13b: stop во время удерживаемого start — код 1 already in progress, ничего не тронуто.
reset_state 1
HELPER_RELEASE_FILE="${WORK}/ss13b.release"; rm -f "${HELPER_RELEASE_FILE}"
FAKE_HELPER_MODE=block
run_fntap start >"${WORK}/ss13c.out" 2>"${WORK}/ss13c.err" &
FPID=$!; TRAP_PIDS="${TRAP_PIDS} ${FPID}"
for i in $(seq 1 100); do grep -q '^set ' "${HCALLS}" 2>/dev/null && break; sleep 0.1; done
FAKE_HELPER_MODE=ok
run_fntap stop >"${WORK}/ss13d.out" 2>"${WORK}/ss13d.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/ss13d.out" ] || C=1
grep -q 'already in progress' "${WORK}/ss13d.err" || C=1
[ "$(snap_get)" = "1" ] || C=1
[ ! -e "${PLIST}" ] || C=1
[ "$(store_get)" = "1" ] || C=1
touch "${HELPER_RELEASE_FILE}"
wait "${FPID}" 2>/dev/null; RC1=$?
TRAP_PIDS=""
[ "${RC1}" -eq 0 ] || C=1
wait_proc_count "${BIN}" 1 || C=1
chk SS-13b "${C}" "rc=${RC}/${RC1} err=$(cat "${WORK}/ss13d.err")"

# SS-14: битый снимок по очереди — каждый код 1 до helper, снимок байт-в-байт цел.
reset_state 1
C=0
for v in empty garbage nine neg float two; do
  case "${v}" in
    empty) printf '' > "${SNAP}" ;;
    garbage) printf 'garbage\n' > "${SNAP}" ;;
    nine) printf '9\n' > "${SNAP}" ;;
    neg) printf -- '-1\n' > "${SNAP}" ;;
    float) printf '1.5\n' > "${SNAP}" ;;
    two) printf '1\n2\n' > "${SNAP}" ;;
  esac
  S0="$(file_sum "${SNAP}")"
  run_fntap start >"${WORK}/ss14.out" 2>"${WORK}/ss14.err"; RC=$?
  { [ "${RC}" -eq 1 ] && [ ! -s "${WORK}/ss14.out" ] && [ "$(file_sum "${SNAP}")" = "${S0}" ] \
    && [ "$(helper_calls)" = "0" ] && [ "$(store_get)" = "1" ]; } || C=1
done
chk SS-14 "${C}" "rc=${RC} err=$(cat "${WORK}/ss14.err")"

# SS-15: каталог снимка не записывается при живом агенте — код 1 до helper.
setup_installed 1
rm -f "${SNAPDIR}/fn-usage.lock"
chmod 500 "${SNAPDIR}"
store_set 2
PLIST_SUM0="$(file_sum "${PLIST}")"
run_fntap start >"${WORK}/ss15.out" 2>"${WORK}/ss15.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/ss15.out" ] || C=1
[ "$(helper_calls)" = "1" ] || C=1
[ "$(store_get)" = "2" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(file_sum "${PLIST}")" = "${PLIST_SUM0}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
chmod 700 "${SNAPDIR}"
chk SS-15 "${C}" "rc=${RC} err=$(cat "${WORK}/ss15.err")"

# SS-16: launchctl не исполняемый — код 1 с именем, снимок создан, store=3, plist остался.
reset_state 1
CASE_PATH="${ND_LC}:${STUBBIN}:${PATH}"
run_fntap start >"${WORK}/ss16.out" 2>"${WORK}/ss16.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -q 'launchctl' "${WORK}/ss16.err" || C=1
[ ! -s "${WORK}/ss16.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "0" ] || C=1
chk SS-16 "${C}" "rc=${RC} err=$(cat "${WORK}/ss16.err")"

# SS-17: каталог LaunchAgents не записывается — код 1 после снимка до helper, tmp нет.
reset_state 1
LA_DIR="$(dirname "${PLIST}")"; mkdir -p "${LA_DIR}"; chmod 500 "${LA_DIR}"
run_fntap start >"${WORK}/ss17.out" 2>"${WORK}/ss17.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/ss17.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(helper_calls)" = "0" ] || C=1
[ "$(store_get)" = "1" ] || C=1
[ ! -e "${PLIST}" ] || C=1
[ "$(find "${LA_DIR}" -name '*.tmp.*' | wc -l | tr -d ' ')" = "0" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "0" ] || C=1
chmod 700 "${LA_DIR}"
chk SS-17 "${C}" "rc=${RC} err=$(cat "${WORK}/ss17.err")"

# SS-18: plutil не исполняемый — код 1 с именем до helper, снимок создан.
reset_state 1
CASE_PATH="${ND_PL}:${STUBBIN}:${PATH}"
run_fntap start >"${WORK}/ss18.out" 2>"${WORK}/ss18.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -q 'plutil' "${WORK}/ss18.err" || C=1
[ ! -s "${WORK}/ss18.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(helper_calls)" = "0" ] || C=1
[ "$(store_get)" = "1" ] || C=1
[ ! -e "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "0" ] || C=1
chk SS-18 "${C}" "rc=${RC} err=$(cat "${WORK}/ss18.err")"

# SS-19: defaults не исполняемый первым в PATH — preflight код 1 с именем, снимка нет.
reset_state 1
CASE_PATH="${ND_DF}:${STUBBIN}:${PATH}"
run_fntap start >"${WORK}/ss19.out" 2>"${WORK}/ss19.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -q 'defaults' "${WORK}/ss19.err" || C=1
[ ! -s "${WORK}/ss19.out" ] || C=1
[ "$(snap_get)" = "absent" ] || C=1
[ "$(helper_calls)" = "0" ] || C=1
[ ! -e "${PLIST}" ] || C=1
chk SS-19 "${C}" "rc=${RC} err=$(cat "${WORK}/ss19.err")"

# SS-20: текущее значение вне 0..3 (9, затем -1) — код 1 до снимка.
reset_state 9
C=0
run_fntap start >"${WORK}/ss20.out" 2>"${WORK}/ss20.err"; RC=$?
{ [ "${RC}" -eq 1 ] && [ ! -s "${WORK}/ss20.out" ] && [ "$(snap_get)" = "absent" ] \
  && [ "$(helper_calls)" = "0" ] && [ "$(store_get)" = "9" ]; } || C=1
store_set -1
run_fntap start >"${WORK}/ss20.out" 2>"${WORK}/ss20.err"; RC=$?
{ [ "${RC}" -eq 1 ] && [ "$(snap_get)" = "absent" ] && [ "$(store_get)" = "-1" ]; } || C=1
chk SS-20 "${C}" "rc=${RC} err=$(cat "${WORK}/ss20.err")"

# SS-21: после записи helper'ом defaults read отстаёт ровно на три poll-попытки.
# Лаг считается только после helper'а (preflight-чтение не в счёт), успех —
# на 4-й попытке опроса из 5; предел 2 попыток этот кейс краснит.
reset_state 1
LAG_VALUE_FILE="${WORK}/lag-value"; printf '1' > "${LAG_VALUE_FILE}"
FAKE_READ_LAG=3
run_fntap start >"${WORK}/ss21.out" 2>"${WORK}/ss21.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
start_stdout_ok "${WORK}/ss21.out" "${BIN}" "${PLIST}" || C=1
[ "$(helper_set_count 3)" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(cat "${STORE}.lag-count" 2>/dev/null)" = "4" ] || C=1
chk SS-21 "${C}" "rc=${RC} lag=$(cat "${STORE}.lag-count" 2>/dev/null) err=$(cat "${WORK}/ss21.err")"

# SS-22: defaults read пишет ~96 КБ шума в stderr на каждое чтение (больше
# буфера пайпа) — конкурентное чтение stdout/stderr не вешает start.
reset_state 1
FAKE_READ_NOISE=3000
run_fntap start >"${WORK}/ss22.out" 2>"${WORK}/ss22.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
start_stdout_ok "${WORK}/ss22.out" "${BIN}" "${PLIST}" || C=1
[ "$(helper_set_count 3)" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
chk SS-22 "${C}" "rc=${RC} err=$(cat "${WORK}/ss22.err")"


printf 'SUMMARY ok=%s err=%s work=%s\n' "${PASS}" "${FAIL}" "${WORK}"
[ "${FAIL}" -eq 0 ]
