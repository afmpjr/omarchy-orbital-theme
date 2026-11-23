# orbital.tray — system tray with a popup drawer

Status notifier icons in the bar. Icons that are not pinned live in a card that pops out of a chevron button, instead of
a strip sliding over the neighbouring widgets.

- **Kind:** `bar-widget` · **Entry point:** `Tray.qml` (+ `TrayModel.js`, the pure grouping/ordering/navigation/contrast model;
  `PopupTokens.qml` and `SectionLabel.qml`, the card's tokens and section label) · **Version:** 1.0.0
- **Design:** the card follows `design/indicators-ux.md` (section 6) of `orbital-indicators`, which also uses it for its own card:
  two separate cards, one visual language.
- **Why a standalone plugin:** a widget placed inside a bar plugin's folder is never registered, so `omarchy.tray` kept
  resolving to the built-in. Only a plugin with its own `manifest.json` (like `orbital.clock`) is loaded.

## Install

Copy this folder to `~/.config/omarchy/plugins/orbital.tray/`, then either:

- `omarchy plugin enable orbital.tray` — the manifest has `clonedFrom: omarchy.tray`, so the registry swaps the
  `omarchy.tray` entry in `shell.json` for `orbital.tray` in place and keeps its `pinned`/`hidden`; or
- edit the layout by hand: change `"id": "omarchy.tray"` to `"id": "orbital.tray"` and leave the other keys alone.

Then restart the shell.

## The drawer card

Click the chevron (or `omarchy-shell omarchy.tray toggle`). The card has:

- a **header**: `Tray`, a count pill (`7 icons`) and a visible **Manage** button (the right click on the chevron still opens
  the same panel);
- a **Quick access** section at the top of the card (`Acesso rápido` when `ORBITAL_LANG=pt`) with icon buttons for tools moved
  off the bar: **Bluetooth**, **Settings** (`io.github.twiking.omasettings`), **Plugins** (`omaplug`), **World clock**
  (`omarchy.elsewhen`), plus **Power** (`orbital.power`, shown while plugged in/charging) and **System health** (`orbital.doctor`,
  shown while healthy). Hovering or focusing any button shows its full name and action in the legend;
- two sections with the same labels as the indicators card: **Active** (icons that need attention are here, with a round `!`
  badge) and **Idle** (StatusNotifier `Passive`). Idle icons are dimmed and desaturated **and** sit under their own label, so
  colour is never the only cue. Both grids share one column count;
- cells of `Style.space(40)` (33 px on text size 10) with the icon at least `Style.space(24)`; hover, pressed and keyboard focus
  look like the indicators card (the focus ring is 2 px **inside** the cell and only paints once the keyboard has been used);
- a **fixed legend** at the bottom (it never makes the card jump): the icon's name in bold and its state underneath, for the
  icon under the pointer or the keyboard focus (`Active · right-click for menu`, `Idle · nothing to report`, or whatever the
  application declares, such as `Sync paused: sign in again`). With neither, it says `7 icons` and `Hover or focus for the name.`
  Names come from the application and have no limit: the legend cuts them with `…` on one line (the full name is the accessible
  name and is in Manage). Application text is always shown as plain text;
- the same border, one-pixel highlight, radius and padding as the indicators card; no drop shadow (the card is the window).

Icons the bar shows (`pinned`) and `hidden` ones behave as before. **Idle icons used to be hidden everywhere; they now appear
in the drawer**, so the chevron is also shown when the only icons are idle.

**Keyboard:** the arrows move over both grids in visual order (down from the last row of Active lands on the first row of Idle,
keeping the column, and the other way round); `Home`/`End`; `Tab`/`Shift+Tab` wrap; `Enter`/`Space` open the application;
`Menu` or `Shift+F10` open its menu (the same as a right click); `M` opens Manage; `Esc` closes. Focus follows the icon (by id),
so an icon that changes group while the card is open keeps it.

Colours and sizes come from `PopupTokens.qml` (a small copy of the tokens of `orbital.indicators`, so each plugin works without
the other): the theme's text, accent and risk colours, with the secondary text alpha derived to stay WCAG AA on every surface
of the card (0.72 on the Orbital theme, 0.92 on Catppuccin Latte), fonts never below their floors (title 14, name 13, body 12,
label 11 px), spacing through `Style.space`, motion through `Style.duration`.

The Manage panel and the application menu keep their previous look.

## Options

Read from the widget entry in `.bar.layout` of `shell.json`:

| Key | Default | Meaning |
|-----|---------|---------|
| `pinned` | `[]` | Tray item ids shown in the bar, in this order |
| `hidden` | `[]` | Tray item ids never shown |
| `drawerColumns` | `5` | Columns in the popup card (1–8) |
| `drawerMaxRows` | `4` | Rows of icons before the list scrolls (1–12); the header and the legend never scroll |
| `quickAccess` | built-in defaults | Optional ordered list of Quick access item IDs or override objects |
| `quickAccessSettings` | `{}` | Per-widget settings passed to hosted Quick access widgets (e.g. `omarchy.elsewhen.cities`) |

`pinned`/`hidden` are written back under the id the bar injects (`moduleName`), so they stay on the `orbital.tray` entry.

## IPC

Quickshell IPC target `omarchy.tray` (the built-in has no handler, so there is no clash; only one tray is ever loaded):

```
quickshell ipc call omarchy.tray open
quickshell ipc call omarchy.tray close
quickshell ipc call omarchy.tray toggle
quickshell ipc call omarchy.tray quickAccess
```

If a future Omarchy release registers `omarchy.tray` itself, rename the target in `Tray.qml` to `orbital.tray`.

## Tests

```
node --test test/
node --check TrayModel.js
dev/run-harness.sh        # needs quickshell
dev/run-power-smoke.sh    # needs quickshell
```

The harness loads the real `Tray.qml` in an isolated quickshell (the installed shell's `Commons`/`Ui`, a mocked `SystemTray`),
and checks the groups, the legend, the keyboard walk across both groups, Manage, and, with 40 icons, scrolling. It exits non-zero
on any QML error or failed check. Its work directory is under `/mnt/btrfs` (never tmpfs).

## Attribution

A modified clone of Omarchy's built-in `omarchy.tray` (MIT) and of the tray in `charlieras262.floating-bar` (MIT).

## License

MIT (see `LICENSE`).
