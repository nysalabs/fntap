---
title: "Журнал багов: FnTap"
summary: "Симптомы, среда, корень и тест-свидетель FnTap; сверяться перед словом «исправлено»"
topic: fntap
kind: knowledge
created: 2026-12-26
updated: 2026-12-26
---

# Баги: FnTap

Открытых: 1.

## Открытые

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
  двойного тапа; интеграционная проверка — `AppleFnUsageType=3`, одиночный
  🌐 переключает ABC ↔ RussianWin, `showTextInputMenuHUD` в логе нет,
  Fn+E открывает Emoji & Symbols, двойной 🌐 запускает диктовку.
- Статус: открыт.
- Задача: fntap-single-tap-switcher

## Записи

Пока пусто.
