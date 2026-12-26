[English 🇬🇧](README.md) | Русский 🇷🇺

# FnTap

[![последний релиз](https://img.shields.io/github/v/release/nysalabs/fntap?style=flat-square&label=release)](https://github.com/nysalabs/fntap/releases/latest)
[![лицензия MIT](https://img.shields.io/github/license/nysalabs/fntap?style=flat-square&label=license)](LICENSE)
[![загрузки](https://img.shields.io/github/downloads/nysalabs/fntap/total?style=flat-square&label=downloads)](https://github.com/nysalabs/fntap/releases)
[![macOS 13+ и universal](https://img.shields.io/badge/macOS%2013%2B-universal-000000?style=flat-square&logo=apple&logoColor=white)](#установка)
[![Homebrew tap](https://img.shields.io/badge/Homebrew-nysalabs%2Ftap-FBB040?style=flat-square&logo=homebrew&logoColor=white)](#установка)
[![разрешения Accessibility и Input Monitoring не нужны](https://img.shields.io/badge/Accessibility%20%26%20Input%20Monitoring-not%20needed-success?style=flat-square)](#приватность)
[![нет запросов в сеть](https://img.shields.io/badge/network-no%20requests-success?style=flat-square)](#приватность)

Переключает раскладку клавиатуры в macOS по одному нажатию клавиши Globe (🌐 или fn). Окно выбора источника ввода не открывается, HUD не появляется, задержки нет, а первый набранный символ сразу попадает в новую раскладку.

FnTap нужен, когда нажатие 🌐 открывает поверх текста окно выбора раскладки, переключает раскладку с опозданием или оставляет первые буквы слова в старой раскладке. FnTap пассивно слушает клавишу Fn и переключает раскладку на следующую включённую через публичный API macOS Text Input Sources.

## Правила тапа

| Действие | Что происходит |
|---|---|
| Один чистый тап 🌐 | Переключает на следующую включённую раскладку: окно выбора не открывается, HUD нет, первый набранный символ остаётся в новой раскладке. |
| Второй чистый тап в пределах 0,40 с | Возвращает раскладку, которая была до первого тапа; при настройке Globe 3 macOS запускает диктовку как обычно. |
| Удержание дольше 0,65 с, другая клавиша, модификатор или клик | Остаётся системе: Fn+E, Fn+Delete, Fn+стрелки и Fn+F-клавиши работают как системные сочетания. |

## Приватность

Разрешения Accessibility и Input Monitoring не нужны. FnTap не перехватывает и не подавляет события клавиатуры, не читает набранный текст и не обращается в сеть.

## Установка

```bash
brew tap nysalabs/tap
brew trust nysalabs/tap
brew install nysalabs/tap/fntap
fntap start
fntap --check
```

Формула ставит бинарник `fntap` в `bin`, а вспомогательную программу `fntap-fnusage` в `libexec` из архива релиза, компилятор не нужен. В Homebrew 7 перед `brew install` выполните `brew trust nysalabs/tap`.

`fntap start` один раз сохраняет текущую настройку Globe, ставит значение `3 (Start Dictation - Press 🌐 Twice)` и загружает LaunchAgent. Когда всё настроено, `fntap --check` печатает `ready: yes`. Нужны macOS 13 или новее, Homebrew и минимум две включённые раскладки. Бинарник универсальный, для Apple Silicon и Intel.

## Остановка

```bash
fntap stop
brew uninstall fntap
```

`fntap stop` возвращает настройку Globe, сохранённую при `start`, выгружает фоновый процесс и удаляет его plist со снимком настройки. Запускайте его перед `brew uninstall fntap`.

## Документация

Подробные руководства собраны в [вики FnTap](https://github.com/nysalabs/fntap/wiki):

- [Русское руководство](https://github.com/nysalabs/fntap/wiki/Russian): как убрать плашку переключения раскладки по Globe.
- [How it works](https://github.com/nysalabs/fntap/wiki/How-it-works): какие события слушает FnTap, зачем настройке Globe значение 3, где лежит журнал.
- [CLI reference](https://github.com/nysalabs/fntap/wiki/CLI): команды, коды возврата, режим отладки.
- [Troubleshooting and FAQ](https://github.com/nysalabs/fntap/wiki/Troubleshooting): плашка всё ещё появляется, раскладка не переключается, диктовка, разрешения.
- [Migrating from the old scripts](https://github.com/nysalabs/fntap/wiki/Migration): `~/Applications/FnTap.app` и `~/.local/bin/fntap`.
- [Differences from similar tools](https://github.com/nysalabs/fntap/wiki/Differences): чем FnTap отличается от QuietGlobe и Globe Switcher.
- [Building from source](https://github.com/nysalabs/fntap/wiki/Building): `build.sh`, тесты, скрипт релиза.

## Отличия от аналогов

- **QuietGlobe** использует активный перехват событий и требует разрешение Accessibility, перехватывает 🌐 при нажатии и ломает сочетания вроде Fn+E. FnTap слушает клавишу пассивно и не просит разрешения Accessibility и Input Monitoring.
- **Globe Switcher** тоже обходится без разрешений, но вызывает приватные API во время работы. Фоновый процесс FnTap использует только публичные API; единственный приватный вызов в проекте находится во вспомогательной программе `fntap-fnusage`, и её запускают только `fntap start` и `fntap stop`.

## Ограничения

- Поддерживаются только раскладки клавиатуры, способы ввода не учитываются.
- В полях безопасного ввода и в окне входа система может не передавать нажатия клавиш фоновому процессу, тогда FnTap ничего не делает.
- Если диктовка выключена или у неё нет разрешения, двойное нажатие всё равно вернёт прежнюю раскладку, но macOS не запустит диктовку.
- Проверено на macOS 27.0 с Apple Silicon. На старых версиях поведение `AppleFnUsageType` может отличаться.

## Лицензия

MIT. См. [LICENSE](LICENSE).
