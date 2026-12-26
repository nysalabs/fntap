#!/bin/bash
# Целевые тесты FnTap: юнит TapDecider (TD-1…TD-10), CLI прежних режимов
# и отказов start/stop (C1…C6, CL-1…CL-4), универсальная сборка и релиз
# (IT-1, REL-1…REL-4, REL-6), статика (ST-1…ST-3). Печатает по строке
# на кейс и итог ok=N err=M; код ненулевой при ошибке.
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
  for c in C1 C2 C3 C4 C5 C6 CL-1 CL-2 CL-3 CL-4; do report_err "$c" "binary missing"; done
else
  OUT="$("$BIN" --version 2>"$TMP/c1.err")"; RC=$?
  if [ "$RC" -eq 0 ] && [ "$OUT" = "fntap 0.1.0" ]; then
    report_ok C1
  else
    report_err C1 "rc=${RC} out=${OUT}"
  fi

  "$BIN" --help >"$TMP/c2.help" 2>"$TMP/c2.err"; RC1=$?
  "$BIN" -h >"$TMP/c2.h" 2>"$TMP/c2h.err"; RC2=$?
  # CL-1: --help и -h — одинаковый stdout, код 0, stderr пуст, есть start/stop.
  CL1_OK=1
  { [ "$RC1" -eq 0 ] && [ "$RC2" -eq 0 ] && cmp -s "$TMP/c2.help" "$TMP/c2.h" \
      && [ ! -s "$TMP/c2.err" ] && [ ! -s "$TMP/c2h.err" ] \
      && grep -q '^  start' "$TMP/c2.help" && grep -q '^  stop' "$TMP/c2.help"; } || CL1_OK=0
  if [ "$CL1_OK" -eq 1 ] \
      && grep -q -- '--help' "$TMP/c2.help" && grep -q -- '--version' "$TMP/c2.help" \
      && grep -q -- '--check' "$TMP/c2.help" && grep -q -- '--debug' "$TMP/c2.help"; then
    report_ok C2
  else
    report_err C2 "help/-h differ or flags missing rc=${RC1}/${RC2}"
  fi
  if [ "$CL1_OK" -eq 1 ]; then report_ok CL-1; else report_err CL-1 "help/-h identical or start/stop missing rc=${RC1}/${RC2}"; fi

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
  HAS_HINT=0
  case "$OUT" in *$'\nhint: '*) HAS_HINT=1 ;; esac
  [ "$VERSION_LINE" = "version: 0.1.0" ] || C3_OK=0
  [ "$LAYOUTS_LINE" = "$IND_LAYOUTS" ] || C3_OK=0
  [ "$CURRENT_LINE" = "$IND_CURRENT" ] || C3_OK=0
  [ "$USAGE_LINE" = "$IND_USAGE" ] || C3_OK=0
  REQ_HIT="$(printf '%s\n' "$OUT" | grep -x 'required: 3 (Start Dictation - Press 🌐 Twice)' || true)"
  [ -n "$REQ_HIT" ] || C3_OK=0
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

  # CL-2: лишний токен рядом с start/stop — код 2, stdout пуст, агент не стартует.
  CL2_OK=1
  for spec in "start extra" "stop extra" "start --check" "--help start" \
      "start --help" "start --debug" "start --json" "stop --dry-run"; do
    # shellcheck disable=SC2086
    "$BIN" $spec >"$TMP/cl2.out" 2>"$TMP/cl2.err"; RC=$?
    [ "$RC" -eq 2 ] || CL2_OK=0
    [ ! -s "$TMP/cl2.out" ] || CL2_OK=0
    FIRST_ERR="$(head -n 1 "$TMP/cl2.err")"; case "$FIRST_ERR" in 'fntap: '*) ;; *) CL2_OK=0 ;; esac
  done
  if [ "$CL2_OK" -eq 1 ]; then
    report_ok CL-2
  else
    report_err CL-2 "subcommand with extra token contract broken"
  fi

  # CL-3: неизвестная подкоманда — дословный прежний разбор позиционных.
  "$BIN" bogus >"$TMP/cl3.out" 2>"$TMP/cl3.err"; RC=$?
  if [ "$RC" -eq 2 ] && [ ! -s "$TMP/cl3.out" ] \
      && grep -qx 'fntap: unexpected argument: bogus' "$TMP/cl3.err"; then
    report_ok CL-3
  else
    report_err CL-3 "rc=${RC} err=$(cat "$TMP/cl3.err")"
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

  # CL-4: регресс прежних режимов — версия дословно, --check согласован
  # со своим ready, передний план агента жив и молчит в stderr без --debug.
  CL4_OK=1
  OUT="$("$BIN" --version 2>/dev/null)"; RC=$?
  { [ "$RC" -eq 0 ] && [ "$OUT" = "fntap 0.1.0" ]; } || CL4_OK=0
  OUT="$("$BIN" --check 2>/dev/null)"; RC=$?
  READY_LINE="$(printf '%s\n' "$OUT" | sed -n 's/^ready: //p')"
  case "${READY_LINE}" in
    yes) [ "$RC" -eq 0 ] || CL4_OK=0 ;;
    no) [ "$RC" -eq 1 ] || CL4_OK=0 ;;
    *) CL4_OK=0 ;;
  esac
  "$BIN" >"$TMP/cl4.out" 2>"$TMP/cl4.err" &
  PID=$!
  sleep 1
  kill -0 "$PID" 2>/dev/null || CL4_OK=0
  kill "$PID" 2>/dev/null || true
  wait "$PID" 2>/dev/null || true
  if [ "$CL4_OK" -eq 1 ]; then
    report_ok CL-4
  else
    report_err CL-4 "legacy modes regression broken rc=${RC} ready=${READY_LINE}"
  fi

  # C6: CLI helper'а настройки только на отказных путях: валидный set здесь
  # не запускается (SPI на реальной системе зовут лишь start/stop).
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

