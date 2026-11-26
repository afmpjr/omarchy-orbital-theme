# orbital.bar — self-contained Orbital bar

A floating glass bar with the dock, workspace pills and system controls built in: one plugin instead of a bar plus four
widgets. It is the earlier Orbital bar design, kept as an **alternative** to
[`orbital.floating-bar`](../orbital.floating-bar/README.md).

- **Kind:** `bar` · **Entry point:** `Bar.qml` · **Version:** 1.0.0
- **Installed by:** `install.sh` (copied with the other plugins; only the bar named in `shell.json` is loaded)

## Pick one bar

Both plugins declare `kind: bar`, and the shell loads **only** the one referenced by `.bar.id` in
`~/.config/omarchy/shell.json`; the other shows up as an option in the bar menu. `install.sh --full` writes
`orbital.floating-bar`. To use this one instead:

```bash
omarchy plugin enable orbital.bar     # sets .bar.id
omarchy restart shell
```

Running both at once is not possible by design — there is one bar.

## Options

Read from `.bar` in `shell.json`:

| Key | Default | Meaning |
|-----|---------|---------|
| `position` | `bottom` | `bottom`, `top`, `left`, `right` |
| `floatGap` | `12` | Gap between the bar and the screen edge, px |
| `cornerRadius` | `16` | Corner radius, px |

Unlike the fork, this bar has no `floatGapScale` option (that is the `orbital.floating-bar` addition).

## Shell access (installed as a plugin)

An installed bar plugin does not get the host shell, only the scoped `PluginShellApi` (`pluginId`, `appLibrary`, `bar`,
`barConfig`, `idleConfig`, `summon`, `hide`, `toggle`, `isPluginOpen`, `updateEntryInline`, `mutateShellConfig`). The bar
reaches the shell through [`ShellActions.js`](ShellActions.js), which only calls members that API has and feature-detects the
legacy ones (`registerBar`, `openMenu`, `openPanel`) for a full shell:

| What the bar wants | Scoped API call | Behaviour |
|--------------------|-----------------|-----------|
| Register itself | none: the host sets `shell.bar` to the loaded bar | nothing to do |
| Settings menu (avatar) | `summon("orbital.settings")`, else `summon("omarchy.menu", {"menu":"setup"})` | works |
| Power menu | `summon("omarchy.menu", {"menu":"system"})` | works |
| Audio, network, Bluetooth, calendar panels | `toggle("omarchy.audio" / "omarchy.network" / "omarchy.bluetooth" / "omarchy.clock")` | these are bar-widget panels, which the host opens through the bar's `summonBarWidget`; this bar hosts no widgets, so the host refuses and the click does nothing (no error) |

Covered by `scripts/test-bar-qml.sh` (real `quickshell`, real `PluginShellApi`).

## Known gaps

This bar is the earlier Orbital design and is not the one installed by default. Besides the shell access above, it still has
defects unrelated to the shell API that `scripts/test-bar-qml.sh` works around or logs: `widgets/DockItem.qml` uses a `DragArea`
type Qt does not have (the bar cannot load with it), `DockModel.js` and the avatar lookup use globals that do not exist
(`Quickshell` in a library, `File`), `Quickshell.run` does not exist, the colour tokens `Color.text`, `Color.surface`,
`Color.surfaceLight` and `Color.border` are not in the current host `Color` singleton, and the centre section references a
`workspacePillsComponent` that is never defined. Use `orbital.floating-bar` until those are addressed.

## License

MIT (see the repository `LICENSE`). Original Orbital code.
