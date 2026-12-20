#!/usr/bin/env bash
# Sandbox unit & integration tests for bin/orbital-workspace-provider.
# Uses fake HOME and stubbed omarchy/quickshell/systemctl on PATH; never touches the live session.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
HELPER="$REPO/bin/orbital-workspace-provider"

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

export ORBITAL_INSTALL_NO_WAIT=1
export HOME="$T/home"
mkdir -p "$HOME/.config/omarchy/plugins/orbital.workspaces" "$T/bin"

cat > "$HOME/.config/omarchy/plugins/orbital.workspaces/manifest.json" <<'EOF'
{"schemaVersion":1,"id":"orbital.workspaces","name":"Orbital Workspaces"}
EOF

cat > "$T/bin/omarchy" <<'STUB'
#!/usr/bin/env bash
echo "omarchy $*" >> "$HOME/omarchy-calls.log"
SJ="$HOME/.config/omarchy/shell.json"
case "$1 $2" in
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
    if [[ ${ORBITAL_TEST_HIDE_LIVE_PROVIDER:-0} == 1 ]]; then
      echo "orbital.dock                     enabled   third-party"
      exit 0
    fi
    {
      jq -r '
        (.disabledPlugins // []) as $dis |
        [.bar.layout[]?[]?.id] | map(select(. as $id | ($dis | index($id)) == null)) | .[]
      ' "$SJ" 2>/dev/null || true
    } | sort -u | grep . | awk '{printf "%-32s enabled   stub\n", $1}' || true
    ;;
  "restart")
    echo "restarted" >> "$HOME/shell-restarts.log"
    ;;
esac
exit 0
STUB

printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/quickshell"
printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/systemctl"
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH"

for c in omarchy quickshell systemctl; do
  [[ $(command -v "$c") == "$T/bin/$c" ]] || { echo "sandbox failed to stub $c"; exit 1; }
done

ok()  { echo "ok   - $1"; }
bad() { echo "FAIL - $1"; exit 1; }

SJ="$HOME/.config/omarchy/shell.json"

reset_shell_json() {
  cat > "$SJ" <<'EOF'
{
  "bar": {
    "id": "orbital.floating-bar",
    "centerAnchor": "orbital.workspaces",
    "layout": {
      "left": [{"id": "orbital.dock"}],
      "center": [
        {"id": "orbital.workspaces", "showEmpty": false},
        {"id": "tornikegomareli.spaces", "showFavicons": true, "maxApps": 4}
      ],
      "centerBegin": [{"id": "omarchy.workspaces"}],
      "right": [{"id": "orbital.clock"}]
    }
  },
  "cloneSourceRestores": {
    "orbital.workspaces": true,
    "orbital.clock": true
  }
}
EOF
  chmod 644 "$SJ"
}

install_spaces_stub() {
  mkdir -p "$HOME/.config/omarchy/plugins/tornikegomareli.spaces"
  cat > "$HOME/.config/omarchy/plugins/tornikegomareli.spaces/manifest.json" <<'EOF'
{"schemaVersion":1,"id":"tornikegomareli.spaces","name":"Spaces"}
EOF
}

remove_spaces_stub() {
  rm -rf "$HOME/.config/omarchy/plugins/tornikegomareli.spaces"
}

# 1. --status reports active provider (spaces > orbital > omarchy > none)
cat > "$SJ" <<'EOF'
{"bar":{"layout":{"center":[{"id":"orbital.workspaces"}]}}}
EOF
[[ $("$HELPER" --status --shell-json "$SJ") == "orbital.workspaces" ]] || bad "status orbital.workspaces"
cat > "$SJ" <<'EOF'
{"bar":{"layout":{"center":[{"id":"tornikegomareli.spaces"}]}},"disabledPlugins":["omarchy.workspaces"]}
EOF
[[ $("$HELPER" --status --shell-json "$SJ") == "tornikegomareli.spaces" ]] || bad "status tornikegomareli.spaces"
cat > "$SJ" <<'EOF'
{"bar":{"layout":{"center":[{"id":"omarchy.workspaces"}]}}}
EOF
[[ $("$HELPER" --status --shell-json "$SJ") == "omarchy.workspaces" ]] || bad "status omarchy.workspaces"
cat > "$SJ" <<'EOF'
{"bar":{"layout":{"left":[{"id":"orbital.dock"}]}}}
EOF
[[ $("$HELPER" --status --shell-json "$SJ") == "none" ]] || bad "status none"
ok "--status detects orbital.workspaces, tornikegomareli.spaces, omarchy.workspaces, and none"