# REL-1…REL-4, REL-6: универсальная сборка, релизный архив и формула.
REL1_OK=1
for b in build/fntap build/fntap-fnusage; do
  [ -x "$b" ] || REL1_OK=0
  ARCHS="$(lipo -archs "$b" 2>/dev/null || true)"
  case " ${ARCHS} " in *" arm64 "*) ;; *) REL1_OK=0 ;; esac
  case " ${ARCHS} " in *" x86_64 "*) ;; *) REL1_OK=0 ;; esac
  SIG_OUT="$(codesign -dv "$b" 2>&1 || true)"
  SIG_HIT="$(printf '%s' "$SIG_OUT" | grep -i 'adhoc' || true)"
  [ -n "$SIG_HIT" ] || REL1_OK=0
done
if [ "$REL1_OK" -eq 1 ]; then
  report_ok REL-1
else
  report_err REL-1 "universal build or ad-hoc signature missing"
fi

REL_HEX="$(./scripts/release.sh 2>"$TMP/rel.err")"; REL_RC=$?
HEX_OK=1
[ "${#REL_HEX}" -eq 64 ] || HEX_OK=0
case "$REL_HEX" in *[!0-9a-f]*) HEX_OK=0 ;; esac
ARCHIVE="build/dist/fntap-0.1.0-macos-universal.tar.gz"
if [ "$REL_RC" -eq 0 ] && [ -f "$ARCHIVE" ] && [ -f "${ARCHIVE}.sha256" ] \
    && [ "$HEX_OK" -eq 1 ]; then
  report_ok REL-2
else
  report_err REL-2 "rc=${REL_RC} err=$(cat "$TMP/rel.err")"
fi

REL3_OK=1
LISTING="$(tar -tzf "$ARCHIVE" 2>/dev/null | sort)"
[ "$LISTING" = "$(printf 'fntap\nfntap-fnusage')" ] || REL3_OK=0
mkdir -p "$TMP/relx"
if tar -xzf "$ARCHIVE" -C "$TMP/relx" 2>/dev/null; then
  [ -x "$TMP/relx/fntap" ] && [ -x "$TMP/relx/fntap-fnusage" ] || REL3_OK=0
  for b in "$TMP/relx/fntap" "$TMP/relx/fntap-fnusage"; do
    ARCHS="$(lipo -archs "$b" 2>/dev/null || true)"
    case " ${ARCHS} " in *" arm64 "*) ;; *) REL3_OK=0 ;; esac
    case " ${ARCHS} " in *" x86_64 "*) ;; *) REL3_OK=0 ;; esac
  done
  OUT="$("$TMP/relx/fntap" --version 2>/dev/null)"; RC=$?
  { [ "$RC" -eq 0 ] && [ "$OUT" = "fntap 0.1.0" ]; } || REL3_OK=0
  "$TMP/relx/fntap-fnusage" --help >"$TMP/rel3.help" 2>/dev/null; RC=$?
  [ "$RC" -eq 0 ] || REL3_OK=0
  grep -q 'set <0|1|2|3>' "$TMP/rel3.help" || REL3_OK=0
  for args in "" "set" "set 4" "set abc" "set 3 extra"; do
    # Отказные аргументы helper'а из архива: код 2 до любого вызова SPI.
    "$TMP/relx/fntap-fnusage" $args >"$TMP/rel3.out" 2>"$TMP/rel3.err"; RC=$?
    [ "$RC" -eq 2 ] || REL3_OK=0
  done
