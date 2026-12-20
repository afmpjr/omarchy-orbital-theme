# orbital.settings — setup center

Sidebar settings for the Orbital theme: accent (live swatches + custom hex),
bar, bar position, widgets, keyboard, wallpaper (theme + ~/Pictures thumbs),
avatar, transparency, gaps and extras, each with a live preview where it
matters (swatches, wallpaper thumbs, bar mock).

- **Kind:** `overlay` · **Entry point:** `Settings.qml` · **Version:** 1.0.0
- **Installed by:** `install.sh` (always). Opened after a successful install,
  from the account Appearance row (now a shortcut here), from the
  `Orbital Settings` apps-menu entry, or directly:
  `omarchy-shell shell toggle orbital.settings`

## Details

- Every choice is saved and applied immediately. Bar configuration is picked
  up by the running shell; Hyprland preferences reload the compositor config
  without restarting Quickshell.
- **Reload Hyprland** re-reads the compositor config without restarting
  Quickshell and leaves Settings open. It confirms nothing: every choice
  above already saved itself when selected.
- Keyboard shortcut styles are mutually exclusive: Default, Mac-style
  (Super/⌘ sends common Ctrl shortcuts to Linux apps; Alt remains Option), and
  Windows-style.
- The panel reads current Omarchy and Hyprland settings whenever it opens.
- **Widgets &rarr; Workspaces widget** lets you switch between the built-in
  `orbital.workspaces` (default) and the optional third-party
  [`tornikegomareli/omarchy-spaces`](https://github.com/tornikegomareli/omarchy-spaces)
  (`tornikegomareli.spaces`). Detection is passive (`omarchy plugin catalog` /
  `manifest.json`) and Orbital never auto-installs external plugins: when
  absent, the option stays disabled alongside a copyable
  `omarchy plugin add https://github.com/tornikegomareli/omarchy-spaces`
  command. Switching runs `orbital-workspace-provider --detached` to mutate
  `shell.json` atomically (preserving inline settings such as
  `pillColors: "theme"`). Note that `omarchy-spaces` is external unpinned code
  (verified at `v1.8.0`): `chromiumFavicons` defaults to `false` (enabling it
  reads local Chromium `History`/`Favicons` SQLite files with no network
  traffic), and its agent `hooks/` are manual-only and never managed by Orbital.
- Summon accepts `{"section": "<id>"}` to open on a specific tab.

## Attribution

Original work for this theme.

## License

MIT (see the repository `LICENSE`).