# 2. Allowlist rejects invalid targets with exit 2
rc=0
out="$("$HELPER" --shell-json "$SJ" "evil.plugin;rm" 2>&1)" || rc=$?
[[ $rc -eq 2 ]] || bad "allowlist should exit 2, got $rc"
grep -q "invalid workspace provider" <<<"$out" || bad "allowlist message unexpected: $out"
ok "allowlist rejects arbitrary provider names (exit 2)"

# 3. Missing spaces addon fails cleanly with exit 1, prints manual install command, never auto-installs
remove_spaces_stub
reset_shell_json
: > "$HOME/omarchy-calls.log"
rc=0
out="$("$HELPER" --shell-json "$SJ" spaces 2>&1)" || rc=$?
[[ $rc -eq 1 ]] || bad "missing spaces should exit 1, got $rc"
grep -q "omarchy plugin add https://github.com/tornikegomareli/omarchy-spaces" <<<"$out" || bad "missing manual install instructions: $out"
! grep -q "plugin add" "$HOME/omarchy-calls.log" || bad "helper called omarchy plugin add"
ok "missing spaces fails cleanly with manual install hint and zero auto-install"

# 4. --dry-run validates without modifying shell.json or creating backup
install_spaces_stub
reset_shell_json
cp "$SJ" "$T/before-dry.json"
rm -f "$SJ.bak-workspace-provider-"*
out="$("$HELPER" --dry-run --shell-json "$SJ" spaces)"
grep -q '\[dry-run\]' <<<"$out" || bad "dry-run output missing"
cmp -s "$SJ" "$T/before-dry.json" || bad "dry-run modified shell.json"
! ls "$SJ.bak-workspace-provider-"* >/dev/null 2>&1 || bad "dry-run created backup"
ok "--dry-run leaves shell.json untouched and creates no backup"

# 5. Switch orbital -> spaces:
#    - removes orbital.workspaces & omarchy.workspaces from all .bar.layout.*
#    - preserves tornikegomareli.spaces inline settings
#    - updates centerAnchor when it pointed to a workspace provider
#    - adds omarchy.workspaces to disabledPlugins and clears cloneSourceRestores["orbital.workspaces"]
reset_shell_json
"$HELPER" --shell-json "$SJ" spaces >/dev/null
[[ $("$HELPER" --status --shell-json "$SJ") == "tornikegomareli.spaces" ]] || bad "status after switch to spaces"
[[ $(jq -c '[.bar.layout[]?[]?.id]' "$SJ") == '["orbital.dock","tornikegomareli.spaces","orbital.clock"]' ]] || bad "layout after switch to spaces: $(jq -c '[.bar.layout[]?[]?.id]' "$SJ")"
[[ $(jq -r '.bar.layout.center[0].showFavicons' "$SJ") == "true" ]] || bad "spaces inline showFavicons lost"
[[ $(jq -r '.bar.layout.center[0].maxApps' "$SJ") == "4" ]] || bad "spaces inline maxApps lost"
[[ $(jq -r '.bar.centerAnchor' "$SJ") == "tornikegomareli.spaces" ]] || bad "centerAnchor not updated to spaces"
jq -e '.disabledPlugins | index("omarchy.workspaces") != null' "$SJ" >/dev/null || bad "omarchy.workspaces missing from disabledPlugins"
! jq -e '.cloneSourceRestores | has("orbital.workspaces")' "$SJ" >/dev/null || bad "cloneSourceRestores.orbital.workspaces not cleaned"
jq -e '.cloneSourceRestores["orbital.clock"] == true' "$SJ" >/dev/null || bad "unrelated cloneSourceRestores entry removed"
ls "$SJ.bak-workspace-provider-"* >/dev/null 2>&1 || bad "backup not created"
[[ $(stat -c %a "$SJ") == 644 ]] || bad "shell.json permissions changed"
ok "orbital -> spaces switch updates layout, centerAnchor, disabledPlugins, cloneSourceRestores, and keeps inline settings"