else
  REL3_OK=0
fi
if [ "$REL3_OK" -eq 1 ]; then
  report_ok REL-3
else
  report_err REL-3 "archive layout or unpacked binaries contract broken"
fi

SHA_HEX="$(shasum -a 256 "$ARCHIVE" 2>/dev/null | awk '{print $1}')"
SHA_LINE="$(cat "${ARCHIVE}.sha256" 2>/dev/null)"
if [ "$SHA_HEX" = "$REL_HEX" ] \
    && [ "$SHA_LINE" = "${SHA_HEX}  fntap-0.1.0-macos-universal.tar.gz" ]; then
  report_ok REL-4
else
  report_err REL-4 "sha256 file mismatch line=${SHA_LINE}"
fi

FORMULA="build/dist/homebrew-tap/Formula/fntap.rb"
REL6_OK=1
[ -f "$FORMULA" ] || REL6_OK=0
ruby -c "$FORMULA" >"$TMP/rel6.out" 2>&1 || REL6_OK=0
grep -q 'Syntax OK' "$TMP/rel6.out" || REL6_OK=0
grep -Fq 'url "https://github.com/nysalabs/fntap/releases/download/v0.1.0/fntap-0.1.0-macos-universal.tar.gz"' "$FORMULA" || REL6_OK=0
grep -Fq "sha256 \"${SHA_HEX}\"" "$FORMULA" || REL6_OK=0
grep -Fq 'bin.install "fntap"' "$FORMULA" || REL6_OK=0
grep -Fq 'libexec.install "fntap-fnusage"' "$FORMULA" || REL6_OK=0
grep -Fq 'license "MIT"' "$FORMULA" || REL6_OK=0
if [ "$REL6_OK" -eq 1 ]; then
  report_ok REL-6
else
  report_err REL-6 "formula syntax or content broken"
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
  NM_OUT="$(nm -u "$BIN" 2>/dev/null || true)"
  NM_HITS="$(printf '%s\n' "$NM_OUT" | grep -E "$PAT_PRIV" || true)"
  [ -z "$NM_HITS" ] || ST1_OK=0
else
  ST1_OK=0
fi
TREE_HITS="$(rg -n "$PAT_PRIV" --glob '!.git/**' --glob '!build/**' --glob '!FnTap.app/**' . 2>/dev/null | grep -vE '^\./(tools/fnusage\.c|tests/run\.sh|TESTING\.md|README\.md|scenarios\.md|workflow\.md|bugs\.md|tests/plans/)' || true)"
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
ST2_PATHS="$(rg -in "$ST2_PAT" src scripts tools ./*.sh README.md TESTING.md scenarios.md workflow.md bugs.md tests/plans tests/tap_decider_tests.swift tests/layouts_probe.swift tests/it_driver.sh tests/it_ss.sh tests/it_race.sh tests/it_hs.sh tests/it_stop.sh tests/lib.sh tests/run.sh 2>/dev/null | wc -l | tr -d ' ')"
if [ -d src ] && [ "$ST2_HITS" = 0 ] && [ "$ST2_PATHS" = 0 ]; then
  report_ok ST-2
else
  report_err ST-2 "network code or personal path found hits=${ST2_HITS}/${ST2_PATHS}"
fi

ST3_OK=1
for f in LICENSE README.md bugs.md scenarios.md workflow.md TESTING.md scripts/release.sh; do
  [ -s "$f" ] || ST3_OK=0
done
[ ! -e install.sh ] || ST3_OK=0
[ ! -e uninstall.sh ] || ST3_OK=0
grep -q 'MIT' LICENSE 2>/dev/null || ST3_OK=0
grep -q 'brew tap nysalabs/tap' README.md 2>/dev/null || ST3_OK=0
grep -q 'brew install nysalabs/tap/fntap' README.md 2>/dev/null || ST3_OK=0
grep -q 'brew uninstall fntap' README.md 2>/dev/null || ST3_OK=0
grep -q 'fntap start' README.md 2>/dev/null || ST3_OK=0
grep -q 'fntap stop' README.md 2>/dev/null || ST3_OK=0
grep -q -- '--check' README.md 2>/dev/null || ST3_OK=0
grep -qi 'migrat' README.md 2>/dev/null || ST3_OK=0
grep -q 'QuietGlobe' README.md 2>/dev/null || ST3_OK=0
grep -q 'Globe Switcher' README.md 2>/dev/null || ST3_OK=0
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
