English 🇬🇧 | [Русский 🇷🇺](README.ru.md)

# FnTap

[![latest release](https://img.shields.io/github/v/release/nysalabs/fntap?style=flat-square&label=release)](https://github.com/nysalabs/fntap/releases/latest)
[![MIT license](https://img.shields.io/github/license/nysalabs/fntap?style=flat-square&label=license)](LICENSE)
[![downloads](https://img.shields.io/github/downloads/nysalabs/fntap/total?style=flat-square&label=downloads)](https://github.com/nysalabs/fntap/releases)
[![macOS 13+ and universal](https://img.shields.io/badge/macOS%2013%2B-universal-000000?style=flat-square&logo=apple&logoColor=white)](#install)
[![Homebrew tap](https://img.shields.io/badge/Homebrew-nysalabs%2Ftap-FBB040?style=flat-square&logo=homebrew&logoColor=white)](#install)
[![Accessibility and Input Monitoring not needed](https://img.shields.io/badge/Accessibility%20%26%20Input%20Monitoring-not%20needed-success?style=flat-square)](#privacy)
[![no network requests](https://img.shields.io/badge/network-no%20requests-success?style=flat-square)](#privacy)

Switch macOS keyboard layouts with one tap of the Globe (🌐 / fn) key. No wide
input-source popup, no HUD, no delay, and the first typed character stays in the
right layout.

FnTap is for the case where pressing 🌐 opens the macOS layout picker over your
text, changes the layout a moment late, or leaves the first letters of a word in
the old layout. The agent listens to the Fn key passively and selects the next
enabled layout through the public macOS Text Input Sources API.

## Tap rules

| Gesture | What happens |
|---|---|
| One clean tap of 🌐 | Switches to the next enabled keyboard layout: no popup, no HUD, the first typed character stays in the new layout. |
| A second clean tap within 0.40 seconds | Returns to the layout you had before the first tap; with the Globe setting on 3, macOS starts dictation as usual. |
| Hold 🌐 longer than 0.65 seconds, press another key, use a modifier, or click | Left to macOS: Fn+E, Fn+Delete, Fn+arrows and Fn+F-keys keep working as system shortcuts. |

## Privacy

No Accessibility or Input Monitoring permission. FnTap does not capture or
suppress keyboard events, never reads typed text, and makes no network requests.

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
Homebrew, at least two enabled keyboard layouts. The binary is universal for
Apple Silicon and Intel.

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

## How it compares

- **QuietGlobe** uses an active event tap and asks for Accessibility permission;
  it intercepts 🌐 on key-down, which breaks shortcuts such as Fn+E. FnTap
  listens passively and asks for no Accessibility or Input Monitoring permission.
- **Globe Switcher** also avoids permissions, but calls private APIs at runtime.
  FnTap's running agent uses only public APIs; the one private call in the
  project lives in a small helper that only `fntap start` and `fntap stop` run.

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
