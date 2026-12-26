#!/bin/bash
# Изолированные IT команды stop (STOP-1..STOP-20) и проверка --check
# при мёртвом агенте. Среда и стабы — tests/lib.sh (it_setup).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "${ROOT}/tests/lib.sh"
it_setup stop
trap it_cleanup EXIT

# STOP-1: восстановление set 1 при живом агенте, затем снятие и уборка; лог остаётся.
setup_installed 1
run_fntap stop >"${WORK}/stop1.out" 2>"${WORK}/stop1.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop1.out" "${LABEL}" "1" || C=1
grep -q '^set 1 alive=1 plist=1' "${HCALLS}" 2>/dev/null || C=1
[ "$(store_get)" = "1" ] || C=1
[ ! -e "${PLIST}" ] || C=1
[ ! -e "${SNAP}" ] || C=1
[ -f "${LOGF}" ] || C=1
wait_proc_count "${BIN}" 0 || C=1
chk STOP-1 "${C}" "rc=${RC} err=$(cat "${WORK}/stop1.err")"

# STOP-5: повторный stop сразу после STOP-1 — not running.
run_fntap stop >"${WORK}/stop5.out" 2>"${WORK}/stop5.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
[ "$(cat "${WORK}/stop5.out")" = "not running" ] || C=1
[ "$(store_get)" = "1" ] || C=1
chk STOP-5 "${C}" "rc=${RC} out=$(cat "${WORK}/stop5.out")"

# STOP-2: снимок unset — helper не вызван, defaults delete при живом агенте.
reset_state unset
run_fntap start >"${WORK}/stop2s.out" 2>"${WORK}/stop2s.err"; RC0=$?
H0="$(helper_calls)"
run_fntap stop >"${WORK}/stop2.out" 2>"${WORK}/stop2.err"; RC=$?
C=0
[ "${RC0}" -eq 0 ] || C=1
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop2.out" "${LABEL}" "unset" || C=1
[ "$(helper_calls)" = "${H0}" ] || C=1
grep -q '^delete com.apple.HIToolbox AppleFnUsageType alive=1 plist=1' "${CALLS}" 2>/dev/null || C=1
[ ! -e "${STORE}" ] || C=1
[ ! -e "${PLIST}" ] || C=1
[ ! -e "${SNAP}" ] || C=1
wait_proc_count "${BIN}" 0 || C=1
chk STOP-2 "${C}" "rc=${RC} err=$(cat "${WORK}/stop2.err")"

# STOP-3: агент и plist есть, снимка нет — unchanged, настройка не тронута.
setup_installed 1
rm -f "${SNAP}"
H0="$(helper_calls)"; D0="$(delete_calls)"
run_fntap stop >"${WORK}/stop3.out" 2>"${WORK}/stop3.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop3.out" "${LABEL}" "unchanged" || C=1
[ "$(helper_calls)" = "${H0}" ] || C=1
[ "$(delete_calls)" = "${D0}" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ ! -e "${PLIST}" ] || C=1
wait_proc_count "${BIN}" 0 || C=1
chk STOP-3 "${C}" "rc=${RC} err=$(cat "${WORK}/stop3.err")"

# STOP-4: ничего нет — ровно not running, каталог снимка и lock не созданы.
fresh_home
store_set 3
run_fntap stop >"${WORK}/stop4.out" 2>"${WORK}/stop4.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
[ "$(cat "${WORK}/stop4.out")" = "not running" ] || C=1
[ ! -s "${WORK}/stop4.err" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ ! -e "${SNAPDIR}" ] || C=1
chk STOP-4 "${C}" "rc=${RC} out=$(cat "${WORK}/stop4.out")"

