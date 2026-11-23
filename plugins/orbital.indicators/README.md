# orbital.indicators — system state switches with a popup list

Screen recording, passwordless administrator access, do not disturb, night light, stay awake, reminders and remote
sessions. The ones that are **on** stay in the bar. **All** of them, on or off, are listed by name in a card that pops
out of a trigger button. Nothing appears, grows or slides over the bar on hover.

- **Kind:** `bar-widget` · **Entry point:** `Indicators.qml` (+ `IndicatorsModel.js`, the pure list/state/keyboard/contrast
  model; `IndicatorRow.qml`, `PopupSwitch.qml`, `ActionButton.qml`, `SectionLabel.qml`, `Spinner.qml` and `PopupTokens.qml`,
  the card's components and tokens; and `indicators/*.qml`, the indicator files copied from the built-in widget) · **Version:** 1.0.0
- **Design:** `design/indicators-ux.md` (spec) and `design/indicators-ux.html` (mockup).
- **Why a standalone plugin:** a widget placed inside a bar plugin's folder is never registered, so `omarchy.indicators`
  kept resolving to the built-in. Only a plugin with its own `manifest.json` (like `orbital.tray`, `orbital.clock`) is loaded.

## Install

Copy this folder to `~/.config/omarchy/plugins/orbital.indicators/`, then either:

- `omarchy plugin enable orbital.indicators` — the manifest has `clonedFrom: omarchy.indicators`, so the registry swaps the
  `omarchy.indicators` entry in `shell.json` for `orbital.indicators` in place; or
- edit the layout by hand: change `"id": "omarchy.indicators"` to `"id": "orbital.indicators"` and leave the other keys alone.

Then restart the shell.

## How it behaves

- **Trigger button** (toggle-switch icon): click to open or close the card. Its tooltip says how many are on.
- **Indicators that are on** sit next to the trigger and behave as before (click to turn off, tooltip).
- **The card** has a header (`Indicators` and a summary pill: `3 on`, `None on`, or a warning pill when something that
  needs attention, such as passwordless administrator access or a remote session, is on) and the rows in four sections:
  **On now** (anything that needs attention first, then the configured order), **Off**, and, only when they exist,
  **Needs setup** and **Checking…**. A row's section is fixed when the card opens, so switching one never slides its
  neighbour under the pointer; the buttons, the pill and the counts do update live. A row that was still **Checking…**
  moves to its section the moment the probe answers (it is not clickable, so nothing moves under the pointer).
- **Three kinds of control**, by what a click really does:
  - **Switch** (do not disturb, night light, stay awake, dictation): instant and reversible. On is a filled track, the knob
    on the right and a tick; off is an outline with the knob on the left. A spinner shows after 150 ms if the live state has
    not confirmed; after 3 s the switch goes back and the row says why, with **Try again** and **Dismiss**.
  - **Button** (screen recording `Start…`/`Stop`, passwordless administrator access `Enable…`/`Turn off`, reminder
    `Add…`/`View`): these open another step, so they are buttons with a label, not switches. **Stop** and **Turn off** keep
    the card open; only starting something that opens another window closes it. Reminder shows its queue (`2 reminders
    queued.`) with an action and no switch.
  - **Status only** (remote session): a label, no control, no click.
- **Clicking a row** does exactly what clicking that indicator in the bar does (the very same item is pressed, so no
  indicator and no process it spawns exists twice). Dictation closes the card in both directions on purpose: the card takes
  keyboard focus, and the dictated text must land in the window you were in.
- **Dictation stopped** (the `voxtype` service is off) is a state, not an error: the row sits under **Needs setup**, says
  `Voice service is off.` and offers **Start voice service** (see below), with **Copy** for the command as an alternative.
- **Every row says what it is** in one plain sentence that changes with the state (`Notifications are silenced.`); names are
  never cut with `…` (they wrap to two lines) and nothing is stated by colour alone.
- **Dismiss:** `Esc`, a click outside, or the trigger.
- **Keyboard:** `Up`/`Down`/`Home`/`End` move between every row (also status and unavailable ones, so a screen reader can
  read them), `Tab`/`Shift+Tab` wrap, `Enter`/`Space` activates the focused row (toggle, press the button, confirm the setup,
  try again), `Delete`/`Backspace` dismisses an error, `C` copies the command of an unavailable row. Focus follows the row id,
  not its position. The focus ring only paints once the keyboard has been used.
- **Tooltips** of the indicators in the bar are suppressed while the card is open, so none lands on it; the card has no
  per-row tooltip because the description is always visible.
- **Legibility:** the card is `Style.space(400)` wide (333 px on text size 10, 400 on 12). Text and rows scale with the theme
  (`Style.font`, `Style.space`) but never drop below a floor (`Math.max`): title 14, names 13, descriptions and buttons 12,
  section labels 11 px, and each row at least the shell's own minimum row (`Style.spacing.popupRowHeight`). The card is
  measured by its content and capped by the screen: only the list scrolls, never the header.
- **Colours** are all derived from the theme, with no hex in the components. The secondary text alpha is the lowest that
  passes WCAG AA on every surface of the card, and the risk colour keeps its hue (it is mixed towards the text colour only as
  far as needed) instead of falling back to black or white. Emphasis is the theme border plus a one-pixel highlight: no drop
  shadow, and `PopupCard` is not overridden.
- **Motion** all goes through `Style.duration`, so it is instant with animations off.

### Start voice service

When `voxtype.service` is stopped, the Dictation row shows **Start voice service**. One press asks for confirmation inline
(`Confirm: starts a background service`); the second press runs `systemctl --user enable --now voxtype` (a user service, no
administrator rights), shows `Starting…` and then either clears the row or shows a short cause with **Try again**. The command
is a named constant in `IndicatorsModel.js` (`VOICE_SERVICE_COMMAND`); the QML never spells it. Moving the focus away or
closing the card cancels a pending confirmation.

## Options

Read from the widget entry in `.bar.layout` of `shell.json`:

| Key | Default | Meaning |
|-----|---------|---------|
| `items` | all | Indicator ids to list, in this order (`PasswordlessSudo`, `ScreenRecording`, `Dictation`, `RemoteSession`, `Reminder`, `NightLight`, `Dnd`, `StayAwake`). An older `indicators` key is read too |
| `maxRows` | `8` | Kept for older layouts and ignored: the card sizes itself to its content and scrolls only when the screen is too short |

The built-in `alwaysShow` option is gone: there is no hover-reveal to turn off.

## IPC

The system scripts (`omarchy-sudo-passwordless`, `omarchy-reminder`, `omarchy-capture-screenrecording`,
`omarchy-toggle-notification-silencing`) call `omarchy-shell -q omarchy.indicators refresh`, so this plugin answers that
target exactly like the built-in. While this plugin replaces the built-in widget the built-in is not loaded, so the target is
free; if both were ever in the layout at once the first live handler would answer, as it already does with one widget per
monitor. It also answers its own target:

```
omarchy-shell omarchy.indicators refresh       # compatibility, used by the system scripts
omarchy-shell orbital.indicators refresh
omarchy-shell orbital.indicators open
omarchy-shell orbital.indicators close
omarchy-shell orbital.indicators toggle
```

## Dictation

`indicators/Dictation.qml` is not a stock Omarchy indicator, so it is not among the files copied from
`/usr/share/omarchy/shell/plugins/bar/indicators/`. It was only in the older `orbital.floating-bar` plugin, whose copy polled
`omarchy-voxtype-status`, a script current Omarchy no longer ships (it now has `omarchy-dictation` with pluggable backends).
Copying the stock files therefore left it out, and the old copy would have stayed silent anyway. This version:

- follows `voxtype status --follow --format json` (one long-lived process) and is "on" while the state is `recording` or
  `transcribing`;
- on click runs `omarchy-dictation toggle`, which uses whichever backend is configured (Setup > Defaults > Dictation).
  A failure (for example no backend configured) is logged and also shown on the row as its error, with **Try again**;
- when `voxtype` is missing or its daemon is not running it is `available: false`: the row goes under **Needs setup** (see
  above). It is `busy` (spinner, not clickable) while the state is `transcribing`.

## Differences from the built-in indicator files

`indicators/*.qml` (except `Dictation.qml`, above) are copies of `/usr/share/omarchy/shell/plugins/bar/indicators/` that only
gain the optional card contract: `known` (true after the first answer of the probe), `available`, `busy`, `lastError`, plus
the read-only `statusDetail` of `Reminder.qml` and `RemoteSession.qml`. Each is optional: an indicator without them still works
(known, available, not busy). A test keeps the copies in step with the installed originals and allows nothing else.

## Tests

```
node --test test/
node --check IndicatorsModel.js
dev/run-harness.sh                 # needs quickshell; HARNESS_VERTICAL=1 for a vertical bar; HARNESS_SHOTS=<dir> saves PNGs
```

The harness loads the real `Indicators.qml` in an isolated quickshell with the installed shell's `Commons`/`Ui`, mocked
first-party services and stub system commands on `PATH`, and fails on any QML error or failed check. Four scenarios:
`main` (slow probe, keyboard, every row), `voice-off` (Copy and the confirmed start), `voice-fail` (cause, Try again, Dismiss)
and `switch-fail` (spinner, then the failure). It also checks the sections and that no row is cut. Its work
directory is under `/mnt/btrfs` (never tmpfs).

## Attribution

A modified clone of Omarchy's built-in `omarchy.indicators` (MIT), with the popup pattern of `orbital.tray`.

## License

MIT (see `LICENSE`).
