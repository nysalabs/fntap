# FnTap

FnTap is a small macOS agent that switches keyboard layouts on a single tap of
the Globe/Fn key (🌐) without the wide system switcher panel. Fn+E, Fn+Delete,
Fn+arrow keys, Fn+F-keys and double-tap dictation keep working as system
shortcuts.

The agent uses public macOS APIs only. It does not request Accessibility or
Input Monitoring, does not capture or suppress keyboard events, and makes no
network requests. One helper binary, `fntap-fnusage`, applies or restores the
Globe preference with the same Carbon call (`TISUpdateFnUsageType`) that
Keyboard Settings uses; the running agent never calls it and only reads the
setting.

## Requirements

- macOS 13 or later (universal binary for Apple Silicon and Intel).
- [Homebrew](https://brew.sh).
- At least two enabled keyboard layouts.

## Install

```bash
brew tap nysalabs/tap
brew trust nysalabs/tap
brew install nysalabs/tap/fntap
fntap start
fntap --check
```

`brew tap` registers this project's Homebrew tap (a repository of Homebrew
formulae). On Homebrew 7, trust the tap first with `brew trust nysalabs/tap`,
then install with `brew install nysalabs/tap/fntap`. The formula installs the
`fntap` binary into `bin` and the `fntap-fnusage` helper into `libexec` from a
published release archive; no compiler is needed.

`fntap start` does the following:

- finds the helper next to the installed binary (`libexec`, or the bundle
  `Helpers` folder when running from `FnTap.app`);
- saves the current `AppleFnUsageType` value once to
  `~/Library/Application Support/FnTap/fn-usage-before` (the string `unset`
  when the key is absent); a repeated `start` never overwrites this snapshot;
- sets `AppleFnUsageType` to 3 (**Start Dictation - Press 🌐 Twice**) through
  the helper and verifies the written value by reading it back; if the helper
  or the check fails, `start` exits with code 1 and the already running agent
  is left untouched;
- writes `~/Library/LaunchAgents/dev.nysalabs.fntap.plist` (label
  `dev.nysalabs.fntap`, `RunAtLoad` and `KeepAlive` enabled) and loads it, so
  exactly one agent process runs;
- prints `started: <path>`, `LaunchAgent: <plist path>` and
  `AppleFnUsageType: 3`.

The plist points at the stable Homebrew path `<prefix>/bin/fntap`, so the
agent keeps working after `brew upgrade fntap`.

`fntap --check` exits with code 0 only when the setting is 3 and at least two
layouts are enabled. The agent re-reads the setting before every tap, so if you
later change the Globe setting in **System Settings → Keyboard**, the agent
stops switching while it is different and starts again when it is 3.

The agent log is at `~/Library/Logs/FnTap/agent.log`.

## Stop and uninstall

```bash
fntap stop
brew uninstall fntap
```

`fntap stop` first restores the Globe setting saved by `start`: a numeric
snapshot value is written back through the helper, an `unset` snapshot deletes
the key again. Only then does it unload the LaunchAgent and remove the plist
and the snapshot file. It prints `stopped: dev.nysalabs.fntap` and
`AppleFnUsageType: <value|unset>`. When there is no snapshot but an agent or
plist is present, the setting is left alone and the second line is
`AppleFnUsageType: unchanged`; when FnTap is not running at all, `stop` prints
`not running`. Running `fntap stop` again is harmless.

`fntap stop` does not remove the Homebrew package, the log, or leftovers of
older installations. Run `fntap stop` first, then `brew uninstall fntap` to
remove the binaries.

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
| `fntap start` | save the current Globe setting once, set it to 3 via the helper, load the LaunchAgent; code 0 on success, 1 on failure |
| `fntap stop` | restore the saved setting, unload the agent, remove plist and snapshot; prints `not running` when nothing is running |
| `fntap` | runs the agent in the foreground |
| `fntap --debug` | runs the agent and prints events and decisions to stderr |
| `fntap --check` | prints layouts, current layout, `AppleFnUsageType`, required value and readiness; exits 0 when ready, 1 otherwise; changes nothing |
| `fntap --version` | prints `fntap 0.1.0` |
| `fntap --help`, `-h` | prints usage |