# STOP-6: helper отказывает при восстановлении — код 1, всё цело; повтор успешен.
setup_installed 1
FAKE_HELPER_MODE=fail
run_fntap stop >"${WORK}/stop6.out" 2>"${WORK}/stop6.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -qi 'helper' "${WORK}/stop6.err" || C=1
[ ! -s "${WORK}/stop6.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
grep -q '^set 1 alive=1 plist=1' "${HCALLS}" 2>/dev/null || C=1
chk STOP-6 "${C}" "rc=${RC} err=$(cat "${WORK}/stop6.err")"
FAKE_HELPER_MODE=ok
run_fntap stop >"${WORK}/stop6b.out" 2>"${WORK}/stop6b.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop6b.out" "${LABEL}" "1" || C=1
chk STOP-6-recover "${C}" "rc=${RC} err=$(cat "${WORK}/stop6b.err")"

# STOP-7: helper выходит 0, но не пишет снимок — код 1, всё цело.
setup_installed 1
FAKE_HELPER_MODE=noop
run_fntap stop >"${WORK}/stop7.out" 2>"${WORK}/stop7.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/stop7.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
chk STOP-7 "${C}" "rc=${RC} err=$(cat "${WORK}/stop7.err")"

# STOP-8: defaults delete отказывает при unset — код 1, всё цело.
reset_state unset
run_fntap start >"${WORK}/stop8s.out" 2>"${WORK}/stop8s.err"; RC0=$?
FAKE_DEFAULTS_DELETE_FAIL=1
run_fntap stop >"${WORK}/stop8.out" 2>"${WORK}/stop8.err"; RC=$?
C=0
[ "${RC0}" -eq 0 ] || C=1
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/stop8.out" ] || C=1
[ "$(snap_get)" = "unset" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
chk STOP-8 "${C}" "rc=${RC} err=$(cat "${WORK}/stop8.err")"

# STOP-9: helper не найден при восстановлении — код 1 до восстановления и снятия.
setup_installed 1
HELPER_MODE=env; HELPER_PATH="${WORK}/gone-helper"
run_fntap stop >"${WORK}/stop9.out" 2>"${WORK}/stop9.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -qi 'helper' "${WORK}/stop9.err" || C=1
[ ! -s "${WORK}/stop9.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
chk STOP-9 "${C}" "rc=${RC} err=$(cat "${WORK}/stop9.err")"

# STOP-10: снимок — текст garbage — код 1 до helper и defaults, файлы целы.
setup_installed 1
printf 'garbage\n' > "${SNAP}"
S0="$(file_sum "${SNAP}")"; H0="$(helper_calls)"; D0="$(delete_calls)"
run_fntap stop >"${WORK}/stop10.out" 2>"${WORK}/stop10.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/stop10.out" ] || C=1
[ "$(file_sum "${SNAP}")" = "${S0}" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ "$(helper_calls)" = "${H0}" ] || C=1
[ "$(delete_calls)" = "${D0}" ] || C=1
chk STOP-10 "${C}" "rc=${RC} err=$(cat "${WORK}/stop10.err")"

# STOP-10b: битые снимки по очереди — каждый как STOP-10.
C=0
for v in empty nine neg float two; do
  case "${v}" in
    empty) printf '' > "${SNAP}" ;;
    nine) printf '9\n' > "${SNAP}" ;;
    neg) printf -- '-1\n' > "${SNAP}" ;;
    float) printf '1.5\n' > "${SNAP}" ;;
    two) printf '1\n2\n' > "${SNAP}" ;;
  esac
  S0="$(file_sum "${SNAP}")"
  run_fntap stop >"${WORK}/stop10b.out" 2>"${WORK}/stop10b.err"; RC=$?
  { [ "${RC}" -eq 1 ] && [ ! -s "${WORK}/stop10b.out" ] && [ "$(file_sum "${SNAP}")" = "${S0}" ] \
    && [ "$(helper_calls)" = "${H0}" ] && [ "$(delete_calls)" = "${D0}" ] \
    && [ "$(proc_count_exe "${BIN}")" = "1" ] && [ "$(store_get)" = "3" ]; } || C=1
done
chk STOP-10b "${C}" "rc=${RC} err=$(cat "${WORK}/stop10b.err")"

# STOP-11: снимок есть, plist и label отсутствуют — восстановление и код 0.
reset_state 3
mkdir -p "${SNAPDIR}"; printf '1\n' > "${SNAP}"
run_fntap stop >"${WORK}/stop11.out" 2>"${WORK}/stop11.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop11.out" "${LABEL}" "1" || C=1
grep -q '^set 1 ' "${HCALLS}" 2>/dev/null || C=1
[ "$(store_get)" = "1" ] || C=1
[ ! -e "${SNAP}" ] || C=1
chk STOP-11 "${C}" "rc=${RC} err=$(cat "${WORK}/stop11.err")"

# STOP-11b: снимок unset без plist/label — defaults delete без helper.
reset_state 3
mkdir -p "${SNAPDIR}"; printf 'unset\n' > "${SNAP}"
run_fntap stop >"${WORK}/stop11b.out" 2>"${WORK}/stop11b.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop11b.out" "${LABEL}" "unset" || C=1
[ "$(helper_calls)" = "0" ] || C=1
grep -q '^delete ' "${CALLS}" 2>/dev/null || C=1
[ ! -e "${STORE}" ] || C=1
[ ! -e "${SNAP}" ] || C=1
chk STOP-11b "${C}" "rc=${RC} err=$(cat "${WORK}/stop11b.err")"

