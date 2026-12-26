#!/bin/bash
# Целевые тесты FnTap: юнит TapDecider (TD-1…TD-8), CLI (C1…C5),
# статика (ST-1…ST-3) и сборка (IT-1). Печатает по строке на кейс и итог
# ok=N err=M; код ненулевой при ошибке.
set -uo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BIN="$ROOT/FnTap.app/Contents/MacOS/fntap"
OK=0
ERR=0

TTMP="${TMPDIR:-/tmp/}"
mkdir -p "${TTMP}opencode"
TMP="$(mktemp -d "${TTMP}opencode/fntap-tests.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

report_ok() { printf '%s ok\n' "$1"; OK=$((OK + 1)); }
report_err() { printf '%s err %s\n' "$1" "$2"; ERR=$((ERR + 1)); }

# Дедлайн swiftc как в build.sh (perl alarm + группа процессов), без timeout.
swiftc_with_deadline() {
  local limit="$1"; shift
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
  ' -- "$limit" "$@" || return $?
}

# IT-1: сборка.
if ./build.sh >"$TMP/build.log" 2>&1 && [ -x "$BIN" ]; then
  report_ok IT-1
else
  cat "$TMP/build.log" >&2
  report_err IT-1 "build.sh failed or FnTap.app missing"
fi

# TD-1…TD-8: юнит TapDecider.
if [ -x "$BIN" ] || [ -f src/TapDecider.swift ]; then
  if swiftc_with_deadline 180 swiftc src/TapDecider.swift src/Layouts.swift \
      tests/tap_decider_tests.swift -o "$TMP/tap_decider_tests" >"$TMP/unit-build.log" 2>&1; then
    "$TMP/tap_decider_tests" >"$TMP/unit.log" 2>&1
    UNIT_RC=$?
    cat "$TMP/unit.log"
    UNIT_OK=$(grep -cE '^TD-[0-9]+ ok$' "$TMP/unit.log" || true)
    UNIT_ERR=$(grep -cE '^TD-[0-9]+ err' "$TMP/unit.log" || true)
    OK=$((OK + UNIT_OK))
    ERR=$((ERR + UNIT_ERR))
    if [ "$UNIT_RC" -ne 0 ] && [ "$UNIT_ERR" -eq 0 ]; then
      report_err TD-0 "unit binary exit ${UNIT_RC} without err case line"
    fi
  else
    cat "$TMP/unit-build.log" >&2
    for td in TD-1 TD-2 TD-3 TD-4 TD-5 TD-6 TD-7 TD-8; do
      report_err "$td" "unit compile failed"
    done
  fi
else
  for td in TD-1 TD-2 TD-3 TD-4 TD-5 TD-6 TD-7 TD-8; do
    report_err "$td" "no sources"
  done
fi

# C1…C5: CLI.
if [ ! -x "$BIN" ]; then
  for c in C1 C2 C3 C4 C5; do report_err "$c" "binary missing"; done
