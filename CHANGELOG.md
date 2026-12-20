# Changelog

All notable changes to the Orbital theme.

## Unreleased

- Added optional external workspace provider support for [`tornikegomareli/omarchy-spaces`](https://github.com/tornikegomareli/omarchy-spaces) (`tornikegomareli.spaces`, zero vendoring, zero auto-install):
  - `bin/orbital-workspace-provider` switches atomically between `orbital.workspaces` (default) and `tornikegomareli.spaces` with strict allowlist validation, `flock`, timestamped backups, automatic rollback, `--detached` support, and mutual exclusivity with `omarchy.workspaces`.
  - `install.sh` adds `--workspaces orbital|spaces`, preserves an existing `tornikegomareli.spaces` setup on upgrades, falls back cleanly to `orbital.workspaces` with a warning if `spaces` is missing on disk, and preserves third-party `tornikegomareli.spaces` + `~/.cache/spaces-favicons` on `--uninstall`.
  - `orbital.settings` (**Widgets** tab) and `bin/orbital-setup` expose a **Workspaces widget** selector with passive detection, a copyable manual `omarchy plugin add` hint when missing, and PT-BR translations in `plugins/orbital.ui/I18n.js` (Decision 55).
  - Documented external installation, `pillColors: "theme"`, `chromiumFavicons` (`false` by default; local SQLite read-only privacy note), and manual-only agent `hooks/` in `README.md`, `plugins/orbital.settings/README.md`, and `CREDITS.md`.

- Fix `orbital.doctor` floating terminal buttons ("Show failed services", "Open report", and custom memory commands with `;` or quotes) opening an empty terminal: `runTerminalCommand` now single-quotes the command via `Model.floatingTerminalCommand` so `bar.run` (`bash -lc`) passes it as one intact argument to `omarchy-launch-floating-terminal-with-presentation`.
- Fix orbital.tray ignoring quickAccess, pinned and hidden when the shell passes native QML sequences (`V4Sequence` /
  `QVariantList` proxies from `shell.json` `bar.layout` `Repeater` `modelData` and `property var`, where `Array.isArray()` returns
  `false`). Added array-like normalisation helpers (`isArrayLike`, `toArray`, `asArray`, `clonePlainValue`) in `TrayModel.js` and
  applied them across `TrayModel.js` and `Tray.qml` (also covering `command` arrays, `quickAccessSettings`, and `doctorState`
  validation). The theme repository does not bundle tray unit tests under `test/`; the Node and headless QML regression suite for
  this bridge (`test/quick-access.test.js` and `dev/run-quick-access-qml.sh`) lives in the upstream `orbital-tray` repository.
- Documented the `orbital.tray` `quickAccess` configuration format (including third-party plugin items) in `README.md`.

- Fixed the Doctor's "Compressed memory" line showing "0.0 GiB of RAM" with its note when compressed memory is almost empty (for
  example 18.9 MiB of RAM holding 75.5 MiB of data). Under 64 MiB of RAM it now says "Not in use" with no note, and any smaller figure
  is shown in MiB ("65.0 MiB of RAM") instead of being rounded to 0.0 GiB. The usage panel sentence uses the same units.
- Fixed the Doctor's "Compressed" line reading like extra memory use ("Compressed 10.9 GiB / 15.5 GiB (70.4%)" under Memory). That
  number was the data held in compressed memory, shown as a share of the total RAM. The row is now "Compressed memory" with the RAM it
  really occupies (for example "5.2 GiB of RAM") and, under it, "Holds 10.5 GiB of data from idle programs, squeezed to take less
  room. Already counted in Memory above, not extra." No percentage, no shortened label. The numbers come from the existing
  `usage-snapshot.py --zram` run (only while the Doctor is open). The usage panel and the Doctor now use the single term
  "compressed memory" (Portuguese: "memória comprimida"). `scripts/test-i18n.sh` also checks the Doctor's strings now.

- Removed: `orbital.bar` (superseded by `orbital.floating-bar`; it did not load on current shells). The plugin, its
  dedicated test (`scripts/test-bar-qml.sh`, `test/bar-harness/`) and its entry in the settings app and `orbital-setup` are gone;
  the installer no longer copies it. `orbital.floating-bar` is the only bar the theme ships.
  Migration: if your `shell.json` still has `"bar": {"id": "orbital.bar"}`, the installer warns and keeps your bar (a copy of
  the old plugin stays in `~/.config/omarchy/plugins/orbital.bar`). Move to the new bar with `./install.sh --migrate-bar` (or pick
  "Migrate to orbital.floating-bar" in the guided installer), or by hand with `omarchy bar use orbital.floating-bar`.
  `./install.sh --uninstall` removes a leftover `orbital.bar` together with the other Orbital plugins.

