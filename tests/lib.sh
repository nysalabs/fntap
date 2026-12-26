#!/bin/bash
# Общие помощники изолированных IT для tests/it_driver.sh: отчёты,
# стабы defaults/launchctl/helper, подсчёт процессов по exe-пути,
# раскладки helper и запуск бинаря со средой кейса. Не тест сам по себе.
# Переменные WORK, FAKE, STUBBIN, STORE, SNAP, SNAPDIR, PLIST, LABEL,
# ROOT и REAL_LAUNCHCTL задаёт драйвер до подключения файла.

ok() { printf '%s ok\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '%s err %s\n' "$1" "$2"; FAIL=$((FAIL + 1)); }
chk() { if [ "$2" = 0 ]; then ok "$1"; else bad "$1" "$3"; fi }

reset_modes() {
  FAKE_HELPER_MODE=ok
  FAKE_LAUNCHCTL_MODE=off
  FAKE_DEFAULTS_DELETE_FAIL=0
  FAKE_READ_LAG=0
  FAKE_READ_NOISE=0
  LAG_VALUE_FILE=""
  HELPER_RELEASE_FILE=""
  HELPER_MODE=env
  HELPER_PATH="${STUBBIN}/fntap-fnusage-stub"
  LABEL_MODE=test
  CASE_PATH="${STUBBIN}:${PATH}"
  BIN_UNDER_TEST="${ROOT}/build/fntap"
}

store_set() {
  if [ "$1" = unset ]; then rm -f "${STORE}"; else printf '%s' "$1" > "${STORE}"; fi
}

store_get() {
  if [ -f "${STORE}" ]; then cat "${STORE}"; else printf 'unset'; fi
}

snap_get() {
  if [ -f "${SNAP}" ]; then cat "${SNAP}"; else printf 'absent'; fi
}

count_matching() {
  # $1 файл, $2 grep-шаблон; отсутствующий журнал — ноль вызовов.
  if [ ! -f "$1" ]; then printf '0'; return; fi
  grep -c "$2" "$1" 2>/dev/null || true
}

helper_calls() { count_matching "${HCALLS}" '^set '; }
helper_set_count() { count_matching "${HCALLS}" "^set $1 "; }
delete_calls() { count_matching "${CALLS}" '^delete '; }
launchctl_count() { count_matching "${LCALLS}" "$1"; }

order_index() {
  # Номер первой строки $2 в журнале порядка, пусто если нет.
  grep -n "$2" "${ORDER}" 2>/dev/null | head -n 1 | cut -d: -f1
}

file_sum() { shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'; }

proc_count_exe() {
  # Процесс считается своим, только если командная строка начинается
  # с разыскиваемого пути целиком; decoy с путём в аргументах не наш.
  local want="$1" pid cmd n=0
  for pid in $(pgrep -f "${want}" 2>/dev/null || true); do
    cmd="$(/bin/ps -p "${pid}" -o command= 2>/dev/null || true)"
    case "${cmd}" in
      "${want}"|"${want} "*) n=$((n + 1)) ;;
    esac
  done
  printf '%s' "${n}"
}

wait_proc_count() {
  # $1 exe-путь, $2 ожидаемое число; опрос до ~10 с.
  local i
  for i in $(seq 1 50); do
    [ "$(proc_count_exe "$1")" = "$2" ] && return 0
    sleep 0.2
  done
  return 1
}

label_has_pid() {
  local out
  out="$("${REAL_LAUNCHCTL}" print "gui/$(id -u)/$1" 2>/dev/null || true)"
  case "$out" in *'pid ='*) return 0 ;; *) return 1 ;; esac
}

wait_label_loaded() {
  local i
  for i in $(seq 1 50); do
    label_has_pid "$1" && return 0
    sleep 0.2
  done
  return 1
}

wait_label_absent() {
  local i
  for i in $(seq 1 50); do
    "${REAL_LAUNCHCTL}" print "gui/$(id -u)/$1" >/dev/null 2>&1 || return 0
    sleep 0.2
  done
  return 1
}

bootout_test_label() {
  "${REAL_LAUNCHCTL}" bootout "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 || true
  wait_label_absent "${LABEL}" || true
}