else
  OUT="$("$BIN" --version 2>"$TMP/c1.err")"; RC=$?
  if [ "$RC" -eq 0 ] && [ "$OUT" = "fntap 0.1.0" ]; then
    report_ok C1
  else
    report_err C1 "rc=${RC} out=${OUT}"
  fi

  "$BIN" --help >"$TMP/c2.help" 2>"$TMP/c2.err"; RC1=$?
  "$BIN" -h >"$TMP/c2.h" 2>"$TMP/c2h.err"; RC2=$?
  if [ "$RC1" -eq 0 ] && [ "$RC2" -eq 0 ] && cmp -s "$TMP/c2.help" "$TMP/c2.h" \
      && [ ! -s "$TMP/c2.err" ] && [ ! -s "$TMP/c2h.err" ] \
      && grep -q -- '--help' "$TMP/c2.help" && grep -q -- '--version' "$TMP/c2.help" \
      && grep -q -- '--check' "$TMP/c2.help" && grep -q -- '--debug' "$TMP/c2.help"; then
    report_ok C2
  else
    report_err C2 "help/-h differ or flags missing rc=${RC1}/${RC2}"
  fi

  OUT="$("$BIN" --check 2>"$TMP/c3.err")"; RC=$?
  VERSION_LINE="$(printf '%s\n' "$OUT" | sed -n '1p')"
  LAYOUTS_LINE="$(printf '%s\n' "$OUT" | sed -n 's/^layouts: //p')"
  CURRENT_LINE="$(printf '%s\n' "$OUT" | sed -n 's/^current: //p')"
  USAGE_LINE="$(printf '%s\n' "$OUT" | sed -n 's/^AppleFnUsageType: //p')"
  READY_LINE="$(printf '%s\n' "$OUT" | sed -n 's/^ready: //p')"
  if [ "$LAYOUTS_LINE" = "none" ]; then NLAYOUTS=0
  else NLAYOUTS="$(printf '%s' "$LAYOUTS_LINE" | awk -F', ' '{print NF}')"; fi
  EXPECT_READY=no
  if [ "$USAGE_LINE" = "3" ] && [ "$NLAYOUTS" -ge 2 ]; then EXPECT_READY=yes; fi
  EXPECT_RC=1; [ "$EXPECT_READY" = yes ] && EXPECT_RC=0
  HAS_HINT=0; printf '%s\n' "$OUT" | grep -q '^hint: ' && HAS_HINT=1
  C3_OK=1
  [ "$VERSION_LINE" = "version: 0.1.0" ] || C3_OK=0
  [ -n "$CURRENT_LINE" ] || C3_OK=0
  case "$USAGE_LINE" in ''|*[!0-9]*) [ "$USAGE_LINE" = unset ] || C3_OK=0 ;; esac
  printf '%s\n' "$OUT" | grep -qx 'required: 3 (Start Dictation - Press 🌐 Twice)' || C3_OK=0
  [ "$READY_LINE" = "$EXPECT_READY" ] || C3_OK=0
  [ "$RC" -eq "$EXPECT_RC" ] || C3_OK=0
  if [ "$EXPECT_READY" = yes ]; then [ "$HAS_HINT" -eq 0 ] || C3_OK=0
  else [ "$HAS_HINT" -eq 1 ] || C3_OK=0; fi
  if [ "$C3_OK" -eq 1 ]; then
    report_ok C3
  else
    report_err C3 "rc=${RC} usage=${USAGE_LINE} layouts=${NLAYOUTS} ready=${READY_LINE} expect=${EXPECT_READY}"
    printf '%s\n' "$OUT" >&2
  fi

  C4_OK=1
  "$BIN" --bogus >"$TMP/c4.out" 2>"$TMP/c4.err"; RC=$?
  [ "$RC" -eq 2 ] || C4_OK=0
  grep -qx 'fntap: unknown option: --bogus' "$TMP/c4.err" || C4_OK=0
  [ ! -s "$TMP/c4.out" ] || C4_OK=0
  "$BIN" extra >"$TMP/c4.out" 2>"$TMP/c4.err"; RC=$?
  [ "$RC" -eq 2 ] || C4_OK=0
  grep -qx 'fntap: unexpected argument: extra' "$TMP/c4.err" || C4_OK=0
  "$BIN" --version --check >"$TMP/c4.out" 2>"$TMP/c4.err"; RC=$?
  [ "$RC" -eq 2 ] || C4_OK=0
  [ -s "$TMP/c4.err" ] || C4_OK=0
  if [ "$C4_OK" -eq 1 ]; then
    report_ok C4
  else
    report_err C4 "unknown/extra/two-mode contract broken"
  fi

  C5_OK=1
  "$BIN" --debug >"$TMP/c5.out" 2>"$TMP/c5.err" &
  PID=$!
  sleep 1
  if kill -0 "$PID" 2>/dev/null; then
    grep -q 'debug' "$TMP/c5.err" || C5_OK=0
  else
    C5_OK=0
  fi
  kill "$PID" 2>/dev/null || true
  wait "$PID" 2>/dev/null || true
  "$BIN" >"$TMP/c5b.out" 2>"$TMP/c5b.err" &
  PID=$!
  sleep 1
  kill -0 "$PID" 2>/dev/null || C5_OK=0
  kill "$PID" 2>/dev/null || true
  wait "$PID" 2>/dev/null || true
  if [ "$C5_OK" -eq 1 ]; then
    report_ok C5
  else
    report_err C5 "foreground agent exited early or no debug stderr"
  fi
fi

# ST-1…ST-3: статика и документы. Паттерны запретов живут только здесь,
# в tests/, чтобы сам поиск не краснел по своим строкам в корне.
PAT_PRIV='TISUpdateFnUsageType|SkyLight|_Invalidate'
PAT_NET='URLSession|NWConnection|socket\('
if [ -d src ] && [ "$(rg -n "$PAT_PRIV" src ./*.sh 2>/dev/null | wc -l | tr -d ' ')" = 0 ]; then
  report_ok ST-1
else
  report_err ST-1 "private API symbol found or src missing"
fi
ST2_HITS="$(rg -n "$PAT_NET" src 2>/dev/null | wc -l | tr -d ' ')"
ST2_PATHS="$(rg -n '/Users/[a-z]+' src ./*.sh README.md 2>/dev/null | wc -l | tr -d ' ')"
if [ -d src ] && [ "$ST2_HITS" = 0 ] && [ "$ST2_PATHS" = 0 ]; then
  report_ok ST-2
else
  report_err ST-2 "network code or personal path found hits=${ST2_HITS}/${ST2_PATHS}"
fi

ST3_OK=1
for f in LICENSE README.md bugs.md scenarios.md workflow.md TESTING.md; do
  [ -s "$f" ] || ST3_OK=0
done
grep -q 'MIT' LICENSE 2>/dev/null || ST3_OK=0
grep -q -- '--restore-fn' README.md 2>/dev/null || ST3_OK=0
grep -q 'QuietGlobe' README.md 2>/dev/null || ST3_OK=0
grep -q 'Globe Switcher' README.md 2>/dev/null || ST3_OK=0
grep -qi 'install' README.md 2>/dev/null || ST3_OK=0
grep -qi 'uninstall' README.md 2>/dev/null || ST3_OK=0
if git rev-parse --verify HEAD >/dev/null 2>&1; then
  git log --oneline -1 >/dev/null 2>&1 || ST3_OK=0
else
  printf '# ST-3 git: коммита ещё нет, чистоту проверит main после коммита\n'
fi
if [ "$ST3_OK" -eq 1 ]; then
  report_ok ST-3
else
  report_err ST-3 "docs incomplete"
fi

printf 'ok=%s err=%s\n' "$OK" "$ERR"
[ "$ERR" -eq 0 ]
