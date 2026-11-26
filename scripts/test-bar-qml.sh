#!/usr/bin/env bash
# QML integration test of orbital.bar's shell access: load the real bar and its widgets in a
# headless quickshell, hand them the same scoped shell API the host gives an installed bar
# plugin (the real PluginShellApi, not the full host shell), exercise every action that
# reaches the shell, and check that (a) only members the scoped API has are called, so no
# click throws "is not a function", and (b) a shell that does offer registerBar, openMenu
# and openPanel is still driven through them.
#
# Runs under offscreen Qt with a throw-away HOME and no Wayland/Hyprland variables, so it
# never touches the session. Skips where quickshell or the Omarchy shell modules are absent.
#
# The only edit to the plugin is swapping the layer-shell PanelWindow of Bar.qml for a plain
# Item (there is no compositor here); every line removed is counted, so a changed window
# block fails the test instead of silently skipping it.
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
cp -r "$REPO/plugins/orbital.bar" "$ROOT/plugins/orbital.bar"
cp "$REPO/test/bar-harness/shell.qml" "$ROOT/shell.qml"

QML="$ROOT/plugins/orbital.bar/Bar.qml"
before=$(wc -l < "$QML")
sed -i -e 's/^PanelWindow {$/Item {/' \
  -e '/^    WlrLayershell\./d' \
  -e '/^    exclusionMode: /d' "$QML"
removed=$(( before - $(wc -l < "$QML") ))
if (( removed != 9 )) || grep -q 'PanelWindow {' "$QML"; then
  echo "FAIL - the PanelWindow block changed (removed $removed lines, expected 9); update this stub"
  exit 1
fi

# widgets/DockItem.qml builds its drag-to-reorder on a type Qt does not have (DragArea), so
# the bar cannot be created at all with it. That is a separate defect; until it is fixed the
# bar is loaded with a stub dock item so the rest of it (the shell access under test) can be.
DOCK_STUBBED=no
if grep -q '^    DragArea {$' "$ROOT/plugins/orbital.bar/widgets/DockItem.qml"; then
  cat > "$ROOT/plugins/orbital.bar/widgets/DockItem.qml" <<'QML'
import QtQuick
Item {
  required property var modelData
  property var bar: null
  property var dockModel: null
}
QML
  DOCK_STUBBED=yes
  echo "note - DockItem stubbed: it still uses the missing DragArea type"
fi

LOG="$T/run.log"
# Quickshell's own log goes to XDG_RUNTIME_DIR; keep it inside the temp dir.
run() { # <mode>
  env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE HOME="$T/home" XDG_RUNTIME_DIR="$T/run" \
    XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" \
    QT_QPA_PLATFORM=offscreen OMARCHY_PATH="${SHELL_DIR%/shell}" BAR_HARNESS_MODE="$1" \
    timeout 30 quickshell -p "$ROOT/shell.qml" > "$LOG" 2>&1 || true
}
field() { sed -n "s/^.*$1 //p" "$LOG" | head -1; }
expect() { # <label> <got> <want>
  [[ $2 == "$3" ]] || { echo "FAIL - $1"; echo "  got:  $2"; echo "  want: $3"; echo "--- log"; head -40 "$LOG"; exit 1; }
  echo "ok   - $1"
}
# A click that reaches a member the shell lacks surfaces as this TypeError in the log.
errors() { grep -cE 'TypeError: .*(registerBar|openMenu|openPanel|shell\.[A-Za-z]+) .*is not a function|Property .(registerBar|openMenu|openPanel). of object' "$LOG" || true; }

# 1. Installed plugin: the scoped API, every call accepted. Menus and panels go through
# summon/toggle with plugin ids; nothing throws; registerBar is feature-detected away.
run scoped
expect "scoped shell: the bar window loads" "$(field HARNESS_BARLOADED)" "true"
expect "scoped shell: no click reaches a member the shell lacks" "$(errors)" "0"
expect "scoped shell: menus and panels go through summon/toggle" "$(field HARNESS_CALLS)" \
  '[["summon","orbital.settings","{}"],["toggle","omarchy.audio",""],["toggle","omarchy.network",""],["toggle","omarchy.bluetooth",""],["summon","omarchy.menu","{\"menu\":\"system\"}"],["toggle","omarchy.clock",""],["summon","orbital.settings","{}"]]'

# 2. The host refuses a summon (disabled plugin): the menu falls back to the Omarchy setup
# menu; panels the bar cannot host are a quiet no-op, never an error.
run refused
expect "refused summon: no click throws" "$(errors)" "0"
expect "refused summon: settings fall back to the Omarchy setup menu" "$(field HARNESS_CALLS | node -e 'const c = JSON.parse(require("fs").readFileSync(0, "utf8")); console.log(JSON.stringify(c.filter(x => x[1] === "omarchy.menu" && x[2].includes("setup")).length > 0))')" "true"

# 3. A full shell keeps the legacy path: registerBar on load, openMenu/openPanel on click.
run full
expect "full shell: legacy members are used" "$(field HARNESS_CALLS)" \
  '[["registerBar","bar"],["openMenu","settings"],["openPanel","audio"],["openPanel","network"],["openPanel","bluetooth"],["openMenu","power"],["openPanel","calendar"],["openMenu","settings"]]'

echo "ok   - orbital.bar shell access test passed"
