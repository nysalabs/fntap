---
title: "Журнал багов: FnTap"
summary: "Симптомы, среда, корень и тест-свидетель FnTap; сверяться перед словом «исправлено»"
topic: fntap
kind: knowledge
created: 2026-12-26
updated: 2026-12-26
---

# Баги: FnTap

Открытых: 0.

## Открытые

Пока пусто.

## Записи

### Широкая плашка переключения раскладки и возврат первого символа при 🌐

- Среда: macOS 27.0 (26A428), MacBook Apple Silicon, встроенная клавиатура,
  `com.apple.HIToolbox` `AppleFnUsageType=1`, включены ABC и RussianWin;
  Ghostty, Telegram, VS Code, Obsidian.
- Симптом: при переключении языка одиночным 🌐 появляется широкая плашка
  переключения, первый введённый символ перехватывается плашкой, и раскладка
  возвращается обратно.
- Корень: системный HUD `TextInputSwitcher.app` → `TextInputMenuUI` →
  `CursorUIViewService`: по одиночному 🌐 при `AppleFnUsageType=1` HUD
  показывается безусловно (`showTextInputMenuHUD`), живёт 0.083–1.004 с
  (среднее 0.265 с за 6 ч) и перехватывает первый символ через
  `eventCaptureOurs`. Штатного ключа, отключающего плашку при 🌐, нет.
- Тест: `tests/run.sh` — `fntap --version`, `--check`, логика одиночного и
  двойного тапа; интеграционная проверка — `AppleFnUsageType=3` (helper),
  одиночный 🌐 переключает ABC ↔ RussianWin, `showTextInputMenuHUD` в логе нет,
  Fn+E открывает Emoji & Symbols, двойной 🌐 запускает диктовку.
- Статус: исправлено 2026-12-26.
- Задача: fntap-single-tap-switcher

### Плашка и двойное переключение вернулись после установки (вернулся)

- Среда: macOS 27.0 (26A428), `AppleFnUsageType=3` записан в plist через
  `defaults write`, `TextInputSwitcher` запущен до записи и держит
  закешированное значение 1; установлен FnTap с агентом.
- Симптом: после установки плашка переключения снова появляется, раскладка
  меняется дважды (система и FnTap).
- Корень: `TISGetFnUsageType` в HIToolbox кеширует значение в статической
  переменной процесса (первый вызов читает преф); `defaults write` не сбрасывает
  кеш и не включает горячую клавишу диктовки 164 в
  `com.apple.symbolichotkeys`. Настройку применяет только
  `TISUpdateFnUsageType` (тот же вызов, что из Keyboard Settings): сброс кеша,
  hotkey 164, `AppleDictationAutoEnable`, рассылка Carbon-события.
- Тест: изолированный IT `tests/it_driver.sh` (stub-helper получает `set 3`) и
  `tests/run.sh` ST-1/C6 (SPI только в `tools/fnusage.c`, отказы CLI helper'а);
  на машине `fntap-fnusage set 3` → `AppleFnUsageType=3`, hotkey 164 enabled,
  синтетический Fn переключает без HUD; владелец 26.12 подтвердил реальными
  нажатиями H1–H6 («Все работает хорошо»).
- Статус: исправлено 2026-12-26.
- Задача: fntap-single-tap-switcher

### Флака REL-1: `codesign | grep -qi adhoc` под `pipefail`

- Среда: macOS, `bash`, `./tests/run.sh`, кейс REL-1, `set -euo pipefail`.
- Симптом: кейс REL-1 падал без причины в 22 прогонах из 30.
- Корень: `codesign -dv` в пайплайне с `grep -qi adhoc`; `grep -q` выходил
  сразу после совпадения, продюсер получал SIGPIPE, и под `pipefail` пайплайн
  становился красным.
- Правка: вывод `codesign -dv` в переменную, затем `grep -qi` по строке;
  добавлен отдельный кейс CL-1. Прогон — `ok=29 err=0` пять раз подряд.
- Тест: `tests/run.sh` (REL-1, CL-1), коммит `75f6968`.
- Статус: исправлено 2026-12-26.
- Задача: fntap-start-stop-homebrew