reset_journals() {
  rm -f "${STORE}.calls" "${STORE}.helper-calls" "${STORE}.launchctl-calls" "${STORE}.order" \
    "${STORE}.lag-count" "${STORE}.lag-started"
}

reset_state() {
  # $1 — значение store до кейса (число или unset)
  bootout_test_label
  rm -f "${PLIST}"
  rm -rf "${SNAP}"
  reset_modes
  reset_journals
  store_set "$1"
}

fresh_home() {
  bootout_test_label
  rm -rf "${FAKE}"
  mkdir -p "${FAKE}"
  reset_modes
  reset_journals
}

run_fntap() {
  # $1 — start|stop; среда кейса — глобальные переменные reset_modes.
  local sub="$1" labelv="${LABEL}"
  [ "${LABEL_MODE}" = empty ] && labelv=""
  local envargs=(
    HOME="${FAKE}"
    PATH="${CASE_PATH}"
    FAKE_STORE="${STORE}"
    FNTAP_LABEL="${labelv}"
    FAKE_HELPER_MODE="${FAKE_HELPER_MODE}"
    FAKE_LAUNCHCTL_MODE="${FAKE_LAUNCHCTL_MODE}"
    FAKE_DEFAULTS_DELETE_FAIL="${FAKE_DEFAULTS_DELETE_FAIL}"
    FAKE_READ_LAG="${FAKE_READ_LAG}"
    FAKE_READ_NOISE="${FAKE_READ_NOISE}"
    FAKE_LAG_VALUE_FILE="${LAG_VALUE_FILE}"
    FAKE_HELPER_RELEASE="${HELPER_RELEASE_FILE}"
  )
  if [ "${HELPER_MODE}" = unset ]; then
    env -u FNTAP_FNUSAGE_HELPER "${envargs[@]}" "${BIN_UNDER_TEST}" "${sub}"
  elif [ "${HELPER_MODE}" = empty ]; then
    env FNTAP_FNUSAGE_HELPER="" "${envargs[@]}" "${BIN_UNDER_TEST}" "${sub}"
  else
    env FNTAP_FNUSAGE_HELPER="${HELPER_PATH}" "${envargs[@]}" "${BIN_UNDER_TEST}" "${sub}"
  fi
}

setup_installed() {
  # $1 — значение store до стартового запуска; снимок = $1, store после = 3.
  reset_state "$1"
  run_fntap start >"${WORK}/setup-start.out" 2>"${WORK}/setup-start.err"
  local rc=$?
  if [ "${rc}" -ne 0 ]; then
    printf 'setup_installed: start rc=%s err=%s\n' "${rc}" "$(cat "${WORK}/setup-start.err")" >&2
  fi
  return "${rc}"
}

start_stdout_ok() {
  # $1 файл stdout, $2 ожидаемый started-путь, $3 ожидаемый plist
  [ "$(wc -l < "$1" | tr -d ' ')" = 3 ] || return 1
  [ "$(sed -n '1p' "$1")" = "started: $2" ] || return 1
  [ "$(sed -n '2p' "$1")" = "LaunchAgent: $3" ] || return 1
  [ "$(sed -n '3p' "$1")" = "AppleFnUsageType: 3" ]
}

stop_stdout_ok() {
  # $1 файл stdout, $2 label, $3 вторая строка целиком после префикса
  [ "$(wc -l < "$1" | tr -d ' ')" = 2 ] || return 1
  [ "$(sed -n '1p' "$1")" = "stopped: $2" ] || return 1
  [ "$(sed -n '2p' "$1")" = "AppleFnUsageType: $3" ]
}

plist_value() {
  # $1 plist, $2 ключ для plutil -extract
  /usr/bin/plutil -extract "$2" raw "$1" 2>/dev/null || true
}

write_valid_plist() {
  # $1 путь, $2 label, $3 ProgramArguments[0]
  mkdir -p "$(dirname "$1")"
  printf '%s\n' \
    '<?xml version="1.0" encoding="UTF-8"?>' \
    '<plist version="1.0"><dict>' \
    "<key>Label</key><string>$2</string>" \
    "<key>ProgramArguments</key><array><string>$3</string></array>" \
    '<key>RunAtLoad</key><true/><key>KeepAlive</key><true/>' \
    '</dict></plist>' > "$1"
}

