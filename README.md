# Orbital

A dark, glassy Omarchy theme inspired by Earth seen from orbit: floating taskbar and dock, centered app drawer, Windows-style Run dialog, calendar, world clock, themed crash handler, and a dynamic color picker that recolors accent and glass tint across the entire desktop.

![Orbital Theme Desktop Preview](preview.png)

---

## Features

| Component | Description |
|---|---|
| **Theme Core** | Glass tokens (`colors.toml`, `shell.toml`), blur rules, rounded corners, and terminal/app themes |
| [`orbital.launcher`](plugins/orbital.launcher/) | Centered app drawer with fuzzy search, categories, recommended apps, and app management |
| [`orbital.run`](plugins/orbital.run/) | Windows-style Run dialog (`Super+R`): launch apps, URLs, paths, or CLI commands with live completions and history |
| [`orbital.dock`](plugins/orbital.dock/) | Floating dock bar widget with pinned and active apps |
| [`orbital.floating-bar`](plugins/orbital.floating-bar/) | Floating bar with rounded corners and edge gaps (default bar) |
| [`orbital.workspaces`](plugins/orbital.workspaces/) | Workspace indicators displaying live window miniatures and snapshot-reconciled state |
| [`orbital.tray`](plugins/orbital.tray/) | System tray with popup drawer, **Quick access** shortcuts, and Active/Idle sections |
| [`orbital.indicators`](plugins/orbital.indicators/) | System state switches card (DND, Night light, Stay awake, Dictation, Screen recording, etc.) |
| [`orbital.power`](plugins/orbital.power/) | Battery indicator shown on the bar only while discharging (lives in Quick access on AC) |
| [`orbital.doctor`](plugins/orbital.doctor/) | Anomaly-only system health indicator, diagnostics flyout, and live Usage/process view |
| [`orbital.clock`](plugins/orbital.clock/) | Clock with calendar popup, reminders, and live weather (`wttr.in`) |
| [`orbital.appearance`](plugins/orbital.appearance/) | Dynamic color picker: recolor accent and glass tints (18 presets or custom hex) via UI or CLI |
| [`orbital.account`](plugins/orbital.account/) | User profile card with quick settings, links, and power actions |
| [`orbital.keyboard`](plugins/orbital.keyboard/) | Tray widget with active layout flag and fast switching (`Alt+Shift` or `Super+Space`) |
| [`orbital.worldclock`](plugins/orbital.worldclock/) | World clock, alarms, and timers |
| [`orbital.crash`](plugins/orbital.crash/) | Themed crash alert with "Diagnose with AI" integration |
| [`orbital.lockscreen`](plugins/orbital.lockscreen/) | Lock screen manager with live visual preview switcher |

---

## Installation

### Quick Install (Recommended)

Run the interactive terminal wizard:

```bash
curl -fsSL https://raw.githubusercontent.com/afmpjr/omarchy-orbital-theme/main/download_cli.sh | bash
```

### Manual Install

```bash
omarchy theme install https://github.com/afmpjr/omarchy-orbital-theme
cd ~/.config/omarchy/themes/orbital && ./install.sh
omarchy theme set orbital
```

### Installer Options

| Flag | Description |
|---|---|
| `--full` | Full desktop profile (bar layout, dock pins, Super+S launcher, Alt+Shift layout toggle, 4-finger swipe) |
| `--windows-keys` | Enables Windows-style keybindings (`Super+R` Run, `Super+V` clipboard, `Ctrl+Alt+Del` btop, etc.) |
| `--bar-widgets` | Installs widgets into your existing bar without changing the bar design |
| `--keep-bar` | Keeps your current bar instead of switching to `orbital.floating-bar` |
| `--migrate-bar` | Moves a leftover `orbital.bar` (removed from the theme) to `orbital.floating-bar`; without it that bar is kept and the installer warns |
| `--workspaces orbital\|spaces` | Selects the bar workspace widget: built-in `orbital.workspaces` (default) or external `tornikegomareli.spaces` (must already be installed) |
| `--keyboard-layouts br,us` | Sets keyboard layouts for the tray widget and toggle |
| `--dry-run` | Previews changes without touching any files |
| `--uninstall` | Reverts all theme changes and restores original configurations |

---

## Key Shortcuts (Windows-Like Mode)

When configured with `--windows-keys`, Orbital provides intuitive Windows-familiar shortcuts:

| Shortcut | Action |
|---|---|
| <kbd>Super</kbd> + <kbd>S</kbd> | Open App Drawer (`orbital.launcher`) |
| <kbd>Super</kbd> + <kbd>R</kbd> | Open Run dialog (`orbital.run`) |
| <kbd>Super</kbd> + <kbd>V</kbd> | Clipboard history |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>S</kbd> | Region screenshot (Snipping) |
| <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Del</kbd> | Task Manager (`btop` in floating terminal) |
| <kbd>Ctrl</kbd> + <kbd>Shift</kbd> + <kbd>Esc</kbd> | Task Manager (`btop`) |
| <kbd>Super</kbd> + <kbd>Space</kbd> / <kbd>Alt</kbd> + <kbd>Shift</kbd> | Switch keyboard layout |
| <kbd>F11</kbd> / <kbd>Super</kbd> + <kbd>F</kbd> | Toggle Fullscreen |
| <kbd>Alt</kbd> + <kbd>F4</kbd> / <kbd>Super</kbd> + <kbd>W</kbd> | Close active window |
| <kbd>Super</kbd> + <kbd>E</kbd> | Open File Manager |
| <kbd>Super</kbd> + <kbd>L</kbd> | Lock screen |
| <kbd>Super</kbd> + <kbd>D</kbd> / <kbd>Super</kbd> + <kbd>Ctrl</kbd> + <kbd>D</kbd> | Minimize all windows / New empty workspace |

---

## Customization

### Accent & Glass Tint Color Picker
- **GUI:** Click your avatar in the dock &rarr; select **Appearance**.
- **CLI:**
  ```bash
  python3 ~/.config/omarchy/plugins/orbital.appearance/orbital-accent.py <preset|#hex|list|current>
  ```

### Profile Avatar
Set your profile picture in the dock, account card, and lock screen:
```bash
~/.config/omarchy/plugins/orbital.account/orbital-avatar ~/Pictures/me.jpg   # Local image
~/.config/omarchy/plugins/orbital.account/orbital-avatar --github            # Pull from GitHub profile
~/.config/omarchy/plugins/orbital.account/orbital-avatar --reset             # Reset to Omarchy icon
```

---

## Update & Maintenance

### Update to Latest Version
```bash
omarchy theme update
cd ~/.config/omarchy/themes/orbital && ./install.sh
```

### Verification
```bash
omarchy plugin list | grep orbital   # Check installed and enabled plugins
hyprctl configerrors                 # Verify Hyprland configuration integrity
```

### Default Bar Layout & Quick Access

Fresh Orbital installs configure `orbital.floating-bar` at the bottom edge with:

- **Left:** `orbital.dock`
- **Center:** `orbital.workspaces`
- **Right:** `orbital.tray`, `orbital.indicators`, `omarchy.network`, `omarchy.audio`, `orbital.power`, `orbital.keyboard`, `orbital.divider`, `orbital.clock`, `orbital.doctor`, `orbital.notifications`

`omarchy.bluetooth`, `io.github.twiking.omasettings`, `omaplug`, and `omarchy.elsewhen` are moved off the bar into the **`orbital.tray` Quick access** drawer (alongside `orbital.power` while on AC/charging and `orbital.doctor` while healthy). World-clock cities can be configured in `shell.json` under the `orbital.tray` entry's `quickAccessSettings`:

```json
{
  "id": "orbital.tray",
  "pinned": [],
  "hidden": [],
  "quickAccessSettings": {
    "omarchy.elsewhen": {
      "cities": []
    }
  }
}
```

#### Customising `quickAccess` (including third-party items)

When `quickAccess` is omitted (or invalid), `orbital.tray` shows the built-in 6-item list (`"omarchy.bluetooth"`, `"io.github.twiking.omasettings"`, `"omaplug"`, `"omarchy.elsewhen"`, `"orbital.power"`, `"orbital.doctor"`). When `quickAccess` is set to an array on the `orbital.tray` widget entry in `shell.json`, items render in the configured order. Each entry can be:

- a **string** matching a built-in id, or
- an **object** overriding a built-in item (`"enabled": false` to omit, or custom `label` / `description` / `glyph` / `showWhen`) or defining a custom / third-party plugin shortcut (`id`, `label`, `description`, `glyph`, `ipcTarget`, `ipcMethod`, `command`, `hostInTray`, `showWhen`, `enabled`).

| Field | Default | Meaning |
|---|---|---|
| `id` | required | Unique shortcut id (built-in id or third-party plugin id) |
| `label` | `id` (or built-in copy) | Name shown in the drawer legend and accessible name |
| `description` | `label` (or built-in copy) | Secondary action line in the drawer legend |
| `glyph` | `""` (&rarr; `\uf013`) | Nerd Font / icon glyph rendered in the Quick access cell |
| `ipcTarget` | `""` | IPC target invoked via `omarchy-shell <ipcTarget> <ipcMethod>` when not hosted |
| `ipcMethod` | `"toggle"` | IPC method passed to `omarchy-shell` (e.g. `"open"`, `"toggle"`) |
| `command` | `null` | Optional argv array (`["cmd", "--arg"]`) executed directly instead of IPC |
| `hostInTray` | `false` | Set `true` only for `bar-widget`-only plugins hosted invisibly inside `Tray.qml` |
| `showWhen` | `"always"` | Visibility rule: `"always"`, `"never"`, `"onAc"`, or `"healthy"` |
| `enabled` | `true` | Set `false` to skip the entry |

Example combining built-in ids with a third-party plugin shortcut (`orbital.gdrive`):

