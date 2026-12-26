#!/bin/bash
# Изолированные IT группы start: базовые пути и отказы preflight/helper
# (SS-1..SS-12b). Среда, стабы и запуск — tests/lib.sh (it_setup).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "${ROOT}/tests/lib.sh"
it_setup ss
trap it_cleanup EXIT

# SS-1: первый start — снимок=1 до helper, один set 3, plist и процесс по контракту.
reset_state 1
run_fntap start >"${WORK}/ss1.out" 2>"${WORK}/ss1.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
start_stdout_ok "${WORK}/ss1.out" "${BIN}" "${PLIST}" || C=1
[ ! -s "${WORK}/ss1.err" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ "$(helper_set_count 3)" = "1" ] || C=1
/usr/bin/plutil -lint "${PLIST}" >/dev/null 2>&1 || C=1
[ "$(plist_value "${PLIST}" Label)" = "${LABEL}" ] || C=1
[ "$(plist_value "${PLIST}" ProgramArguments.0)" = "${BIN}" ] || C=1
[ "$(plist_value "${PLIST}" RunAtLoad)" = "true" ] || C=1
[ "$(plist_value "${PLIST}" KeepAlive)" = "true" ] || C=1
[ "$(plist_value "${PLIST}" ProcessType)" = "Interactive" ] || C=1
[ "$(plist_value "${PLIST}" StandardOutPath)" = "${LOGF}" ] || C=1
wait_proc_count "${BIN}" 1 || C=1
wait_label_loaded "${LABEL}" || C=1
[ -f "${LOGF}" ] || C=1
chk SS-1 "${C}" "rc=${RC} snap=$(snap_get) store=$(store_get) err=$(cat "${WORK}/ss1.err")"

# SS-2: повторный start после ручной смены store на 2 — снимок прежний, set 3 снова, процесс один.
store_set 2
run_fntap start >"${WORK}/ss2.out" 2>"${WORK}/ss2.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
start_stdout_ok "${WORK}/ss2.out" "${BIN}" "${PLIST}" || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(helper_set_count 3)" = "2" ] || C=1
[ "$(store_get)" = "3" ] || C=1
wait_proc_count "${BIN}" 1 || C=1
chk SS-2 "${C}" "rc=${RC} snap=$(snap_get) calls=$(helper_calls)"

# SS-3: start при отсутствующем ключе — снимок unset.
reset_state unset
run_fntap start >"${WORK}/ss3.out" 2>"${WORK}/ss3.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
[ "$(snap_get)" = "unset" ] || C=1
[ "$(store_get)" = "3" ] || C=1
wait_proc_count "${BIN}" 1 || C=1
chk SS-3 "${C}" "rc=${RC} snap=$(snap_get)"

# SS-4: снимок уже есть (1) при store=2 — не перезаписан.
bootout_test_label
rm -f "${PLIST}"
mkdir -p "${SNAPDIR}"; printf '1\n' > "${SNAP}"
reset_modes; reset_journals; store_set 2
run_fntap start >"${WORK}/ss4.out" 2>"${WORK}/ss4.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
wait_proc_count "${BIN}" 1 || C=1
chk SS-4 "${C}" "rc=${RC} snap=$(snap_get)"

