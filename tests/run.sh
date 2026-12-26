#!/bin/bash
# Целевые тесты FnTap: юнит TapDecider (TD-1…TD-10), CLI (C1…C5),
# статика (ST-1…ST-3) и сборка (IT-1). Печатает по строке на кейс и итог
# ok=N err=M; код ненулевой при ошибке.
set -uo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BIN="$ROOT/FnTap.app/Contents/MacOS/fntap"
HELPER_BIN="$ROOT/FnTap.app/Contents/Helpers/fntap-fnusage"
OK=0
ERR=0

TTMP="${TMPDIR:-/tmp/}"
mkdir -p "${TTMP}opencode"
TMP="$(mktemp -d "${TTMP}opencode/fntap-tests.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

report_ok() { printf '%s ok\n' "$1"; OK=$((OK + 1)); }
report_err() { printf '%s err %s\n' "$1" "$2"; ERR=$((ERR + 1)); }

# Дедлайн swiftc — общий хелпер scripts/swiftc_deadline.sh (как в build.sh).
. ./scripts/swiftc_deadline.sh

# IT-1: сборка (агент и helper настройки).
if ./build.sh >"$TMP/build.log" 2>&1 && [ -x "$BIN" ] && [ -x "$HELPER_BIN" ]; then
  report_ok IT-1
else
  cat "$TMP/build.log" >&2
  report_err IT-1 "build.sh failed or FnTap.app/helper missing"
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
    for td in TD-1 TD-2 TD-3 TD-4 TD-5 TD-6 TD-7 TD-8 TD-9 TD-10; do
      report_err "$td" "unit compile failed"
    done
  fi
else
  for td in TD-1 TD-2 TD-3 TD-4 TD-5 TD-6 TD-7 TD-8 TD-9 TD-10; do
    report_err "$td" "no sources"
  done
fi

# C1…C5: CLI.
if [ ! -x "$BIN" ]; then
  for c in C1 C2 C3 C4 C5 C6; do report_err "$c" "binary missing"; done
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

  # C3: ожидание — из независимых источников (TIS-проба tests/layouts_probe.swift
  # и /usr/bin/defaults), не из строк самого бинаря. Три состояния контракта
  # дополнительно покрыты юнит-рендером TD-10 с инъекцией.
  C3_OK=1
  PROBE_OUT=""
  if swiftc_with_deadline 120 swiftc -parse-as-library tests/layouts_probe.swift -o "$TMP/layouts_probe" >"$TMP/probe-build.log" 2>&1; then
    PROBE_OUT="$("$TMP/layouts_probe" 2>/dev/null)"
  else
    cat "$TMP/probe-build.log" >&2
    C3_OK=0
  fi
  IND_LAYOUTS="$(printf '%s\n' "$PROBE_OUT" | sed -n 's/^layouts: //p')"
  IND_CURRENT="$(printf '%s\n' "$PROBE_OUT" | sed -n 's/^current: //p')"
  [ -n "$IND_LAYOUTS" ] || C3_OK=0
  [ -n "$IND_CURRENT" ] || C3_OK=0
  IND_USAGE="$(/usr/bin/defaults read com.apple.HIToolbox AppleFnUsageType 2>/dev/null || printf 'unset')"
  case "$IND_USAGE" in ''|*[!0-9-]*) IND_USAGE=unset ;; esac
  if [ "$IND_LAYOUTS" = none ]; then IND_N=0
  else IND_N="$(printf '%s' "$IND_LAYOUTS" | awk -F', ' '{print NF}')"; fi
  EXPECT_READY=no
  if [ "$IND_USAGE" = "3" ] && [ "$IND_N" -ge 2 ]; then EXPECT_READY=yes; fi
  EXPECT_RC=1; [ "$EXPECT_READY" = yes ] && EXPECT_RC=0

  OUT="$("$BIN" --check 2>"$TMP/c3.err")"; RC=$?
  VERSION_LINE="$(printf '%s\n' "$OUT" | sed -n '1p')"
  LAYOUTS_LINE="$(printf '%s\n' "$OUT" | sed -n 's/^layouts: //p')"
  CURRENT_LINE="$(printf '%s\n' "$OUT" | sed -n 's/^current: //p')"
  USAGE_LINE="$(printf '%s\n' "$OUT" | sed -n 's/^AppleFnUsageType: //p')"
  READY_LINE="$(printf '%s\n' "$OUT" | sed -n 's/^ready: //p')"
  HAS_HINT=0; printf '%s\n' "$OUT" | grep -q '^hint: ' && HAS_HINT=1
  [ "$VERSION_LINE" = "version: 0.1.0" ] || C3_OK=0
  [ "$LAYOUTS_LINE" = "$IND_LAYOUTS" ] || C3_OK=0
  [ "$CURRENT_LINE" = "$IND_CURRENT" ] || C3_OK=0
  [ "$USAGE_LINE" = "$IND_USAGE" ] || C3_OK=0
  printf '%s\n' "$OUT" | grep -qx 'required: 3 (Start Dictation - Press 🌐 Twice)' || C3_OK=0
  [ "$READY_LINE" = "$EXPECT_READY" ] || C3_OK=0
  [ "$RC" -eq "$EXPECT_RC" ] || C3_OK=0
  if [ "$EXPECT_READY" = yes ]; then [ "$HAS_HINT" -eq 0 ] || C3_OK=0
  else [ "$HAS_HINT" -eq 1 ] || C3_OK=0; fi
  if [ "$C3_OK" -eq 1 ]; then
    report_ok C3
  else
    report_err C3 "rc=${RC} usage=${USAGE_LINE}/${IND_USAGE} layouts=${LAYOUTS_LINE}/${IND_LAYOUTS} ready=${READY_LINE} expect=${EXPECT_READY}"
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

  # C6: CLI helper'а настройки только на отказных путях: валидный set здесь
  # не запускается (SPI на реальной системе зовёт лишь install/uninstall).
  C6_OK=1
  if [ ! -x "$HELPER_BIN" ]; then
    C6_OK=0
  else
    c6_expect2() {
      "$HELPER_BIN" "$@" >"$TMP/c6.out" 2>"$TMP/c6.err"; local rc=$?
      [ "$rc" -eq 2 ] || C6_OK=0
      [ -s "$TMP/c6.err" ] || C6_OK=0
    }
    c6_expect2
    c6_expect2 set
    c6_expect2 set 4
    c6_expect2 set abc
    c6_expect2 set 3 extra
    "$HELPER_BIN" --help >"$TMP/c6.help" 2>"$TMP/c6.err"; RC=$?
    [ "$RC" -eq 0 ] || C6_OK=0
    grep -q 'set <0|1|2|3>' "$TMP/c6.help" || C6_OK=0
    "$HELPER_BIN" -h >"$TMP/c6.h" 2>/dev/null; RC=$?
    [ "$RC" -eq 0 ] || C6_OK=0
    cmp -s "$TMP/c6.help" "$TMP/c6.h" || C6_OK=0
  fi
  if [ "$C6_OK" -eq 1 ]; then
    report_ok C6
  else
    report_err C6 "helper CLI invalid-args/help contract broken"
  fi