# 6. Custom centerAnchor (non-workspace widget) is preserved across switch
jq '.bar.centerAnchor = "orbital.clock"' "$SJ" > "$T/sj.tmp" && mv "$T/sj.tmp" "$SJ"
"$HELPER" --shell-json "$SJ" orbital >/dev/null
[[ $(jq -r '.bar.centerAnchor' "$SJ") == "orbital.clock" ]] || bad "custom centerAnchor was overwritten"
[[ $("$HELPER" --status --shell-json "$SJ") == "orbital.workspaces" ]] || bad "status after switch back to orbital"
! jq -e 'has("disabledPlugins")' "$SJ" >/dev/null || bad "disabledPlugins not cleaned on switch back to orbital"
[[ $(jq -c '[.bar.layout[]?[]?.id]' "$SJ") == '["orbital.dock","orbital.workspaces","orbital.clock"]' ]] || bad "layout after switch back to orbital"
ok "spaces -> orbital cleans disabledPlugins and preserves custom centerAnchor"

# 7. Automatic rollback on verification failure (ORBITAL_FAIL_AT=workspace-provider-verify)
reset_shell_json
cp "$SJ" "$T/before-rb.json"
rc=0
ORBITAL_FAIL_AT=workspace-provider-verify "$HELPER" --shell-json "$SJ" spaces >/dev/null 2>&1 || rc=$?
[[ $rc -ne 0 ]] || bad "expected non-zero exit on simulated verification failure"
cmp -s "$SJ" "$T/before-rb.json" || bad "shell.json was not rolled back after verification failure"
ok "automatic rollback restores exact shell.json on verification failure"

# 8. Automatic rollback when live 'omarchy plugin list' fails to confirm target enabled
reset_shell_json
cp "$SJ" "$T/before-live-rb.json"
rc=0
ORBITAL_TEST_HIDE_LIVE_PROVIDER=1 "$HELPER" --shell-json "$SJ" spaces >/dev/null 2>&1 || rc=$?
[[ $rc -ne 0 ]] || bad "expected non-zero exit when live plugin list hides target"
cmp -s "$SJ" "$T/before-live-rb.json" || bad "shell.json was not rolled back when live verification failed"
ok "automatic rollback restores shell.json when live plugin list fails to confirm target"

# 9. Symlink shell.json is preserved (atomic replacement updates symlink target)
SYMLINK_DIR="$HOME/dotfiles"
mkdir -p "$SYMLINK_DIR"
rm -f "$SJ"
reset_shell_json
mv "$SJ" "$SYMLINK_DIR/shell.json"
ln -s "$SYMLINK_DIR/shell.json" "$SJ"
"$HELPER" --shell-json "$SJ" spaces >/dev/null
[[ -L $SJ ]] || bad "shell.json symlink was replaced by a regular file"
[[ $(readlink -f "$SJ") == "$SYMLINK_DIR/shell.json" ]] || bad "shell.json symlink target changed"
[[ $("$HELPER" --status --shell-json "$SJ") == "tornikegomareli.spaces" ]] || bad "symlinked shell.json did not switch to spaces"
ok "symlinked shell.json preserved and target updated atomically"

# 10. --detached returns immediately and setsid child completes switch + writes log
rm -f "$SJ" "$HOME/.local/state/omarchy/workspace-provider.log"
reset_shell_json
out="$("$HELPER" --detached --shell-json "$SJ" orbital)"
grep -q "Scheduled detached switch" <<<"$out" || bad "detached output unexpected: $out"
for _ in $(seq 1 40); do
  [[ $("$HELPER" --status --shell-json "$SJ") == "orbital.workspaces" ]] && break
  sleep 0.1
done
[[ $("$HELPER" --status --shell-json "$SJ") == "orbital.workspaces" ]] || bad "detached switch did not complete"
[[ -s $HOME/.local/state/omarchy/workspace-provider.log ]] || bad "detached switch did not write log"
ok "--detached executes via setsid, completes switch, and writes log"

echo "ALL WORKSPACE-PROVIDER TESTS PASSED"
