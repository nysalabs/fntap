# FnTap

Switch macOS keyboard layouts with one tap of the Globe (🌐 / fn) key. No wide
input-source popup, no HUD, no delay, and the first typed character stays in the
right layout.

FnTap is for the case where pressing 🌐 opens the macOS layout picker over your
text, changes the layout a moment late, or leaves the first letters of a word in
the old layout. The agent listens to the Fn key passively and selects the next
enabled layout through the public macOS Text Input Sources API.

- Fn+E, Fn+Delete, Fn+arrow keys, Fn+F-keys and any combination with another
  key or a modifier keep working as system shortcuts.
- Double-tap dictation keeps working: a second clean tap within 0.40 seconds
  returns to the previous layout, and macOS starts dictation as usual.
- No Accessibility or Input Monitoring permission. FnTap does not capture or
  suppress keyboard events, never reads typed text, and makes no network
  requests.
- Universal binary for Apple Silicon and Intel, macOS 13 or later.

## Install

```bash
brew tap nysalabs/tap
brew trust nysalabs/tap
brew install nysalabs/tap/fntap
fntap start
fntap --check
```

The formula installs the `fntap` binary into `bin` and the `fntap-fnusage`
helper into `libexec` from a published release archive; no compiler is needed.
On Homebrew 7, run `brew trust nysalabs/tap` before `brew install`.

`fntap start` saves your current Globe setting once, sets it to
`3 (Start Dictation - Press 🌐 Twice)` and loads a LaunchAgent. `fntap --check`
prints `ready: yes` when everything is set up. Requirements: macOS 13+,
Homebrew, at least two enabled keyboard layouts.

## Stop

```bash
fntap stop
brew uninstall fntap
```

`fntap stop` restores the Globe setting saved by `start`, unloads the agent and
removes its plist and snapshot. Run it before `brew uninstall fntap`.

## Documentation

Detailed guides are in the [FnTap wiki](https://github.com/nysalabs/fntap/wiki):

- [How it works](https://github.com/nysalabs/fntap/wiki/How-it-works): which
  events FnTap listens to, why the Globe setting must be 3, where the log lives.
- [CLI reference](https://github.com/nysalabs/fntap/wiki/CLI): commands, exit
  codes, debug mode.
- [Troubleshooting and FAQ](https://github.com/nysalabs/fntap/wiki/Troubleshooting):
  the Globe popup still appears, the layout does not switch, dictation,
  permissions.
- [Migrating from the old scripts](https://github.com/nysalabs/fntap/wiki/Migration):
  `~/Applications/FnTap.app` and `~/.local/bin/fntap`.
- [Differences from similar tools](https://github.com/nysalabs/fntap/wiki/Differences):
  how FnTap compares with QuietGlobe and Globe Switcher.
- [Building from source](https://github.com/nysalabs/fntap/wiki/Building):
  `build.sh`, tests, release script.
- [По-русски](https://github.com/nysalabs/fntap/wiki/Russian): как убрать плашку
  переключения раскладки по Globe.

## По-русски

Если вас раздражает плашка переключения раскладки по Globe (🌐), FnTap убирает
её и переключает раскладку по одному тапу. Первый набранный символ остаётся в
новой раскладке. Сочетания Fn+E, Fn+Delete, стрелки, F-клавиши и диктовка по
двойному тапу работают как обычно.

```bash
brew tap nysalabs/tap
brew trust nysalabs/tap
brew install nysalabs/tap/fntap
fntap start
```

Работает без Accessibility и Input Monitoring: агент не перехватывает нажатия
и не ходит в сеть. `fntap stop` возвращает прежнюю настройку и останавливает
агента.
Полное руководство: [убрать плашку Globe на macOS](https://github.com/nysalabs/fntap/wiki/Russian).

## Limitations

- Only keyboard layouts are supported, not input methods.
- Secure input fields and the login window can hide key events from the agent;
  nothing happens there.
- If dictation is disabled or has no permission, a double tap still restores
  the layout, but macOS will not start dictation.
- Tested on macOS 27.0 on Apple Silicon. `AppleFnUsageType` behavior may differ
  on older releases.

## License

MIT. See [LICENSE](LICENSE).
