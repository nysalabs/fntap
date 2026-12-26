# FnTap

[English](README.md) | Русский

Переключает раскладку клавиатуры в macOS по одному нажатию клавиши Globe (🌐 или fn). Окно выбора источника ввода не открывается, HUD не появляется, задержки нет, а первый набранный символ сразу попадает в новую раскладку.

FnTap нужен, когда нажатие 🌐 открывает поверх текста окно выбора раскладки, переключает раскладку с опозданием или оставляет первые буквы слова в старой раскладке. FnTap пассивно слушает клавишу Fn и переключает раскладку на следующую включённую через публичный API macOS Text Input Sources.

- Fn+E, Fn+Delete, Fn+стрелки, Fn+F-клавиши и любые сочетания с другой клавишей или модификатором работают как системные.
- Диктовка по двойному нажатию работает: второе чистое нажатие за 0,40 секунды возвращает прежнюю раскладку, а macOS запускает диктовку как обычно.
- Разрешения Accessibility и Input Monitoring не нужны. FnTap не перехватывает и не подавляет события клавиатуры, не читает набранный текст и не обращается в сеть.
- Универсальный бинарник для Apple Silicon и Intel, macOS 13 или новее.

## Установка

```bash
brew tap nysalabs/tap
brew trust nysalabs/tap
brew install nysalabs/tap/fntap
fntap start
fntap --check
```

Формула ставит бинарник `fntap` в `bin`, а вспомогательную программу `fntap-fnusage` в `libexec` из архива релиза, компилятор не нужен. В Homebrew 7 перед `brew install` выполните `brew trust nysalabs/tap`.

`fntap start` один раз сохраняет текущую настройку Globe, ставит значение `3 (Start Dictation - Press 🌐 Twice)` и загружает LaunchAgent. Когда всё настроено, `fntap --check` печатает `ready: yes`. Нужны macOS 13 или новее, Homebrew и минимум две включённые раскладки.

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

## Ограничения

- Поддерживаются только раскладки клавиатуры, способы ввода не учитываются.
- В полях безопасного ввода и в окне входа система может не передавать нажатия клавиш фоновому процессу, тогда FnTap ничего не делает.
- Если диктовка выключена или у неё нет разрешения, двойное нажатие всё равно вернёт прежнюю раскладку, но macOS не запустит диктовку.
- Проверено на macOS 27.0 с Apple Silicon. На старых версиях поведение `AppleFnUsageType` может отличаться.

## Лицензия

MIT. См. [LICENSE](LICENSE).