fi

# ST-1…ST-3: статика и документы. Паттерны запретов живут только здесь,
# в tests/, чтобы сам поиск не краснел по своим строкам в корне.
# ST-1: SPI настройки разрешён только в tools/fnusage.c (решение владельца);
# в агенте (src/, бинарь MacOS/fntap) и shell-скриптах его быть не должно.
PAT_PRIV='TISUpdateFnUsageType|TISGetFnUsageType|SkyLight|_Invalidate'
PAT_NET='URLSession|NWConnection|socket\('
ST1_OK=1
[ -d src ] || ST1_OK=0
[ "$(rg -n "$PAT_PRIV" src scripts ./*.sh 2>/dev/null | wc -l | tr -d ' ')" = 0 ] || ST1_OK=0
if [ -x "$BIN" ]; then
  if nm -u "$BIN" 2>/dev/null | grep -qE "$PAT_PRIV"; then ST1_OK=0; fi
else
  ST1_OK=0
fi
TREE_HITS="$(rg -n "$PAT_PRIV" --glob '!.git/**' --glob '!build/**' --glob '!FnTap.app/**' . 2>/dev/null | grep -vE '^\./(tools/fnusage\.c|tests/run\.sh|TESTING\.md|README\.md|scenarios\.md|workflow\.md|tests/plans/)' || true)"
[ -z "$TREE_HITS" ] || ST1_OK=0
if [ "$ST1_OK" -eq 1 ]; then
  report_ok ST-1
else
  report_err ST-1 "private API symbol outside tools/fnusage.c or in agent binary"
  printf '%s\n' "$TREE_HITS" >&2
fi
ST2_HITS="$(rg -n "$PAT_NET" src 2>/dev/null | wc -l | tr -d ' ')"
# Личный путь ловим без литерала в самом файле: префикс собран из двух кусков.
ST2_PAT="/Us"'ers/[a-zA-Z]+'
ST2_PATHS="$(rg -in "$ST2_PAT" src scripts tools ./*.sh README.md TESTING.md scenarios.md workflow.md tests/plans tests/tap_decider_tests.swift tests/layouts_probe.swift tests/it_driver.sh tests/run.sh 2>/dev/null | wc -l | tr -d ' ')"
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