make_nonexec_stub() {
  # $1 каталог, $2 имя: файл существует, но не исполняемый.
  mkdir -p "$1"
  printf '#!/bin/bash\nexit 99\n' > "$1/$2"
  chmod 644 "$1/$2"
}

make_layout_helper() {
  # $1 путь stub, $2 метка в журнале, $3 журнал: stub пишет метку,
  # аргументы и значение store (как настоящий helper).
  mkdir -p "$(dirname "$1")"
  {
    printf '#!/bin/bash\n'
    printf 'printf "%%s %%s\\n" "%s" "$*" >> "%s"\n' "$2" "$3"
    printf 's="${FAKE_STORE:?FAKE_STORE не задан}"\n'
    printf 'printf "%%s" "${2:-}" > "$s"\n'
  } > "$1"
  chmod +x "$1"
}

make_defaults_stub() {
  cat > "${STUBBIN}/defaults" <<'STUB'
#!/bin/bash
store="${FAKE_STORE:?FAKE_STORE не задан}"
printf '%s\n' "$*" >> "${store}.calls"
alive_plist() {
  lbl="${FNTAP_LABEL:-dev.nysalabs.fntap}"
  a=0; p=0
  launchctl print "gui/$(id -u)/${lbl}" >/dev/null 2>&1 && a=1
  [ -f "${HOME}/Library/LaunchAgents/${lbl}.plist" ] && p=1
  printf '%s' "${a} ${p}"
}
case "${1:-}" in
  read)
    noise="${FAKE_READ_NOISE:-0}"
    if [ "${noise}" -gt 0 ] 2>/dev/null; then
      i=0
      while [ "${i}" -lt "${noise}" ]; do
        echo "noise ${i} padding padding padding" >&2
        i=$((i + 1))
      done
    fi
    lag="${FAKE_READ_LAG:-0}"
    if [ "${lag}" -gt 0 ] 2>/dev/null && [ -f "${store}.lag-started" ] && [ -n "${FAKE_LAG_VALUE_FILE:-}" ] && [ -f "${FAKE_LAG_VALUE_FILE}" ]; then
      cfile="${store}.lag-count"; c=0
      [ -f "${cfile}" ] && c="$(cat "${cfile}")"
      c=$((c + 1)); printf '%s' "${c}" > "${cfile}"
      if [ "${c}" -le "${lag}" ]; then cat "${FAKE_LAG_VALUE_FILE}"; exit 0; fi
    fi
    if [ -f "${store}" ]; then cat "${store}"; exit 0; fi
    echo "The domain/default pair does not exist" >&2
    exit 1
    ;;
  write)
    val=""; for a in "$@"; do val="${a}"; done
    printf '%s' "${val}" > "${store}"
    ;;
  delete)
    ap="$(alive_plist)"
    printf '%s alive=%s plist=%s\n' "$*" "${ap%% *}" "${ap##* }" >> "${store}.calls"
    printf 'defaults %s alive=%s plist=%s\n' "$*" "${ap%% *}" "${ap##* }" >> "${store}.order"
    if [ "${FAKE_DEFAULTS_DELETE_FAIL:-0}" = 1 ]; then
      echo "stub defaults: delete refused" >&2
      exit 1
    fi
    rm -f "${store}"
    ;;
  *)
    echo "stub defaults: неподдержанная команда ${1:-}" >&2
    exit 1
    ;;
esac
STUB
  chmod +x "${STUBBIN}/defaults"
}

make_launchctl_stub() {
  cat > "${STUBBIN}/launchctl" <<'STUB'
#!/bin/bash
store="${FAKE_STORE:?FAKE_STORE не задан}"
line="launchctl $*"
printf '%s\n' "${line}" >> "${store}.launchctl-calls"
printf '%s\n' "${line}" >> "${store}.order"
case "${FAKE_LAUNCHCTL_MODE:-off}" in
  fail-bootstrap)
    if [ "${1:-}" = bootstrap ]; then echo "stub: bootstrap refused" >&2; exit 1; fi
    ;;
  bootstrap-nopid)
    if [ "${1:-}" = bootstrap ]; then exit 0; fi
    if [ "${1:-}" = print ]; then echo "stub print without identifier"; exit 0; fi
    ;;
  fail-bootout)
    if [ "${1:-}" = bootout ]; then echo "stub: bootout refused" >&2; exit 1; fi
    ;;
  fake-live)
    case "${1:-}" in
      print) printf 'service = stub\narchitecture = arm64\npid = 424242\n'; exit 0 ;;
      bootout) exit 0 ;;
      bootstrap) exit 0 ;;
    esac
    ;;
