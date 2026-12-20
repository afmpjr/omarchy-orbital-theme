#!/usr/bin/env bash
# Exercise immediate settings changes with isolated config and command stubs.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" PATH="$T/bin:$PATH" ORBITAL_INSTALL_NO_WAIT=1
PLUGINS="$HOME/.config/omarchy/plugins"
HYPR="$HOME/.config/hypr"
mkdir -p "$T/bin" "$HOME/.local/bin" "$PLUGINS/orbital.settings" "$PLUGINS/orbital.account" \
  "$PLUGINS/orbital.appearance" "$PLUGINS/orbital.workspaces" "$HOME/.local/state/omarchy" "$HYPR"
cp "$REPO/bin/orbital-workspace-provider" "$HOME/.local/bin/orbital-workspace-provider"
cp "$REPO/plugins/orbital.settings/orbital-settings-change" "$PLUGINS/orbital.settings/"
cp "$REPO/plugins/orbital.settings/orbital-settings-apply" "$PLUGINS/orbital.settings/"
cp "$REPO/plugins/orbital.settings/orbital-settings-state" "$PLUGINS/orbital.settings/"
cp "$REPO/plugins/orbital.settings/orbital-keys-"*.lua "$PLUGINS/orbital.settings/"
cp "$REPO/plugins/orbital.account/orbital-widgets-lock" "$PLUGINS/orbital.account/"
cp "$REPO/plugins/orbital.account/orbital-avatar" "$PLUGINS/orbital.account/"
chmod +x "$HOME/.local/bin/orbital-workspace-provider" "$PLUGINS/orbital.settings/"orbital-settings-* "$PLUGINS/orbital.account/"*
cat > "$PLUGINS/orbital.workspaces/manifest.json" <<'EOF'
{"schemaVersion":1,"id":"orbital.workspaces","name":"Orbital Workspaces"}
EOF
cat > "$PLUGINS/orbital.appearance/orbital-accent.py" <<'PY'
import sys
open(__import__("os").path.expanduser("~/accent.log"), "w").write(sys.argv[1])
PY
cat > "$T/bin/omarchy" <<'STUB'
#!/usr/bin/env bash
printf 'omarchy %s\n' "$*" >> "$HOME/commands.log"
SJ="$HOME/.config/omarchy/shell.json"
case "${1:-} ${2:-}" in
  "plugin catalog")
    shopt -s nullglob
    manifests=("$HOME/.config/omarchy/plugins"/*/manifest.json)
    if (( ${#manifests[@]} == 0 )); then
      echo "[]"
    else
      jq -s '[ .[] | {id: .id, name: (.name // .id)} ]' "${manifests[@]}"
    fi
    ;;
  "plugin list")
    {
      jq -r '
        (.disabledPlugins // []) as $dis |
        [.bar.layout[]?[]?.id] | map(select(. as $id | ($dis | index($id)) == null)) | .[]
      ' "$SJ" 2>/dev/null || true
    } | sort -u | grep . | awk '{printf "%-32s enabled   stub\n", $1}' || true
    ;;
esac
STUB
cat > "$T/bin/hyprctl" <<'STUB'
#!/usr/bin/env bash
printf 'hyprctl %s\n' "$*" >> "$HOME/commands.log"
STUB
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/quickshell"
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/systemctl"
chmod +x "$T/bin/omarchy" "$T/bin/hyprctl" "$T/bin/quickshell" "$T/bin/systemctl"
change() { "$PLUGINS/orbital.settings/orbital-settings-change" "$@" >/dev/null; }
ok() { echo "ok   - $1"; }

printf 'require("default.hypr.omarchy")\n' > "$HYPR/hyprland.lua"
change accent purple
[[ $(cat "$HOME/accent.log") == purple ]]
change bar orbital.floating-bar
change bar-position top
change transparency true
change divider true
change widget-lock false
[[ $(cat "$HOME/.local/state/omarchy/orbital-widgets-lock") == 0 ]]
change keyboard us,br
grep -q 'kb_layout = "us,br"' "$HYPR/orbital-keyboard.lua"
change gaps 4,4
grep -q 'gaps_in = 4, gaps_out = 4' "$HYPR/orbital-gaps.lua"
grep -q 'hypr.orbital-keyboard' "$HYPR/hyprland.lua"
grep -q 'hypr.orbital-gaps' "$HYPR/hyprland.lua"
ok "accent, bar, widgets, keyboard and gaps apply immediately"

touch "$T/wallpaper.png"
if command -v magick >/dev/null; then
  magick -size 1x1 xc:white "$T/avatar.png"
else
  printf 'avatar test file\n' > "$T/avatar.png"
fi
change wallpaper "$T/wallpaper.png"
change avatar "file:$T/avatar.png"
[[ -f "$HOME/.config/omarchy/avatar.png" ]]
change avatar clear
[[ ! -f "$HOME/.config/omarchy/avatar.png" ]]
ok "wallpaper and avatar apply without shell restart"

change shortcuts mac
grep -q 'hypr.orbital-keys-mac' "$HYPR/hyprland.lua"
grep -q 'send_shortcut' "$HYPR/orbital-keys-mac.lua"
grep -q 'CTRL + SHIFT' "$HYPR/orbital-keys-mac.lua"
change shortcuts windows
grep -q 'hypr.orbital-keys-windows' "$HYPR/hyprland.lua"
[[ ! -e "$HYPR/orbital-keys-mac.lua" ]]
change shortcuts default
! grep -q 'orbital-keys-' "$HYPR/hyprland.lua"
[[ ! -e "$HYPR/orbital-keys-windows.lua" ]]
ok "shortcut profiles replace one another and default restores stock bindings"

printf '{"version":1,"bar":{"id":"orbital.floating-bar","position":"top","transparent":true,"layout":{"right":[]}}}\n' > "$HOME/.config/omarchy/shell.json"
change shortcuts mac
state=$("$PLUGINS/orbital.settings/orbital-settings-state")
[[ $(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["shortcutStyle"])' "$state") == mac ]]
ok "current shortcut profile loads into the settings state"

printf '{"pinned":[]}\n' > "$HOME/.local/state/omarchy/orbital-dock.json"
state=$("$PLUGINS/orbital.settings/orbital-settings-state")
[[ $(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["pinsBackup"])' "$state") == False ]]
printf '{"pinned":[{"key":"test","entry":"test.desktop"}]}\n' > "$HOME/.local/state/omarchy/orbital-dock.json"
change reset-pins true
[[ ! -e "$HOME/.local/state/omarchy/orbital-dock.json" ]]
[[ $(cat "$HOME/.local/state/omarchy/orbital-dock.json.bak") == '{"pinned":[{"key":"test","entry":"test.desktop"}]}' ]]
state=$("$PLUGINS/orbital.settings/orbital-settings-state")
[[ $(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["pinsBackup"])' "$state") == True ]]
change restore-pins true
[[ $(cat "$HOME/.local/state/omarchy/orbital-dock.json") == '{"pinned":[{"key":"test","entry":"test.desktop"}]}' ]]
ok "reset-pins backs the pins up first and restore-pins brings them back"
rm -f "$HOME/.local/state/omarchy/orbital-dock.json" "$HOME/.local/state/omarchy/orbital-dock.json.bak"
! "$PLUGINS/orbital.settings/orbital-settings-change" restore-pins true >/dev/null 2>&1
[[ ! -e "$HOME/.local/state/omarchy/orbital-dock.json" ]]
ok "restore-pins without a backup fails instead of writing an empty dock"
apply_output=$("$PLUGINS/orbital.settings/orbital-settings-apply")
[[ $apply_output == "Hyprland reloaded. Setup remains open." ]]
! grep -q 'restart shell' "$HOME/commands.log"
ok "Reload Hyprland reloads the compositor without restarting the shell"

grep -q 'Array.isArray(data.pinned)' "$REPO/plugins/orbital.dock/Dock.qml"
grep -q 'root.pinned = out' "$REPO/plugins/orbital.dock/Dock.qml"
ok "dock state preserves an intentionally empty pin list"

# Workspace provider state, allowlist, passive detection, and detached switch
cat > "$HOME/.config/omarchy/shell.json" <<'EOF'
{"version":1,"bar":{"id":"orbital.floating-bar","position":"top","centerAnchor":"orbital.workspaces","transparent":true,"layout":{"center":[{"id":"orbital.workspaces"}],"right":[]}}}
EOF
state=$("$PLUGINS/orbital.settings/orbital-settings-state")
[[ $(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d["workspaceProvider"], d["spacesInstalled"])' "$state") == "orbital.workspaces False" ]]

for bad_wp in orbital spaces omarchy.workspaces "bad;id" ""; do
  ! "$PLUGINS/orbital.settings/orbital-settings-change" workspace-provider "$bad_wp" >/dev/null 2>&1
done
! "$PLUGINS/orbital.settings/orbital-settings-change" workspace-provider tornikegomareli.spaces >/dev/null 2>&1
! grep -q 'plugin add' "$HOME/commands.log"
[[ $(jq -r '.bar.layout.center[0].id' "$HOME/.config/omarchy/shell.json") == orbital.workspaces ]]
ok "workspace-provider enforces strict allowlist and rejects missing spaces without auto-install"

mkdir -p "$PLUGINS/tornikegomareli.spaces"
cat > "$PLUGINS/tornikegomareli.spaces/manifest.json" <<'EOF'
{"schemaVersion":1,"id":"tornikegomareli.spaces","name":"Spaces"}
EOF
state=$("$PLUGINS/orbital.settings/orbital-settings-state")
[[ $(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d["workspaceProvider"], d["spacesInstalled"])' "$state") == "orbital.workspaces True" ]]

change workspace-provider tornikegomareli.spaces
for _ in $(seq 1 40); do
  [[ $("$HOME/.local/bin/orbital-workspace-provider" --status) == "tornikegomareli.spaces" ]] && break
  sleep 0.1
done
state=$("$PLUGINS/orbital.settings/orbital-settings-state")
[[ $(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d["workspaceProvider"], d["spacesInstalled"])' "$state") == "tornikegomareli.spaces True" ]]
change workspace-provider orbital.workspaces
for _ in $(seq 1 40); do
  [[ $("$HOME/.local/bin/orbital-workspace-provider" --status) == "orbital.workspaces" ]] && break
  sleep 0.1
done
[[ $("$HOME/.local/bin/orbital-workspace-provider" --status) == "orbital.workspaces" ]]
ok "workspace-provider switches atomically via detached helper and updates settings state"

grep -q 'omarchy plugin add https://github.com/tornikegomareli/omarchy-spaces' "$REPO/plugins/orbital.settings/Settings.qml"
grep -q 'enabled: root.pSpacesInstalled' "$REPO/plugins/orbital.settings/Settings.qml"
grep -q 'setPreference("workspace-provider"' "$REPO/plugins/orbital.settings/Settings.qml"
ok "Settings.qml exposes workspace-provider selector and unavailable external install hint"
