#!/usr/bin/env bash
# QML integration test of the lock screen service: load the real Service.qml in a
# headless quickshell, hand it the same scoped shell API the host gives an installed
# plugin, and check that the settings stored in shell.json reach the service and that
# changing one setting writes the entry back without dropping the others.
#
# Runs under offscreen Qt with a throw-away HOME and no Wayland/Hyprland variables, so
# it never touches the session and cannot lock it. Skips where quickshell or the
# Omarchy shell modules are absent.
#
# The only edit to the plugin is swapping the layer-shell PanelWindow of the explorer
# preview for a plain Item (there is no compositor here); every line removed is
# counted, so a changed window block fails the test instead of silently skipping it.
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
cp -r "$REPO/plugins/orbital.lockscreen" "$ROOT/plugins/orbital.lockscreen"
cp "$REPO/test/lockscreen-harness/shell.qml" "$ROOT/shell.qml"

QML="$ROOT/plugins/orbital.lockscreen/Service.qml"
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

CONFIG="$T/home/.config/omarchy/shell.json"

# Quickshell's own log goes to XDG_RUNTIME_DIR; keep it inside the temp dir.
run() { # <mode> <HARNESS_STATE|HARNESS_WRITE>
  env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE HOME="$T/home" XDG_RUNTIME_DIR="$T/run" \
    XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" \
    QT_QPA_PLATFORM=offscreen OMARCHY_PATH="${SHELL_DIR%/shell}" LS_HARNESS_MODE="$1" \
    timeout 30 quickshell -p "$ROOT/shell.qml" 2>&1 | sed -n "s/^.*$2 //p"
}
expect() { # <label> <got> <want>
  [[ $2 == "$3" ]] || { echo "FAIL - $1"; echo "  got:  $2"; echo "  want: $3"; exit 1; }
  echo "ok   - $1"
}

FULL_ENTRY='{"id":"orbital.lockscreen","design":"classic-test","inputMonitor":"DP-1","unlock":"zoom","unlockMs":800,"avatar":"/pictures/me.png","video":"/videos/loop.mp4","sting":"/sounds/sting.wav","stingVolume":40,"clipSpeed":2,"clipWallpaper":true,"boot":"follow","bootResync":false,"bootClipSeconds":7,"bootRotation":["one","two"]}'
DEFAULTS_STATE=$(node -e 'console.log(JSON.stringify({
  design: process.argv[1], inputMonitor: "all", unlock: "none", unlockMs: 400, avatar: "", video: "", sting: "",
  stingVolume: 0, clipSpeed: 1, clipWallpaper: false, boot: "stock", bootResync: true, bootClipSeconds: 0, bootRotation: []
}))' "$(sed -n 's/^.*DEFAULT_ID *= *"\([^"]*\)".*$/\1/p' "$REPO/plugins/orbital.lockscreen/Designs.js" | head -1)")
FULL_STATE='{"design":"classic-test","inputMonitor":"DP-1","unlock":"zoom","unlockMs":800,"avatar":"/pictures/me.png","video":"/videos/loop.mp4","sting":"/sounds/sting.wav","stingVolume":40,"clipSpeed":2,"clipWallpaper":true,"boot":"follow","bootResync":false,"bootClipSeconds":7,"bootRotation":["one","two"]}'

# 1. The scoped shell has no shellConfig: every setting must come from shell.json itself.
echo "{\"version\":1,\"plugins\":[{\"id\":\"orbital.tray\"},$FULL_ENTRY]}" > "$CONFIG"
expect "installed plugin: settings read from shell.json" "$(run scoped HARNESS_STATE)" "$FULL_STATE"

# 2. Changing one setting writes the whole entry back, not just the changed key.
want=$(node -e 'const e = JSON.parse(process.argv[1]); e.clipSpeed = 3; console.log(JSON.stringify(e))' "$FULL_ENTRY")
expect "installed plugin: a change keeps the other settings of the entry" "$(run scoped HARNESS_WRITE)" "$want"

# 3. No entry for the plugin, then a missing and an unreadable file: defaults, no crash.
echo '{"version":1,"plugins":[{"id":"orbital.tray"}]}' > "$CONFIG"
expect "no lockscreen entry: defaults" "$(run scoped HARNESS_STATE)" "$DEFAULTS_STATE"
rm "$CONFIG"
expect "missing shell.json: defaults" "$(run scoped HARNESS_STATE)" "$DEFAULTS_STATE"
echo '{ not json' > "$CONFIG"
expect "unreadable shell.json: defaults" "$(run scoped HARNESS_STATE)" "$DEFAULTS_STATE"

# 4. A shell that does offer shellConfig wins over the file, for reads and for writes.
echo "{\"version\":1,\"plugins\":[$FULL_ENTRY]}" > "$CONFIG"
want=$(node -e 'console.log(JSON.stringify(Object.assign(JSON.parse(process.argv[1]), { design: "from-host", avatar: "/host/avatar.png" })))' "$DEFAULTS_STATE")
expect "shell offering shellConfig: used instead of the file" "$(run hostconfig HARNESS_STATE)" "$want"
expect "shell offering shellConfig: a change builds on its entry" "$(run hostconfig HARNESS_WRITE)" '{"id":"orbital.lockscreen","design":"from-host","avatar":"/host/avatar.png","clipSpeed":3}'