```json
{
  "id": "orbital.tray",
  "pinned": [],
  "hidden": [],
  "quickAccess": [
    "omarchy.bluetooth",
    "io.github.twiking.omasettings",
    "omaplug",
    "omarchy.elsewhen",
    "orbital.power",
    "orbital.doctor",
    {
      "id": "orbital.gdrive",
      "label": "Google Drive",
      "glyph": "",
      "ipcTarget": "orbital.gdrive",
      "ipcMethod": "open",
      "hostInTray": false,
      "showWhen": "always"
    }
  ],
  "quickAccessSettings": {
    "omarchy.elsewhen": {
      "cities": []
    }
  }
}
```

### Optional Third-Party Addon: `omarchy-spaces`

Orbital ships [`orbital.workspaces`](plugins/orbital.workspaces/) as the built-in default workspace widget. If you prefer [`tornikegomareli/omarchy-spaces`](https://github.com/tornikegomareli/omarchy-spaces) (`tornikegomareli.spaces`, MIT), Orbital supports switching to it cleanly while keeping it strictly external (**zero vendoring** and **never auto-installed**).

- **Install externally (unpinned upstream URL; verified against `v1.8.0`):**
  ```bash
  omarchy plugin add https://github.com/tornikegomareli/omarchy-spaces
  ```
- **Switch workspace provider:**
  - **Orbital Settings:** Open **Orbital Settings** (`omarchy-shell shell toggle orbital.settings`) &rarr; **Widgets** &rarr; **Workspaces widget**. When `tornikegomareli.spaces` is not installed, the option stays disabled and displays the copyable external install command above.
  - **Terminal Setup:** Run `orbital-setup` &rarr; **Widgets** &rarr; **Workspaces widget**.
  - **CLI / Installer:** Pass `--workspaces spaces` to `./install.sh` (e.g. `./install.sh --full --workspaces spaces` or `./install.sh --bar-widgets --workspaces spaces`), or switch later with `orbital-workspace-provider spaces` / `orbital-workspace-provider orbital` (updates `shell.json` atomically with a timestamped backup and suppresses `omarchy.workspaces` so no duplicate workspace widget appears).
- **Recommended theme alignment:** Set `"pillColors": "theme"` in the `tornikegomareli.spaces` widget settings (default is `"neutral"`) so workspace pills follow Orbital's `#39A9FF` accent.
- **Privacy note (`chromiumFavicons`):** `chromiumFavicons` is `false` by default in `omarchy-spaces`. Enabling it runs `scripts/chromium-favicon`, which reads local Chromium `History` and `Favicons` SQLite databases (copied read-only to a temporary directory, with no outbound network traffic) and caches icons in `~/.cache/spaces-favicons`. Leave `chromiumFavicons` disabled if you do not want workspace scripts inspecting local browsing history metadata.
- **Agent `hooks/` (manual-only):** `omarchy-spaces` ships optional coding-agent hooks (`hooks/`). Orbital never installs, enables, or manages those hooks; wire them manually upstream only if you choose to use them.
- **Fallback & uninstall:** If `tornikegomareli.spaces` is removed from disk, `./install.sh` warns and falls back to `orbital.workspaces`. `./install.sh --uninstall` removes `~/.local/bin/orbital-workspace-provider` and leaves `tornikegomareli.spaces` and `~/.cache/spaces-favicons` untouched.

### Upgrades & Rollback

- **Upgrades:** When a previous Orbital installation is detected, `./install.sh` defaults to keeping your current bar and widget layout untouched; switching to the new bar layout requires an explicit choice in the wizard (or `--full`).
- **Switch bar back without uninstalling:** `omarchy bar reset` (or `omarchy bar use <previous-bar-id>`).
- **Restore built-in tray/indicators/power:** `omarchy plugin disable orbital.tray orbital.indicators orbital.power` (each declares `clonedFrom` and restores the built-in id).
- **Full rollback:** `./install.sh --uninstall` disables and removes all Orbital plugins, removes Hyprland hooks, and restores `shell.json` from the pre-install backup (`~/.config/omarchy/shell.json.bak-orbital-*`).

### IPC Shortcuts

```bash
# Orbital Doctor (diagnostics panel and live resource usage view)
omarchy-shell orbital.doctor open
omarchy-shell orbital.doctor openUsage

# Orbital Tray (drawer card and Quick access state)
omarchy-shell omarchy.tray open
omarchy-shell omarchy.tray close
omarchy-shell omarchy.tray toggle
omarchy-shell omarchy.tray quickAccess
omarchy-shell omarchy.tray triggerQuickAccess orbital.gdrive

# Orbital Indicators (status card and refresh)
omarchy-shell orbital.indicators open
omarchy-shell orbital.indicators close
omarchy-shell orbital.indicators toggle
omarchy-shell orbital.indicators refresh
```

---

## Requirements

- **Omarchy** &ge; 4.0 (with Quickshell plugin system)
- **Hyprland** with Lua configuration support
- **Core tools:** `python3`, `jq`, `curl`
- Optional: `systemd-coredump` (for AI crash diagnostics), `wttr.in` network access (for weather)

---

## License

Distributed under the [MIT License](LICENSE). Third-party acknowledgments in [docs/NOTICE.md](docs/NOTICE.md) and asset credits in [CREDITS.md](CREDITS.md).
