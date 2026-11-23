# orbital.workspaces — workspace indicators

Numbered workspace previews for the bar. Occupied workspaces show proportionally positioned window miniatures with application icons; the focused workspace is highlighted.

- **Kind:** `bar-widget` · **Entry point:** `Workspaces.qml` · **Version:** 1.1.0
- **Installed by:** `install.sh --bar-widgets` (center section) or `install.sh --full`

## Details

- Everything a chip shows (windows, occupancy, focus) is derived from **one consistent snapshot** of Hyprland's own
  IPC: a single `hyprctl --batch "j/monitors ; j/workspaces ; j/clients"`. The Quickshell `Hyprland.*` models are
  event-driven caches that can keep a destroyed workspace or a closed window after one lost event, so they are never
  used for drawing. The pure reconciliation lives in `WorkspacesModel.js` (tested in `test/`).
- The focused chip is the active workspace of the focused monitor, so exactly one chip is ever focused; special
  workspaces (scratchpad) are ignored; a workspace Hyprland no longer lists shows no icon and no outline.
- Resynchronisation: relevant `Hyprland.rawEvent`s (`openwindow`, `closewindow`, `movewindow*`, `workspace*`,
  `createworkspace*`, `destroyworkspace*`, `moveworkspace*`, `focusedmon*`, ...) trigger a debounced (100 ms) refresh
  of the shared Hyprland models and a new snapshot; a 500 ms poll catches resizes (no event exists for them); a 5 s
  reserve timer compares the cached models with the snapshot, logs any drift and refreshes them. A hung `hyprctl` is
  terminated by a 2 s watchdog.
- Application icons identify each window, and hovering a workspace shows the application names.
- Gaps adapt when the bar is vertical (`trailingGap` collapses), so the chips do not double the spacing on a side edge.
- Drag a chip onto another chip to **swap the two workspaces' windows**: the dragged chip lifts off as a
  ghost of its own pixels and the drop target gets the accent border; releasing anywhere else cancels.
  Clicks still switch workspaces exactly as before. The move sequence runs through the companion script
  `orbital-workspace-swap <ws-a> <ws-b>` (via a scratch workspace, so neither side ever merges into the
  other), which is also how the drop path is tested headlessly: `orbital-workspace-swap 2 4`.

## Development

- `npm test` (or `node --test test/`) runs the pure-logic tests, including the open/focus/close/refocus regression.
- `scripts/qml-smoke.sh <workdir>` runs the real `Workspaces.qml` in an isolated, offscreen Quickshell instance
  (read-only against Hyprland, no window) and prints the reconciled chips and CPU cost;
  `scripts/cpu-compare.sh <workdir> <old-source-dir>` alternates it with an older version.
- Install: copy `Workspaces.qml`, `WorkspacesModel.js`, `manifest.json`, `README.md` and `orbital-workspace-swap`
  into `~/.config/omarchy/plugins/orbital.workspaces/`, then `omarchy restart shell`. `WorkspacesModel.js` is a new
  file and must be copied too.

## Attribution

A modified clone of Omarchy's built-in `omarchy.workspaces` (MIT). See `docs/NOTICE.md`.

## License

MIT (see the repository `LICENSE`).
