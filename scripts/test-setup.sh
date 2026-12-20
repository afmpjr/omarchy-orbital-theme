#!/usr/bin/env bash
# Headless interaction tests for bin/orbital-setup: piped keystrokes drive the
# real menus in a sandbox HOME and assert the side effects. Every case runs
# under `timeout` so a stuck read fails loudly instead of hanging the suite.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; export HOME="$T/home" ORBITAL_SETUP_FORCE_TTY=1
mkdir -p "$HOME/.config/omarchy/plugins/orbital.account" "$HOME/.config/hypr"
cp "$REPO/plugins/orbital.account/orbital-widgets-lock" "$HOME/.config/omarchy/plugins/orbital.account/"
cp "$REPO/plugins/orbital.account/orbital-avatar" "$HOME/.config/omarchy/plugins/orbital.account/" 2>/dev/null || true
SETUP="$REPO/bin/orbital-setup"
pass=0; fail=0
ok() { pass=$((pass+1)); echo "ok   - $1"; }
bad() { fail=$((fail+1)); echo "FAIL - $1"; }

# 1. quit immediately, nothing touched
printf 'q' | timeout 10 bash "$SETUP" >/dev/null 2>&1 || bad "quit hangs or errors"
[[ ! -f $HOME/.config/hypr/orbital-keyboard.lua ]] || bad "quit wrote files"
(( fail == 0 )) && ok "quit is clean"

# 2. keyboard: us,br layout file with Alt+Shift binds
printf 'jjjj\nj\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "keyboard flow errors"
grep -q 'kb_layout = "us,br"' "$HOME/.config/hypr/orbital-keyboard.lua" 2>/dev/null || bad "keyboard layout not written"
grep -q 'ALT + SHIFT' "$HOME/.config/hypr/orbital-keyboard.lua" 2>/dev/null || bad "Alt+Shift binds missing"
(( fail == 0 )) && ok "keyboard writes us,br + Alt+Shift"

# 3. widgets lock toggle writes state
printf 'jjj\n\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "widgets flow errors"
[[ $(cat "$HOME/.local/state/omarchy/orbital-widgets-lock" 2>/dev/null) == 0 ]] || bad "lock toggle did not unlock"
(( fail == 0 )) && ok "widgets lock toggles"

# 4. gaps preset writes lua
printf 'jjjjjjjj\n\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "gaps flow errors"
grep -q 'gaps_in = 8, gaps_out = 12' "$HOME/.config/hypr/orbital-gaps.lua" 2>/dev/null || bad "gaps preset not written"
(( fail == 0 )) && ok "gaps preset writes lua"

# 5. bar section navigates without omarchy present (no crash, no hang)
printf 'j\n\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "bar flow errors"
(( fail == 0 )) && ok "bar section is hang-free without omarchy"

# 6. Esc backs out of a section to main, then quits
printf 'jjjjjj\n\x1bq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "esc-back errors"
(( fail == 0 )) && ok "esc returns to main"

# 7. bar position: each pick passes exactly one position value (regression:
# a && || chain used to accumulate echoes into multi-line arguments)
mkdir -p "$T/bin"
cat > "$T/bin/omarchy" <<'STUB'
#!/usr/bin/env bash
echo "omarchy $*" >> "$HOME/omarchy-calls.log"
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
exit 0
STUB
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/quickshell"
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/systemctl"
chmod +x "$T/bin/omarchy" "$T/bin/quickshell" "$T/bin/systemctl"
export PATH="$T/bin:$PATH" ORBITAL_INSTALL_NO_WAIT=1
i=0
for pos in bottom top left right; do
  : > "$HOME/omarchy-calls.log"
  downs=""; j=0; while (( j < i )); do downs+="j"; j=$((j+1)); done
  printf "jj\n%s\nq" "$downs" | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "position $pos errors"
  [[ $(wc -l < "$HOME/omarchy-calls.log") -eq 2 ]] || bad "position $pos leaked extra lines"
  grep -qx "omarchy bar position $pos" "$HOME/omarchy-calls.log" || bad "position $pos not passed exactly"
  i=$((i+1))
done
(( fail == 0 )) && ok "bar position passes exact value for all 4"

