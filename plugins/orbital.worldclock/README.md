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

## Tabs

Switch with the tab bar, or cycle from the keyboard with the tab-order helper. Alarms and the timer are independent tabs, so
a running timer is not lost when you look at the clock.

## License

MIT (see the repository `LICENSE`).