- Fixed `orbital.lockscreen` ignoring every setting stored in `shell.json` (design, avatar, unlock animation and clip, boot
  options, ...) and, worse, erasing them on the next change: the service read `shell.shellConfig`, which the scoped shell object
  an installed plugin receives does not have, so each setter rebuilt the plugin entry from nothing and the host replaced the
  stored entry with just the one changed key. The service now reads `~/.config/omarchy/shell.json` itself (and watches it),
  preferring the shell's `shellConfig` if one is offered, the same way `orbital.worldclock` does. Covered by the new headless QML
  test `scripts/test-lockscreen-qml.sh` (real `quickshell`, real `PluginShellApi`, throw-away `HOME`, no Wayland session).

- Fixed `orbital.worldclock` ignoring the cities in `shell.json`: an installed plugin receives a scoped shell object without
  `shellConfig`, so the list always showed only the local zone. The panel now reads `~/.config/omarchy/shell.json` itself (and
  watches it), preferring the shell's `shellConfig` if one is offered. Covered by the new headless QML test
  `scripts/test-worldclock-qml.sh` (real `quickshell`, real `PluginShellApi`) and by extra cases in
  `scripts/test-worldclock-model.sh`.

- `install.sh --dry-run` no longer warns that the notification bell is missing: a dry run copies no plugins, so the warning was
  always spurious there. The warning is unchanged for real installs that lack the bell.
- `orbital.worldclock` no longer ships a fixed list of cities. The first row is the system time zone and extra cities come from
  the plugin's `cities` entry in `shell.json` (none by default); invalid zone names are ignored. Covered by
  `scripts/test-worldclock-model.sh`.
- `scripts/test-gum-defaults.sh` is now executable in the git index, and the mode check in `scripts/test-install.sh` covers it.