# 8. workspace provider: unavailable tornikegomareli.spaces shows manual install hint and never auto-installs
mkdir -p "$HOME/.config/omarchy/plugins/orbital.workspaces"
cat > "$HOME/.config/omarchy/plugins/orbital.workspaces/manifest.json" <<'EOF'
{"schemaVersion":1,"id":"orbital.workspaces","name":"Orbital Workspaces"}
EOF
cat > "$HOME/.config/omarchy/shell.json" <<'EOF'
{"bar":{"id":"orbital.floating-bar","centerAnchor":"orbital.workspaces","layout":{"center":[{"id":"orbital.workspaces"}]}}}
EOF
: > "$HOME/omarchy-calls.log"
out="$(printf 'jjj\njj\nj\n\nq' | timeout 15 bash "$SETUP" 2>&1 || true)"
grep -q "omarchy plugin add https://github.com/tornikegomareli/omarchy-spaces" <<<"$out" || bad "missing spaces manual install hint in orbital-setup"
! grep -q "plugin add" "$HOME/omarchy-calls.log" || bad "orbital-setup invoked omarchy plugin add"
[[ $("$REPO/bin/orbital-workspace-provider" --status) == "orbital.workspaces" ]] || bad "missing spaces modified shell.json"
(( fail == 0 )) && ok "widgets workspace-provider shows manual install hint when spaces is absent"

# 9. workspace provider: switches to tornikegomareli.spaces and back to orbital.workspaces when installed
mkdir -p "$HOME/.config/omarchy/plugins/tornikegomareli.spaces"
cat > "$HOME/.config/omarchy/plugins/tornikegomareli.spaces/manifest.json" <<'EOF'
{"schemaVersion":1,"id":"tornikegomareli.spaces","name":"Spaces"}
EOF
printf 'jjj\njj\nj\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "setup switch to spaces failed"
[[ $("$REPO/bin/orbital-workspace-provider" --status) == "tornikegomareli.spaces" ]] || bad "setup did not switch to tornikegomareli.spaces"
printf 'jjj\njj\n\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "setup switch back to orbital failed"
[[ $("$REPO/bin/orbital-workspace-provider" --status) == "orbital.workspaces" ]] || bad "setup did not switch back to orbital.workspaces"
(( fail == 0 )) && ok "widgets workspace-provider switches cleanly between orbital.workspaces and tornikegomareli.spaces"

# 10. extras -> workspace overview (Hyprtasking): missing .so shows manual build hint and never enables
out="$(printf 'jjjjjjjjj\njj\n\n\nq' | timeout 15 bash "$SETUP" 2>&1 || true)"
grep -q "https://github.com/afmpjr/orbital-hyprtasking" <<<"$out" || bad "missing overview manual build hint in orbital-setup"
[[ ! -e $HOME/.local/state/omarchy/orbital-hyprtasking.json ]] || bad "missing .so wrote orbital-hyprtasking.json"
(( fail == 0 )) && ok "extras overview shows manual build hint when libhyprtasking.so is absent"

# 11. extras -> workspace overview (Hyprtasking): enable, layout, hotkey, disable
mkdir -p "$HOME/.local/share/orbital-hyprtasking"
printf 'stub so\n' > "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
printf 'jjjjjjjjj\njj\n\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "setup enable overview failed"
[[ $(jq -r '.enabled' "$HOME/.local/state/omarchy/orbital-hyprtasking.json") == true ]] || bad "setup did not enable overview"
grep -q 'require("hypr.orbital-hyprtasking")' "$HOME/.config/hypr/hyprland.lua" || bad "setup did not require hypr.orbital-hyprtasking"
printf 'jjjjjjjjj\njj\nj\nj\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "setup overview layout failed"
[[ $(jq -r '.layout' "$HOME/.local/state/omarchy/orbital-hyprtasking.json") == grid ]] || bad "setup did not set overview layout to grid"
printf 'jjjjjjjjj\njj\njj\nj\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "setup overview hotkey failed"
[[ $(jq -r '.hotkey' "$HOME/.local/state/omarchy/orbital-hyprtasking.json") == "SUPER + GRAVE" ]] || bad "setup did not set overview hotkey to SUPER + GRAVE"
printf 'jjjjjjjjj\njj\n\nq' | timeout 15 bash "$SETUP" >/dev/null 2>&1 || bad "setup disable overview failed"
[[ $(jq -r '.enabled' "$HOME/.local/state/omarchy/orbital-hyprtasking.json") == false ]] || bad "setup did not disable overview"
! grep -q 'hypr.orbital-hyprtasking' "$HOME/.config/hypr/hyprland.lua" || bad "setup did not remove hypr.orbital-hyprtasking require"
(( fail == 0 )) && ok "extras overview toggles, sets layout/hotkey, and disables cleanly"

rm -rf "$T"
if (( fail > 0 )); then echo "SETUP TESTS: $fail failed"; exit 1; fi
echo "SETUP TESTS: all $pass passed"