esac
exec /bin/launchctl "$@"
STUB
  chmod +x "${STUBBIN}/launchctl"
}

make_helper_stub() {
  cat > "${STUBBIN}/fntap-fnusage-stub" <<'STUB'
#!/bin/bash
store="${FAKE_STORE:?FAKE_STORE не задан}"
lbl="${FNTAP_LABEL:-dev.nysalabs.fntap}"
alive=0; plist=0
launchctl print "gui/$(id -u)/${lbl}" >/dev/null 2>&1 && alive=1
[ -f "${HOME}/Library/LaunchAgents/${lbl}.plist" ] && plist=1
printf '%s alive=%s plist=%s\n' "$*" "${alive}" "${plist}" >> "${store}.helper-calls"
printf 'helper %s alive=%s plist=%s\n' "$*" "${alive}" "${plist}" >> "${store}.order"
if [ "${FAKE_READ_LAG:-0}" -gt 0 ] 2>/dev/null; then : > "${store}.lag-started"; fi
case "${FAKE_HELPER_MODE:-ok}" in
  fail)
    echo "stub helper: set failed" >&2
    exit 1
    ;;
  block)
    rel="${FAKE_HELPER_RELEASE:?FAKE_HELPER_RELEASE не задан}"
    n=0
    while [ ! -f "${rel}" ] && [ "${n}" -lt 600 ]; do sleep 0.1; n=$((n + 1)); done
    printf '%s' "${2:-}" > "${store}"
    ;;
  noop)
    ;;
  wrong)
    printf '2' > "${store}"
    ;;
  *)
    printf '%s' "${2:-}" > "${store}"
    ;;
esac
STUB
  chmod +x "${STUBBIN}/fntap-fnusage-stub"
}

it_cleanup() {
  for p in ${TRAP_PIDS}; do kill "${p}" 2>/dev/null || true; done
  bootout_test_label
  chmod -R u+w "${WORK}" 2>/dev/null || true
  case "${WORK:-}" in
    "${TMPDIR}opencode/"fntap-it-*) rm -rf "${WORK}" ;;
  esac
}

it_setup() {
  # $1 — префикс группы кейсов; задаёт WORK/FAKE/стабы, собирает бинарь.
  local prefix="$1"
  WORK="${TMPDIR}opencode/fntap-it-${prefix}-$(date +%Y%m%d%H%M%S)-$$"
  FAKE="${WORK}/home"
  STUBBIN="${WORK}/bin"
  STORE="${WORK}/fake-store"
  CALLS="${STORE}.calls"
  HCALLS="${STORE}.helper-calls"
  LCALLS="${STORE}.launchctl-calls"
  ORDER="${STORE}.order"
  SNAPDIR="${FAKE}/Library/Application Support/FnTap"
  SNAP="${SNAPDIR}/fn-usage-before"
  LABEL="dev.nysalabs.fntap.it.$$"
  PLIST="${FAKE}/Library/LaunchAgents/${LABEL}.plist"
  LOGF="${FAKE}/Library/Logs/FnTap/agent.log"
  BIN="${ROOT}/build/fntap"
  PASS=0; FAIL=0; TRAP_PIDS=""
  REAL_LAUNCHCTL="$(command -v launchctl || printf '/bin/launchctl')"
  mkdir -p "${FAKE}" "${STUBBIN}" "${WORK}/journals"
  ND_LC="${WORK}/nonexec-launchctl"; make_nonexec_stub "${ND_LC}" launchctl
  ND_PL="${WORK}/nonexec-plutil"; make_nonexec_stub "${ND_PL}" plutil
  ND_DF="${WORK}/nonexec-defaults"; make_nonexec_stub "${ND_DF}" defaults
  if ! (cd "${ROOT}" && ./build.sh >"${WORK}/build.log" 2>&1); then
    cat "${WORK}/build.log" >&2
    echo "it_setup: сборка не удалась" >&2
    exit 1
  fi
  make_defaults_stub
  make_launchctl_stub
  make_helper_stub
  reset_state 1
}