# STOP-12: decoy-процесс с путём бинаря в командной строке не убивается.
setup_installed 1
/bin/bash -c 'while :; do sleep 1; done' decoy "${BIN}" &
DECOY=$!; TRAP_PIDS="${TRAP_PIDS} ${DECOY}"
sleep 1
run_fntap stop >"${WORK}/stop12.out" 2>"${WORK}/stop12.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop12.out" "${LABEL}" "1" || C=1
wait_proc_count "${BIN}" 0 || C=1
kill -0 "${DECOY}" 2>/dev/null || C=1
chk STOP-12 "${C}" "rc=${RC} decoy=$(kill -0 "${DECOY}" 2>/dev/null && echo alive || echo dead)"
kill "${DECOY}" 2>/dev/null || true
wait "${DECOY}" 2>/dev/null || true
TRAP_PIDS=""

# STOP-13: ручной foreground-процесс того же бинаря stop не трогает.
setup_installed 1
"${BIN}" --debug >"${WORK}/manual13.out" 2>"${WORK}/manual13.err" &
MANPID=$!; TRAP_PIDS="${TRAP_PIDS} ${MANPID}"
for i in $(seq 1 25); do kill -0 "${MANPID}" 2>/dev/null && break; sleep 0.2; done
run_fntap stop >"${WORK}/stop13.out" 2>"${WORK}/stop13.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop13.out" "${LABEL}" "1" || C=1
wait_label_absent "${LABEL}" || C=1
kill -0 "${MANPID}" 2>/dev/null || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
chk STOP-13 "${C}" "rc=${RC} manual=$(kill -0 "${MANPID}" 2>/dev/null && echo alive || echo dead)"
kill "${MANPID}" 2>/dev/null || true
wait "${MANPID}" 2>/dev/null || true
TRAP_PIDS=""

# STOP-14: битый, затем чужой plist не блокирует stop.
setup_installed 1
printf 'мусор не plist\n' > "${PLIST}"
run_fntap stop >"${WORK}/stop14.out" 2>"${WORK}/stop14.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop14.out" "${LABEL}" "1" || C=1
[ "$(store_get)" = "1" ] || C=1
[ ! -e "${PLIST}" ] || C=1
[ ! -e "${SNAP}" ] || C=1
wait_proc_count "${BIN}" 0 || C=1
chk STOP-14 "${C}" "rc=${RC} err=$(cat "${WORK}/stop14.err")"
reset_state 1
run_fntap start >"${WORK}/stop14s.out" 2>"${WORK}/stop14s.err"; RC0=$?
write_valid_plist "${PLIST}" "com.example.other" "${BIN}"
run_fntap stop >"${WORK}/stop14b.out" 2>"${WORK}/stop14b.err"; RC=$?
C=0
[ "${RC0}" -eq 0 ] || C=1
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop14b.out" "${LABEL}" "1" || C=1
[ ! -e "${PLIST}" ] || C=1
wait_proc_count "${BIN}" 0 || C=1
chk STOP-14-foreign "${C}" "rc=${RC} err=$(cat "${WORK}/stop14b.err")"

# STOP-15: label есть, plist удалён, снимка нет — unchanged, label снят.
setup_installed 1
rm -f "${PLIST}" "${SNAP}"
H0="$(helper_calls)"
run_fntap stop >"${WORK}/stop15.out" 2>"${WORK}/stop15.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop15.out" "${LABEL}" "unchanged" || C=1
[ "$(helper_calls)" = "${H0}" ] || C=1
[ "$(store_get)" = "3" ] || C=1
wait_label_absent "${LABEL}" || C=1
wait_proc_count "${BIN}" 0 || C=1
chk STOP-15 "${C}" "rc=${RC} err=$(cat "${WORK}/stop15.err")"

