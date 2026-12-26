# FnTap

FnTap is a small macOS agent that switches keyboard layouts on a single tap of
the Globe/Fn key (🌐) without the wide system switcher panel. Fn+E, Fn+Delete,
Fn+arrow keys, Fn+F-keys and double-tap dictation keep working as system
shortcuts.

The agent uses public macOS APIs only. It does not request Accessibility or
Input Monitoring, does not capture or suppress keyboard events, and makes no
network requests. The installer and uninstaller use one Carbon system call,
`TISUpdateFnUsageType`, to apply or restore the Globe preference the same way
Keyboard Settings does; the running agent never calls it.

## Requirements

- macOS 13 or later; tested on macOS 27.0 (26A428), Apple Silicon.
- Xcode Command Line Tools (`swiftc`).
- At least two enabled keyboard layouts.
- `install.sh` sets the system setting `Press 🌐 key to` to **Start Dictation
  (Press 🌐 Twice)** (`AppleFnUsageType = 3`) through the helper
  `fntap-fnusage` (the same `TISUpdateFnUsageType` call Keyboard Settings uses,
  so running system components pick it up immediately and the dictation
  shortcut is enabled). The previous value is saved so `./uninstall.sh
  --restore-fn` can put it back. The agent itself only reads this setting.

## Install

```bash
./build.sh
./install.sh
fntap --check
```

`install.sh` does the following:

- builds `FnTap.app` unless `--no-build` is passed;
- saves the current `AppleFnUsageType` value to
  `~/Library/Application Support/FnTap/fn-usage-before` if no saved value
  exists yet;
- sets `AppleFnUsageType` to 3 (**Start Dictation - Press 🌐 Twice**) via
  `FnTap.app/Contents/Helpers/fntap-fnusage set 3` (`TISUpdateFnUsageType`,
  which also refreshes macOS's cached value and enables the dictation
  shortcut) and verifies the written value; if the call or the check fails, the
  script exits with code 1 before installing or replacing the app;
- installs the app to `~/Applications/FnTap.app`;
- writes `~/Library/LaunchAgents/dev.nysalabs.fntap.plist` and starts the agent;
- links `~/.local/bin/fntap` to the binary inside the app;
- prints the paths and a hint if the Globe setting is not 3.

`fntap --check` exits with code 0 only when the setting is 3 and at least two
layouts are enabled. The agent re-reads the setting before every tap, so if you
later change the Globe setting in **System Settings → Keyboard**, the agent
stops switching while it is different and starts again when it is 3.

The agent log is at `~/Library/Logs/FnTap/agent.log`.

## What it does

- A single clean tap of 🌐 switches to the next enabled keyboard layout.
  The system panel does not appear, and the first typed character stays in the
  text field.
- A double tap within 0.40 seconds returns to the layout you had before the
  first tap. With the Globe setting on 3, macOS starts dictation on a double
  tap; FnTap only undoes its own first switch.
- Fn+E, Fn+Delete, Fn+arrows, Fn+F-keys and any combination with another key or
  a modifier while holding 🌐 are left alone. FnTap does not switch layouts
  for them.
- Holding 🌐 longer than 0.65 seconds is not a tap. Caps Lock does not cancel
  a tap. A modifier (⌘ ⌥ ⌃ ⇧) held before 🌐 or pressed during the hold
  cancels the tap, as do another key or a mouse click pressed during the hold.
- Only enabled keyboard layouts are cycled; input methods and palettes are
  ignored.

If the setting is not 3, FnTap does not switch layouts at all. That avoids the
double switch you would get with `Change Input Source` (= 1), where macOS
already switches and shows its panel on its own. `Do Nothing` (= 0) also
disables FnTap, because the agent only acts when the setting is exactly 3.
Use 3 to switch layouts without the panel and keep dictation on a double tap.

## CLI

| Command | Result |
|---|---|
| `fntap` | runs the agent in the foreground |
| `fntap --debug` | runs the agent and prints events and decisions to stderr |
| `fntap --check` | prints layouts, current layout, `AppleFnUsageType`, required value and readiness; exits 0 when ready, 1 otherwise; changes nothing |
| `fntap --version` | prints `fntap 0.1.0` |
| `fntap --help`, `-h` | prints usage |

An unknown option or an extra argument prints an error to stderr, exits with
code 2 and does not start the agent.

Do not run `fntap` or `fntap --debug` while the LaunchAgent is loaded: two
agents would both react to the same tap. To debug, stop the job first
(`launchctl bootout gui/$(id -u)/dev.nysalabs.fntap`), run `fntap --debug`,
then load it again (`launchctl bootstrap gui/$(id -u)
~/Library/LaunchAgents/dev.nysalabs.fntap.plist`).

## Uninstall and rollback

```bash
./uninstall.sh
```

This stops the LaunchAgent and removes the plist, the app, the symlink and the
saved setting file. It leaves `AppleFnUsageType` at its current value.

```bash
./uninstall.sh --restore-fn
```

This also writes back the value saved during the first install through the
same helper (or deletes the key when it was unset). It fails with code 1 if no
saved value exists. Use this to return macOS to the state before FnTap,
including the original system switcher panel (`AppleFnUsageType = 1` on a
typical Mac).

## How it works

FnTap listens to `flagsChanged` events for the Fn key (key code 63). On a clean
single tap it selects the next enabled layout with `TISSelectInputSource` from
the Carbon Text Input Sources API. It reads `AppleFnUsageType` from
`com.apple.HIToolbox` through `CFPreferences` and never writes it; only the
installer helper `fntap-fnusage` sets it to 3 (`TISUpdateFnUsageType`) and
`uninstall.sh --restore-fn` puts the saved value back. Writing the preference
alone is not enough: macOS caches it in running components and updates its
dictation shortcut only inside that call. The agent never installs an event tap
and never swallows or modifies system events.

The system sees the same key presses it would see without FnTap. That is why
Fn+E still opens Emoji & Symbols, Fn+Delete still sends forward delete, and the
system dictation shortcut still fires on a double tap.

Keyboard events are only inspected for timing and modifier state. Text is never
read. There are no analytics and no network code in the project.

## Differences from similar tools

- **QuietGlobe** uses an active `CGEventTap`, requires Accessibility permission
  and intercepts the Globe key on key-down. That breaks Globe combinations such
  as Fn+E. Its release binaries are not notarized. FnTap listens passively and
  needs no TCC permission.
- **Globe Switcher** also avoids TCC, but relies on private APIs at runtime
  (`TISUpdateFnUsageType`, SkyLight focus lookup, private TSM delivery). FnTap's
  running agent uses only public APIs; the only SPI in the project is
  `TISUpdateFnUsageType` in the installer helper `fntap-fnusage`, used to apply
  and restore the Globe preference from `install.sh`/`uninstall.sh`.
- FnTap does not ship a menu bar app yet. It is a background LaunchAgent plus a
  small CLI.

## Limitations

- Only keyboard layouts are supported, not input methods.
- Secure input fields and the login window can hide keyboard events from the
  agent; in those places nothing happens.
- If dictation is disabled or has no permission, a double tap still restores
  the layout, but macOS will not start dictation.
- Tested only on macOS 27.0. The `AppleFnUsageType` behavior may differ on
  older releases.
- The build produces a binary for the current architecture. There is no
  universal build yet.

## Development

```bash
./build.sh
./tests/run.sh
```

`tests/run.sh` covers the tap state machine, the CLI contract, the
`fntap-fnusage` helper CLI and static checks. The integration paths that
require a physical Globe key are listed in `TESTING.md`.

## License

MIT. See `LICENSE`.
