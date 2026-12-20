#!/usr/bin/env bash
# Sandbox test of install.sh + the accent picker: fake HOME, stubbed `omarchy`.
# Verifies files land where expected, the baseline is pristine blue, blue
# regenerates byte-identical, other colors actually change accent AND glass,
# and uninstall cleans up. Does not touch the real system.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
REAL_OMARCHY="$(command -v omarchy || true)"   # the real CLI, for plugin validate (the stub below replaces it on PATH)
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export ORBITAL_INSTALL_NO_WAIT=1 HOME="$T/home"; mkdir -p "$HOME/.config/hypr" "$T/bin" "$HOME/.config/omarchy/themes"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
cat > "$T/bin/omarchy" <<'STUB'
#!/usr/bin/env bash
# Minimal stand-in for the omarchy CLI: records calls, remembers enabled plugins, "installs" plugins.
echo "omarchy $*" >> "$HOME/omarchy-calls.log"
case "$1 $2" in
  "plugin enable")
    echo "$3" >> "$HOME/enabled.txt"
    SJ="$HOME/.config/omarchy/shell.json"
    cloned_from="$(jq -r '.omarchy.clonedFrom // empty' "$HOME/.config/omarchy/plugins/$3/manifest.json" 2>/dev/null || true)"
    if [[ -n $cloned_from ]] && jq -e --arg cf "$cloned_from" '[.bar.layout[]?[]?.id] | index($cf)' "$SJ" >/dev/null 2>&1; then
      jq --arg id "$3" --arg cf "$cloned_from" '
        (.bar.layout // {}) |= with_entries(.value |= map(if .id == $cf then .id = $id else . end))
      ' "$SJ" > "$HOME/.sj.new" && mv "$HOME/.sj.new" "$SJ"
    fi
    if [[ $4 == --section ]]; then   # mirror PluginRegistry.qml: place or move into requested section
      jq --arg id "$3" --arg sec "$5" '
        ([.bar.layout[]?[]? | select(.id == $id)] | .[0] // {id: $id}) as $entry |
        if ([.bar.layout[$sec][]?.id] | index($id)) != null then .
        else
          (.bar.layout // {}) |= with_entries(.value |= map(select(.id != $id))) |
          .bar.layout[$sec] = ([$entry] + (.bar.layout[$sec] // []))
        end
      ' "$SJ" > "$HOME/.sj.new" && mv "$HOME/.sj.new" "$SJ"
    fi
    case "$3" in   # picking a bar is what the real CLI records in shell.json
      omarchy.bar|orbital.bar|orbital.floating-bar) jq --arg id "$3" '.bar.id = $id' "$SJ" > "$HOME/.sj.new" && mv "$HOME/.sj.new" "$SJ" ;;
    esac ;;
  "plugin disable")
    SJ="$HOME/.config/omarchy/shell.json"
    if [[ -f $HOME/enabled.txt ]]; then
      grep -vxF "$3" "$HOME/enabled.txt" > "$HOME/enabled.txt.new" 2>/dev/null || true
      mv "$HOME/enabled.txt.new" "$HOME/enabled.txt"
    fi
    cloned_from="$(jq -r '.omarchy.clonedFrom // empty' "$HOME/.config/omarchy/plugins/$3/manifest.json" 2>/dev/null || true)"
    if [[ -n $cloned_from ]] && jq -e --arg id "$3" '[.bar.layout[]?[]?.id] | index($id)' "$SJ" >/dev/null 2>&1; then
      jq --arg id "$3" --arg cf "$cloned_from" '
        (.bar.layout // {}) |= with_entries(.value |= map(if .id == $id then .id = $cf else . end))
      ' "$SJ" > "$HOME/.sj.new" && mv "$HOME/.sj.new" "$SJ"
    fi ;;
  "plugin catalog")
    shopt -s nullglob
    manifests=("$HOME/.config/omarchy/plugins"/*/manifest.json)
    if (( ${#manifests[@]} == 0 )); then
      echo "[]"
    else
      jq -s '[ .[] | {id: .id, name: (.name // .id)} ]' "${manifests[@]}"
    fi ;;
  "bar move")   # move a widget to an index of a section, like the real CLI
    jq --arg id "$3" --arg sec "$5" --argjson idx "${7:-0}" '
        .bar.layout[$sec] as $s | ($s | map(.id) | index($id)) as $at
        | if $at == null then . else
            ($s[$at]) as $o | ($s | del(.[$at])) as $rest
            | .bar.layout[$sec] = (if $idx >= ($rest | length) then $rest + [$o]
                                   else $rest[0:$idx] + [$o] + $rest[$idx:] end)
          end' "$HOME/.config/omarchy/shell.json" > "$HOME/.sj.new" && mv "$HOME/.sj.new" "$HOME/.config/omarchy/shell.json" ;;
  "plugin add") : ;;   # the installer must never fetch plugins from the network (a call here is a regression, asserted below)
  "theme list") printf '%s\n' "Tokyo Night" "Catppuccin" "Orbital" ;;
  "theme current") echo "Tokyo Night" ;;
  "theme set") echo "$3" >> "$HOME/theme-set.txt" ;;
  "theme remove") rm -rf "$HOME/.config/omarchy/themes/$3" ;;
  # A bar widget counts as enabled when it is in the bar layout: that is how the real shell decides.
  "plugin list")
    { grep -vxE 'orbital\.workspaces|omarchy\.workspaces|tornikegomareli\.spaces' "$HOME/enabled.txt" 2>/dev/null || true
      jq -r '(.disabledPlugins // []) as $dis | [.bar.layout[]?[]?.id, (.bar.id // empty)] | map(select(. != "" and (. as $id | ($dis | index($id)) == null))) | .[]' "$HOME/.config/omarchy/shell.json" 2>/dev/null || true; } \
      | sort -u | grep . | awk '{printf "%-32s enabled   stub\n", $1}' || true ;;
esac
exit 0
STUB
# Everything that could touch the REAL session is stubbed: this test must never restart, kill or
# reload anything on the machine that runs it (an earlier version killed the user's shell).
for c in omarchy-shell quickshell hyprctl systemctl xdg-settings; do
  printf '#!/usr/bin/env bash\nexit 1\n' > "$T/bin/$c"
done
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/bin/omarchy-shell"
chmod +x "$T/bin/"*; export PATH="$T/bin:$PATH"
for c in quickshell hyprctl systemctl; do [[ $(command -v $c) == "$T/bin/$c" ]] || { echo "sandbox failed to stub $c"; exit 1; }; done
ok() { echo "ok   - $1"; }; bad() { echo "FAIL - $1"; exit 1; }

# Theme as `omarchy theme install` would leave it (clone in themes/orbital).
cp -r "$REPO" "$HOME/.config/omarchy/themes/orbital"; rm -rf "$HOME/.config/omarchy/themes/orbital/.git"

mkdir -p "$HOME/.config/omarchy" "$HOME/.local/share/applications"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.toggles")\n' >> "$HOME/.config/hypr/hyprland.lua"
# Omarchy's stock input.lua: kb_layout/kb_options only in comments (a grep with no match must not abort the installer)
printf -- '-- hl.config({ input = { kb_layout = "us" } })\nhl.config({ input = { repeat_rate = 40 } })\n' > "$HOME/.config/hypr/input.lua"
touch "$HOME/.local/share/applications/com.mitchellh.ghostty.desktop"
mkdir -p "$HOME/.config/ghostty"; printf 'font-size = 9\n' > "$HOME/.config/ghostty/config"
"$REPO/install.sh" --full --no-restart >/dev/null
GC="$HOME/.config/ghostty/config"
[[ $(grep -c 'ctrl+enter=unbind' "$GC") == 1 ]] || bad "ghostty ctrl+enter not freed"; ok "Ghostty: Ctrl+Enter freed"
SJ="$HOME/.config/omarchy/shell.json"
[[ $(jq -r .bar.id "$SJ") == orbital.floating-bar && $(jq -r .bar.floatGapScale "$SJ") == 0.5 && $(jq -r .bar.cornerRadius "$SJ") == 10 ]] || bad "bar config"
[[ $(jq -c '[.bar.layout.left[].id, .bar.layout.center[].id]' "$SJ") == '["orbital.dock","orbital.workspaces"]' ]] || bad "layout left/center"
[[ $(jq -c '[.bar.layout.right[0:5][].id]' "$SJ") == '["orbital.tray","orbital.indicators","omarchy.network","omarchy.audio","orbital.power"]' && $(jq -c '[.bar.layout.right[-5:][].id]' "$SJ") == '["orbital.keyboard","orbital.divider","orbital.clock","orbital.doctor","orbital.notifications"]' ]] || bad "layout right order: $(jq -c '[.bar.layout.right[].id]' "$SJ")"
jq -e '.bar.layout.right[0].quickAccessSettings["omarchy.elsewhen"].cities | type == "array" and length == 0' "$SJ" >/dev/null || bad "tray quickAccessSettings neutral cities default"
! jq -e '[.bar.layout[]?[]?.id] | any(. == "omarchy.bluetooth" or . == "io.github.twiking.omasettings" or . == "omaplug" or . == "omarchy.elsewhen" or . == "omarchy.tray" or . == "omarchy.indicators" or . == "omarchy.power")' "$SJ" >/dev/null || bad "Quick access or replaced builtin items leaked onto the bar"
[[ $(jq -r '.bar.layout.right[-3].formatAlt' "$SJ") == "d MMMM 'W'ww yyyy" ]] || bad "clock format"
ok "full: bar config + layout"
[[ $(stat -c %a "$SJ") == 644 ]] || bad "shell.json permissions"; ok "shell.json keeps 644"
[[ $(jq -c '[.bar.layout.right[].id | select(. == "orbital.notifications")] | length' "$SJ") == 1 ]] || bad "bell missing/duplicated"; ok "notification center installed and placed last"
! grep -q 'jankeesvw' "$SJ" || bad "retired bell id in shell.json"; ok "no retired bell references in shell.json"
! grep -q 'plugin add' "$HOME/omarchy-calls.log" || bad "installer fetched a plugin from the network"; ok "bell comes bundled, nothing fetched"
ls "$HOME/.config/omarchy/shell.json.bak-orbital-"* >/dev/null || bad "shell.json backup"; ok "shell.json backed up"
G="$(grep -n 'hypr.orbital-gaps' "$HOME/.config/hypr/hyprland.lua" | cut -d: -f1)"; TG="$(grep -n 'default.hypr.toggles' "$HOME/.config/hypr/hyprland.lua" | cut -d: -f1)"
(( G < TG )) || bad "gaps must load before toggles"; ok "gaps load before the gaps toggle"
grep -q "orbital-bindings" "$HOME/.config/hypr/hyprland.lua" || bad "bindings hook"; ok "launcher binding hooked"
grep -q "orbital-gestures" "$HOME/.config/hypr/hyprland.lua" && grep -q "hl.gesture" "$HOME/.config/hypr/orbital-gestures.lua" || bad "gesture hook"; ok "4-finger swipe hooked"
[[ $(grep -c 'orbital-gestures' "$HOME/.config/hypr/hyprland.lua") == 1 ]] || bad "gesture require duplicated"
jq -e '.pinned | map(.entry) | index("com.mitchellh.ghostty")' "$HOME/.local/state/omarchy/orbital-dock.json" >/dev/null || bad "dock pins"; ok "default dock pins from installed apps"
jq -e '.theme == "Tokyo Night"' "$HOME/.local/state/omarchy/orbital-install.json" >/dev/null || bad "install state not recorded"; ok "install state recorded for a complete uninstall"
[[ $(cat "$HOME/.local/state/omarchy/orbital-widgets-lock" 2>/dev/null) == 1 ]] || bad "widget lock not created locked"; ok "bars start locked"
[[ -f $HOME/.local/share/applications/orbital-settings.desktop ]] || bad "settings menu entry missing"; ok "settings menu entry installed"
"$REPO/install.sh" --full --no-restart >/dev/null
[[ $(jq -c '.bar.layout.right | map(.id) | map(select(. == "orbital.clock")) | length' "$SJ") == 1 ]] || bad "full not idempotent"; ok "full is idempotent"
[[ $(grep -c 'ctrl+enter=unbind' "$GC") == 1 ]] || bad "ghostty block duplicated"; ok "Ghostty fix idempotent"
[[ $(jq -r '.bar.layout.right[-5].id' "$SJ") == orbital.keyboard ]] || bad "keyboard widget not in layout"; ok "keyboard widget placed before divider + clock + doctor + bell"
[[ ! -f $HOME/.config/hypr/orbital-keyboard.lua ]] || bad "keyboard file written with a single layout"; ok "single layout: no keyboard config forced"
"$REPO/install.sh" --full --no-restart --keyboard-layouts br,us >/dev/null
KB="$HOME/.config/hypr/orbital-keyboard.lua"
grep -q 'kb_layout = "br,us"' "$KB" && grep -q 'Shift_L", next_layout, { release = true }' "$KB" && grep -q 'Alt_L", next_layout' "$KB" || bad "keyboard config"
! grep -q 'grp:' "$KB" || bad "grp: option must not be set (it would double-toggle)"; ok "Alt+Shift release binds configured for br,us (no grp: option)"
[[ $(grep -c 'hypr.orbital-keyboard' "$HOME/.config/hypr/hyprland.lua") == 1 ]] || bad "keyboard hook twice"
"$REPO/install.sh" --full --no-restart --keyboard-layouts br,us >/dev/null
[[ $(grep -c 'hypr.orbital-keyboard' "$HOME/.config/hypr/hyprland.lua") == 1 ]] || bad "keyboard hook not idempotent"; ok "keyboard hook idempotent"
for id in orbital.launcher orbital.dock orbital.account orbital.appearance orbital.worldclock orbital.crash orbital.ui orbital.clock orbital.workspaces orbital.divider orbital.floating-bar orbital.lockscreen orbital.settings orbital.run orbital.doctor orbital.notifications orbital.tray orbital.power orbital.indicators; do
  [[ -d $HOME/.config/omarchy/plugins/$id ]] || bad "plugin $id missing"
done; ok "plugins installed (including tray, power, indicators, doctor, notifications)"
[[ ! -e $HOME/.config/omarchy/plugins/orbital.bar && ! -e $REPO/plugins/orbital.bar ]] || bad "the removed orbital.bar plugin was copied or still ships"
ok "fresh install does not copy the removed orbital.bar"
# The schema is Omarchy's, not ours: ask the real CLI, so a manifest that this Omarchy would
# reject cannot ship. orbital.ui is a shared library and deliberately has no manifest.
if [[ -n $REAL_OMARCHY ]]; then
  for d in "$REPO"/plugins/*/; do
    id="$(basename "$d")"
    if [[ -f $d/manifest.json ]]; then
      OMARCHY_PATH=/usr/share/omarchy "$REAL_OMARCHY" plugin validate "$d" >/dev/null 2>&1 || bad "omarchy plugin validate rejected $id"
    else
      [[ $id == orbital.ui ]] || bad "$id has no manifest.json"
    fi
  done
  ok "every manifest passes 'omarchy plugin validate'"
else
  echo "skip - 'omarchy plugin validate' (no omarchy on PATH)"
fi
# Every entryPoints target must exist on disk, exactly once. Omarchy's shell resolves these
# paths, not install.sh, so a typo or a stale duplicate passes the whole suite and only
# fails on the user's screen.
for d in "$REPO"/plugins/*/; do
  id="$(basename "$d")"
  [[ -f $d/manifest.json ]] || continue
  while IFS= read -r rel; do
    [[ -n $rel ]] || continue
    [[ -f $d/$rel ]] || bad "$id: entryPoints target missing on disk: $rel"
    stem="${rel##*/}"
    n=$(find "$d" -name "$stem" -type f | wc -l)
    [[ $n == 1 ]] || bad "$id: $stem exists in $n copies (entryPoint is $rel) - stale duplicate"
  done < <(jq -r '.entryPoints // {} | to_entries[].value' "$d/manifest.json")
done; ok "every entryPoints target exists exactly once on disk"
# Companion scripts a plugin shells out to must ship executable and parse: a dead
# drop handler only fails on the user's screen (a plugin that shipped with a missing
# helper taught us that). orbital-workspace-swap is invoked by path from Workspaces.qml.
sw="$REPO/plugins/orbital.workspaces/orbital-workspace-swap"
[[ -x $sw ]] || bad "orbital-workspace-swap missing or not executable"
python3 -m py_compile "$sw" 2>/dev/null || bad "orbital-workspace-swap does not parse"
grep -q "hl.dsp.window.move" "$sw" || bad "orbital-workspace-swap lost its Hyprland 0.56 move call"
wl="$REPO/plugins/orbital.account/orbital-widgets-lock"
[[ -x $wl ]] || bad "orbital-widgets-lock missing or not executable"
bash -n "$wl" || bad "orbital-widgets-lock does not parse"
for py in \
  "$REPO/plugins/orbital.doctor/usage-snapshot.py" \
  "$REPO/plugins/orbital.doctor/scripts/usage-terminate.py" \
  "$REPO/plugins/orbital.appearance/orbital-accent.py" \
  "$REPO/plugins/orbital.settings/orbital-settings-state"; do
  [[ -x $py ]] || bad "$py missing or not executable"
  python3 -m py_compile "$py" 2>/dev/null || bad "$py does not parse"
done
for sh in \
  "$REPO/bin/orbital-setup" \
  "$REPO/bin/orbital-audio" \
  "$REPO/bin/orbital-workspace-provider" \
  "$REPO/scripts/test-workspace-provider.sh" \
  "$REPO/plugins/orbital.account/orbital-avatar" \
  "$REPO/plugins/orbital.crash/orbital-crash-show" \
  "$REPO/plugins/orbital.crash/orbital-crash-watch" \
  "$REPO/plugins/orbital.doctor/omarchy-agent-doctor.sh" \
  "$REPO/plugins/orbital.doctor/omarchy-doctor-view.sh" \
  "$REPO/plugins/orbital.doctor/sanitize-station.sh" \
  "$REPO/plugins/orbital.doctor/systemd-inspector.sh" \
  "$REPO/plugins/orbital.settings/orbital-settings-apply" \
  "$REPO/plugins/orbital.settings/orbital-settings-change"; do
  [[ -x $sh ]] || bad "$sh missing or not executable"
  bash -n "$sh" || bad "$sh does not parse"
done
for rel in \
  usage-snapshot.py \
  scripts/usage-terminate.py \
  omarchy-agent-doctor.sh \
  omarchy-doctor-view.sh \
  sanitize-station.sh \
  systemd-inspector.sh; do
  [[ -x $HOME/.config/omarchy/plugins/orbital.doctor/$rel ]] || bad "installed doctor script lost +x: $rel"
done
# git index modes: generic rule in scripts/check-git-modes.sh (every #! script and every
# script path pattern must be 100755), not a list that a new script can slip past.
if git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 && command -v git >/dev/null 2>&1; then
  "$REPO/scripts/check-git-modes.sh" "$REPO" || bad "git index modes (see above)"
  # Negative proof on a throwaway copy of the index: a shebang script (and a script path
  # without one) dropped back to 100644 must make the check fail and name the file.
  IDX_COPY="$T/index-copy"; cp "$(git -C "$REPO" rev-parse --git-path index)" "$IDX_COPY"
  GIT_INDEX_FILE="$IDX_COPY" git -C "$REPO" update-index --chmod=-x -- scripts/security-check.sh bin/orbital-setup
  if modes_out="$(GIT_INDEX_FILE="$IDX_COPY" "$REPO/scripts/check-git-modes.sh" "$REPO" 2>&1)"; then
    bad "the mode check passed with scripts demoted to 100644"
  fi
  grep -q "scripts/security-check.sh" <<<"$modes_out" || bad "the mode check did not name scripts/security-check.sh"
  grep -q "bin/orbital-setup" <<<"$modes_out" || bad "the mode check did not name bin/orbital-setup"
  ok "git index mode check passes, and fails when a script is demoted to 100644"
fi
ok "plugin companion scripts ship executable (disk) and parse"
# The theme ships its own icon set (plugins/orbital.ui/icons/): the scanner gives
# it absolute priority, so a missing or malformed file silently changes what the
# user sees. Every name the account panel and the dock fallback ask for must exist
# here as a well-formed 24x24 SVG -- exactly once, like entryPoints above.
for name in emblem-system-symbolic preferences-desktop-appearance-symbolic preferences-desktop-keyboard-shortcuts-symbolic pan-end-symbolic system-lock-screen-symbolic media-playback-pause-symbolic system-reboot-symbolic system-shutdown-symbolic application-x-executable-symbolic widget-lock-symbolic; do
  f="$REPO/plugins/orbital.ui/icons/$name.svg"
  [[ -f $f ]] || bad "theme icon missing: icons/$name.svg"
  [[ $(find "$REPO/plugins/orbital.ui/icons" -name "$name.svg" -type f | wc -l) == 1 ]] || bad "theme icon $name.svg exists more than once"
  head -c 4 "$f" | grep -q '<svg' || bad "theme icon $name.svg is not an SVG"
  grep -q 'viewBox="0 0 24 24"' "$f" || bad "theme icon $name.svg is not on the 24x24 contract"
done; ok "theme icon set complete (10 names) and on the 24x24 contract"
# Every bundled third-party fork must keep its upstream license text in the plugin folder, and be named in
# docs/NOTICE.md. Adding a fork without attribution is the failure mode this guards.
for id in orbital.dock orbital.floating-bar orbital.keyboard orbital.lockscreen orbital.tray orbital.indicators; do
  ls "$REPO/plugins/$id"/LICENSE* >/dev/null 2>&1 || bad "$id is a bundled fork but ships no upstream LICENSE text"
  grep -q "$id" "$REPO/docs/NOTICE.md" || bad "$id is a bundled fork but is not attributed in docs/NOTICE.md"
done; ok "every bundled fork keeps its upstream LICENSE and is attributed in NOTICE.md"
# A bundled plugin must not carry the fork repo's own git metadata.
for d in "$REPO"/plugins/*/; do
  [[ -e $d/.git ]] && bad "$(basename "$d") ships a nested .git directory"
done; ok "no bundled plugin carries a nested .git directory"
grep -q 'require("hypr.orbital")' "$HOME/.config/hypr/hyprland.lua" && [[ -f $HOME/.config/hypr/orbital.lua ]] || bad "hyprland hook"; ok "hyprland hook"
"$REPO/install.sh" --no-restart >/dev/null
[[ $(grep -c 'require("hypr.orbital")' "$HOME/.config/hypr/hyprland.lua") == 1 ]] || bad "hook not idempotent"; ok "idempotent hook"
[[ $(jq -r '.bar.layout.right[-3].id' "$HOME/.config/omarchy/shell.json") == orbital.clock ]] || bad "--full layout was disturbed by widget placement"
# The generated keyboard file can disappear (hand-deleted, or a dotfiles sync that drops it) while
# its require stays: that is a hard Hyprland error. The installer must drop the dangling require.
rm -f "$HOME/.config/hypr/orbital-keyboard.lua"
printf 'require("hypr.orbital-keyboard") -- orbital\n' >> "$HOME/.config/hypr/hyprland.lua"
[[ -n $(grep -c 'hypr.orbital-keyboard' "$HOME/.config/hypr/hyprland.lua") ]] || bad "test setup: dangling require not created"
"$REPO/install.sh" --no-restart >/dev/null
! grep -q 'hypr.orbital-keyboard' "$HOME/.config/hypr/hyprland.lua" || bad "dangling require kept: Hyprland would fail to load the config"
grep -q 'require("hypr.orbital")' "$HOME/.config/hypr/hyprland.lua" || bad "reconcile dropped a require that has its file"
ok "dangling require removed, valid ones kept"
! grep -q "plugin enable orbital.clock --section" "$HOME/omarchy-calls.log" || bad "--full must not re-place widgets"; ok "--full keeps its layout (no widget re-placement)"

# The path the README documents: plugins + widgets, no --full. The theme's own bar has to be the one
# in use, or the widgets land on Omarchy's stock bar and the divider never shows up at all.
cp /usr/share/omarchy/config/omarchy/shell.json "$SJ"; chmod 644 "$SJ"
"$REPO/install.sh" --bar-widgets --no-restart >/dev/null
[[ $(jq -r '.bar.id' "$SJ") == orbital.floating-bar ]] || bad "README path: theme bar not selected (bar.id=$(jq -r '.bar.id // "none"' "$SJ"))"
grep -qx 'orbital.divider' "$HOME/enabled.txt" || bad "README path: divider left disabled"
jq -e '.bar.layout.left | map(.id) | index("orbital.dock")' "$SJ" >/dev/null || bad "README path: dock not on the left"
jq -e '.bar.layout.right | map(.id) | index("orbital.divider")' "$SJ" >/dev/null || bad "README path: divider not on the right"
ok "README path: theme bar selected, divider enabled and placed, widgets kept"
[[ -f $HOME/.local/state/omarchy/orbital-accent-base/colors.toml ]] || bad "baseline"
grep -q '^accent = "#39A9FF"' "$HOME/.local/state/omarchy/orbital-accent-base/colors.toml" || bad "baseline not blue"; ok "pristine blue baseline"

ACC="$HOME/.config/omarchy/plugins/orbital.appearance/orbital-accent.py"
T_DIR="$HOME/.config/omarchy/themes/orbital"
python3 "$ACC" purple || bad "purple apply crashed (exit code hid by the grep below before)"; grep -q '^accent = "#9539FF"' "$T_DIR/colors.toml" || bad "purple accent"
[[ $(grep -m1 '^background' "$T_DIR/shell.toml") != *0A1422* ]] || bad "glass not recolored"; ok "purple recolors accent and glass"
grep -q '"border": "rgba(' "$HOME/.local/state/omarchy/orbital-accent.json" || bad "border state"; ok "border color state written"
python3 "$ACC" blue || bad "blue apply crashed"
diff -r -q "$HOME/.local/state/omarchy/orbital-accent-base" "$T_DIR" 2>&1 | grep -v "^Only in" && bad "blue not identical" || ok "blue regenerates identical"

rm -rf "$HOME/.local/state/omarchy/orbital-accent-base"
out="$(python3 "$ACC" red 2>&1 || true)"
[[ $out == *"pristine theme copy missing"* ]] && ok "missing baseline fails loudly" || bad "silent failure"
"$REPO/install.sh" --uninstall >/dev/null
! grep -q 'orbital-shortcuts' "$GC" || bad "ghostty block not removed"; ok "uninstall removes the Ghostty block"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json.bak-orbital-20000101T000000"
"$REPO/install.sh" --uninstall >/dev/null
[[ ! -d $HOME/.config/omarchy/themes/orbital ]] || bad "uninstall left the theme copy"; ok "uninstall removes the theme"
grep -qx "Tokyo Night" "$HOME/theme-set.txt" || bad "uninstall did not switch to the recorded theme"; ok "uninstall switches to the pre-Orbital theme"
cmp -s "$HOME/.config/omarchy/shell.json" "$HOME/.config/omarchy/shell.json.bak-orbital-20000101T000000" || bad "uninstall did not restore shell.json"; ok "uninstall restores shell.json"
[[ ! -e $HOME/.local/state/omarchy/orbital-install.json ]] || bad "uninstall left the install state"; ok "uninstall removes the install state"
[[ ! -e $HOME/.local/state/omarchy/orbital-widgets-lock ]] || bad "uninstall left the widget lock (a stale unlock would open the next install)"; ok "uninstall removes the widget lock"
[[ ! -e $HOME/.local/share/applications/orbital-settings.desktop ]] || bad "uninstall left the settings menu entry"; ok "uninstall removes the settings menu entry"
[[ ! -d $HOME/.config/omarchy/plugins/orbital.notifications ]] || bad "uninstall left the notification bell"; ok "uninstall removes the notification bell"
[[ ! -d $HOME/.config/omarchy/plugins/orbital.dock && ! -d $HOME/.config/omarchy/plugins/orbital.bar && ! -d $HOME/.config/omarchy/plugins/orbital.floating-bar && ! -f $HOME/.config/hypr/orbital.lua ]] || bad "uninstall"
! grep -q 'hypr.orbital' "$HOME/.config/hypr/hyprland.lua" || bad "hook not removed"; ok "uninstall clean"
# ---- --dry-run must describe the work without doing any of it ---------------------------------
SAVED_HOME="$HOME"
export HOME="$T/dry"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy/themes" "$HOME/.config/hypr" "$HOME/.config/omarchy"
cp -r "$REPO" "$HOME/.config/omarchy/themes/orbital"; rm -rf "$HOME/.config/omarchy/themes/orbital/.git"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
cp "$HOME/.config/omarchy/shell.json" "$T/dry-stock.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
dry_out="$("$REPO/install.sh" --full --dry-run 2>&1)" || bad "--dry-run exited non-zero"
grep -q '\[dry-run\]' <<<"$dry_out" || bad "--dry-run printed no [dry-run] lines"
grep -q 'plugins/orbital.tray' <<<"$dry_out" && grep -q 'plugins/orbital.power' <<<"$dry_out" && grep -q 'plugins/orbital.indicators' <<<"$dry_out" || bad "--dry-run missed new plugins"
[[ ! -e $HOME/.config/omarchy/plugins/orbital.dock ]] || bad "--dry-run installed a plugin"
[[ ! -e $HOME/.config/hypr/orbital.lua ]] || bad "--dry-run wrote the Hyprland part"
[[ ! -e $HOME/.local/state/omarchy/orbital-accent-base ]] || bad "--dry-run created the accent baseline"
! grep -q 'hypr.orbital' "$HOME/.config/hypr/hyprland.lua" || bad "--dry-run edited hyprland.lua"
! grep -qF 'orbital.bar' <<<"$dry_out" || bad "--dry-run still mentions the removed orbital.bar"
ok "--dry-run has no orbital.bar reference"
cmp -s "$HOME/.config/omarchy/shell.json" "$T/dry-stock.json" || bad "--dry-run changed shell.json"
! grep -q 'notification bell' <<<"$dry_out" || bad "--dry-run warned that the bell is missing although a real run installs it"
export HOME="$SAVED_HOME"
ok "--dry-run describes everything and writes nothing"

# The missing-bell warning is real outside a dry run: a theme copy that ships no bell still says so.
export HOME="$T/nobell"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr"
cp -r "$REPO" "$T/nobell-repo"; rm -rf "$T/nobell-repo/.git" "$T/nobell-repo/plugins/orbital.notifications"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
nobell_out="$("$T/nobell-repo/install.sh" --full --no-restart 2>&1)" || { echo "$nobell_out"; bad "install without the bell plugin failed"; }
grep -q 'the notification bell (orbital.notifications) is not installed' <<<"$nobell_out" || bad "a real install without the bell plugin did not warn"
export HOME="$SAVED_HOME"
ok "missing-bell warning kept outside --dry-run, absent inside it"

# ---- all or nothing: a failed install must leave the system exactly as it was ----------------
# The installer promises that nothing is applied unless everything worked. Force one step to fail
# and check the promise: non-zero exit, the reason named, and not one file left behind.
rollback_case() { # label fail-at-point
  local label=$1 at=$2 rc=0 out
  export HOME="$T/rb-$label"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy/themes" "$HOME/.config/hypr" "$HOME/.config/omarchy"
  cp -r "$REPO" "$HOME/.config/omarchy/themes/orbital"; rm -rf "$HOME/.config/omarchy/themes/orbital/.git"
  cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
  cp "$HOME/.config/omarchy/shell.json" "$T/rb-$label-stock.json"
  printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
  out="$(ORBITAL_FAIL_AT=$at "$REPO/install.sh" --bar-widgets --no-restart 2>&1)" || rc=$?
  [[ $rc -ne 0 ]] || bad "$label: the installer exited 0 even though a step failed"
  grep -qiE 'nothing (was applied|was changed)' <<<"$out" || bad "$label: the failure was not reported as 'nothing applied'"
  # Nothing at all may survive a failure.
  [[ -z $(ls -A "$HOME/.config/omarchy/plugins" 2>/dev/null) ]] || bad "$label: plugin folders were left behind"
  cmp -s "$HOME/.config/omarchy/shell.json" "$T/rb-$label-stock.json" || bad "$label: shell.json was modified"
  [[ ! -f $HOME/.config/hypr/orbital.lua ]] || bad "$label: the Hyprland part was left behind"
  ! grep -q 'hypr.orbital' "$HOME/.config/hypr/hyprland.lua" || bad "$label: the hyprland.lua hook was left behind"
  [[ ! -f $HOME/.config/systemd/user/omarchy-crash-watch.service.d/orbital.conf ]] || bad "$label: the crash drop-in was left behind"
  [[ ! -d $HOME/.local/state/omarchy/orbital-accent-base ]] || bad "$label: the accent baseline was left behind"
  [[ ! -f $HOME/.local/state/omarchy/orbital-dock.json ]] || bad "$label: dock pins were left behind"
  [[ ! -f $HOME/.local/state/omarchy/orbital-widgets-lock ]] || bad "$label: the widget lock was left behind"
  [[ ! -f $HOME/.local/share/applications/orbital-settings.desktop ]] || bad "$label: the settings menu entry was left behind"
  export HOME="$SAVED_HOME"
}
rollback_case validate validate
ok "a manifest this Omarchy rejects: refused before touching anything"
rollback_case plugins plugins
ok "a failure while copying the plugins: everything rolled back"
rollback_case dropin dropin
ok "a failure after the Hyprland part: everything rolled back"
rollback_case enable enable
ok "a plugin that would not enable: everything rolled back, nothing half-enabled"
rollback_case widgets widgets
ok "a widget that would not be placed: everything rolled back"
rollback_case verify verify
ok "a failed verification: everything rolled back instead of being called done"
# The report has to name what went wrong, not just that something did.
export HOME="$T/rb-why"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy/themes" "$HOME/.config/hypr" "$HOME/.config/omarchy"
cp -r "$REPO" "$HOME/.config/omarchy/themes/orbital"; rm -rf "$HOME/.config/omarchy/themes/orbital/.git"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
out="$(ORBITAL_FAIL_AT=enable "$REPO/install.sh" --bar-widgets --no-restart 2>&1 || true)"
grep -q 'could not be enabled' <<<"$out" || bad "the failure report does not say which plugin failed"
grep -q 'run ./install.sh again' <<<"$out" || bad "the failure report does not say what to do next"
export HOME="$SAVED_HOME"
ok "the failure report names the problem and the next step"

# An existing setup (dotfiles with symlinks, glass rules, launcher key, gesture, own keyboard file and a
# third-party bar already in place): the installer adopts it and adds nothing twice.
export HOME="$T/adopt"; rm -rf "$HOME"; D="$HOME/dotfiles"
mkdir -p "$HOME/.config/omarchy/themes" "$HOME/.config/hypr" "$HOME/.config/omarchy" "$D/keybindings" "$HOME/.local/share/applications"
cp -r "$REPO" "$HOME/.config/omarchy/themes/orbital"; rm -rf "$HOME/.config/omarchy/themes/orbital/.git"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
jq '.bar.id = "someone.floating-bar"' "$HOME/.config/omarchy/shell.json" > "$HOME/.sj" && mv "$HOME/.sj" "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\nrequire("hypr.looknfeel")\nrequire("default.hypr.toggles")\nrequire("hypr.orbital-keyboard")\n' > "$D/hyprland.lua"
printf 'hl.layer_rule({ match = { namespace = "^(orbital-.*)$" }, blur = true })\n' > "$D/looknfeel.lua"
printf 'o.bind("SUPER + S", "Search", "omarchy-shell shell toggle orbital.launcher")\n' > "$D/keybindings/windows-like.lua"
printf 'hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })\nhl.config({ input = { kb_layout = "br,us" } })\n' > "$D/input.lua"
printf -- '-- my own keyboard file\nhl.config({ input = { kb_layout = "br,us" } })\n' > "$D/orbital-keyboard.lua"
for f in hyprland looknfeel input orbital-keyboard; do ln -s "$D/$f.lua" "$HOME/.config/hypr/$f.lua"; done
cp "$D/orbital-keyboard.lua" "$HOME/kb.orig"; cp "$D/hyprland.lua" "$HOME/hl.orig"
"$REPO/install.sh" --full --keep-bar --no-restart >/dev/null 2>"$HOME/err" || { cat "$HOME/err"; bad "install on an existing setup failed"; }
"$REPO/install.sh" --full --keep-bar --no-restart >/dev/null 2>&1 || bad "second install failed"
H="$HOME/.config/hypr"
[[ -L $H/hyprland.lua ]] || bad "hyprland.lua symlink was replaced by a plain file"
[[ ! -e $H/orbital.lua && ! -e $H/orbital-bindings.lua && ! -e $H/orbital-gestures.lua ]] || bad "duplicated glass/launcher key/gesture"
cmp -s "$D/orbital-keyboard.lua" "$HOME/kb.orig" || bad "the user's own keyboard file was overwritten"
cmp -s "$D/hyprland.lua" "$HOME/hl.orig" || [[ $(grep -c 'hypr.orbital-gaps' "$D/hyprland.lua") == 1 ]] || bad "hyprland.lua changed unexpectedly"
[[ $(grep -c 'orbital-gaps' "$D/hyprland.lua") -le 1 ]] || bad "gaps required twice"
[[ $(jq -r .bar.id "$HOME/.config/omarchy/shell.json") == someone.floating-bar ]] || bad "--keep-bar changed the bar"
[[ $(jq -c '[.bar.layout[][]?.id] | group_by(.) | map(select(length > 1)) | length' "$HOME/.config/omarchy/shell.json") == 0 ]] || bad "a widget is placed twice"
"$REPO/install.sh" --uninstall --no-restart >/dev/null 2>&1 || bad "uninstall on an existing setup failed"
[[ -L $H/orbital-keyboard.lua ]] && cmp -s "$D/orbital-keyboard.lua" "$HOME/kb.orig" || bad "uninstall removed the user's own keyboard file"
grep -qF 'hypr.orbital-keyboard' "$D/hyprland.lua" || bad "uninstall removed the user's own keyboard require"
[[ -L $H/hyprland.lua ]] || bad "uninstall replaced the hyprland.lua symlink"
! grep -q -- '-- orbital$' "$D/hyprland.lua" || bad "uninstall left the installer's require lines"
export HOME="$SAVED_HOME"
ok "existing setup adopted: nothing duplicated, symlinks and your own files untouched"

# Run from a clone anywhere: the theme files are copied into themes/orbital, only what is missing.
export HOME="$T/anywhere"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr" "$HOME/.local/share/applications"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\nrequire("default.hypr.toggles")\n' > "$HOME/.config/hypr/hyprland.lua"
"$REPO/install.sh" --bar-widgets --no-restart >/dev/null 2>"$HOME/err" || { cat "$HOME/err"; bad "install from a clone elsewhere failed"; }
TD="$HOME/.config/omarchy/themes/orbital"
[[ -f $TD/colors.toml && -f $TD/shell.toml && -f $TD/.omarchy-theme.yml && -d $TD/backgrounds ]] || bad "theme files were not copied to themes/orbital"
[[ ! -e $TD/plugins && ! -e $TD/.git && ! -e $TD/install.sh ]] || bad "package-only files leaked into the theme copy"
echo "# mine" >> "$TD/colors.toml"; rm -f "$TD/shell.toml"
"$REPO/install.sh" --bar-widgets --no-restart >/dev/null 2>&1 || bad "second install from a clone failed"
grep -q "# mine" "$TD/colors.toml" || bad "an existing theme file was overwritten"
[[ -f $TD/shell.toml ]] || bad "a missing theme file was not restored"
export HOME="$SAVED_HOME"
ok "run from any folder: missing theme files copied to themes/orbital, existing ones untouched"

# --refresh-theme overwrites (after a backup); --theme-dir keeps the copy elsewhere and links to it.
export HOME="$T/anywhere"
"$REPO/install.sh" --bar-widgets --refresh-theme --no-restart >/dev/null 2>&1 || bad "--refresh-theme failed"
grep -q "# mine" "$TD/colors.toml" && bad "--refresh-theme did not overwrite the theme copy"
ls -d "$HOME/.config/omarchy/backups/orbital-theme-"* >/dev/null 2>&1 || bad "--refresh-theme made no backup"
grep -q "# mine" "$HOME"/.config/omarchy/backups/orbital-theme-*/colors.toml || bad "the backup does not hold the old copy"
export HOME="$T/elsewhere"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr" "$HOME/.local/share/applications"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\nrequire("default.hypr.toggles")\n' > "$HOME/.config/hypr/hyprland.lua"
"$REPO/install.sh" --bar-widgets --theme-dir "$HOME/my-themes/orbital" --no-restart >/dev/null 2>"$HOME/err" || { cat "$HOME/err"; bad "--theme-dir install failed"; }
[[ -f $HOME/my-themes/orbital/colors.toml ]] || bad "theme not copied to --theme-dir"
[[ $(readlink "$HOME/.config/omarchy/themes/orbital") == "$HOME/my-themes/orbital" ]] || bad "themes/orbital does not link to --theme-dir"
"$REPO/install.sh" --bar-widgets --theme-dir "$HOME/my-themes/orbital" --no-restart >/dev/null 2>&1 || bad "second --theme-dir install failed"
export HOME="$SAVED_HOME"
ok "--refresh-theme backs up and overwrites; --theme-dir keeps the copy elsewhere and links to it"

# Wallpapers are the user's: when backgrounds/ already has one, the theme's own are not added.
export HOME="$T/anywhere"
rm -rf "$TD/backgrounds"; mkdir -p "$TD/backgrounds"; : > "$TD/backgrounds/mine.png"
"$REPO/install.sh" --bar-widgets --no-restart >/dev/null 2>&1 || bad "install with the user's own wallpaper failed"
[[ $(ls "$TD/backgrounds") == mine.png ]] || bad "the theme added its wallpaper next to the user's"
export HOME="$SAVED_HOME"
ok "the user's own wallpaper stays the only one"

# --windows-keys: opt-in, installed once, never by --full alone, removed by --uninstall.
export HOME="$T/winkeys"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr" "$HOME/.local/share/applications"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\nrequire("default.hypr.toggles")\n' > "$HOME/.config/hypr/hyprland.lua"
"$REPO/install.sh" --bar-widgets --no-restart >/dev/null 2>&1 || bad "plain install failed"
[[ ! -e $HOME/.config/hypr/orbital-keys-windows.lua ]] || bad "Windows keys installed without --windows-keys"
"$REPO/install.sh" --bar-widgets --windows-keys --no-restart >/dev/null 2>"$HOME/err" || { cat "$HOME/err"; bad "--windows-keys install failed"; }
"$REPO/install.sh" --bar-widgets --windows-keys --no-restart >/dev/null 2>&1 || bad "second --windows-keys install failed"
[[ -f $HOME/.config/hypr/orbital-keys-windows.lua ]] || bad "Windows keys file missing"
[[ $(grep -c 'orbital-keys-windows' "$HOME/.config/hypr/hyprland.lua") == 1 ]] || bad "Windows keys required twice"
WK="$HOME/.config/hypr/orbital-keys-windows.lua"
grep -q 'omarchy-shell orbital.notifications toggle' "$WK" || bad "Super+N does not toggle the bundled bell"
! grep -q 'jankeesvw' "$WK" || bad "Windows keys still reference the retired bell"
ok "Super+N toggles the bundled bell, no retired references"
"$REPO/install.sh" --uninstall --no-restart >/dev/null 2>&1 || bad "uninstall failed"
[[ ! -e $HOME/.config/hypr/orbital-keys-windows.lua ]] && ! grep -q 'orbital-keys-windows' "$HOME/.config/hypr/hyprland.lua" || bad "uninstall left the Windows keys"
export HOME="$SAVED_HOME"
ok "--windows-keys is opt-in, idempotent and removed by --uninstall"

# ---- notification bell: bundled plugin is the default, the retired third-party bell migrates once ----
# A system from the third-party era: legacy plugin installed, legacy bell in the bar, real archives on disk.
export HOME="$T/notif"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr" "$HOME/.local/share/applications" "$HOME/.local/state/omarchy/orbital-notifications" "$HOME/.local/state/omarchy-notification-center"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\nrequire("default.hypr.toggles")\n' > "$HOME/.config/hypr/hyprland.lua"
mkdir -p "$HOME/.config/omarchy/plugins/jankeesvw.notification-center"
printf '{"schemaVersion":1,"id":"jankeesvw.notification-center"}\n' > "$HOME/.config/omarchy/plugins/jankeesvw.notification-center/manifest.json"
jq '.bar.layout.right += [{id: "jankeesvw.notification-center"}]' "$HOME/.config/omarchy/shell.json" > "$HOME/.sj" && mv "$HOME/.sj" "$HOME/.config/omarchy/shell.json"
printf '{"v":1}\n' > "$HOME/.local/state/omarchy/orbital-notifications/archive.jsonl"
printf '{"legacy":true}\n' > "$HOME/.local/state/omarchy-notification-center/archive.jsonl"
: > "$HOME/omarchy-calls.log"
"$REPO/install.sh" --full --no-restart >/dev/null 2>"$HOME/err" || { cat "$HOME/err"; bad "full install over a legacy bell failed"; }
SJ2="$HOME/.config/omarchy/shell.json"
! grep -q 'jankeesvw' "$SJ2" || bad "legacy bell id survived in shell.json"
[[ $(jq -c '[.bar.layout.right[].id | select(. == "orbital.notifications")] | length' "$SJ2") == 1 ]] || bad "bundled bell missing/duplicated after migration"
[[ $(jq -r '.bar.layout.right[-1].id' "$SJ2") == orbital.notifications ]] || bad "bundled bell not last after migration"
[[ -d $HOME/.config/omarchy/plugins/orbital.notifications ]] || bad "bundled bell plugin not installed"
[[ ! -e $HOME/.config/omarchy/plugins/jankeesvw.notification-center ]] || bad "legacy plugin dir left behind"
! grep -q 'plugin add' "$HOME/omarchy-calls.log" || bad "installer fetched a plugin from the network"
grep -q 'plugin enable orbital.notifications' "$HOME/omarchy-calls.log" || bad "bundled bell never enabled"
[[ -f $HOME/.local/state/omarchy/orbital-notifications/archive.jsonl && -f $HOME/.local/state/omarchy-notification-center/archive.jsonl ]] || bad "migration touched user notification data"
"$REPO/install.sh" --full --no-restart >/dev/null 2>&1 || bad "second install over a migrated bell failed"
[[ $(jq -c '[.bar.layout[]?[]?.id | select(. == "orbital.notifications")] | length' "$SJ2") == 1 ]] || bad "migration not idempotent (bell duplicated)"
! grep -q 'jankeesvw' "$SJ2" || bad "legacy bell id came back on reinstall"
export HOME="$SAVED_HOME"
ok "legacy bell migrates to the bundled one exactly once; archives untouched; no network fetch"
# The standard path migrates too (there is no --full layout rewrite there).
export HOME="$T/notif-std"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr" "$HOME/.local/share/applications"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\nrequire("default.hypr.toggles")\n' > "$HOME/.config/hypr/hyprland.lua"
mkdir -p "$HOME/.config/omarchy/plugins/jankeesvw.notification-center"
printf '{"schemaVersion":1,"id":"jankeesvw.notification-center"}\n' > "$HOME/.config/omarchy/plugins/jankeesvw.notification-center/manifest.json"
jq '.bar.layout.right += [{id: "jankeesvw.notification-center"}]' "$HOME/.config/omarchy/shell.json" > "$HOME/.sj" && mv "$HOME/.sj" "$HOME/.config/omarchy/shell.json"
: > "$HOME/omarchy-calls.log"
"$REPO/install.sh" --bar-widgets --no-restart >/dev/null 2>"$HOME/err" || { cat "$HOME/err"; bad "standard install over a legacy bell failed"; }
! grep -q 'jankeesvw' "$HOME/.config/omarchy/shell.json" || bad "standard path left the legacy bell id"
[[ $(jq -c '[.bar.layout[]?[]?.id | select(. == "orbital.notifications")] | length' "$HOME/.config/omarchy/shell.json") == 1 ]] || bad "standard path did not map the bell exactly once"
grep -q 'plugin enable orbital.notifications' "$HOME/omarchy-calls.log" || bad "standard path never enabled the bundled bell"
export HOME="$SAVED_HOME"
ok "standard install maps the legacy bell without a --full rewrite"

# The guided flow runs only with a terminal. A Gum stub selects each displayed default so this
# exercises the real wizard and install transaction without driving an interactive user session.
export HOME="$T/wizard"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
cp "$REPO/scripts/test-gum-defaults.sh" "$T/bin/gum"
chmod +x "$T/bin/gum"
command -v script >/dev/null || bad "pseudo-terminal utility 'script' is required for the wizard test"
env -u ORBITAL_INSTALL_NO_WAIT script -qec "bash '$REPO/install.sh' --no-restart" /dev/null >"$HOME/wizard.log" 2>&1 \
  || { cat "$HOME/wizard.log"; bad "guided install with Gum defaults failed"; }
[[ $(jq -r .bar.id "$HOME/.config/omarchy/shell.json") == orbital.floating-bar ]] || bad "wizard did not apply the default Orbital bar"
[[ $(jq -c '[.bar.layout.right[0:5][].id]' "$HOME/.config/omarchy/shell.json") == '["orbital.tray","orbital.indicators","omarchy.network","omarchy.audio","orbital.power"]' && $(jq -c '[.bar.layout.right[-5:][].id]' "$HOME/.config/omarchy/shell.json") == '["orbital.keyboard","orbital.divider","orbital.clock","orbital.doctor","orbital.notifications"]' ]] || bad "wizard default did not apply the new right-hand bar layout"
[[ ! -f $HOME/theme-set.txt ]] || bad "wizard's default activated the theme without consent"
grep -q 'Installer.*complete\|Installation complete\|Installed' "$HOME/wizard.log" || bad "wizard install did not reach completion"
export ORBITAL_INSTALL_NO_WAIT=1 HOME="$SAVED_HOME"
ok "guided wizard uses defaults in a TTY and keeps theme activation separate"

# Upgrade: a previous Orbital install keeps the current bar and widgets unless the user
# explicitly asks for Orbital's layout. Same TTY wizard, Gum stub picks the defaults.
export HOME="$T/upgrade"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr" "$HOME/.local/state/omarchy"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
jq '.bar.id = "someone.floating-bar"' "$HOME/.config/omarchy/shell.json" > "$HOME/.sj" && mv "$HOME/.sj" "$HOME/.config/omarchy/shell.json"
printf '{"theme":"Tokyo Night","shell_backup":""}' > "$HOME/.local/state/omarchy/orbital-install.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
env -u ORBITAL_INSTALL_NO_WAIT script -qec "bash '$REPO/install.sh' --no-restart" /dev/null >"$HOME/upgrade.log" 2>&1 \
  || { cat "$HOME/upgrade.log"; bad "upgrade install with defaults failed"; }
[[ $(jq -r .bar.id "$HOME/.config/omarchy/shell.json") == someone.floating-bar ]] || bad "upgrade wizard changed the bar by default"
grep -q orbital <<<"$(jq -r '[.bar.layout[]?[]?.id] | join(" ")' "$HOME/.config/omarchy/shell.json")" && bad "upgrade wizard added Orbital widgets by default"
grep -q 'Installer.*complete\|Installation complete\|Installed' "$HOME/upgrade.log" || bad "upgrade install did not reach completion"
export ORBITAL_INSTALL_NO_WAIT=1 HOME="$SAVED_HOME"
ok "upgrade preserves the current bar and widgets by default"

# Upgrade with an explicit choice applies Orbital's bar and widgets.
export HOME="$T/upgrade-apply"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr" "$HOME/.local/state/omarchy"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
jq '.bar.id = "someone.floating-bar"' "$HOME/.config/omarchy/shell.json" > "$HOME/.sj" && mv "$HOME/.sj" "$HOME/.config/omarchy/shell.json"
printf '{"theme":"Tokyo Night","shell_backup":""}' > "$HOME/.local/state/omarchy/orbital-install.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
env -u ORBITAL_INSTALL_NO_WAIT ORBITAL_GUM_PICK='Apply Orbital bar and widgets' script -qec "bash '$REPO/install.sh' --no-restart" /dev/null >"$HOME/upgrade-apply.log" 2>&1 \
  || { cat "$HOME/upgrade-apply.log"; bad "upgrade install with explicit Orbital layout failed"; }
[[ $(jq -r .bar.id "$HOME/.config/omarchy/shell.json") == orbital.floating-bar ]] || bad "explicit Orbital layout did not switch the bar"
jq -e '[.bar.layout.left[]?.id] | index("orbital.dock")' "$HOME/.config/omarchy/shell.json" >/dev/null || bad "explicit Orbital layout did not place the dock"
jq -e '[.bar.layout.center[]?.id] | index("orbital.workspaces")' "$HOME/.config/omarchy/shell.json" >/dev/null || bad "explicit Orbital layout did not place workspaces"
export ORBITAL_INSTALL_NO_WAIT=1 HOME="$SAVED_HOME"
ok "upgrade applies the Orbital bar and widgets when explicitly chosen"

# Cancelling the wizard (Esc) changes nothing and says so.
export HOME="$T/cancel"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
cp "$HOME/.config/omarchy/shell.json" "$HOME/shell.before.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
env -u ORBITAL_INSTALL_NO_WAIT ORBITAL_GUM_EXIT=130 script -qec "bash '$REPO/install.sh' --no-restart" /dev/null >"$HOME/cancel.log" 2>&1 \
  || bad "cancelled wizard did not exit cleanly"
grep -q 'Installer cancelled; nothing was changed' "$HOME/cancel.log" || bad "cancel did not say nothing was changed"
cmp -s "$HOME/shell.before.json" "$HOME/.config/omarchy/shell.json" || bad "cancelled wizard touched shell.json"
[[ ! -e $HOME/.local/state/omarchy/orbital-install.json ]] || bad "cancelled wizard left install state behind"
export ORBITAL_INSTALL_NO_WAIT=1 HOME="$SAVED_HOME"
ok "cancelling the wizard changes nothing"

# orbital.bar was removed from the theme. An older install that still uses it must never be switched
# silently: non-interactive keeps it and warns, --migrate-bar and the wizard can move it.
legacy_home() {
  export HOME="$T/$1"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy/plugins/orbital.bar" "$HOME/.config/hypr" "$HOME/.local/state/omarchy"
  cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
  jq '.bar.id = "orbital.bar"' "$HOME/.config/omarchy/shell.json" > "$HOME/.sj" && mv "$HOME/.sj" "$HOME/.config/omarchy/shell.json"
  printf '{"theme":"Tokyo Night","shell_backup":""}' > "$HOME/.local/state/omarchy/orbital-install.json"
  printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
  echo '{}' > "$HOME/.config/omarchy/plugins/orbital.bar/manifest.json"
}
legacy_home legacy-keep
"$REPO/install.sh" --full --no-restart >"$HOME/out.log" 2>"$HOME/err.log" || { cat "$HOME/err.log"; bad "upgrade over orbital.bar failed"; }
[[ $(jq -r .bar.id "$HOME/.config/omarchy/shell.json") == orbital.bar ]] || bad "non-interactive upgrade silently switched the removed orbital.bar"
grep -q 'orbital.bar, which was removed from the Orbital theme' "$HOME/err.log" || bad "upgrade over orbital.bar did not warn"
grep -q -- '--migrate-bar' "$HOME/err.log" || bad "the warning does not say how to migrate"
ok "upgrade with bar.id=orbital.bar warns and keeps it (non-interactive)"
"$REPO/install.sh" --uninstall >/dev/null || bad "uninstall failed with a leftover orbital.bar"
[[ ! -e $HOME/.config/omarchy/plugins/orbital.bar ]] || bad "uninstall left the leftover orbital.bar"
ok "uninstall removes a leftover orbital.bar without error"
legacy_home legacy-migrate
"$REPO/install.sh" --full --no-restart --migrate-bar >/dev/null 2>"$HOME/err.log" || { cat "$HOME/err.log"; bad "--migrate-bar install failed"; }
[[ $(jq -r .bar.id "$HOME/.config/omarchy/shell.json") == orbital.floating-bar ]] || bad "--migrate-bar did not move to orbital.floating-bar"
ok "--migrate-bar moves a leftover orbital.bar to orbital.floating-bar"
legacy_home legacy-wizard-keep
env -u ORBITAL_INSTALL_NO_WAIT script -qec "bash '$REPO/install.sh' --no-restart" /dev/null >"$HOME/wizard.log" 2>&1 \
  || { cat "$HOME/wizard.log"; bad "wizard upgrade over orbital.bar failed"; }
[[ $(jq -r .bar.id "$HOME/.config/omarchy/shell.json") == orbital.bar ]] || bad "wizard default switched the removed orbital.bar"
grep -q 'removed from the Orbital theme' "$HOME/wizard.log" || bad "wizard did not say orbital.bar was removed"
ok "wizard defaults to keeping orbital.bar"
legacy_home legacy-wizard-migrate
env -u ORBITAL_INSTALL_NO_WAIT ORBITAL_GUM_PICK='Migrate to orbital.floating-bar' script -qec "bash '$REPO/install.sh' --no-restart" /dev/null >"$HOME/wizard.log" 2>&1 \
  || { cat "$HOME/wizard.log"; bad "wizard migration from orbital.bar failed"; }
[[ $(jq -r .bar.id "$HOME/.config/omarchy/shell.json") == orbital.floating-bar ]] || bad "wizard migration did not move to orbital.floating-bar"
ok "wizard can migrate orbital.bar to orbital.floating-bar"
export ORBITAL_INSTALL_NO_WAIT=1 HOME="$SAVED_HOME"

# ---- --workspaces orbital|spaces: optional tornikegomareli.spaces support ----
# Missing addon: --workspaces spaces must fail in checks() before touching anything and print manual install hint.
export HOME="$T/ws-missing"; rm -rf "$HOME"; mkdir -p "$HOME/.config/omarchy" "$HOME/.config/hypr"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
cp "$HOME/.config/omarchy/shell.json" "$HOME/shell.before.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
rc=0
ws_missing_out="$("$REPO/install.sh" --full --workspaces spaces --no-restart 2>&1)" || rc=$?
[[ $rc -ne 0 ]] || bad "--workspaces spaces succeeded without tornikegomareli.spaces installed"
grep -q 'omarchy plugin add https://github.com/tornikegomareli/omarchy-spaces' <<<"$ws_missing_out" || bad "missing manual install instructions for spaces"
! grep -q 'plugin add' "$HOME/omarchy-calls.log" 2>/dev/null || bad "installer attempted auto-install of spaces"
cmp -s "$HOME/shell.before.json" "$HOME/.config/omarchy/shell.json" || bad "missing-spaces failure touched shell.json"
[[ -z $(ls -A "$HOME/.config/omarchy/plugins" 2>/dev/null) ]] || bad "missing-spaces failure installed plugins"
ok "--workspaces spaces rejects missing addon cleanly without touching the system"

# --full --workspaces spaces with addon installed: places spaces, updates centerAnchor, disables omarchy.workspaces.
export HOME="$T/ws-spaces"; rm -rf "$HOME"
mkdir -p "$HOME/.config/omarchy/plugins/tornikegomareli.spaces" "$HOME/.config/hypr" "$HOME/.cache/spaces-favicons"
printf '{"schemaVersion":1,"id":"tornikegomareli.spaces","name":"Spaces"}\n' > "$HOME/.config/omarchy/plugins/tornikegomareli.spaces/manifest.json"
printf 'favicon\n' > "$HOME/.cache/spaces-favicons/example.ico"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
"$REPO/install.sh" --full --workspaces spaces --no-restart >/dev/null 2>"$HOME/err.log" || { cat "$HOME/err.log"; bad "--full --workspaces spaces failed"; }
SJ_WS="$HOME/.config/omarchy/shell.json"
[[ $(jq -c '[.bar.layout.center[].id]' "$SJ_WS") == '["tornikegomareli.spaces"]' ]] || bad "--full --workspaces spaces did not place spaces in center"
[[ $(jq -r '.bar.centerAnchor' "$SJ_WS") == tornikegomareli.spaces ]] || bad "--full --workspaces spaces did not set centerAnchor"
! jq -e '[.bar.layout[]?[]?.id] | any(. == "orbital.workspaces" or . == "omarchy.workspaces")' "$SJ_WS" >/dev/null || bad "conflicting workspace widget remained with spaces"
jq -e '.disabledPlugins | index("omarchy.workspaces") != null' "$SJ_WS" >/dev/null || bad "omarchy.workspaces not disabled with spaces"
[[ -x $HOME/.local/bin/orbital-workspace-provider ]] || bad "orbital-workspace-provider helper not installed"
! grep -q 'plugin add' "$HOME/omarchy-calls.log" || bad "installer called plugin add"
# Re-running --full without --workspaces preserves configured spaces.
"$REPO/install.sh" --full --no-restart >/dev/null 2>"$HOME/err.log" || { cat "$HOME/err.log"; bad "reinstall preserving spaces failed"; }
[[ $(jq -c '[.bar.layout.center[].id]' "$SJ_WS") == '["tornikegomareli.spaces"]' ]] || bad "reinstall dropped configured spaces"
ok "--full --workspaces spaces installs cleanly and is preserved on reinstall"

# --bar-widgets --workspaces spaces over an existing orbital.workspaces setup switches atomically without duplicates.
export HOME="$T/ws-bar-widgets"; rm -rf "$HOME"
mkdir -p "$HOME/.config/omarchy/plugins/tornikegomareli.spaces" "$HOME/.config/hypr"
printf '{"schemaVersion":1,"id":"tornikegomareli.spaces","name":"Spaces"}\n' > "$HOME/.config/omarchy/plugins/tornikegomareli.spaces/manifest.json"
cp /usr/share/omarchy/config/omarchy/shell.json "$HOME/.config/omarchy/shell.json"
printf 'require("default.hypr.omarchy")\n' > "$HOME/.config/hypr/hyprland.lua"
"$REPO/install.sh" --bar-widgets --no-restart >/dev/null
"$REPO/install.sh" --bar-widgets --workspaces spaces --no-restart >/dev/null 2>"$HOME/err.log" || { cat "$HOME/err.log"; bad "--bar-widgets --workspaces spaces failed"; }
[[ $(jq -c '[.bar.layout[]?[]?.id | select(. == "tornikegomareli.spaces" or . == "orbital.workspaces" or . == "omarchy.workspaces")]' "$HOME/.config/omarchy/shell.json") == '["tornikegomareli.spaces"]' ]] || bad "--bar-widgets --workspaces spaces left duplicate workspace widgets"
ok "--bar-widgets --workspaces spaces switches atomically without duplicates"

# Graceful fallback: spaces configured in shell.json but removed from disk -> falls back to orbital.workspaces with warning.
export HOME="$T/ws-spaces"
rm -rf "$HOME/.config/omarchy/plugins/tornikegomareli.spaces"
fb_err="$("$REPO/install.sh" --full --no-restart 2>&1)" || { echo "$fb_err"; bad "fallback install failed"; }
grep -q 'falling back to orbital.workspaces' <<<"$fb_err" || bad "fallback warning missing when spaces was removed from disk"
[[ $(jq -c '[.bar.layout.center[].id]' "$SJ_WS") == '["orbital.workspaces"]' ]] || bad "fallback did not restore orbital.workspaces"
[[ $(jq -r '.bar.centerAnchor' "$SJ_WS") == orbital.workspaces ]] || bad "fallback did not update centerAnchor to orbital.workspaces"
! jq -e 'has("disabledPlugins")' "$SJ_WS" >/dev/null || bad "fallback did not clean disabledPlugins"
ok "graceful fallback to orbital.workspaces when spaces was removed from disk"

# --uninstall removes ~/.local/bin/orbital-workspace-provider and preserves external spaces & ~/.cache/spaces-favicons.
mkdir -p "$HOME/.config/omarchy/plugins/tornikegomareli.spaces"
printf '{"schemaVersion":1,"id":"tornikegomareli.spaces","name":"Spaces"}\n' > "$HOME/.config/omarchy/plugins/tornikegomareli.spaces/manifest.json"
printf 'favicon\n' > "$HOME/.cache/spaces-favicons/example.ico"
# Re-install --full to also verify opt-in orbital-hyprtasking artifacts and uninstall preservation of external .so
"$REPO/install.sh" --full --no-restart >/dev/null 2>"$HOME/err.log" || { cat "$HOME/err.log"; bad "reinstall for hyprtasking check failed"; }
[[ -f $HOME/.config/hypr/orbital-hyprtasking.lua ]] || bad "install did not copy hypr/orbital-hyprtasking.lua"
[[ -x $HOME/.local/bin/orbital-hyprtasking ]] || bad "install did not install ~/.local/bin/orbital-hyprtasking"
! grep -q 'orbital-hyprtasking' "$HOME/.config/hypr/hyprland.lua" || bad "install enabled orbital-hyprtasking by default (must be opt-in)"
mkdir -p "$HOME/.local/share/orbital-hyprtasking"
printf 'external so\n' > "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
printf '{"enabled":false,"layout":"auto","hotkey":"SUPER + TAB","override_macos_tab":false}\n' > "$HOME/.local/state/omarchy/orbital-hyprtasking.json"
"$REPO/install.sh" --uninstall --no-restart >/dev/null
[[ ! -e $HOME/.local/bin/orbital-workspace-provider ]] || bad "uninstall left ~/.local/bin/orbital-workspace-provider"
[[ ! -e $HOME/.local/bin/orbital-hyprtasking ]] || bad "uninstall left ~/.local/bin/orbital-hyprtasking"
[[ ! -e $HOME/.config/hypr/orbital-hyprtasking.lua ]] || bad "uninstall left ~/.config/hypr/orbital-hyprtasking.lua"
[[ ! -e $HOME/.local/state/omarchy/orbital-hyprtasking.json ]] || bad "uninstall left ~/.local/state/omarchy/orbital-hyprtasking.json"
[[ -f $HOME/.local/share/orbital-hyprtasking/libhyprtasking.so ]] || bad "uninstall deleted external ~/.local/share/orbital-hyprtasking/libhyprtasking.so"
[[ -d $HOME/.config/omarchy/plugins/tornikegomareli.spaces ]] || bad "uninstall deleted third-party tornikegomareli.spaces"
[[ -f $HOME/.cache/spaces-favicons/example.ico ]] || bad "uninstall deleted ~/.cache/spaces-favicons"
ok "--uninstall removes orbital helpers/state and preserves external spaces, favicon cache, and libhyprtasking.so"
export HOME="$SAVED_HOME"

echo "ALL PASSED"
