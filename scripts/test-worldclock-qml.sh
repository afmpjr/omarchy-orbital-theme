#!/usr/bin/env bash
# QML integration test of the world clock overlay: load the real WorldClock.qml in a
# headless quickshell, hand it the same scoped shell API the host gives an installed
# plugin, and check that the cities in shell.json reach the panel.
#
# The only edit to the plugin is swapping its layer-shell PanelWindow for a plain Item
# (there is no compositor here); every line removed is counted, so a changed window
# block fails the test instead of silently skipping it. Skips where quickshell or the
# Omarchy shell modules are absent. Runs under offscreen Qt, never touching the session.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
SHELL_DIR="${OMARCHY_PATH:-/usr/share/omarchy}/shell"
if ! command -v quickshell >/dev/null 2>&1 || [[ ! -d $SHELL_DIR/Commons ]]; then
  echo "skip  - quickshell or the Omarchy shell modules not found"
  exit 0
fi

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
ROOT="$T/shell"
mkdir -p "$ROOT/plugins" "$T/home/.config/omarchy" "$T/run"
chmod 700 "$T/run"
for d in Commons Ui services; do ln -s "$SHELL_DIR/$d" "$ROOT/$d"; done
cp -r "$REPO/plugins/orbital.ui" "$ROOT/plugins/orbital.ui"
cp -r "$REPO/plugins/orbital.worldclock" "$ROOT/plugins/orbital.worldclock"
cp "$REPO/test/worldclock-harness/shell.qml" "$ROOT/shell.qml"

QML="$ROOT/plugins/orbital.worldclock/WorldClock.qml"
before=$(wc -l < "$QML")
sed -i -e 's/^  PanelWindow {$/  Item {/' \
  -e '/^    anchors { top: true; bottom: true; left: true; right: true }$/d' \
  -e '/^    color: "transparent"$/d' \
  -e '/^    WlrLayershell\./d' \
  -e '/^    exclusionMode: /d' "$QML"
removed=$(( before - $(wc -l < "$QML") ))
if (( removed != 6 )) || grep -q 'PanelWindow {' "$QML"; then
  echo "FAIL - the PanelWindow block changed (removed $removed lines, expected 6); update this stub"
  exit 1
fi

# Quickshell's own log goes to XDG_RUNTIME_DIR; keep it inside the temp dir.
run() {
  env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE HOME="$T/home" XDG_RUNTIME_DIR="$T/run" \
    QT_QPA_PLATFORM=offscreen OMARCHY_PATH="${SHELL_DIR%/shell}" WC_HARNESS_MODE="$1" \
    timeout 30 quickshell -p "$ROOT/shell.qml" 2>&1 | sed -n 's/^.*HARNESS_CITIES //p'
}
LOCAL_ZONE="$(timedatectl show --property=Timezone --value 2>/dev/null || true)"
# JSON array of the rows' names, minus the first (local) row and minus a row equal to the local zone.
names_after_local() {
  node -e '
    const rows = JSON.parse(process.argv[1]); const local = process.argv[2];
    if (!rows[0] || rows[0].local !== true) { console.error("first row is not the local row"); process.exit(1) }
    console.log(JSON.stringify(rows.slice(1).map((c) => c.name + "@" + c.tz)))' "$1" "$LOCAL_ZONE"
}
expect() { # <label> <got> <want>
  [[ $2 == "$3" ]] || { echo "FAIL - $1"; echo "  got:  $2"; echo "  want: $3"; exit 1; }
  echo "ok   - $1"
}

# 1. The scoped shell has no shellConfig: the cities must come from shell.json itself.
cat > "$T/home/.config/omarchy/shell.json" <<'JSON'
{"version":1,"plugins":[{"id":"orbital.tray"},{"id":"orbital.worldclock","cities":[
  {"tz":"Europe/London","name":"London"},{"tz":"America/Sao_Paulo","name":"São Paulo"},
  {"tz":"America/Cuiaba","name":"Cuiabá"},"Asia/Tokyo","Asia/Tokyo",{"tz":"bad zone; id"}]}]}
JSON
want='["London@Europe/London","São Paulo@America/Sao_Paulo","Cuiabá@America/Cuiaba","Tokyo@Asia/Tokyo"]'
# A configured zone equal to the local one is the local row, not listed twice.
want=$(node -e 'console.log(JSON.stringify(JSON.parse(process.argv[1]).filter((c) => !c.endsWith("@" + process.argv[2]))))' "$want" "$LOCAL_ZONE")
expect "installed plugin: cities from shell.json after the local row" "$(names_after_local "$(run scoped)")" "$want"

# 2. No entry for the plugin: only the local row.
echo '{"version":1,"plugins":[{"id":"orbital.tray"}]}' > "$T/home/.config/omarchy/shell.json"
expect "no worldclock entry: local row only" "$(names_after_local "$(run scoped)")" '[]'

# 3. Missing and unreadable shell.json: local row only, no crash.
rm "$T/home/.config/omarchy/shell.json"
expect "missing shell.json: local row only" "$(names_after_local "$(run scoped)")" '[]'
echo '{ not json' > "$T/home/.config/omarchy/shell.json"
expect "unreadable shell.json: local row only" "$(names_after_local "$(run scoped)")" '[]'

# 4. A shell that does offer shellConfig wins over the file.
echo '{"version":1,"plugins":[{"id":"orbital.worldclock","cities":["Europe/London"]}]}' > "$T/home/.config/omarchy/shell.json"
want='["Tokyo@Asia/Tokyo"]'
[[ $LOCAL_ZONE == Asia/Tokyo ]] && want='[]'
expect "shell offering shellConfig: used instead of the file" "$(names_after_local "$(run hostconfig)")" "$want"
