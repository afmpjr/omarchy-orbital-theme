# orbital.worldclock — world clock, alarms, timer

One overlay with three tabs: **Clock** (other time zones), **Alarms** and **Timer**.

- **Kind:** `overlay` · **Entry point:** `WorldClock.qml` · **Version:** 1.0.0
- **Installed by:** `install.sh` (always, as an overlay)

## Cities

The first row is always your system time zone (the local reference). The theme ships no other city: none are listed until you
add them.

Added by time-zone name, so there is no city database to update and no network call. Add cities in the panel (for this
session), or list them permanently on the plugin's entry in `~/.config/omarchy/shell.json`, either as plain zone names or
with a display name:

```json
{ "id": "orbital.worldclock", "cities": ["Asia/Tokyo", { "tz": "America/New_York", "name": "New York" }] }
```

Names that are not valid IANA zone names are ignored.

Edits to `shell.json` are picked up while the panel is open, unless you have already added or removed a city in the panel this session (that list then stays as you left it until the panel is reopened).

### How the list is read

An installed overlay plugin gets a scoped shell object (`PluginShellApi`) that deliberately has no `shellConfig`, so the panel
cannot ask the host for its own config. It reads `~/.config/omarchy/shell.json` itself, at the same path the host loads and
writes, and watches it for changes. If a shell ever does offer `shellConfig`, that is used instead of the file. Reading the
file needs no permission beyond what the plugin already has (it is the user's own config).

## Tabs

Switch with the tab bar, or cycle from the keyboard with the tab-order helper. Alarms and the timer are independent tabs, so
a running timer is not lost when you look at the clock.

## License

MIT (see the repository `LICENSE`).