# STOP-16: пустой FNTAP_LABEL — эффективный живой label; launchctl целиком stub.
reset_state 3
mkdir -p "${SNAPDIR}"
write_valid_plist "${FAKE}/Library/LaunchAgents/dev.nysalabs.fntap.plist" "dev.nysalabs.fntap" "${BIN}"
printf '1\n' > "${SNAP}"
LABEL_MODE=empty
FAKE_LAUNCHCTL_MODE=fake-live
run_fntap stop >"${WORK}/stop16.out" 2>"${WORK}/stop16.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop16.out" "dev.nysalabs.fntap" "1" || C=1
grep -Eq 'bootout gui/[0-9]+/dev\.nysalabs\.fntap' "${LCALLS}" 2>/dev/null || C=1
HI="$(order_index "${ORDER}" 'helper set 1')"
BI="$(order_index "${ORDER}" 'launchctl bootout')"
{ [ -n "${HI}" ] && [ -n "${BI}" ] && [ "${HI}" -lt "${BI}" ]; } || C=1
[ ! -e "${FAKE}/Library/LaunchAgents/dev.nysalabs.fntap.plist" ] || C=1
[ ! -e "${SNAP}" ] || C=1
[ "$(store_get)" = "1" ] || C=1
chk STOP-16 "${C}" "rc=${RC} hi=${HI} bi=${BI} err=$(cat "${WORK}/stop16.err")"

# STOP-17: снимок=3 при текущем 3 — helper вызван, вторая строка 3, не unchanged.
setup_installed 1
printf '3\n' > "${SNAP}"
H0="$(helper_calls)"
run_fntap stop >"${WORK}/stop17.out" 2>"${WORK}/stop17.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop17.out" "${LABEL}" "3" || C=1
[ "$(helper_calls)" = "$((H0 + 1))" ] || C=1
[ "$(store_get)" = "3" ] || C=1
chk STOP-17 "${C}" "rc=${RC} err=$(cat "${WORK}/stop17.err")"

# STOP-18: путь снимка — каталог — код 1 до helper и defaults.
setup_installed 1
rm -f "${SNAP}"; mkdir -p "${SNAP}"
H0="$(helper_calls)"; D0="$(delete_calls)"
run_fntap stop >"${WORK}/stop18.out" 2>"${WORK}/stop18.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/stop18.out" ] || C=1
[ -d "${SNAP}" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ "$(helper_calls)" = "${H0}" ] || C=1
[ "$(delete_calls)" = "${D0}" ] || C=1
chk STOP-18 "${C}" "rc=${RC} err=$(cat "${WORK}/stop18.err")"

# STOP-19: bootout отказывает — код 1, настройка уже восстановлена, файлы сохранены; повтор доводит.
setup_installed 1
FAKE_LAUNCHCTL_MODE=fail-bootout
run_fntap stop >"${WORK}/stop19.out" 2>"${WORK}/stop19.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/stop19.out" ] || C=1
[ "$(store_get)" = "1" ] || C=1
grep -q '^set 1 alive=1 plist=1' "${HCALLS}" 2>/dev/null || C=1
[ -f "${SNAP}" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
chk STOP-19 "${C}" "rc=${RC} err=$(cat "${WORK}/stop19.err")"
reset_modes
run_fntap stop >"${WORK}/stop19b.out" 2>"${WORK}/stop19b.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop19b.out" "${LABEL}" "1" || C=1
[ ! -e "${SNAP}" ] || C=1
[ ! -e "${PLIST}" ] || C=1
wait_proc_count "${BIN}" 0 || C=1
chk STOP-19-recover "${C}" "rc=${RC} err=$(cat "${WORK}/stop19b.err")"

# STOP-20: plist есть, label отсутствует, снимка нет — unchanged, plist удалён.
reset_state 3
write_valid_plist "${PLIST}" "${LABEL}" "${BIN}"
run_fntap stop >"${WORK}/stop20.out" 2>"${WORK}/stop20.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
stop_stdout_ok "${WORK}/stop20.out" "${LABEL}" "unchanged" || C=1
[ "$(helper_calls)" = "0" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ ! -e "${PLIST}" ] || C=1
chk STOP-20 "${C}" "rc=${RC} err=$(cat "${WORK}/stop20.err")"

# Финал группы: тестового job нет; --check при мёртвом агенте работает.
C=0
"${REAL_LAUNCHCTL}" print "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 && C=1
OUT="$("${BIN}" --check 2>/dev/null)"; RC=$?
printf '%s\n' "${OUT}" | grep -q '^ready: ' || C=1
{ [ "${RC}" -eq 0 ] || [ "${RC}" -eq 1 ]; } || C=1
chk IT-deadcheck "${C}" "rc=${RC}"

printf 'SUMMARY ok=%s err=%s work=%s\n' "${PASS}" "${FAIL}" "${WORK}"
[ "${FAIL}" -eq 0 ]