# SS-5: env-helper несуществующий эксклюзивно — код 1 до снимка/helper, сосед не вызван, агент цел.
L5="${WORK}/ss5layout"
mkdir -p "${L5}/bin"; cp "${BIN}" "${L5}/bin/fntap"; chmod +x "${L5}/bin/fntap"
make_layout_helper "${L5}/bin/fntap-fnusage" NEIGHBOR "${WORK}/journals/ss5-neighbor.log"
J5="${WORK}/journals/ss5-neighbor.log"
store_set 2
PLIST_SUM0="$(file_sum "${PLIST}")"
BIN_UNDER_TEST="${L5}/bin/fntap"; HELPER_MODE=env; HELPER_PATH="${WORK}/nonexistent-helper"
run_fntap start >"${WORK}/ss5.out" 2>"${WORK}/ss5.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -qi 'helper' "${WORK}/ss5.err" || C=1
[ ! -s "${WORK}/ss5.out" ] || C=1
[ ! -s "${J5}" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(file_sum "${PLIST}")" = "${PLIST_SUM0}" ] || C=1
[ "$(store_get)" = "2" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
chk SS-5 "${C}" "rc=${RC} err=$(cat "${WORK}/ss5.err")"
rm -f "${SNAP}"
run_fntap start >"${WORK}/ss5b.out" 2>"${WORK}/ss5b.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ "$(snap_get)" = "absent" ] || C=1
[ ! -s "${J5}" ] || C=1
chk SS-5-nosnap "${C}" "rc=${RC} err=$(cat "${WORK}/ss5b.err")"

# SS-6: единственный кандидат рядом не исполняемый — helper не найден, снимка нет.
reset_state 2
L6="${WORK}/ss6layout"
mkdir -p "${L6}/bin"; cp "${BIN}" "${L6}/bin/fntap"; chmod +x "${L6}/bin/fntap"
printf '#!/bin/bash\nexit 0\n' > "${L6}/bin/fntap-fnusage"; chmod 644 "${L6}/bin/fntap-fnusage"
BIN_UNDER_TEST="${L6}/bin/fntap"; HELPER_MODE=unset
run_fntap start >"${WORK}/ss6.out" 2>"${WORK}/ss6.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -qi 'helper' "${WORK}/ss6.err" || C=1
[ "$(snap_get)" = "absent" ] || C=1
[ "$(store_get)" = "2" ] || C=1
[ "$(proc_count_exe "${L6}/bin/fntap")" = "0" ] || C=1
chk SS-6 "${C}" "rc=${RC} err=$(cat "${WORK}/ss6.err")"

# SS-7: helper отказывает при живом агенте — код 1, всё прежнее цело, процесс жив.
setup_installed 1
store_set 2
PLIST_SUM0="$(file_sum "${PLIST}")"; BIN_SUM0="$(file_sum "${BIN}")"
FAKE_HELPER_MODE=fail
run_fntap start >"${WORK}/ss7.out" 2>"${WORK}/ss7.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -qi 'helper' "${WORK}/ss7.err" || C=1
[ ! -s "${WORK}/ss7.out" ] || C=1
[ "$(file_sum "${PLIST}")" = "${PLIST_SUM0}" ] || C=1
[ "$(file_sum "${BIN}")" = "${BIN_SUM0}" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(store_get)" = "2" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
chk SS-7 "${C}" "rc=${RC} err=$(cat "${WORK}/ss7.err")"

# SS-8: helper отказывает при отсутствующем снимке — снимок создан (=2), агент цел.
rm -f "${SNAP}"
run_fntap start >"${WORK}/ss8.out" 2>"${WORK}/ss8.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ "$(snap_get)" = "2" ] || C=1
[ "$(file_sum "${PLIST}")" = "${PLIST_SUM0}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
chk SS-8 "${C}" "rc=${RC} snap=$(snap_get)"

# SS-9: helper выходит 0, но значение не пишет (агент есть) — код 1 после опроса.
# Дельта чтений defaults = 1 preflight + 5 poll-попыток: предел 2 попыток краснит.
printf '1\n' > "${SNAP}"
store_set 2
FAKE_HELPER_MODE=noop
R0="$(count_matching "${CALLS}" '^read ')"
run_fntap start >"${WORK}/ss9.out" 2>"${WORK}/ss9.err"; RC=$?
R1="$(count_matching "${CALLS}" '^read ')"
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/ss9.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(file_sum "${PLIST}")" = "${PLIST_SUM0}" ] || C=1
[ "$(store_get)" = "2" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "1" ] || C=1
[ "$((R1 - R0))" = "6" ] || C=1
chk SS-9 "${C}" "rc=${RC} reads=$((R1 - R0)) err=$(cat "${WORK}/ss9.err")"

# SS-10: helper не пишет, агента нет — код 1, снимок создан, plist нет.
reset_state 1
FAKE_HELPER_MODE=noop
run_fntap start >"${WORK}/ss10.out" 2>"${WORK}/ss10.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ ! -e "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "0" ] || C=1
[ "$(store_get)" = "1" ] || C=1
chk SS-10 "${C}" "rc=${RC} snap=$(snap_get)"

# SS-11: bootstrap отказывает при первом запуске — код 1 с маркером, снимок и plist остались.
reset_state 1
FAKE_LAUNCHCTL_MODE=fail-bootstrap
run_fntap start >"${WORK}/ss11.out" 2>"${WORK}/ss11.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -q 'bootstrap' "${WORK}/ss11.err" || C=1
[ ! -s "${WORK}/ss11.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "0" ] || C=1
chk SS-11 "${C}" "rc=${RC} err=$(cat "${WORK}/ss11.err")"

# SS-11b: bootstrap отказывает при повторном start — старый не восстановлен; повтор доводит.
reset_modes
run_fntap start >"${WORK}/ss11b0.out" 2>"${WORK}/ss11b0.err"; RC0=$?
FAKE_LAUNCHCTL_MODE=fail-bootstrap
run_fntap start >"${WORK}/ss11b.out" 2>"${WORK}/ss11b.err"; RC=$?
C=0
[ "${RC0}" -eq 0 ] || C=1
[ "${RC}" -eq 1 ] || C=1
grep -q 'bootstrap' "${WORK}/ss11b.err" || C=1
[ ! -s "${WORK}/ss11b.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "0" ] || C=1
chk SS-11b "${C}" "rc=${RC} err=$(cat "${WORK}/ss11b.err")"
reset_modes
run_fntap start >"${WORK}/ss11c0.out" 2>"${WORK}/ss11c0.err"; RC=$?
C=0
[ "${RC}" -eq 0 ] || C=1
[ "$(snap_get)" = "1" ] || C=1
wait_proc_count "${BIN}" 1 || C=1
chk SS-11b-recover "${C}" "rc=${RC} err=$(cat "${WORK}/ss11c0.err")"

# SS-11c: bootstrap выходит 0, но pid нет — код 1 с маркером bootstrap.
reset_state 1
FAKE_LAUNCHCTL_MODE=bootstrap-nopid
run_fntap start >"${WORK}/ss11c.out" 2>"${WORK}/ss11c.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
grep -q 'bootstrap' "${WORK}/ss11c.err" || C=1
[ ! -s "${WORK}/ss11c.out" ] || C=1
[ "$(snap_get)" = "1" ] || C=1
[ -f "${PLIST}" ] || C=1
[ "$(store_get)" = "3" ] || C=1
[ "$(proc_count_exe "${BIN}")" = "0" ] || C=1
chk SS-11c "${C}" "rc=${RC} err=$(cat "${WORK}/ss11c.err")"

# SS-12: существующий plist — мусор: preflight код 1 до снимка и helper.
reset_state 1
LA_DIR="$(dirname "${PLIST}")"; mkdir -p "${LA_DIR}"
printf 'мусор не plist\n' > "${PLIST}"
PLIST_SUM0="$(file_sum "${PLIST}")"
run_fntap start >"${WORK}/ss12.out" 2>"${WORK}/ss12.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ ! -s "${WORK}/ss12.out" ] || C=1
[ "$(file_sum "${PLIST}")" = "${PLIST_SUM0}" ] || C=1
[ "$(snap_get)" = "absent" ] || C=1
[ "$(store_get)" = "1" ] || C=1
[ "$(helper_calls)" = "0" ] || C=1
chk SS-12 "${C}" "rc=${RC} err=$(cat "${WORK}/ss12.err")"

# SS-12b: plist валиден по lint, но Label чужой — как SS-12.
write_valid_plist "${PLIST}" "com.example.other" "${BIN}"
PLIST_SUM0="$(file_sum "${PLIST}")"
/usr/bin/plutil -lint "${PLIST}" >/dev/null 2>&1 || PLIST_SUM0="lint-broken"
run_fntap start >"${WORK}/ss12b.out" 2>"${WORK}/ss12b.err"; RC=$?
C=0
[ "${RC}" -eq 1 ] || C=1
[ "$(file_sum "${PLIST}")" = "${PLIST_SUM0}" ] || C=1
[ "$(snap_get)" = "absent" ] || C=1
[ "$(store_get)" = "1" ] || C=1
[ "$(helper_calls)" = "0" ] || C=1
chk SS-12b "${C}" "rc=${RC} err=$(cat "${WORK}/ss12b.err")"


printf 'SUMMARY ok=%s err=%s work=%s\n' "${PASS}" "${FAIL}" "${WORK}"
[ "${FAIL}" -eq 0 ]
