#!/bin/bash
# Изолированные IT FnTap: агрегатор групп SS/HS/STOP по CLI start/stop.
# Группы живут отдельными драйверами (tests/it_ss.sh, it_race.sh,
# it_hs.sh, it_stop.sh) с общей средой из tests/lib.sh; каждая печатает
# SUMMARY ok=N err=M. Этот скрипт суммирует группы и в конце сверяет,
# что реальная настройка и реальный агент до/после равны.
# Запуск: ./tests/it_driver.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REAL_LAUNCHCTL="$(command -v launchctl || printf '/bin/launchctl')"
PASS=0; FAIL=0
ok() { printf '%s ok\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '%s err %s\n' "$1" "$2"; FAIL=$((FAIL + 1)); }

real_pid() {
  "${REAL_LAUNCHCTL}" print "gui/$(id -u)/dev.nysalabs.fntap" 2>/dev/null \
    | awk '/pid =/{print $3; exit}'
}

REAL_BEFORE="$(/usr/bin/defaults read com.apple.HIToolbox AppleFnUsageType 2>/dev/null || printf 'unset')"
REAL_PID_BEFORE="$(real_pid)"
printf 'real-before=%s real-label-pid=%s\n' "${REAL_BEFORE}" "${REAL_PID_BEFORE:-absent}"

AGG="${TMPDIR}opencode/fntap-it-agg-$$"
mkdir -p "${AGG}"
trap 'rm -rf "${AGG}"' EXIT

for d in it_ss it_race it_hs it_stop; do
  printf '== %s ==\n' "${d}"
  "${ROOT}/tests/${d}.sh" 2>&1 | tee "${AGG}/${d}.log"
  LINE="$(grep '^SUMMARY ok=' "${AGG}/${d}.log" 2>/dev/null | tail -n 1)"
  if [ -n "${LINE}" ]; then
    D_OK="$(printf '%s' "${LINE}" | sed -n 's/.*ok=\([0-9][0-9]*\).*/\1/p')"
    D_ERR="$(printf '%s' "${LINE}" | sed -n 's/.*err=\([0-9][0-9]*\).*/\1/p')"
    PASS=$((PASS + ${D_OK:-0}))
    FAIL=$((FAIL + ${D_ERR:-0}))
  else
    bad "${d}" "driver produced no SUMMARY line"
  fi
done

REAL_AFTER="$(/usr/bin/defaults read com.apple.HIToolbox AppleFnUsageType 2>/dev/null || printf 'unset')"
if [ "${REAL_AFTER}" = "${REAL_BEFORE}" ]; then
  ok IT-real-untouched
else
  bad IT-real-untouched "real=${REAL_BEFORE}->${REAL_AFTER}"
fi
REAL_PID_AFTER="$(real_pid)"
if [ "${REAL_PID_AFTER}" = "${REAL_PID_BEFORE}" ]; then
  ok IT-real-label-untouched
else
  bad IT-real-label-untouched "real-label-pid=${REAL_PID_BEFORE:-absent}->${REAL_PID_AFTER}"
fi
printf 'IT-SUMMARY ok=%s err=%s\n' "${PASS}" "${FAIL}"
[ "${FAIL}" -eq 0 ]