An unknown option, an unknown subcommand or an extra argument prints an error
to stderr, exits with code 2 and does not start the agent.

Do not run `fntap` or `fntap --debug` while the LaunchAgent is loaded: two
agents would both react to the same tap. To debug, stop the agent first
(`fntap stop`), run `fntap --debug`, then start it again (`fntap start`).

## Migrating from the old shell scripts

Installations before the Homebrew release used the project's old shell scripts,
which put a copy of the app in `~/Applications/FnTap.app`, a symlink at
`~/.local/bin/fntap`, and the same LaunchAgent plist and Globe-setting snapshot
that `fntap start`/`stop` use today. Migrate in this order:

1. Install the Homebrew build:

   ```bash
   brew tap nysalabs/tap
   brew trust nysalabs/tap
   brew install nysalabs/tap/fntap
   ```

2. Stop the old installation with the new binary, invoked by its full
   Homebrew path so the old `~/.local/bin/fntap` symlink cannot shadow it if
   `~/.local/bin` precedes the Homebrew prefix in your `PATH`. `fntap stop`
   understands the snapshot and plist left by the old scripts: it restores the
   Globe setting from that snapshot and unloads the old LaunchAgent, whose
   plist it removes:

   ```bash
   "$(brew --prefix)/bin/fntap" stop
   ```

   If it prints `not running`, the old agent is already gone; continue anyway.

3. Remove the old copies by hand **before** the first `fntap start`, so no
   plist can point at the deleted app and the old symlink cannot shadow the
   Homebrew binary if `~/.local/bin` precedes the Homebrew prefix in your
   `PATH`:

   ```bash
   rm -rf ~/Applications/FnTap.app ~/.local/bin/fntap
   ```

4. Start FnTap. The snapshot now saves the already restored setting, so a
   later `fntap stop` returns to exactly that value:

   ```bash
   fntap start
   ```

## How it works

FnTap listens to `flagsChanged` events for the Fn key (key code 63). On a clean
single tap it selects the next enabled layout with `TISSelectInputSource` from
the Carbon Text Input Sources API. It reads `AppleFnUsageType` from
`com.apple.HIToolbox` through `CFPreferences` and never writes it; only the
`fntap-fnusage` helper writes it (`fntap start` sets 3, `fntap stop` restores
the snapshot). Writing the preference alone is not enough: macOS caches it in
running components and updates its dictation shortcut only inside that call.
The agent never installs an event tap and never swallows or modifies system
events.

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
  `TISUpdateFnUsageType` in the separate `fntap-fnusage` helper, used by
  `fntap start` and `fntap stop` only.

## Limitations

- Only keyboard layouts are supported, not input methods.
- Secure input fields and the login window can hide keyboard events from the
  agent; in those places nothing happens.
- If dictation is disabled or has no permission, a double tap still restores
  the layout, but macOS will not start dictation.
- Tested on macOS 27.0, Apple Silicon. The `AppleFnUsageType` behavior may
  differ on older releases.

## Development

Building from source needs the Xcode Command Line Tools (`swiftc`, `clang`).

```bash
./build.sh
./tests/run.sh
./tests/it_driver.sh
```

`./build.sh` compiles `fntap` and `fntap-fnusage` for arm64 and x86_64
(macOS 13+), joins them with `lipo` into the universal `build/fntap` and
`build/fntap-fnusage`, signs both ad-hoc, and assembles `FnTap.app` from them.

```bash
./scripts/release.sh
```

`./scripts/release.sh` runs the build and creates the release artifacts in
`build/dist/` (git-ignored): the flat archive
`fntap-0.1.0-macos-universal.tar.gz` containing exactly the two executables
`fntap` and `fntap-fnusage`, its `.sha256` in `shasum` format
(`<hex>  <file name>`), and a draft Homebrew formula at
`build/dist/homebrew-tap/Formula/fntap.rb` pinned to that archive. The script
prints the archive's sha256 hex to stdout. `tests/run.sh` covers the tap state
machine, the CLI contract, the helper CLI, the universal build and release
archive, and static checks. `tests/it_driver.sh` runs the isolated
`start`/`stop` integration cases against stubbed `defaults`/`launchctl`. The
integration paths that require a physical Globe key are listed in `TESTING.md`.

## License

MIT. See `LICENSE`.