- Bundled [`orbital.tray`](plugins/orbital.tray/), [`orbital.power`](plugins/orbital.power/), and [`orbital.indicators`](plugins/orbital.indicators/):
  - `orbital.tray` replaces `omarchy.tray` (`clonedFrom`) with a popup drawer featuring **Quick access** (Bluetooth, Settings, Plugins, World clock, Power when on AC/charging, and Doctor when healthy), **Active**/**Idle** sections, a fixed legend, and full keyboard navigation.
  - `orbital.power` replaces `omarchy.power` (`clonedFrom`), staying hidden on AC/charging/desktops and appearing on the bar only while discharging on battery.
  - `orbital.indicators` replaces `omarchy.indicators` (`clonedFrom`) with a grouped status card (**On now**, **Off**, **Needs setup**, **Checking…**), plain-language rows, inline confirmation, and one-step `voxtype` voice service setup.
- Synced [`orbital.doctor`](plugins/orbital.doctor/): added the live **Usage** view (`UsagePanel.qml`, `UsageController.qml`, `usage-snapshot.py`, `scripts/usage-terminate.py`) with per-group/per-process Close / Force quit and user-service Stop / Start again controls, anomaly-only bar visibility (`showOnlyOnAnomaly: true`), plain-language copy, `ORBITAL_LANG`-only locale override, and preserved multi-disk SMART alerts (ST-237) and portable script resolution.
- Synced [`orbital.workspaces`](plugins/orbital.workspaces/): added `WorkspacesModel.js` to reconcile all chip state from one atomic `hyprctl --batch` snapshot so closed windows and stale focus never linger.
- Updated `install.sh` default bar layout for new installs (`orbital.tray`, `orbital.indicators`, `omarchy.network`, `omarchy.audio`, `orbital.power`, `orbital.keyboard`, `orbital.divider`, `orbital.clock`, `orbital.doctor`, `orbital.notifications`, moving Bluetooth/omasettings/omaplug/elsewhen into Tray Quick access) while continuing to preserve existing bars and widgets by default on upgrades.
- New `orbital.run` Windows-style Run dialog (`plugins/orbital.run/`, bound to `Super+R` in `--windows-keys`):
  bottom-left anchored card with live suggestions (GUI apps, MRU history, `PATH` binaries), `Tab` completion,
  arrow history navigation, inline error feedback for unknown commands, and floating terminal execution
  (`org.omarchy.terminal`) for CLI commands.
- New `scripts/security-check.sh` repository-wide QML/shell security linter and `docs/security-audit-2026-11-06.md`.
- `orbital.notifications` now tracks read/unread per notification, Slack/Jira
  style: opening the center marks nothing; the bell badge and tooltip count
  unread only. The panel filters `All` / `Unread` (choice remembered while the
  bar lives), offers `Mark all as read` in the header, toggles read per row
  (mouse, Tab + Enter/Space, screen-reader label), and marks a row read when
  its body is clicked. Unread rows carry the accent dot and a bold subject;
  read rows render attenuated. Markings persist append-only in
  `read.jsonl` (newest marking wins across per-monitor instances, bounded by
  `keepDays` / `maxItems`); pre-existing entries at or below the legacy `seen`
  timestamp migrate to read and the retired-center import always arrives read,
  so the first run never lights the bell over old rows. All append-only
  writes (dismissals and markings) now go through one FIFO queue with grouped
  bursts, fixing the shared-`Process` race that could drop a discard. New IPC
  verbs `markRead` / `markUnread` / `markAllRead`; `state` reports the
  map-coherent unread count.
- New `orbital.doctor` bar-widget plugin (`plugins/orbital.doctor`): system health
  and diagnostics indicator and flyout panel for `omarchy-doctor`. Receptive to
  state transitions (`ok`, `warning`, `critical`, `stale`, `stopped`), PSI pressure gauges,
  SMART storage status, failed systemd units, recent automated remediation actions,
  and safe terminal shortcuts (`omarchy-doctor scan --full`, `fix --dry-run`).
  100% vector SVG icons, zero emojis, full keyboard navigation (Tab, Escape).
- Installer upgrades keep the current bar and widgets by default: when a previous Orbital install is
  detected, the guided wizard offers to keep everything and applies Orbital's bar and widgets only on
  explicit choice. The verifier no longer demands bar widgets that were deliberately skipped.
- Settings: the ambiguous **Apply** button is now **Reload Hyprland**, matching what it does (re-read
  the compositor config; every choice already saved itself when selected).
- Settings: **Reset dock pins** asks first (Cancel is the default) and snapshots the current pins;
  a **Restore dock pins** row appears while the backup exists.
- New `scripts/test-qml-lint.sh` syntax gate over all shipped QML; it caught and fixed a duplicated
  `editorCard` id in the lockscreen editor gallery.

## v0.2.0 — 2026-10-06

- New `orbital.settings` setup center (the official graphical setup; the bash TUI stays parked): sidebar with
  10 sections, live previews (accent swatches apply live, wallpaper thumbnails, data-driven bar mock),
  staged choices and one **Apply all** (single applier script, one Hyprland reload + one shell restart).
  Opens after install, from the account Appearance row (now a shortcut here) and from an apps-menu entry.
- New `orbital-setup` TUI (`bin/orbital-setup`, also via `install.sh --setup`): dua-style keyboard setup
  covering accent, bar, bar position, widgets, keyboard, wallpaper, avatar, transparency, gaps and extras.
  Bash + ANSI, zero new dependencies; every action reuses a tested path and the shell restarts at most once
  on exit. Headless-tested with piped keystrokes (`scripts/test-setup.sh`).
- `--uninstall` is now complete: it offers the visual theme switcher when a human is present (numbered text
  list otherwise, silent recorded-or-Tokyo-Night default for scripts), switches themes, removes the Orbital
  copy, restores `shell.json` from the pre-install backup (asking first, with a safety backup of the current
  file), and restarts the shell once. Install records the prior theme and backup path for this; suite covers
  switch, removal, restore and rollback.
- Bars start **locked** against accidental widget rearranging (the floating bar moves any widget past a 4px
  drag with no undo): the account panel has a "Lock/Unlock widgets" row backed by the `orbital-widgets-lock`
  companion script and `~/.local/state/omarchy/orbital-widgets-lock` state (missing = locked). The lock only
  gates widget rearranging — clicks and workspace chip drag-to-swap keep working, because a press that starts
  on a chip is yielded to the widget (new `claimsPress` hook) instead of grabbed by the bar. Installer creates
  the locked state, uninstall removes it, suite asserts both plus rollback.
- `orbital.workspaces` chips are draggable: drop one chip onto another to **swap the two workspaces' windows**,
  with the dragged chip's own pixels as the ghost and the accent border on the drop target (releasing elsewhere
  cancels; clicks still switch workspaces). The move sequence lives in the companion script
  `orbital-workspace-swap` (via a scratch workspace) so the drop path stays testable without a mouse.
- `orbital.bar` loads again: `Bar.qml` used `DockItem`/`DockModel` from `widgets/`, which only `widgets/qmldir`
  declares, so the bar died with "DockItem is not a type" and the shell silently fell back to `omarchy.bar`.
  `Bar.qml` now imports its own `widgets/` directory. The same failure also exposed a QML syntax error that made
  the type unresolvable in the first place: `widgets/DockItem.qml` used bare `if`/`else` blocks as `Menu` children
  for the conditional entries ("Fechar todas as janelas", "Desfixar"/"Fixar no dock") — replaced with `visible`
  bindings, same behaviour. Verified live: `bar use orbital.bar` renders with dock pins, no fallback warning.
- `orbital-accent.py` no longer crashes on the `preview-web/` tree: the installed theme deliberately excludes it
  but the pristine baseline contains it, so every picker click died with `FileNotFoundError` after writing
  `colors.toml` but before `theme refresh` — the selector silently did nothing. The tree is now skipped (like the
  installer does) and destination dirs are created defensively; the test suite asserts the apply exit code.
  The refresh also silently pushed nothing: the shell spawns the script without a login env, so `OMARCHY_PATH`
  was unset and every `shell_ipc ... || true` failed hidden (files updated, bar unchanged). The script now exports
  the same `/usr/share/omarchy` fallback the QML side uses — pink→blue round-trip verified live on the bar chip,
  no shell restart needed.
- The theme ships its own icon set (`plugins/orbital.ui/icons/`, 9 white 24×24 SVG glyphs): the account panel, its
  settings gear and chevrons, and the dock's generic-app placeholder no longer depend on Adwaita's dark symbolic
  assets, which rendered washed-out on Orbital's dark surfaces. The scanner gives the theme set absolute priority;
  system icons stay as fallback. Also fixes a latent crash: `OrbitalIcon` called `OrbitalIcons.pick()`, which never
  existed — it now uses `file()`.
- `install.sh --windows-keys` adds an opt-in set of Windows-style shortcuts (`hypr/orbital-keys-windows.lua`); never part of `--full`,
  skipped when your config already has them, removed by `--uninstall`.
- The account panel resolves themed system icons from XDG icon directories, including symbolic variants, with a visible fallback when an icon name is missing.
- `orbital.workspaces` previews each open window in its on-screen position, labels it with the application icon, shows app names on hover, and tracks live resizes.
- `orbital.ui` adds `OrbitalIcon`, a reusable icon component tinted with the selected accent colour, with an option to preserve the source colours.
- `orbital.workspaces` reads window geometry and workspace membership from a live `hyprctl clients -j` poll instead of
  Hyprland's toplevel cache, which goes stale on resize because Hyprland emits no resize event for it.
- `install.sh` now asserts that every plugin's `entryPoints` target exists exactly once on disk. Omarchy's shell resolves
  those paths, not the installer, so a wrong path or a stale duplicate copy previously passed the whole test suite and
  only failed on screen.
- `orbital.lockscreen` is now bundled: a fork of `SirJul1337/omarchy-lock-explorer` (MIT), previously installed by hand
  and unknown to the installer, which therefore neither copied nor removed it. Orbital's changes are the plugin id/name
  and showing the real display name on the lock screen. See `docs/NOTICE.md`.

## v0.1.0 — 2026-09-26

First tagged version (pre-release): everything below.

### Dock, keyboard and clock

- Dock tooltips show just the app name (no "right-click for options").
- A window on a special workspace (the scratchpad terminal) is not listed in the dock while that workspace is hidden;
  it appears while it is up, and pinning it keeps it always.
- The layout menu shows the language with a 2-3 letter country on the left (`Portuguese (BR)`) and the variant on the right
  (`ABNT2`); every layout has a variant label (defaults: `ABNT2` for br, `QWERTY` for us, `Standard` otherwise)
- The time in the bar is 2px larger.

### Languages

- The interface is available in English and Brazilian Portuguese (system locale, or `ORBITAL_LANG=pt|en`); day and month
  names in the calendar follow it. `scripts/test-i18n.sh` keeps the dictionary and the plugins in sync.

### Installer: adopts what you already have

- The installer no longer adds a second copy of something your Hyprland config already does: glass rules, the launcher
  key, gaps and the touchpad gesture are left alone (dotfiles symlinks are followed and never replaced), and an
  `orbital-keyboard.lua` you wrote yourself is kept. `--keep-bar` keeps the bar you use now.
- `--refresh-theme` overwrites the theme copy (after a backup); `--theme-dir DIR` (or the prompt, in a terminal) keeps it
  elsewhere and links `themes/orbital` to it.
- Run from a clone in any folder, the installer copies the theme files that are missing into
  `~/.config/omarchy/themes/orbital` (never overwriting the ones already there).
- `--full` enables the 4-finger horizontal touchpad swipe for workspaces (`--no-gestures` skips it).
- `--uninstall` removes the `require` lines before the files (no transient Hyprland config error), and never removes
  symlinks or files that are not the installer's own.
- Tested on a sandbox that imitates a dotfiles setup, and on a clean VM (fresh install from the public URL, all screens,
  idempotent re-install, uninstall).

### Installer: all or nothing

- `install.sh` applies nothing until everything succeeds. Phase one checks the package is complete, that **every**
  `manifest.json` is accepted by the real `omarchy plugin validate`, that `shell.json` is valid JSON, that the
  destinations are writable and that the shell answers — writing nothing, and reporting *all* the problems it found at
  once. Phase two applies the changes behind a snapshot with an undo stack. Phase three reads the real state back (every
  plugin enabled, the bar in use, the widgets in place and in order, no `require` without a file) and only then restarts
  the shell. Any failure aborts, restores the previous state — with the shell stopped, or it rewrites `shell.json` from
  memory — and prints what failed and what to do next.
- Widget placement and ordering are checked against `shell.json` with retries instead of trusting the CLI's exit code:
  `omarchy plugin enable --section` and `omarchy bar move` report `omarchy-shell is not responding` under a burst of
  calls and sometimes apply the change anyway.
- A shell that is still starting up is given time to answer before the install is called off.
- The documented path (`--bar-widgets`) selects Orbital's floating bar and enables the divider; it appends the dock
  (left), the workspaces (center) and the keyboard flag, hairline divider and clock (right), and leaves the bar's
  position alone.
- `--full` reproduces the author's whole desktop (bar at the bottom, widget layout, Super+S launcher, gaps, text size 10,
  Alt+Shift layout switching, dock pins) after backing up `shell.json`.
- Steps that would only degrade something — a missing optional command such as `curl` for the weather, a notification bell
  that could not be fetched — are reported as warnings and never block the install.
- `--dry-run` still writes nothing, `--no-restart` leaves the shell alone, `--uninstall` removes everything the installer
  added, and `--no-launcher-key` / `--no-alt-shift` / `--fix-terminal-shortcuts` / `--keyboard-layouts` opt out of the
  individual extras.

### Bar and widgets

- `orbital.floating-bar`: self-contained floating bar (rounded corners, a gap off the edge), the default bar.
  `orbital.bar` is kept and documented as the alternative; only the bar named in `shell.json`'s `.bar.id` is ever loaded.
- `orbital.dock` (derived from arc.dock, MIT), `orbital.workspaces`, `orbital.keyboard` (country flags, layout dropdown),
  `orbital.divider` (hairline) and `orbital.clock` (clock and calendar).
- `orbital.worldclock`, `orbital.account` (avatar with an Omarchy icon fallback and an `orbital-avatar` helper),
  `orbital.appearance` (color picker: 18 colors — accent plus glass tint — custom hex, borders following the accent,
  wallpaper untouched), `orbital.launcher` (Recommended, per-app context menu, move-to-category, themed uninstall
  confirmation) and `orbital.crash` with the shared `orbital.ui` contract (themed crash modal).
- Theme-level font base size 10 and configurable text size; Alt+Shift layout switching that works in either order; a
  keybind audit that frees Ctrl+Enter in Ghostty.
- `CREDITS.md` itemizes the provenance of the wallpaper that ships (one, `backgrounds/01-orbital-astronaut.png`);
  `docs/NOTICE.md` covers attribution and the limits of a pre-release.

### Tests

- `scripts/test-install.sh`: sandbox with a realistic `omarchy` stub and seven forced-failure scenarios
  (`ORBITAL_FAIL_AT`) proving a failed install leaves nothing behind — no plugin folders, byte-identical `shell.json`,
  no `orbital.lua`, no hook, no systemd drop-in, no accent baseline, no dock pins — plus the failure report naming the
  problem, plus `--dry-run`.
- `scripts/e2e-fresh-install.sh`: installs the theme from the public GitHub URL in a clean account, then forces a
  re-install to fail and requires the real system to be left exactly as it was.
- `scripts/e2e-testbed.sh` and `scripts/e2e-screens.sh`: end-to-end checks of the `--full` path and screenshots in the
  test VM; `scripts/keybind-audit.sh` checks the keybinds.

### Docs

- README: per-plugin options, attribution and how each one is installed; both bars documented; the files Omarchy itself
  drops from a git-installed theme (Lua, terminal configs, `vscode.json`); a "Check it worked" section; update
  instructions; how to check the install; an all-or-nothing section with a table of the failures it can report; and which
  stock widgets Orbital takes over (Omarchy allows a single workspaces and a single clock widget) with the commands to
  hand a role back.
- README and NOTICE point at the real GitHub URL and carry no local paths; every manifest declares its license and
  author; MIT license.
