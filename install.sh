#!/usr/bin/env bash
# Orbital installer: theme companions that `omarchy theme install` cannot ship.
#
#   omarchy theme install https://github.com/afmpjr/omarchy-orbital-theme   # the theme itself
#   ./install.sh [options]   # guided Omarchy wizard; Enter accepts defaults and Esc goes back
#   ./install.sh --uninstall
#
#   --full  also reproduces the author's desktop: Orbital floating bar (bottom, half-size gap),
#           dock left / workspaces center / tray, indicators, network, audio, power, keyboard, divider, clock, doctor, notifications right
#           (Bluetooth, omasettings, omaplug, and elsewhen move off the bar into the Tray Quick access drawer),
#           Super+S launcher binding,
#           (--refresh-theme overwrites the theme copy in themes/orbital, --theme-dir DIR keeps that copy elsewhere and links to it),
#           (--windows-keys adds Windows-style shortcuts, opt-in and never part of --full; see hypr/orbital-keys-windows.lua),
#           (--keep-bar keeps the bar you already use instead of switching to orbital.floating-bar),
#           (--migrate-bar moves a leftover orbital.bar (removed from the theme) to orbital.floating-bar),
#           (--workspaces orbital|spaces chooses the workspace widget: built-in orbital.workspaces or external tornikegomareli.spaces),
#           4-finger touchpad swipe switches workspaces (--no-gestures skips it),
#           frees Ctrl+Enter in Ghostty (--fix-terminal-shortcuts does only that), 8/12 window gaps, text size 10, keyboard layout widget + Alt+Shift and default dock pins. Your shell.json is backed up first.
#
# The theme ships one bar, orbital.floating-bar. The old orbital.bar plugin was removed; an install
# that still uses it keeps it (with a warning) unless you migrate with --migrate-bar or in the wizard.
#
# Upgrades keep what you have. When a previous Orbital install is detected (the install state file,
# the settings plugin, or the theme copy), the guided wizard defaults to keeping the current bar
# and widgets; applying Orbital's bar and widgets is an explicit choice. Fresh installs keep the
# current guided flow, which defaults to the Orbital bar and widgets.
#
# All or nothing. Every problem that can be found without touching the system is found first and
# reported together; anything that goes wrong while applying is rolled back to the exact previous
# state and reported. The shell is only restarted, and the install only declared done, after a
# verification pass reads the real state back and finds every promised plugin enabled and placed.
#
# Idempotent. Never edits shell.json by hand (uses `omarchy plugin enable`),
# backs up anything it replaces OUTSIDE the plugins folder (the shell scans it).
set -euo pipefail

export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CFG="$HOME/.config"
PLUGINS="$CFG/omarchy/plugins"
BACKUPS="$CFG/omarchy/plugin-backups"
BASE="$HOME/.local/state/omarchy/orbital-accent-base"
THEME_DIR="$CFG/omarchy/themes/orbital"
STATE="$HOME/.local/state/omarchy/orbital-install.json"
HYPR="$CFG/hypr"
DROPIN="$CFG/systemd/user/omarchy-crash-watch.service.d"
SJ="$CFG/omarchy/shell.json"
MARK='require("hypr.orbital") -- orbital'
STAMP="$(date +%Y%m%dT%H%M%S)"

OVERLAYS=(orbital.launcher orbital.account orbital.appearance orbital.worldclock orbital.crash orbital.settings orbital.run)
LIBS=(orbital.ui)
WIDGETS=("orbital.dock:left" "orbital.workspaces:center" "orbital.keyboard:right" "orbital.clock:right")
EXTRA_WIDGETS=(orbital.divider)
CLONED_WIDGETS=(orbital.tray orbital.indicators orbital.power)
DOCTOR_ID="orbital.doctor"
# service+overlay, not a bar widget: bundled because it is part of the Orbital lock screen.
LOCKSCREEN=(orbital.lockscreen)
BAR_IDS=(orbital.floating-bar)
# Removed from the theme (superseded by orbital.floating-bar). Only ever met as a leftover of an
# older install: warned about on upgrade, and removed by --uninstall.
REMOVED_BAR_ID="orbital.bar"
SPACES_ID="tornikegomareli.spaces"
SPACES_REPO_URL="https://github.com/tornikegomareli/omarchy-spaces"
WIZARD_ASKED_BAR=0

DRY=0 RESTART=1 BAR=0 UNINSTALL=0 FULL=0 APPLY_LAYOUT=0 KBLAYOUTS='' LAUNCHER_KEY=1 ALT_SHIFT=1 GESTURES=1 KEEP_BAR=0 MIGRATE_BAR=0 WINDOWS_KEYS=0 REFRESH_THEME=0 THEME_TARGET='' TERM_FIX=0 ACTIVATE_THEME=0 DOCTOR=1
WORKSPACES_ARG='' WS_PROVIDER='orbital.workspaces' WS_FALLBACK=0
while (( $# )); do
  a=$1; shift
  case $a in
    --dry-run) DRY=1 ;; --no-restart) RESTART=0 ;; --bar-widgets) BAR=1 ;; --full) FULL=1; BAR=1; APPLY_LAYOUT=1 ;;
    --no-launcher-key) LAUNCHER_KEY=0 ;; --no-alt-shift) ALT_SHIFT=0 ;; --no-gestures) GESTURES=0 ;; --keep-bar) KEEP_BAR=1 ;; --migrate-bar) MIGRATE_BAR=1 ;; --windows-keys) WINDOWS_KEYS=1 ;; --refresh-theme) REFRESH_THEME=1 ;;
    --doctor) DOCTOR=1 ;; --no-doctor) DOCTOR=0 ;;
    --workspaces) WORKSPACES_ARG="${1:?--workspaces needs orbital or spaces}"; shift ;;
    --theme-dir) THEME_TARGET="${1:?--theme-dir needs a folder}"; shift ;; --fix-terminal-shortcuts) TERM_FIX=1 ;;
    --keyboard-layouts) KBLAYOUTS="${1:?--keyboard-layouts needs a list, e.g. us,br}"; shift ;; --uninstall) UNINSTALL=1 ;;
    --setup) exec "$REPO/bin/orbital-setup" ;;
    # The header comment is the help text: print the block of '#' lines under the shebang.
    -h|--help) awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "$0"; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

if [[ -n $WORKSPACES_ARG ]]; then
  case "$WORKSPACES_ARG" in
    orbital|orbital.workspaces) WORKSPACES_ARG="orbital.workspaces" ;;
    spaces|tornikegomareli.spaces) WORKSPACES_ARG="$SPACES_ID" ;;
    *) echo "invalid --workspaces value: $WORKSPACES_ARG (expected orbital or spaces)" >&2; exit 2 ;;
  esac
fi

say() { echo "==> $*"; }
nap() { [[ ${ORBITAL_INSTALL_NO_WAIT:-} == 1 ]] || sleep "$1"; }  # tests skip the waits
run() { if (( DRY )); then echo "    [dry-run] $*"; else "$@"; fi; }

wizard_header() {
  local active=$1 i marker
  local -a labels=("Install profile" "Bar" "Extras" "Keyboard" "Theme files" "Review")
  printf 'Orbital installer\n'
  for i in "${!labels[@]}"; do
    if (( i < active )); then marker='[✓]'
    elif (( i == active )); then marker='[>]'
    else marker='[ ]'; fi
    printf '%s %s\n' "$marker" "${labels[$i]}"
  done
  printf '\nStep %d of %d · Enter continues · Esc goes back\n' "$((active + 1))" "${#labels[@]}"
}

wizard_select() {
  local header=$1 selected=$2; shift 2
  gum choose --height 8 --header "$header" --selected "$selected" "$@"
}

guided_setup() {
  local step=0 choice status default_profile layout_default selected
  local UPGRADE=0
  orbital_detected && UPGRADE=1
  local -a selected_args=()
  local -a full_options=('Super+S launcher' 'Alt+Shift layout switching' '4-finger workspace gestures' 'Free Ctrl+Enter in Ghostty' 'Health diagnostics (orbital.doctor)')
  local -a standard_options=('Windows-style shortcuts' 'Free Ctrl+Enter in Ghostty' 'Health diagnostics (orbital.doctor)')

  if ! command -v gum >/dev/null 2>&1; then
    echo "This guided installer needs gum (included with Omarchy)." >&2
    return 1
  fi

  if removed_bar_in_use && (( ! MIGRATE_BAR && ! KEEP_BAR )); then
    choice="$(wizard_select "$(printf 'Your bar is %s, which was removed from the Orbital theme.\nIt is superseded by orbital.floating-bar.' "$REMOVED_BAR_ID")" \
      'Keep my current bar for now' \
      'Keep my current bar for now' 'Migrate to orbital.floating-bar')" && status=0 || status=$?
    (( status == 0 )) || return 130
    WIZARD_ASKED_BAR=1
    if [[ $choice == 'Migrate to orbital.floating-bar' ]]; then MIGRATE_BAR=1; else KEEP_BAR=1; fi
  fi

  while (( step < 6 )); do
    local header
    header="$(wizard_header "$step")"
    case $step in
      0)
        default_profile='Standard (Orbital bar and widgets)'
        (( FULL )) && default_profile='Full desktop'
        if (( UPGRADE )) && (( ! FULL )); then default_profile='Standard (keep current bar and widgets)'; fi
        choice="$(wizard_select "$header" "$default_profile" \
          'Standard (Orbital bar and widgets)' 'Standard (keep current bar and widgets)' 'Full desktop')" && status=0 || status=$?
        if (( status != 0 )); then (( step > 0 )) && ((step--)) || return 130; continue; fi
        if [[ $choice == 'Full desktop' ]]; then FULL=1; BAR=1; APPLY_LAYOUT=1
        else FULL=0; BAR=1; APPLY_LAYOUT=0; fi
        ;;
      1)
        if (( FULL )); then
          default_profile='Use Orbital floating bar'
          if (( UPGRADE )) || (( KEEP_BAR )); then default_profile='Keep my current bar'; fi
          choice="$(wizard_select "$header" "$default_profile" \
            'Use Orbital floating bar' 'Keep my current bar')" && status=0 || status=$?
        if (( status != 0 )); then ((step--)); continue; fi
          if [[ $choice == 'Keep my current bar' ]]; then KEEP_BAR=1; else KEEP_BAR=0; fi
          BAR=1; APPLY_LAYOUT=1
        elif (( UPGRADE )); then
          default_profile='Keep current bar and skip widgets'
          (( KEEP_BAR && BAR )) && default_profile='Keep current bar and add Orbital widgets'
          choice="$(wizard_select "$header" "$default_profile" \
            'Keep current bar and skip widgets' 'Keep current bar and add Orbital widgets' 'Apply Orbital bar and widgets')" && status=0 || status=$?
        if (( status != 0 )); then ((step--)); continue; fi
          case $choice in
            'Apply Orbital bar and widgets') BAR=1; KEEP_BAR=0; APPLY_LAYOUT=1 ;;
            'Keep current bar and add Orbital widgets') BAR=1; KEEP_BAR=1; APPLY_LAYOUT=0 ;;
            *) BAR=0; KEEP_BAR=1; APPLY_LAYOUT=0 ;;
          esac
        else
          default_profile='Install Orbital bar and widgets'
          (( KEEP_BAR )) && default_profile='Keep current bar and add Orbital widgets'
          (( ! BAR && KEEP_BAR )) && default_profile='Keep current bar and skip widgets'
          choice="$(wizard_select "$header" "$default_profile" \
            'Install Orbital bar and widgets' 'Keep current bar and add Orbital widgets' 'Keep current bar and skip widgets')" && status=0 || status=$?
        if (( status != 0 )); then ((step--)); continue; fi
          case $choice in
            'Install Orbital bar and widgets') BAR=1; KEEP_BAR=0; APPLY_LAYOUT=1 ;;
            'Keep current bar and add Orbital widgets') BAR=1; KEEP_BAR=1; APPLY_LAYOUT=0 ;;
            *) BAR=0; KEEP_BAR=1; APPLY_LAYOUT=0 ;;
          esac
        fi
        ;;
      2)
        if (( FULL )); then
          selected=''
          (( LAUNCHER_KEY )) && selected+="${selected:+,}Super+S launcher"
          (( ALT_SHIFT )) && selected+="${selected:+,}Alt+Shift layout switching"
          (( GESTURES )) && selected+="${selected:+,}4-finger workspace gestures"
          (( TERM_FIX )) && selected+="${selected:+,}Free Ctrl+Enter in Ghostty"
          (( DOCTOR )) && selected+="${selected:+,}Health diagnostics (orbital.doctor)"
          selected_args=(); [[ -n $selected ]] && selected_args=(--selected "$selected")
          choice="$(gum choose --no-limit --height 9 --header "$header" "${selected_args[@]}" "${full_options[@]}")" && status=0 || status=$?
        if (( status != 0 )); then ((step--)); continue; fi
          grep -qxF 'Super+S launcher' <<<"$choice"; LAUNCHER_KEY=$?
          grep -qxF 'Alt+Shift layout switching' <<<"$choice"; ALT_SHIFT=$?
          grep -qxF '4-finger workspace gestures' <<<"$choice"; GESTURES=$?
          grep -qxF 'Free Ctrl+Enter in Ghostty' <<<"$choice"; TERM_FIX=$?
          grep -qxF 'Health diagnostics (orbital.doctor)' <<<"$choice"; DOCTOR=$?
          (( LAUNCHER_KEY == 0 )) && LAUNCHER_KEY=1 || LAUNCHER_KEY=0
          (( ALT_SHIFT == 0 )) && ALT_SHIFT=1 || ALT_SHIFT=0
          (( GESTURES == 0 )) && GESTURES=1 || GESTURES=0
          (( TERM_FIX == 0 )) && TERM_FIX=1 || TERM_FIX=0
          (( DOCTOR == 0 )) && DOCTOR=1 || DOCTOR=0
        else
          selected=''
          (( WINDOWS_KEYS )) && selected='Windows-style shortcuts'
          (( TERM_FIX )) && selected+="${selected:+,}Free Ctrl+Enter in Ghostty"
          (( DOCTOR )) && selected+="${selected:+,}Health diagnostics (orbital.doctor)"
          selected_args=(); [[ -n $selected ]] && selected_args=(--selected "$selected")
          choice="$(gum choose --no-limit --height 7 --header "$header" "${selected_args[@]}" "${standard_options[@]}")" && status=0 || status=$?
        if (( status != 0 )); then ((step--)); continue; fi
          grep -qxF 'Windows-style shortcuts' <<<"$choice"; WINDOWS_KEYS=$?
          grep -qxF 'Free Ctrl+Enter in Ghostty' <<<"$choice"; TERM_FIX=$?
          grep -qxF 'Health diagnostics (orbital.doctor)' <<<"$choice"; DOCTOR=$?
          (( WINDOWS_KEYS == 0 )) && WINDOWS_KEYS=1 || WINDOWS_KEYS=0
          (( TERM_FIX == 0 )) && TERM_FIX=1 || TERM_FIX=0
          (( DOCTOR == 0 )) && DOCTOR=1 || DOCTOR=0
        fi
        ;;
      3)
        if (( FULL && ALT_SHIFT )); then
          layout_default="$KBLAYOUTS"
          if [[ -z $layout_default && -f $HYPR/input.lua ]]; then
            layout_default="$(grep -E '^[[:space:]]*kb_layout[[:space:]]*=' "$HYPR/input.lua" | head -1 | sed -E 's/.*=[[:space:]]*"([^"]*)".*/\1/' || true)"
          fi
          [[ -n $layout_default ]] || layout_default=us
          KBLAYOUTS="$(gum input --header "$header" --prompt 'Keyboard layouts> ' --value "$layout_default" --placeholder 'us,br')" && status=0 || status=$?
        if (( status != 0 )); then ((step--)); continue; fi
        fi
        ;;
      4)
        if [[ -n $THEME_TARGET ]]; then layout_default=$THEME_TARGET
        else layout_default=$THEME_DIR; fi
        choice="$(wizard_select "$header" 'Keep existing theme files' 'Keep existing theme files' 'Refresh existing theme files')" && status=0 || status=$?
        if (( status != 0 )); then ((step--)); continue; fi
        (( REFRESH_THEME=0 )); [[ $choice == 'Refresh existing theme files' ]] && REFRESH_THEME=1
        THEME_TARGET="$(gum input --header 'Theme file location · Enter keeps the default · Esc goes back' --prompt 'Path> ' --value "$layout_default")" && status=0 || status=$?
        if (( status != 0 )); then ((step--)); continue; fi
        THEME_TARGET="${THEME_TARGET/#\~/$HOME}"
        ;;
      5)
        local profile_text bar_text extras_text
        if (( FULL )); then profile_text='Full desktop'; else profile_text='Standard'; fi
        if (( KEEP_BAR )); then bar_text='Keep current bar'; elif (( BAR )); then bar_text='Orbital floating bar and widgets'; else bar_text='No bar changes'; fi
        extras_text=''
        (( WINDOWS_KEYS )) && extras_text+='Windows shortcuts, '
        (( TERM_FIX )) && extras_text+='Ghostty Ctrl+Enter, '
        (( FULL && LAUNCHER_KEY )) && extras_text+='Super+S, '
        (( FULL && ALT_SHIFT )) && extras_text+='Alt+Shift keyboard switching, '
        (( FULL && GESTURES )) && extras_text+='workspace gestures, '
        extras_text="${extras_text%, }"; [[ -n $extras_text ]] || extras_text='None'
        gum style --border rounded --padding '1 2' --border-foreground 212 \
          "Profile: $profile_text" "Bar: $bar_text" "Extras: $extras_text" \
          "Theme files: $THEME_TARGET" "Refresh: $([[ $REFRESH_THEME == 1 ]] && echo yes || echo no)" \
          'Choose separately whether Orbital should become the active theme'
        default_activation='Install and keep current theme'
        (( ACTIVATE_THEME )) && default_activation='Install and activate Orbital'
        choice="$(wizard_select "$header" "$default_activation" \
          'Install and activate Orbital' 'Install and keep current theme' 'Go back and edit')" && status=0 || status=$?
        if (( status != 0 )); then ((step--)); continue; fi
        case $choice in
          'Install and activate Orbital') ACTIVATE_THEME=1; return 0 ;;
          'Install and keep current theme') ACTIVATE_THEME=0; return 0 ;;
          *) ((step--)); continue ;;
        esac
        ;;
    esac
    ((step++))
  done
}

run_install_phase() {
  local title=$1 function=$2 index=$3 total=$4
  say "Step $index/$total: $title"
  if "$function"; then
    if [[ -t 1 ]] && command -v gum >/dev/null 2>&1; then gum style --foreground 42 "  ✓ $title complete"
    else printf '  [✓] %s complete\n' "$title"; fi
  else
    if [[ -t 1 ]] && command -v gum >/dev/null 2>&1; then gum style --foreground 196 "  ✗ $title failed"
    else printf '  [!] %s failed\n' "$title"; fi
    return 1
  fi
}
# Does your own Hyprland config (every .lua except Orbital'"'"'s own files) already have a live line matching this
# ERE? Used to adopt what you already have instead of loading a second copy of it.
user_hypr_has() {
  local f d dirs=("$HYPR")
  # dotfiles setups symlink hyprland.lua and keep the rest (e.g. a keybindings/ folder) next to the real file
  [[ -e $HYPR/hyprland.lua ]] && dirs+=("$(dirname "$(readlink -f "$HYPR/hyprland.lua")")")
  for d in "${dirs[@]}"; do
    for f in "$d"/*.lua "$d"/*/*.lua; do
      [[ -f $f ]] || continue
      case ${f##*/} in orbital.lua|orbital-*.lua) continue ;; esac
      grep -E "$1" "$f" 2>/dev/null | grep -vqE '^[[:space:]]*--' && return 0
    done
  done
  return 1
}
have_omarchy() { command -v omarchy >/dev/null 2>&1; }
# A previous Orbital install leaves the state file behind; even without it, the settings plugin
# or the theme copy means Orbital was installed here before. Upgrades default to preserving the
# current bar and widgets (see guided_setup); only an explicit choice applies Orbital's layout.
orbital_detected() {
  [[ -f $STATE || -d $PLUGINS/orbital.settings || -d $THEME_DIR ]]
}
# orbital.bar was removed from the theme. An older install may still have it as the bar in use:
# never switch that silently. The wizard asks; without a terminal the current bar is kept and the
# user is told how to migrate.
removed_bar_in_use() {
  [[ -f $SJ ]] && [[ $(jq -r '.bar.id // ""' "$SJ" 2>/dev/null || true) == "$REMOVED_BAR_ID" ]]
}
handle_removed_bar() {
  removed_bar_in_use || return 0
  # In the wizard, picking Orbital's bar after keeping the old one is an explicit migration.
  (( WIZARD_ASKED_BAR && ! KEEP_BAR )) && MIGRATE_BAR=1
  if (( MIGRATE_BAR )); then
    KEEP_BAR=0
    echo "==> $REMOVED_BAR_ID was removed from the theme; migrating your bar to orbital.floating-bar."
    return 0
  fi
  KEEP_BAR=1
  echo "==> Warning: your bar is $REMOVED_BAR_ID, which was removed from the Orbital theme" \
       "(superseded by orbital.floating-bar; it did not load on current shells)." >&2
  echo "    Keeping your current bar. To move to orbital.floating-bar, run: ./install.sh --migrate-bar" >&2
}
problem() { PROBLEMS+=("$1"); echo "    ! $1" >&2; }
warn() { WARNINGS+=("$1"); }

# ---------------------------------------------------------------------------------------------
# Transaction: snapshot what we are about to change, and put it back if anything fails.
# ORBITAL_FAIL_AT is a test hook (scripts/test-install.sh) that fails one named step on purpose.
# ---------------------------------------------------------------------------------------------
PROBLEMS=(); WARNINGS=(); UNDO=(); TOUCHED_SHELL_JSON=0; DONE=0
SNAP=""
trip() { [[ ${ORBITAL_FAIL_AT:-} == "$1" ]]; }

ensure_dir() { # mkdir -p, remembering whether we were the ones who created it
  local d=$1
  if (( DRY )); then echo "    [dry-run] mkdir -p $d"; return 0; fi
  [[ -d $d ]] && return 0
  snapshot "$d"
  mkdir -p "$d"
}
snapshot() { # remember <path>: enough to restore it byte for byte, including "it did not exist"
  local f=$1
  (( DRY )) && return 0
  if [[ -e $f ]]; then mkdir -p "$SNAP$(dirname "$f")"; cp -a "$f" "$SNAP$f"
  else mkdir -p "$SNAP$(dirname "$f")"; : > "$SNAP$f.absent"; fi
  UNDO+=("$f")
}
rollback() { # newest first; every step is best effort, and every failure to undo is reported
  local f i
  if (( TOUCHED_SHELL_JSON )) && have_omarchy; then
    stop_shell   # the running shell rewrites shell.json from memory, so it must be down while we restore
  fi
  for (( i = ${#UNDO[@]} - 1; i >= 0; i-- )); do
    f=${UNDO[i]}
    if [[ -f $SNAP$f.absent ]]; then                       # it did not exist before: take it away again
      rm -rf "$f" 2>/dev/null || echo "    ! could not remove $f" >&2
    elif [[ -e $SNAP$f ]]; then
      rm -rf "$f" 2>/dev/null || true                       # cp -a into an existing dir would nest, not replace
      mkdir -p "$(dirname "$f")"
      cp -a "$SNAP$f" "$f" 2>/dev/null || echo "    ! could not restore $f" >&2
    fi
  done
  if (( TOUCHED_SHELL_JSON )) && have_omarchy; then
    restart_shell_wait
    omarchy plugin list >/dev/null 2>&1 || echo "    ! the shell did not come back; run 'omarchy restart shell'" >&2
  fi
}
report_failure() {
  echo >&2
  echo "==> Installation failed. Nothing was applied: every change was rolled back." >&2
  local p
  for p in "${PROBLEMS[@]}"; do echo "    - $p" >&2; done
  if (( ${#WARNINGS[@]} )); then
    echo "    (not the cause, but worth knowing:)" >&2
    for p in "${WARNINGS[@]}"; do echo "    - $p" >&2; done
  fi
  echo "    Your desktop is the way it was before. Fix the problems above and run ./install.sh again." >&2
}
cleanup() { [[ -n $SNAP && -d $SNAP ]] && rm -rf "$SNAP"; }
on_exit() {
  local rc=$?
  if (( rc != 0 && ! DONE && ${#UNDO[@]} )); then rollback; fi
  cleanup
  exit $rc
}

# A require without its file is a hard Hyprland error ("module not found"), and it takes the
# whole config down with it. The generated orbital-keyboard.lua is the usual victim: deleted by
# hand, replaced by a dotfiles sync, or never written because the user has no Ghostty config.
reconcile_hypr_requires() {
  (( DRY )) && return 0
  [[ -f $HYPR/hyprland.lua ]] || return 0
  local mod re="" dangling=()
  for mod in orbital orbital-gaps orbital-bindings orbital-gestures orbital-keys-windows orbital-keyboard orbital-hyprtasking; do
    if grep -qF "hypr.$mod\")" "$HYPR/hyprland.lua" && [[ ! -f $HYPR/$mod.lua ]]; then
      dangling+=("$mod"); re="${re:+$re|}$mod"
    fi
  done
  (( ${#dangling[@]} )) || return 0
  sed -i --follow-symlinks -E "/require\(\"hypr\.($re)\"\)/d" "$HYPR/hyprland.lua" \
    || { problem "could not remove the require(s) whose file is missing (${dangling[*]}) from $HYPR/hyprland.lua"; return 1; }
  say "Removed require(s) whose file is missing: ${dangling[*]}"
  echo "    (that part of the theme is off; re-run install.sh to get it back)"
}

# Remember enough for a future --uninstall to leave nothing behind: the theme
# active before Orbital (this script never switches themes itself) and the
# shell.json backup this run made, if any. Written only on success, so a failed
# install never leaves a state file behind (no rollback entry needed).
record_install_state() {
  local theme="" bak=""
  (( DRY )) && return 0
  theme="$(omarchy theme current 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' || true)"
  [[ -f $SJ.bak-orbital-$STAMP ]] && bak="$SJ.bak-orbital-$STAMP"
  ensure_dir "$(dirname "$STATE")" || { warn "could not create $(dirname "$STATE"); --uninstall will ask instead of defaulting"; return 0; }
  jq -n --arg theme "$theme" --arg bak "$bak" '{theme: $theme, shell_backup: $bak}' > "$STATE" \
    || warn "could not record the install state; --uninstall will ask instead of defaulting"
}

default_theme() { # $1 = recorded theme: it, or Tokyo Night when there is none
  if [[ -n ${1:-} ]]; then printf '%s\n' "$1"; else printf 'Tokyo Night\n'; fi
}

text_prompt_choice() { # $1 = recorded default; stdout: the chosen theme (never empty)
  local recorded="$1" def="" choice="" i
  local -a themes=()
  while IFS= read -r line; do
    line="$(sed 's/^[[:space:]]*//;s/[[:space:]]*$//' <<<"$line")"
    [[ -n $line && ${line,,} != orbital ]] && themes+=("$line")
  done < <(omarchy theme list 2>/dev/null)
  if (( ${#themes[@]} == 0 )); then default_theme "$recorded"; return 0; fi
  def="$recorded"
  { [[ -n $def ]] && printf '%s\n' "${themes[@]}" | grep -qxF "$def"; } || def=""
  [[ -n $def ]] || def="$(printf '%s\n' "${themes[@]}" | grep -xF "Tokyo Night" || true)"
  [[ -n $def ]] || def="${themes[0]}"
  say "Pick the theme to keep (Orbital is being removed):" >&2
  for i in "${!themes[@]}"; do
    if [[ ${themes[$i]} == "$def" ]]; then echo "    $((i + 1))) ${themes[$i]}  <-- default (Enter keeps it)" >&2;
    else echo "    $((i + 1))) ${themes[$i]}" >&2; fi
  done
  while true; do
    read -r -p "Theme number [$def]: " choice || { printf '%s\n' "$def"; return 0; }
    [[ -z $choice ]] && { printf '%s\n' "$def"; return 0; }
    if [[ $choice =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#themes[@]} )); then
      printf '%s\n' "${themes[$((choice - 1))]}"; return 0
    fi
    echo "Pick 1-${#themes[@]} (Enter keeps $def)." >&2
  done
}

choose_replacement_theme() { # stdout: theme name (possibly empty = nothing to replace)
  local recorded="" cur=""
  recorded="$(jq -r '.theme // ""' "$STATE" 2>/dev/null || true)"
  # 1. the visual picker, when a human is present to see it
  if [[ -t 0 && -t 1 ]] && (( ! DRY )) && [[ ${ORBITAL_INSTALL_NO_WAIT:-} != 1 ]] \
    && command -v omarchy-theme-switcher >/dev/null 2>&1; then
    say "Pick the theme to keep (visual switcher; Esc falls back to a text list)" >&2
    omarchy-theme-switcher >/dev/null 2>&1 || true
    cur="$(omarchy theme current 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' || true)"
    if [[ -n $cur && ${cur,,} != orbital ]]; then printf '%s\n' "$cur"; return 0; fi
  fi
  # 2. numbered text list (pipe-friendly; EOF answers the default)
  if [[ ${ORBITAL_INSTALL_NO_WAIT:-} != 1 ]]; then
    text_prompt_choice "$recorded" && return 0
  fi
  # 3. silent default for scripts and suites
  default_theme "$recorded"
}

restore_shell_json() {
  local bak="" sj="$SJ" ans=""
  bak="$(jq -r '.shell_backup // ""' "$STATE" 2>/dev/null || true)"
  [[ -f $bak ]] || bak=""
  if [[ -z $bak ]]; then
    bak="$(grep -L orbital "$sj".bak-orbital-* 2>/dev/null | sort | head -1 || true)"
  fi
  if [[ -z $bak ]]; then
    say "shell.json is not reverted automatically; restore a backup: $CFG/omarchy/shell.json.bak-orbital-*"
    return 0
  fi
  cp "$sj" "$sj.pre-uninstall-$STAMP" 2>/dev/null || true
  if [[ -t 0 ]] && (( ! DRY )) && [[ ${ORBITAL_INSTALL_NO_WAIT:-} != 1 ]]; then
    read -r -p "Restore shell.json from $bak? [Y/n] " ans || ans=""
    if [[ $ans =~ ^[Nn] ]]; then
      say "shell.json left as is (yours is saved at $sj.pre-uninstall-$STAMP)"
      return 0
    fi
  fi
  if (( DRY )); then echo "    [dry-run] restore shell.json from $bak"; return 0; fi
  cp "$bak" "$sj" && say "shell.json restored from $bak (previous saved at $sj.pre-uninstall-$STAMP)" \
    || warn "could not restore shell.json from $bak; do it by hand"
}

uninstall() {
  say "Removing Orbital plugins, Hyprland hook and crash drop-in"
  for id in "${OVERLAYS[@]}" "${LIBS[@]}" "${BAR_IDS[@]}" "$REMOVED_BAR_ID" "${EXTRA_WIDGETS[@]}" "${WIDGETS[@]%%:*}" "${CLONED_WIDGETS[@]}" "${LOCKSCREEN[@]}" "$NOTIF_ID" "$DOCTOR_ID"; do
    have_omarchy && run omarchy plugin disable "$id" 2>/dev/null || true
    run rm -rf "$PLUGINS/$id"
  done
  # The retired third-party bell: disabled and removed if a previous era left it behind.
  have_omarchy && run omarchy plugin disable "$LEGACY_NOTIF_ID" 2>/dev/null || true
  run rm -rf "$PLUGINS/$LEGACY_NOTIF_ID"
  [[ -f $CFG/ghostty/config ]] && run sed -i --follow-symlinks '/^# orbital-shortcuts/,/^# orbital-shortcuts end/d' "$CFG/ghostty/config"
  # Take the require() lines out first: Hyprland reloads when a file it loads disappears, and a
  # require without its file is a hard config error. Only what this installer put there is removed:
  # symlinks and a keyboard file you wrote yourself stay, and so do the require lines that go with them.
  [[ -f $HYPR/hyprland.lua ]] && run sed -i --follow-symlinks '/-- orbital$/d' "$HYPR/hyprland.lua"
  local f
  for f in orbital orbital-gaps orbital-bindings orbital-gestures orbital-keys-windows orbital-hyprtasking; do
    [[ -L $HYPR/$f.lua ]] || run rm -f "$HYPR/$f.lua"
  done
  if [[ ! -L $HYPR/orbital-keyboard.lua ]] && grep -qs 'generated by orbital install.sh' "$HYPR/orbital-keyboard.lua"; then
    run rm -f "$HYPR/orbital-keyboard.lua"
  elif [[ -e $HYPR/orbital-keyboard.lua ]]; then
    echo "    Keeping $HYPR/orbital-keyboard.lua (yours, not generated by this installer)"
  fi
  run rm -f "$DROPIN/orbital.conf"
  run rm -f "$HOME/.local/state/omarchy/orbital-widgets-lock"
  run rm -f "$HOME/.local/state/omarchy/orbital-hyprtasking.json"
  run rm -f "$HOME/.local/share/applications/orbital-settings.desktop"
  run rm -f "$HOME/.local/bin/orbital-audio"
  run rm -f "$HOME/.local/bin/orbital-workspace-provider"
  run rm -f "$HOME/.local/bin/orbital-hyprtasking"
  # Never delete external third-party tornikegomareli.spaces, ~/.cache/spaces-favicons,
  # or ~/.local/share/orbital-hyprtasking/libhyprtasking.so.
  # Complete removal: switch themes, drop the Orbital copy, put shell.json back.
  if [[ -d $THEME_DIR ]] || omarchy theme list 2>/dev/null | grep -qi '^orbital$'; then
    local replacement=""
    replacement="$(choose_replacement_theme)"
    if [[ -n $replacement ]]; then
      if (( DRY )); then echo "    [dry-run] omarchy theme set $replacement";
      else omarchy theme set "$replacement" >/dev/null 2>&1 \
        || warn "could not switch to '$replacement'; set a theme by hand after this"; fi
    fi
    if (( DRY )); then echo "    [dry-run] omarchy theme remove orbital";
    else
      omarchy theme remove orbital >/dev/null 2>&1 || true
      [[ ! -d $THEME_DIR ]] || rm -rf "$THEME_DIR" 2>/dev/null || true
    fi
  fi
  run rm -f "$STATE"
  # The running shell keeps Orbital's config in memory and would rewrite
  # shell.json from it on exit, so it goes down before the restore lands and
  # comes back exactly once, on the restored config.
  if (( ! DRY )); then
    stop_shell
    restore_shell_json || true
  fi
  (( DRY )) || hyprctl reload >/dev/null 2>&1 || true
  if (( ! DRY )); then
    restart_shell_wait
  else
    echo "    [dry-run] restart the shell"
  fi
  systemctl --user daemon-reload 2>/dev/null || true
  if (( ${#WARNINGS[@]} )); then
    echo "    with warnings (check these):"
    for w in "${WARNINGS[@]}"; do echo "    ! $w"; done
  fi
  say "Done. Orbital is fully uninstalled."
}


desktop_id() { # first installed .desktop among candidates
  local c; for c in "$@"; do
    for d in /usr/share/applications ~/.local/share/applications; do [[ -f $d/$c.desktop ]] && { echo "$c"; return; }; done
  done
}

# Notification center: the bell after the clock is this repo's own bundled
# `orbital.notifications` (plugins/orbital.notifications, installed by apply_plugins
# like every other plugin, no network involved). It replaced the retired third-party
# `jankeesvw.notification-center`: that id is migrated away wherever it is found and
# its plugin folder is removed. User data is never touched: the archives under
# ~/.local/state stay exactly as they are (the widget imports the retired archive
# read-only on first run). A missing bell degrades to a warning, never an abort:
# the layout is then written without it.
NOTIF_ID="orbital.notifications"
LEGACY_NOTIF_ID="jankeesvw.notification-center"
bell_present() { [[ -d $PLUGINS/$NOTIF_ID ]]; }
doctor_present() { [[ -d $PLUGINS/$DOCTOR_ID ]]; }
ensure_notification_bell() {
  # A dry run copies no plugins, so the bell is always "missing" there even though a real run installs it.
  if (( DRY )) || bell_present; then return 0; fi
  warn "the notification bell ($NOTIF_ID) is not installed; the bar is written without it"
}
# One-way, idempotent migration from the retired third-party bell. No-op when
# neither its shell.json entries nor its plugin folder exist.
migrate_notification_bell() {
  local sj="$SJ" has_legacy=0 has_dir=0 tmp
  [[ -f $sj ]] && jq -e --arg l "$LEGACY_NOTIF_ID" '[.bar.layout[]?[]?.id] | index($l)' "$sj" >/dev/null 2>&1 && has_legacy=1
  [[ -d $PLUGINS/$LEGACY_NOTIF_ID ]] && has_dir=1
  (( has_legacy == 0 && has_dir == 0 )) && return 0
  say "Migrating the notification bell to the bundled $NOTIF_ID"
  if (( has_dir )); then
    snapshot "$PLUGINS/$LEGACY_NOTIF_ID"
    if (( DRY )); then
      echo "    [dry-run] disable and remove $PLUGINS/$LEGACY_NOTIF_ID (your notification archives are kept)"
    else
      have_omarchy && omarchy plugin disable "$LEGACY_NOTIF_ID" >/dev/null 2>&1 || true
      rm -rf "$PLUGINS/$LEGACY_NOTIF_ID" \
        || warn "could not remove the retired bell $PLUGINS/$LEGACY_NOTIF_ID; remove it by hand"
    fi
  fi
  if (( has_legacy )) && (( FULL || APPLY_LAYOUT )); then return 0; fi  # full_shell_json rewrites the layout next, shell stopped
  if (( has_legacy )); then
    if (( DRY )); then echo "    [dry-run] replace $LEGACY_NOTIF_ID with $NOTIF_ID in $sj"; return 0; fi
    # The running shell rewrites shell.json from memory on every change, so it
    # goes down while the mapping lands and comes back on the migrated file.
    stop_shell
    tmp="$(mktemp)"
    if ! jq --arg l "$LEGACY_NOTIF_ID" --arg n "$NOTIF_ID" '
        (.bar.layout // {}) |= with_entries(.value |= (
          map(if .id == $l then .id = $n else . end) |
          reduce .[] as $x ([]; if ($x.id == $n and (map(.id) | index($n))) then . else . + [$x] end)
        ))' "$sj" > "$tmp"; then
      rm -f "$tmp"; restart_shell_wait
      problem "could not migrate the retired bell out of $sj (jq failed; is the file valid JSON?)"
      return 1
    fi
    cat "$tmp" > "$sj"; rm -f "$tmp"
    restart_shell_wait
  fi
}

spaces_installed() {
  have_omarchy && omarchy plugin catalog 2>/dev/null | jq -e --arg id "$SPACES_ID" 'any(.[]; .id == $id)' >/dev/null 2>&1
}
shell_workspace_provider() {
  [[ -f $SJ ]] || { echo "none"; return 0; }
  jq -r --arg spaces "$SPACES_ID" --arg orbital "orbital.workspaces" --arg omarchy "omarchy.workspaces" '
    (.disabledPlugins // []) as $dis |
    ([.bar.layout[]?[]?.id] | map(select(. as $id | ($dis | index($id)) == null))) as $active |
    if ($active | index($spaces)) != null then $spaces
    elif ($active | index($orbital)) != null then $orbital
    elif ($active | index($omarchy)) != null then $omarchy
    else "none"
    end
  ' "$SJ" 2>/dev/null || echo "none"
}
shell_uses_spaces() {
  [[ $(shell_workspace_provider) == "$SPACES_ID" ]]
}
resolve_workspace_provider() {
  WS_FALLBACK=0
  if [[ -n $WORKSPACES_ARG ]]; then
    if [[ $WORKSPACES_ARG == "$SPACES_ID" ]]; then
      if ! spaces_installed; then
        problem "$SPACES_ID is not installed. Install the optional third-party addon manually with: omarchy plugin add $SPACES_REPO_URL"
        return 1
      fi
      WS_PROVIDER="$SPACES_ID"
    else
      WS_PROVIDER="orbital.workspaces"
    fi
    return 0
  fi
  if shell_uses_spaces; then
    if spaces_installed; then
      WS_PROVIDER="$SPACES_ID"
    else
      WS_PROVIDER="orbital.workspaces"
      WS_FALLBACK=1
      warn "$SPACES_ID is configured in $SJ but is no longer installed; falling back to orbital.workspaces"
    fi
  else
    WS_PROVIDER="orbital.workspaces"
  fi
}

full_shell_json() {
  say "Orbital bar and layout in shell.json"
  local sj="$SJ" ws_provider="${1:-$WS_PROVIDER}" real_sj tmp
  ensure_dir "$CFG/omarchy" || { problem "could not create $CFG/omarchy"; return 1; }
  if [[ ! -f $sj ]]; then
    run cp "${OMARCHY_PATH:-/usr/share/omarchy}/config/omarchy/shell.json" "$sj" || { problem "could not create $sj from Omarchy's defaults"; return 1; }
  fi
  run cp "$sj" "$sj.bak-orbital-$STAMP"
  if (( DRY )); then return 0; fi
  real_sj="$(readlink -f "$sj")"
  tmp="$(mktemp "$(dirname "$real_sj")/.shell.json.tmp.XXXXXX")"
  if ! jq --argjson keep "$( (( KEEP_BAR )) && echo true || echo false )" \
          --argjson bell "$( bell_present && echo true || echo false )" \
          --argjson doc "$( (( DOCTOR )) && doctor_present && echo true || echo false )" \
          --arg wsid "$ws_provider" --arg spacesid "$SPACES_ID" \
          --arg bellid "$NOTIF_ID" --arg docid "$DOCTOR_ID" --arg legacyid "$LEGACY_NOTIF_ID" '
      .bar = (.bar // {}) |
      (if $keep then . else
        .bar.id = "orbital.floating-bar" | .bar.position = "bottom" | .bar.transparent = false |
        .bar.cornerRadius = 10 | .bar.floatGapScale = 0.5 end) |
      .bar.centerAnchor = $wsid |
      (.bar.layout // {}) as $l |
      ([($l.left // [])[], ($l.centerBegin // [])[], ($l.center // [])[], ($l.centerEnd // [])[], ($l.right // [])[], ($l.tray // [])[]]) as $all |
      ($l.right // []) as $right |
      (($all | map(select(.id == $wsid)) | .[0]) // {id: $wsid}) as $ws |
      (($all | map(select(.id == "orbital.tray" or .id == "omarchy.tray")) | .[0]) // {id: "orbital.tray"}) as $raw_tray |
      (($all | map(select(.id == "omarchy.elsewhen")) | .[0]) // null) as $elsewhen |
      ($raw_tray
        | .id = "orbital.tray"
        | .pinned = (.pinned // [])
        | .hidden = (.hidden // [])
        | .quickAccessSettings = (
            (.quickAccessSettings // {})
            + (if (.quickAccessSettings["omarchy.elsewhen"]? != null) then {}
               elif ($elsewhen != null and (($elsewhen | del(.id) | length) > 0)) then {"omarchy.elsewhen": ($elsewhen | del(.id))}
               else {"omarchy.elsewhen": {"cities": []}} end)
          )) as $tray |
      ((($all | map(select(.id == "orbital.indicators" or .id == "omarchy.indicators")) | .[0]) // {id: "orbital.indicators"}) | .id = "orbital.indicators") as $ind |
      (($all | map(select(.id == "omarchy.network")) | .[0]) // {id: "omarchy.network"}) as $net |
      (($all | map(select(.id == "omarchy.audio")) | .[0]) // {id: "omarchy.audio"}) as $aud |
      ((($all | map(select(.id == "orbital.power" or .id == "omarchy.power")) | .[0]) // {id: "orbital.power"}) | .id = "orbital.power") as $pwr |
      ($right | map(select(
        .id != "omarchy.tray" and .id != "orbital.tray"
        and .id != "omarchy.indicators" and .id != "orbital.indicators"
        and .id != "omarchy.network" and .id != "omarchy.audio"
        and .id != "omarchy.power" and .id != "orbital.power"
        and .id != "omarchy.bluetooth" and .id != "io.github.twiking.omasettings"
        and .id != "omaplug" and .id != "omarchy.elsewhen"
        and .id != "omarchy.agents" and .id != "omarchy.monitor"
        and .id != "omarchy.keyboard-layout" and .id != "orbital.keyboard"
        and .id != "orbital.divider"
        and .id != "orbital.clock" and .id != "omarchy.clock"
        and .id != $bellid and .id != $legacyid and .id != $docid
      ))) as $extra_right |
      .bar.layout = {
        left:        [{id: "orbital.dock"}],
        center:      [$ws],
        centerBegin: [],
        centerEnd:   [],
        tray:        [],
        right: (
          [$tray, $ind, $net, $aud, $pwr]
          + $extra_right
          + [{id: "orbital.keyboard"}, {id: "orbital.divider"},
             {id: "orbital.clock", format: "HH:mm", formatAlt: "d MMMM '"'"'W'"'"'ww yyyy", verticalFormat: "HH\n—\nmm"}]
          + (if $doc then [{id: $docid}] else [] end)
          + (if $bell then [{id: $bellid}] else [] end)
        )
      } |
      (
        ((.disabledPlugins // []) | map(select(. != $spacesid and . != "orbital.workspaces" and . != "omarchy.workspaces"))) +
        (if $wsid == $spacesid then ["omarchy.workspaces"] else [] end)
      ) as $new_disabled |
      (if ($new_disabled | length) > 0 then .disabledPlugins = ($new_disabled | unique)
       else del(.disabledPlugins) end) |
      (if (.cloneSourceRestores? | type) == "object" then
         .cloneSourceRestores |= del(.["orbital.workspaces"]) |
         if (.cloneSourceRestores | length) == 0 then del(.cloneSourceRestores) else . end
       else . end)
    ' "$real_sj" > "$tmp"; then
    problem "could not write the bar layout into $sj (jq failed; is the file valid JSON?)"
    rm -f "$tmp"; return 1
  fi
  jq -e . "$tmp" >/dev/null 2>&1 || { problem "the bar layout written to $sj is not valid JSON"; rm -f "$tmp"; return 1; }
  chmod --reference="$real_sj" "$tmp" 2>/dev/null || chmod 0644 "$tmp"
  mv -f "$tmp" "$real_sj"
}

# Alt+Shift switches layouts (xkb grp:alt_shift_toggle). Uses the layouts you already have in
# ~/.config/hypr/input.lua, or --keyboard-layouts us,br. Written to its own file, loaded last.
# Ghostty binds Ctrl+Enter to fullscreen (and Ctrl+Shift+Enter, Ctrl+Tab to split-zoom/tabs), so apps in
# the terminal (Claude Code, editors, TUIs) never receive them. Free Ctrl+Enter, the one people hit by accident.
terminal_shortcuts() {
  local cfg="$CFG/ghostty/config" mark="# orbital-shortcuts"
  [[ -f $cfg ]] || return 0
  grep -qF "$mark" "$cfg" && return 0
  grep -qE '^[[:space:]]*keybind[[:space:]]*=[[:space:]]*ctrl\+enter=' "$cfg" && return 0
  say "Ghostty: freeing Ctrl+Enter for applications (was: toggle fullscreen)"
  if (( DRY )); then return 0; fi
  if ! printf '\n%s (added by the Orbital installer; remove this block to get Ctrl+Enter fullscreen back)\nkeybind = ctrl+enter=unbind\n%s end\n' "$mark" "$mark" >> "$cfg"; then
    problem "could not write to the Ghostty config ($cfg) to free Ctrl+Enter"; return 1
  fi
  omarchy restart terminal >/dev/null 2>&1 || warn "the terminal was not restarted; run 'omarchy restart terminal' to free Ctrl+Enter"
}

keyboard_setup() {
  local input="$HYPR/input.lua" layouts="$KBLAYOUTS" opts="compose:caps,shift:both_capslock_cancel"
  if [[ -f $input ]]; then
    [[ -n $layouts ]] || layouts="$(grep -E '^[[:space:]]*kb_layout[[:space:]]*=' "$input" | head -1 | sed -E 's/.*=[[:space:]]*"([^"]*)".*/\1/' || true)"
    local existing; existing="$(grep -E '^[[:space:]]*kb_options[[:space:]]*=' "$input" | head -1 | sed -E 's/.*=[[:space:]]*"([^"]*)".*/\1/' || true)"
    [[ -n $existing ]] && opts="$existing"
  fi
  if [[ $layouts != *,* ]]; then
    echo "    Keyboard: only one layout configured; pass --keyboard-layouts us,br to enable switching (the tray widget stays hidden until then)."
    return 0
  fi
  # xkb's own grp:alt_shift_toggle only fires when Alt goes down while Shift is already held, so the
  # usual Alt-then-Shift does nothing. Drop any grp: option and use two release binds instead: they
  # fire once per Alt+Shift chord in either order (mods at release time are ALT+SHIFT), and never on
  # Alt or Shift alone.
  if [[ -f $HYPR/orbital-keyboard.lua ]] && ! grep -q 'generated by orbital install.sh' "$HYPR/orbital-keyboard.lua"; then
    echo "    Keyboard: $HYPR/orbital-keyboard.lua is yours (not generated by this installer); keeping it as it is."
    return 0
  fi
  opts="$(echo "$opts" | tr ',' '\n' | { grep -v '^grp:' || true; } | paste -sd, -)"
  say "Keyboard layouts: $layouts (Alt+Shift switches, either order)"
  ensure_dir "$HYPR" || { problem "could not create $HYPR"; return 1; }
  if (( DRY )); then return 0; fi
  if ! cat > "$HYPR/orbital-keyboard.lua" <<LUA
-- Orbital keyboard: layouts + Alt+Shift switching (loaded last; generated by orbital install.sh).
-- Remove the "generated by" words from this comment to stop the installer from rewriting the file.
hl.config({ input = { kb_layout = "$layouts", kb_options = "$opts" } })
LUA
  then problem "could not write $HYPR/orbital-keyboard.lua"; return 1; fi
  if (( ALT_SHIFT )); then
    if ! cat >> "$HYPR/orbital-keyboard.lua" <<'LUA'
local next_layout = hl.dsp.exec_cmd("hyprctl switchxkblayout all next")
hl.bind("ALT + SHIFT + Shift_L", next_layout, { release = true })
hl.bind("ALT + SHIFT + Alt_L", next_layout, { release = true })
LUA
    then problem "could not add the Alt+Shift binds to $HYPR/orbital-keyboard.lua"; return 1; fi
  fi
  if ! grep -qF 'hypr.orbital-keyboard' "$HYPR/hyprland.lua" && ! printf 'require("hypr.orbital-keyboard") -- orbital\n' >> "$HYPR/hyprland.lua"; then
    problem "could not add the require to $HYPR/hyprland.lua"; return 1
  fi
}

# 4-finger horizontal swipe = workspace switch. Left alone when the user's own config already sets a gesture.
gestures_setup() {
  if (( ! GESTURES )); then echo "    Gestures: skipped (--no-gestures)"; return 0; fi
  if grep -qsE '^[[:space:]]*hl\.gesture\(' "$HYPR"/*.lua; then
    echo "    Gestures: your Hyprland config already defines one; leaving it alone."; return 0
  fi
  run cp "$REPO/hypr/orbital-gestures.lua" "$HYPR/orbital-gestures.lua" || { problem "could not install $HYPR/orbital-gestures.lua"; return 1; }
  if [[ -f $HYPR/hyprland.lua ]] && (( ! DRY )) && ! grep -qF 'hypr.orbital-gestures' "$HYPR/hyprland.lua" \
    && ! printf 'require("hypr.orbital-gestures") -- orbital\n' >> "$HYPR/hyprland.lua"; then
    problem "could not add the gestures require to $HYPR/hyprland.lua"; return 1
  fi
}

full_setup() {
  say "Full desktop: bindings, gaps, text size, dock pins"
  # Text size the layout was tuned at (shell, GTK and terminals), like the author's machine.
  if ! run omarchy display text size 10; then
    problem "'omarchy display text size 10' failed; --full promises the author's text size"
    return 1
  fi
  # Hyprland: bindings + gaps (gaps go BEFORE Omarchy's toggles so the gaps toggle still wins).
  if (( LAUNCHER_KEY )) && user_hypr_has 'orbital\.launcher'; then
    LAUNCHER_KEY=0; echo "    Launcher key: your Hyprland config already opens the launcher; not adding a second binding."
  elif (( LAUNCHER_KEY )); then
    run cp "$REPO/hypr/orbital-bindings.lua" "$HYPR/orbital-bindings.lua" || { problem "could not install $HYPR/orbital-bindings.lua"; return 1; }
  else echo "    Launcher key: skipped (--no-launcher-key); bind it yourself: omarchy-shell shell toggle orbital.launcher"; fi
  local own_gaps=0
  if user_hypr_has 'gaps_in[[:space:]]*='; then
    own_gaps=1; echo "    Gaps: your Hyprland config already sets them; leaving them alone."
  else
    run cp "$REPO/hypr/orbital-gaps.lua" "$HYPR/orbital-gaps.lua" || { problem "could not install $HYPR/orbital-gaps.lua"; return 1; }
  fi
  if [[ -f $HYPR/hyprland.lua ]] && (( ! DRY )); then
    if (( LAUNCHER_KEY )) && ! grep -qF 'hypr.orbital-bindings' "$HYPR/hyprland.lua" \
      && ! printf 'require("hypr.orbital-bindings") -- orbital\n' >> "$HYPR/hyprland.lua"; then
      problem "could not add the launcher binding require to $HYPR/hyprland.lua"; return 1
    fi
    if (( ! own_gaps )) && ! grep -qF 'hypr.orbital-gaps' "$HYPR/hyprland.lua"; then
      if grep -q 'require("default.hypr.toggles")' "$HYPR/hyprland.lua"; then
        sed -i --follow-symlinks 's|^require("default.hypr.toggles")|require("hypr.orbital-gaps") -- orbital\n&|' "$HYPR/hyprland.lua" \
          || { problem "could not add the gaps require to $HYPR/hyprland.lua"; return 1; }
      elif ! printf 'require("hypr.orbital-gaps") -- orbital\n' >> "$HYPR/hyprland.lua"; then
        problem "could not add the gaps require to $HYPR/hyprland.lua"; return 1
      fi
    fi
  fi
  keyboard_setup || return 1
  gestures_setup || return 1
  terminal_shortcuts || return 1
  # Dock pins: only if the user has none yet; from what is actually installed.
  local pins="$HOME/.local/state/omarchy/orbital-dock.json"
  if [[ ! -f $pins ]] && (( ! DRY )); then
    local b t f entries=()
    b="$(xdg-settings get default-web-browser 2>/dev/null | sed 's/\.desktop$//' || true)"
    t="$(desktop_id com.mitchellh.ghostty Alacritty kitty foot)"
    f="$(desktop_id org.gnome.Nautilus org.kde.dolphin thunar)"
    for e in "$b" "$t" "$f"; do [[ -n $e ]] && entries+=("$e"); done
    if (( ${#entries[@]} )); then
      ensure_dir "$(dirname "$pins")" || { problem "could not create $(dirname "$pins")"; return 1; }
      if ! printf '%s\n' "${entries[@]}" | jq -R '{key: (. | ascii_downcase), entry: .}' | jq -s '{version: 1, pinned: .}' > "$pins"; then
        problem "could not write the default dock pins to $pins"; return 1
      fi
    fi
  fi
}

# ---------------------------------------------------------------------------------------------
# Phase 1 - checks. Nothing here touches the system: every problem that can be seen up front is
# collected and reported together, so one run tells the user everything that is wrong.
# ---------------------------------------------------------------------------------------------
writable_path() { # a path we may have to create: writable if the closest existing parent is
  local d=$1
  while [[ ! -e $d ]]; do
    local p; p="$(dirname "$d")"
    [[ $p == "$d" ]] && return 1
    d=$p
  done
  [[ -w $d ]]
}

checks() {
  local c d id
  for c in python3 jq bash; do command -v "$c" >/dev/null || problem "missing requirement: $c"; done
  have_omarchy || problem "missing requirement: omarchy (this is an Omarchy theme)"

  # The package has to be complete before we start: a missing plugin folder is a broken download.
  for d in "$REPO"/plugins/*/; do
    id="$(basename "$d")"
    if [[ $id == orbital.ui ]]; then
      # OrbitalIcons is registered as a singleton in qmldir, so a missing file or a
      # missing qmldir line ships a package that installs cleanly and then fails to
      # load in the shell. Check both here rather than at runtime.
      for f in OrbitalTokens.qml OrbitalI18n.qml OrbitalIcons.qml I18n.js qmldir; do
        [[ -f $d/$f ]] || problem "the package is incomplete: plugins/$id/$f is missing"
      done
      grep -q '^singleton OrbitalIcons ' "$d/qmldir" || problem "plugins/$id/qmldir does not register OrbitalIcons as a singleton"
    elif [[ ! -f $d/manifest.json ]]; then
      problem "the package is incomplete: plugins/$id/manifest.json is missing"
    else
      while IFS= read -r rel; do
        [[ -n $rel ]] || continue
        [[ -f $d/$rel ]] || problem "the package is incomplete: plugins/$id/$rel is missing"
      done < <(jq -r '.entryPoints // {} | to_entries[].value' "$d/manifest.json" 2>/dev/null)
    fi
  done
  for f in hypr/orbital.lua hypr/orbital-hyprtasking.lua hypr/orbital-keys-windows.lua systemd/orbital.conf .omarchy-theme.yml \
           bin/orbital-workspace-provider bin/orbital-hyprtasking \
           plugins/orbital.workspaces/orbital-workspace-swap \
           plugins/orbital.doctor/usage-snapshot.py plugins/orbital.doctor/scripts/usage-terminate.py \
           plugins/orbital.doctor/omarchy-agent-doctor.sh plugins/orbital.doctor/omarchy-doctor-view.sh \
           plugins/orbital.doctor/sanitize-station.sh plugins/orbital.doctor/systemd-inspector.sh; do
    [[ -f $REPO/$f ]] || problem "the package is incomplete: $f is missing"
  done

  # The schema is Omarchy's, not ours: ask the real CLI before installing anything.
  if have_omarchy; then
    for d in "$REPO"/plugins/*/; do
      id="$(basename "$d")"
      [[ -f $d/manifest.json ]] || continue
      trip validate && { problem "omarchy plugin validate $id failed"; continue; }
      omarchy plugin validate "$d" >/dev/null 2>&1 || problem "this Omarchy rejects the manifest of $id (omarchy plugin validate)"
    done
  fi

  # shell.json is how plugins get enabled; without it (and without a default to copy) we cannot work.
  if [[ ! -f $SJ && ! -f $OMARCHY_PATH/config/omarchy/shell.json ]]; then
    problem "no $SJ and no default at $OMARCHY_PATH/config/omarchy/shell.json to create it from"
  elif [[ -f $SJ ]] && ! jq -e . "$SJ" >/dev/null 2>&1; then
    problem "$SJ is not valid JSON; fix or remove it and run this again"
  fi

  # Every place we will write to has to be writable before we start.
  for d in "$PLUGINS" "$BACKUPS" "$HYPR" "$DROPIN" "$BASE" "${THEME_TARGET:-$THEME_DIR}"; do
    writable_path "$d" || problem "cannot write to $d (or to create it)"
  done
  [[ -f $HYPR/hyprland.lua ]] && { [[ -w $HYPR/hyprland.lua ]] || problem "$HYPR/hyprland.lua is not writable"; } \
    || problem "no $HYPR/hyprland.lua to hook into (this does not look like an Omarchy Hyprland setup)"

  # `omarchy plugin enable` needs a live shell; without it nothing can be enabled and every later
  # step would fail for the wrong reason. A shell that is still starting up gets a chance to answer.
  if have_omarchy && ! wait_shell; then
    problem "the Omarchy shell is not answering ('omarchy plugin list' failed); start it and run this again"
  fi
  resolve_workspace_provider || true
  (( ${#PROBLEMS[@]} == 0 ))
}

# ---------------------------------------------------------------------------------------------
# Phase 2 - apply. Each step reports what went wrong and unwinds; nothing is declared done yet.
# ---------------------------------------------------------------------------------------------
apply_plugins() {
  local d id
  say "Installing plugins into $PLUGINS"
  if (( DRY )); then
    for d in "$REPO"/plugins/*/; do echo "    [dry-run] install plugins/$(basename "$d") into $PLUGINS"; done
    return 0
  fi
  ensure_dir "$PLUGINS" && ensure_dir "$BACKUPS" || { problem "could not create $PLUGINS"; return 1; }
  for d in "$REPO"/plugins/*/; do
    id="$(basename "$d")"
    trip plugins && { problem "could not install the plugins (simulated failure)"; return 1; }
    if [[ -d $PLUGINS/$id ]] && ! diff -rq "$d" "$PLUGINS/$id" >/dev/null 2>&1; then
      snapshot "$PLUGINS/$id"
      mv "$PLUGINS/$id" "$BACKUPS/$id.$STAMP" || { problem "could not move the old $id aside"; return 1; }
    fi
    if [[ ! -d $PLUGINS/$id ]]; then
      snapshot "$PLUGINS/$id"
      cp -r "$d" "$PLUGINS/$id" || { problem "could not copy plugins/$id into $PLUGINS"; return 1; }
    fi
    find "$PLUGINS/$id" -type f \( -name '*.py' -o -name '*.sh' -o \( \( -name 'orbital-*' -o -name 'omarchy-*' \) ! -name '*.lua' \) \) -exec chmod +x {} + 2>/dev/null || true
  done
  # A copy that silently lost a file is exactly the "installed but broken" case we must not ship.
  for d in "$REPO"/plugins/*/; do
    id="$(basename "$d")"
    diff -rq "$d" "$PLUGINS/$id" >/dev/null 2>&1 || { problem "plugins/$id was not copied completely"; return 1; }
  done
}

apply_baseline() {
  say "Creating the accent picker baseline in $BASE"
  ensure_dir "$BASE" || { problem "could not create $BASE"; return 1; }
  (( DRY )) && return 0
  (cd "$REPO" && tar cf - --exclude=./plugins --exclude=./hypr --exclude=./systemd --exclude=./scripts \
     --exclude=./docs --exclude=./backgrounds --exclude=./.git --exclude=./install.sh \
     --exclude=./README.md --exclude=./CHANGELOG.md --exclude='./LICENSE*' --exclude='*.png' --exclude='*.jpg' .) \
    | tar xf - -C "$BASE" || { problem "could not write the pristine theme copy to $BASE"; return 1; }
  [[ -f $BASE/colors.toml ]] || { problem "the baseline in $BASE has no colors.toml"; return 1; }
}

# Run from a clone anywhere (not from themes/orbital, where `omarchy theme install` puts it): copy the theme
# files that are not there yet into ~/.config/omarchy/themes/orbital, so `omarchy theme set orbital` works.
# Nothing already there is overwritten unless --refresh-theme (the accent picker rewrites those files, so a
# refresh puts the default blue back, after saving the old copy under ~/.config/omarchy/backups).
# --theme-dir DIR (or the prompt, in a terminal) keeps the copy in DIR; themes/orbital then links to it,
# because Omarchy only looks in its own themes folder.
choose_theme_dir() {
  [[ -n $THEME_TARGET ]] && return 0
  THEME_TARGET="$THEME_DIR"
  [[ -t 0 && -t 1 && $DRY == 0 && ${ORBITAL_INSTALL_NO_WAIT:-} != 1 ]] || return 0
  [[ $(readlink -f "$REPO") == "$(readlink -m "$THEME_DIR")" ]] && return 0
  local ans; read -r -p "Where should the theme files go? [$THEME_DIR] " ans || ans=""
  [[ -n $ans ]] && THEME_TARGET="${ans/#\~/$HOME}"
  return 0
}

apply_theme_copy() {
  local here dest link; here="$(readlink -f "$REPO")"
  link="$(readlink -m "$THEME_DIR")"
  [[ -n $THEME_TARGET ]] || THEME_TARGET="$THEME_DIR"
  dest="$(readlink -m "$THEME_TARGET")"
  [[ $here == "$dest" || $here == "$link" ]] && return 0
  say "Copying the theme files $( (( REFRESH_THEME )) && echo "(refreshing) ")to $dest"
  ensure_dir "$dest" || { problem "could not create $dest"; return 1; }
  if (( DRY )); then echo "    [dry-run] copy $( (( REFRESH_THEME )) && echo everything || echo what is missing ) from $REPO into $dest$( [[ $dest != "$link" ]] && echo " (and link $link to it)" )"; return 0; fi
  snapshot "$dest"
  if (( REFRESH_THEME )) && [[ -d $dest ]] && [[ -n $(ls -A "$dest" 2>/dev/null) ]]; then
    local bk="$CFG/omarchy/backups/orbital-theme-$STAMP"
    mkdir -p "$CFG/omarchy/backups" && cp -a "$dest" "$bk" || { problem "could not back up $dest before refreshing it"; return 1; }
    echo "    Old theme copy saved in $bk (the accent color goes back to the default blue; pick yours again in Appearance)"
  fi
  local mode=--skip-old-files; (( REFRESH_THEME )) && mode=--overwrite
  # Wallpapers are the user's: once a backgrounds/ folder has any, the theme's own are not added to it.
  local skipbg=(); [[ -n $(ls -A "$dest/backgrounds" 2>/dev/null) ]] && skipbg=(--exclude=./backgrounds)
  (cd "$REPO" && tar cf - ${skipbg[@]+"${skipbg[@]}"} --exclude=./.git --exclude=./plugins --exclude=./hypr --exclude=./systemd --exclude=./scripts \
     --exclude=./docs --exclude=./test --exclude=./test-output --exclude=./preview-web --exclude=./install.sh \
     --exclude='./AI_HANDOFF*' --exclude=__pycache__ .) \
    | tar xf - -C "$dest" $mode || { problem "could not copy the theme into $dest"; return 1; }
  [[ -f $dest/colors.toml ]] || { problem "the theme copy in $dest has no colors.toml"; return 1; }
  if [[ $dest != "$link" ]]; then
    ensure_dir "$(dirname "$link")" || { problem "could not create $(dirname "$link")"; return 1; }
    if [[ -L $link ]]; then snapshot "$link"; ln -sfn "$dest" "$link" || { problem "could not link $link to $dest"; return 1; }
    elif [[ -e $link ]]; then
      problem "$link already exists and is not a link; move it away, or drop --theme-dir to keep the theme there"; return 1
    else
      snapshot "$link"; ln -s "$dest" "$link" || { problem "could not link $link to $dest"; return 1; }
    fi
  fi
}

apply_hypr() {
  say "Installing the Hyprland part ($HYPR/orbital.lua)"
  ensure_dir "$HYPR" || { problem "could not create $HYPR"; return 1; }
  trip hypr && { problem "could not install $HYPR/orbital.lua (simulated failure)"; return 1; }
  if [[ -f $REPO/hypr/orbital-hyprtasking.lua ]]; then
    if (( DRY )); then
      echo "    [dry-run] install $REPO/hypr/orbital-hyprtasking.lua -> $HYPR/orbital-hyprtasking.lua (opt-in, not required in hyprland.lua)"
    else
      snapshot "$HYPR/orbital-hyprtasking.lua"
      cp "$REPO/hypr/orbital-hyprtasking.lua" "$HYPR/orbital-hyprtasking.lua" || { problem "could not install $HYPR/orbital-hyprtasking.lua"; return 1; }
    fi
  fi
  if user_hypr_has 'orbital-\.\*'; then
    echo "    Glass rules: your Hyprland config already has them; not loading a second copy (hypr/orbital.lua)."; return 0
  fi
  if (( DRY )); then echo "    [dry-run] install $REPO/hypr/orbital.lua -> $HYPR/orbital.lua (+ require in hyprland.lua)"; return 0; fi
  snapshot "$HYPR/orbital.lua"
  cp "$REPO/hypr/orbital.lua" "$HYPR/orbital.lua" || { problem "could not install $HYPR/orbital.lua"; return 1; }
  if [[ -f $HYPR/hyprland.lua ]] && ! grep -qF "$MARK" "$HYPR/hyprland.lua"; then
    snapshot "$HYPR/hyprland.lua"
    cp "$HYPR/hyprland.lua" "$HYPR/hyprland.lua.bak-orbital-$STAMP"
    if ! printf '\n-- Orbital glass, borders, animations (loaded last so it wins over earlier settings).\n%s\n' "$MARK" >> "$HYPR/hyprland.lua"; then
      problem "could not add the require to $HYPR/hyprland.lua"; return 1
    fi
  fi
  reconcile_hypr_requires
}

apply_dropin() {
  say "Installing the crash-watch drop-in"
  ensure_dir "$DROPIN" || { problem "could not create $DROPIN"; return 1; }
  trip dropin && { problem "could not install the crash-watch drop-in (simulated failure)"; return 1; }
  if (( DRY )); then echo "    [dry-run] install $REPO/systemd/orbital.conf -> $DROPIN/orbital.conf"; return 0; fi
  snapshot "$DROPIN/orbital.conf"
  cp "$REPO/systemd/orbital.conf" "$DROPIN/orbital.conf" || { problem "could not install $DROPIN/orbital.conf"; return 1; }
  if ! systemctl --user daemon-reload 2>/dev/null; then
    warn "systemd did not accept 'daemon-reload'; the crash dialog only matters if a process crashes"
  fi
  systemctl --user try-restart omarchy-crash-watch >/dev/null 2>&1 || true
}

restart_shell_wait() { # the running shell keeps its config in memory and rewrites shell.json on every change
  local n            # (e.g. `plugin enable`), so a hand edit is lost unless the shell reloads it first
  omarchy restart shell >/dev/null 2>&1 || true
  for n in $(seq 1 30); do omarchy plugin list >/dev/null 2>&1 && break; nap 2; done
  nap 3
}
stop_shell() { # same kill loop as omarchy-restart-shell: returns only once the shell has fully exited
  while timeout 5 quickshell kill -p "$OMARCHY_PATH/shell" --any-display >/dev/null 2>&1; do :; done
}
wait_shell() { # `plugin enable` needs a responsive shell; right after a rescan or a restart it is busy
  local n; for n in $(seq 1 15); do omarchy plugin list >/dev/null 2>&1 && return 0; nap 2; done; return 1
}

apply_shell_json() {
  # A fresh Omarchy has no ~/.config/omarchy/shell.json and `plugin enable` then silently records
  # nothing, so create it from the defaults first.
  if [[ ! -f $SJ ]]; then
    say "Creating $SJ from Omarchy's defaults"
    ensure_dir "$CFG/omarchy" || { problem "could not create $CFG/omarchy"; return 1; }
    if (( DRY )); then
      echo "    [dry-run] cp $OMARCHY_PATH/config/omarchy/shell.json $SJ"
    else
      cp "$OMARCHY_PATH/config/omarchy/shell.json" "$SJ" || { problem "could not create $SJ from Omarchy's defaults"; return 1; }
      chmod 644 "$SJ"
    fi
  fi
  # From here on the shell itself rewrites shell.json (every `plugin enable` goes through it), so this
  # is the file a rollback has to put back: snapshot it once, before anything touches it.
  snapshot "$SJ"; TOUCHED_SHELL_JSON=1
  migrate_notification_bell || return 1
  if (( FULL || APPLY_LAYOUT )); then
    ensure_notification_bell
    if (( ! DRY )); then stop_shell; fi   # the shell rewrites shell.json from memory when it exits
    full_shell_json "$WS_PROVIDER" || return 1
    if (( ! DRY )); then restart_shell_wait; fi
  fi
  (( DRY )) || omarchy-shell shell rescanPlugins >/dev/null 2>&1 || warn "the plugin rescan did not answer; continuing"
  (( DRY )) || nap 2
  if (( ! DRY )) && ! wait_shell; then
    problem "the Omarchy shell stopped answering after the plugin rescan; nothing could be enabled"
    return 1
  fi
}

enable_verified() { # `plugin enable` talks to the running shell; confirm it stuck, retry if not
  local id="$1" n
  for n in 1 2 3 4 5; do
    trip enable && { problem "$id could not be enabled (simulated failure)"; return 1; }
    omarchy plugin enable "$id" >/dev/null 2>&1 || true
    omarchy plugin list 2>/dev/null | grep -E "^$id +enabled" >/dev/null && { echo "    enabled $id"; return 0; }
    nap 2
  done
  if ! omarchy plugin list >/dev/null 2>&1; then
    problem "$id could not be enabled and the shell is no longer answering"
  else
    problem "$id is installed but 'omarchy plugin enable $id' did not stick"
  fi
  return 1
}

enable_best_effort() { # like enable_verified, but a bell that will not enable is a warning, not an abort
  local id="$1" n
  for n in 1 2 3; do
    trip enable && break
    omarchy plugin enable "$id" >/dev/null 2>&1 || true
    omarchy plugin list 2>/dev/null | grep -E "^$id +enabled" >/dev/null && { echo "    enabled $id"; return 0; }
    nap 2
  done
  warn "$id is installed but 'omarchy plugin enable $id' did not stick; enable it by hand"
}

# `omarchy plugin enable --section` reports "omarchy-shell is not responding" under a burst of calls
# even when the change lands, so the exit code is not the truth: read the layout back instead.
place_verified() { # <id> <section>: confirm the widget is really in the bar layout
  local id="$1" sec="$2" n
  for n in 1 2 3 4 5; do
    trip widgets && { problem "could not place $id in the bar (simulated failure)"; return 1; }
    omarchy plugin enable "$id" --section "$sec" >/dev/null 2>&1 || true
    if in_bar "$id"; then echo "    placed $id in $sec"; return 0; fi
    nap 2
  done
  problem "could not place $id in the $sec section of the bar"
  return 1
}
in_bar() { jq -e --arg id "$1" '[.bar.layout[]?[]?.id] | index($id)' "$SJ" >/dev/null 2>&1; }
move_verified() { # <id> <section> <index>: same shell-busy flakiness, so confirm the position
  local id="$1" sec="$2" idx="$3" n at
  for n in 1 2 3 4 5; do
    trip widgets && { problem "could not move $id to the end of the bar (simulated failure)"; return 1; }
    omarchy bar move "$id" --section "$sec" --index "$idx" >/dev/null 2>&1 || true
    at="$(jq -r --arg sec "$sec" --argjson i "$idx" '.bar.layout[$sec][$i].id // empty' "$SJ" 2>/dev/null || true)"
    [[ $at == "$id" ]] && return 0
    nap 2
  done
  problem "$id could not be moved to the end of the $sec section of the bar"
  return 1
}

apply_enable() {
  local id w
  say "Enabling plugins"
  for id in "${OVERLAYS[@]}" "${LOCKSCREEN[@]}"; do
    (( DRY )) && { echo "    [dry-run] enable $id"; continue; }
    enable_verified "$id" || return 1
  done
  (( DRY )) && return 0
  # The bundled notification bell: wherever the layout names it, make sure it is
  # enabled. Best effort (a bell that will not enable is a warning, like the old
  # fetch failure was), never a reason to abort the install.
  if in_bar "$NOTIF_ID" && bell_present; then
    enable_best_effort "$NOTIF_ID" || true
  elif in_bar "$NOTIF_ID"; then
    warn "the bar names $NOTIF_ID but it is not installed; the bell stays empty"
  fi
  if (( BAR && DOCTOR )) && doctor_present; then
    enable_best_effort "$DOCTOR_ID" || true
  fi
  # The theme ships its own bar, so use it: without this the plugins install but the user keeps
  # Omarchy's stock bar. Reverting is one command, printed below.
  TOUCHED_SHELL_JSON=1
  local cur; cur="$(jq -r '.bar.id // "omarchy.bar"' "$SJ" 2>/dev/null || echo omarchy.bar)"
  if (( KEEP_BAR )); then
    echo "    Bar: keeping your current one ($cur)."
  elif [[ $cur != orbital.floating-bar ]]; then
    enable_verified orbital.floating-bar || return 1
    echo "    (revert with: omarchy plugin enable $cur)"
  fi
  # Only the bar in .bar.id is ever loaded: a leftover of the removed orbital.bar that is no longer
  # the bar in use is turned off (a kept orbital.bar is the bar in use, so it stays).
  local want
  want="$(jq -r '.bar.id // ""' "$SJ" 2>/dev/null || true)"
  if (( ! KEEP_BAR )) && [[ $want != "$REMOVED_BAR_ID" ]] && omarchy plugin list 2>/dev/null | grep -qE "^$REMOVED_BAR_ID +enabled"; then
    if ! omarchy plugin disable "$REMOVED_BAR_ID" >/dev/null 2>&1; then
      problem "could not disable the unused bar ($REMOVED_BAR_ID)"; return 1
    fi
    echo "    disabled the removed bar: $REMOVED_BAR_ID"
  fi
  if (( ! BAR )); then
    if [[ -n $WORKSPACES_ARG ]] || (( WS_FALLBACK )); then
      if (( DRY )); then
        echo "    [dry-run] switch workspace provider to $WS_PROVIDER"
      else
        "$REPO/bin/orbital-workspace-provider" "$WS_PROVIDER" \
          || { problem "could not switch workspace provider to $WS_PROVIDER"; return 1; }
      fi
    fi
    return 0
  fi
  if (( FULL || APPLY_LAYOUT )); then
    for id in "${CLONED_WIDGETS[@]}"; do
      enable_verified "$id" || return 1
    done
    echo "    Bar layout already written."
    return 0
  fi
  if (( DRY )); then
    for w in "${WIDGETS[@]}" "${EXTRA_WIDGETS[@]}"; do
      if [[ ${w%%:*} == orbital.workspaces ]]; then
        echo "    [dry-run] place $WS_PROVIDER in the bar (${w##*:})"
      else
        echo "    [dry-run] place ${w%%:*} in the bar (${w##*:})"
      fi
    done
    for id in "${CLONED_WIDGETS[@]}"; do echo "    [dry-run] place $id in the bar (right)"; done
    (( DOCTOR )) && doctor_present && echo "    [dry-run] place $DOCTOR_ID in the bar (right)"
    return 0
  fi
  for w in "${WIDGETS[@]}"; do
    if [[ ${w%%:*} == orbital.workspaces ]]; then
      if [[ $WS_PROVIDER == "$SPACES_ID" ]] || (( WS_FALLBACK )) || [[ -n $WORKSPACES_ARG ]] || shell_uses_spaces; then
        "$REPO/bin/orbital-workspace-provider" "$WS_PROVIDER" \
          || { problem "could not switch workspace provider to $WS_PROVIDER"; return 1; }
      else
        place_verified "${w%%:*}" "${w##*:}" || return 1
      fi
    else
      place_verified "${w%%:*}" "${w##*:}" || return 1
    fi
  done
  for id in "${EXTRA_WIDGETS[@]}" "${CLONED_WIDGETS[@]}"; do place_verified "$id" right || return 1; done
  if (( DOCTOR )) && doctor_present; then
    place_verified "$DOCTOR_ID" right || return 1
  fi
  # `enable --section` inserts at the START of a section; right-hand widgets belong at the end
  # (keyboard, divider, clock), so move them there.
  local n; n="$(jq '.bar.layout.right | length' "$SJ" 2>/dev/null || echo 0)"
  if (( n > 0 )); then
    # keyboard, divider, clock (and doctor/bell if present), each to the last slot.
    for id in orbital.keyboard orbital.divider orbital.clock; do
      move_verified "$id" right $((n - 1)) || return 1
    done
    if (( DOCTOR )) && doctor_present && in_bar "$DOCTOR_ID"; then
      move_verified "$DOCTOR_ID" right $((n - 1)) || return 1
    fi
    if in_bar "$NOTIF_ID"; then
      move_verified "$NOTIF_ID" right $((n - 1)) || return 1
    fi
  fi
}

# Windows-style shortcuts: only with --windows-keys (they replace some Omarchy defaults). Left alone when your own
# config already binds the Windows-style clipboard/search keys, so nothing ends up bound twice.
windows_keys_setup() {
  (( WINDOWS_KEYS )) || return 0
  if user_hypr_has '"SUPER \+ V"' || user_hypr_has '"SUPER \+ SHIFT \+ S".*(Snip|screenshot)'; then
    echo "    Windows keys: your Hyprland config already has Windows-style shortcuts; not adding a second set."; return 0
  fi
  say "Windows-style shortcuts (hypr/orbital-keys-windows.lua)"
  run cp "$REPO/hypr/orbital-keys-windows.lua" "$HYPR/orbital-keys-windows.lua" || { problem "could not install $HYPR/orbital-keys-windows.lua"; return 1; }
  if [[ -f $HYPR/hyprland.lua ]] && (( ! DRY )) && ! grep -qF 'hypr.orbital-keys-windows' "$HYPR/hyprland.lua" \
    && ! printf 'require("hypr.orbital-keys-windows") -- orbital\n' >> "$HYPR/hyprland.lua"; then
    problem "could not add the Windows keys require to $HYPR/hyprland.lua"; return 1
  fi
}

# Widget lock: bars start locked so widgets cannot be rearranged by accident;
# the account panel row toggles it. Only created when missing (never overwrite
# a user's choice). Rollback-safe through ensure_dir's snapshot, and uninstall
# removes the file so a fresh install starts locked again.
widgets_lock_setup() {
  local lock="$HOME/.local/state/omarchy/orbital-widgets-lock"
  [[ -f $lock ]] && return 0
  say "Widget lock: bars start locked (unlock in the account panel to rearrange)"
  (( DRY )) && return 0
  ensure_dir "$(dirname "$lock")" || { problem "could not create $(dirname "$lock")"; return 1; }
  snapshot "$lock"
  echo 1 > "$lock" || { problem "could not write the widget lock to $lock"; return 1; }
}

# Apps-menu entry that opens Orbital Settings (a shell panel needs a launcher).
install_settings_desktop() {
  local dst="$HOME/.local/share/applications/orbital-settings.desktop"
  [[ -f $dst ]] && return 0
  (( DRY )) && return 0
  ensure_dir "$(dirname "$dst")" || { problem "could not create $(dirname "$dst")"; return 1; }
  snapshot "$dst"
  cp "$REPO/orbital-settings.desktop" "$dst" || { problem "could not install the settings menu entry"; return 1; }
}

# Fast audio controller for Fn+volume shortcuts.
install_audio_controller() {
  local src="$REPO/bin/orbital-audio"
  local dst="$HOME/.local/bin/orbital-audio"
  [[ -f $src ]] || return 0
  say "Fast audio controller ($dst)"
  if (( DRY )); then
    echo "    [dry-run] install $src -> $dst"
    return 0
  fi
  ensure_dir "$HOME/.local/bin" || { problem "could not create $HOME/.local/bin"; return 1; }
  snapshot "$dst"
  cp "$src" "$dst" || { problem "could not install orbital-audio"; return 1; }
  chmod +x "$dst" || true
}

install_workspace_provider() {
  local src="$REPO/bin/orbital-workspace-provider"
  local dst="$HOME/.local/bin/orbital-workspace-provider"
  [[ -f $src ]] || return 0
  say "Workspace provider helper ($dst)"
  if (( DRY )); then
    echo "    [dry-run] install $src -> $dst"
    return 0
  fi
  ensure_dir "$HOME/.local/bin" || { problem "could not create $HOME/.local/bin"; return 1; }
  snapshot "$dst"
  cp "$src" "$dst" || { problem "could not install orbital-workspace-provider"; return 1; }
  chmod +x "$dst" || true
}

install_hyprtasking_helper() {
  local src="$REPO/bin/orbital-hyprtasking"
  local dst="$HOME/.local/bin/orbital-hyprtasking"
  [[ -f $src ]] || return 0
  say "Hyprtasking overview helper ($dst)"
  if (( DRY )); then
    echo "    [dry-run] install $src -> $dst"
    return 0
  fi
  ensure_dir "$HOME/.local/bin" || { problem "could not create $HOME/.local/bin"; return 1; }
  snapshot "$dst"
  cp "$src" "$dst" || { problem "could not install orbital-hyprtasking"; return 1; }
  chmod +x "$dst" || true
}

apply_extras() {
  if (( FULL )); then full_setup || return 1; elif (( TERM_FIX )); then terminal_shortcuts || return 1; fi
  windows_keys_setup || return 1
  widgets_lock_setup || return 1
  install_settings_desktop || return 1
  install_audio_controller || return 1
  install_workspace_provider || return 1
  install_hyprtasking_helper || return 1
  (( DRY )) || hyprctl reload >/dev/null 2>&1 || warn "'hyprctl reload' did not answer; the new glass/borders load on the next Hyprland reload"
}

# ---------------------------------------------------------------------------------------------
# Phase 3 - verify. Read the real state back: the install is only "done" if everything the theme
# promises is actually there. Anything missing means rollback, not a warning.
# ---------------------------------------------------------------------------------------------
verify_all() {
  local list id w ws_provider="${1:-$WS_PROVIDER}"
  say "Verifying the installation"
  (( DRY )) && { echo "    [dry-run] would verify: plugins enabled, bar in use, widgets placed, no dangling require"; return 0; }
  trip verify && { problem "verification failed (simulated failure)"; return 1; }

  # Right after a shell restart the plugin list can come back empty or half done for a while, so read it
  # again for up to half a minute before calling a plugin "not enabled".
  # Bar widgets are only promised when they were asked for (BAR): "keep my bar and skip widgets"
  # must verify cleanly without them.
  local try missing
  local -a need=("${OVERLAYS[@]}" "${LOCKSCREEN[@]}")
  if (( BAR )); then
    need+=("${EXTRA_WIDGETS[@]}" "${CLONED_WIDGETS[@]}")
    for w in "${WIDGETS[@]}"; do
      id="${w%%:*}"
      if [[ $id == orbital.workspaces ]]; then
        need+=("$ws_provider")
      else
        need+=("$id")
      fi
    done
  elif [[ -n $WORKSPACES_ARG ]] || (( WS_FALLBACK )); then
    need+=("$ws_provider")
  fi
  (( BAR && DOCTOR )) && doctor_present && need+=("$DOCTOR_ID")
  for try in $(seq 1 15); do
    list="$(omarchy plugin list 2>/dev/null || true)"; missing=()
    for id in "${need[@]}"; do
      grep -qE "^${id//./\\.} +enabled" <<<"$list" || missing+=("$id")
    done
    (( ${#missing[@]} == 0 )) && break
    nap 2
  done
  for id in "${missing[@]}"; do problem "$id is installed but not enabled after the install"; done

  jq -e . "$SJ" >/dev/null 2>&1 || problem "$SJ is not valid JSON after the install"
  local bar; bar="$(jq -r '.bar.id // ""' "$SJ" 2>/dev/null || true)"
  case $bar in
    orbital.floating-bar) ;;
    *) (( KEEP_BAR )) || problem "the bar in use is '${bar:-none}', not an Orbital one" ;;
  esac
  (( KEEP_BAR )) || grep -qE "^$bar +enabled" <<<"$list" || problem "the bar in use ($bar) is not enabled after the install"
  # Only the bar named in .bar.id is ever loaded, so a leftover of the removed orbital.bar must be off.
  if (( ! KEEP_BAR )) && grep -qE "^$REMOVED_BAR_ID +enabled" <<<"$list"; then
    problem "both bars are enabled at once ($bar and $REMOVED_BAR_ID); the shell would load only one"
  fi
  if (( BAR )); then
    local left right all_bar_ids other_ws
    left="$(jq -r '[.bar.layout.left[]?.id] | join(" ")' "$SJ" 2>/dev/null || true)"
    right="$(jq -r '[.bar.layout.right[]?.id] | join(" ")' "$SJ" 2>/dev/null || true)"
    all_bar_ids="$(jq -r '[.bar.layout[]?[]?.id] | join(" ")' "$SJ" 2>/dev/null || true)"
    grep -qw orbital.dock <<<"$left" || problem "the dock is not in the left section of the bar (left: ${left:-empty})"
    for w in orbital.tray orbital.indicators orbital.power orbital.keyboard orbital.divider orbital.clock; do
      grep -qw "$w" <<<"$right" || problem "$w is not in the right section of the bar (right: ${right:-empty})"
    done
    # keyboard, then the hairline, then the clock: the order is the whole point of the divider
    local order; order="$(jq -r '[.bar.layout.right[]?.id] | join(" ")' "$SJ" 2>/dev/null || true)"
    [[ $(awk '{for (i=1;i<=NF;i++) {if ($i=="orbital.keyboard") k=i; if ($i=="orbital.divider") d=i; if ($i=="orbital.clock") c=i}}
                       END {print (k && d && c && k<d && d<c) ? "yes" : "no"}' <<<"$order") == yes ]] \
      || problem "the right side of the bar is out of order (want keyboard, divider, clock: ${order:-empty})"
    grep -qw "$ws_provider" <<<"$all_bar_ids" \
      || problem "$ws_provider is not in the bar layout"
    for other_ws in orbital.workspaces omarchy.workspaces "$SPACES_ID"; do
      [[ $other_ws == "$ws_provider" ]] && continue
      grep -qw "$other_ws" <<<"$all_bar_ids" \
        && problem "conflicting workspace widget $other_ws is still in the bar layout alongside $ws_provider"
    done
    if (( FULL || APPLY_LAYOUT )); then
      [[ $(jq -r '.bar.centerAnchor // ""' "$SJ" 2>/dev/null || true) == "$ws_provider" ]] \
        || problem "the bar centerAnchor should be $ws_provider with the Orbital layout"
    fi
    # The full/default Orbital layout is written by this installer, so the bundled bell must be
    # there exactly once (elsewhere the bell is best-effort and not promised), and Quick access
    # items must no longer sit directly on the bar.
    if (( FULL || APPLY_LAYOUT )) && (( ! KEEP_BAR )) && bell_present; then
      [[ $(jq -c --arg b "$NOTIF_ID" '[.bar.layout.right[].id | select(. == $b)] | length' "$SJ") == 1 ]] \
        || problem "the notification bell ($NOTIF_ID) is missing or duplicated in the right section of the bar"
    fi
    if (( FULL || APPLY_LAYOUT )); then
      local qid
      for qid in omarchy.bluetooth io.github.twiking.omasettings omaplug omarchy.elsewhen; do
        in_bar "$qid" && problem "$qid should be in Tray Quick access, not in the bar layout"
      done
    fi
    # The installer never writes a bind to the retired bell, but a hand-kept
    # Hyprland config may still dispatch Super+N to it: point at it, do not fail.
    if user_hypr_has 'jankeesvw'; then
      warn "your Hyprland config still mentions jankeesvw (probably a Super+N bind); point that bind at '$NOTIF_ID' (see hypr/orbital-keys-windows.lua)"
    fi
  fi
  if (( FULL || APPLY_LAYOUT )); then
    (( KEEP_BAR )) || [[ $(jq -r '.bar.position' "$SJ") == bottom ]] || problem "the bar should be at the bottom with the Orbital layout"
  fi

  # Every file the theme hooks into has to exist, or Hyprland takes the whole config down.
  for f in "$HYPR/hyprland.lua" "$DROPIN/orbital.conf"; do
    [[ -f $f ]] || problem "$f is missing after the install"
  done
  if [[ -f $HYPR/hyprland.lua ]]; then
    local mod dangling=()
    for mod in orbital orbital-gaps orbital-bindings orbital-gestures orbital-keys-windows orbital-keyboard orbital-hyprtasking; do
      grep -qF "hypr.$mod\")" "$HYPR/hyprland.lua" && [[ ! -f $HYPR/$mod.lua ]] && dangling+=("$mod")
    done
    (( ${#dangling[@]} == 0 )) || problem "require() with no file: ${dangling[*]} (Hyprland would refuse to load the config)"
  fi
  for d in "$REPO"/plugins/*/; do
    id="$(basename "$d")"
    diff -rq "$d" "$PLUGINS/$id" >/dev/null 2>&1 || problem "plugins/$id in $PLUGINS differs from the package"
  done
  [[ -f $THEME_DIR/colors.toml ]] || problem "the theme is not in $THEME_DIR (omarchy theme set orbital would fail)"
  [[ -f $BASE/colors.toml ]] || problem "the color picker baseline ($BASE/colors.toml) is missing"

  (( ${#PROBLEMS[@]} == 0 ))
}

# ---------------------------------------------------------------------------------------------
# Run it.
# ---------------------------------------------------------------------------------------------
if [[ -t 0 && -t 1 ]] && (( ! DRY && ! UNINSTALL )) && [[ ${ORBITAL_INSTALL_NO_WAIT:-} != 1 ]]; then
  guided_setup || {
    status=$?
    if (( status == 130 )); then echo 'Installer cancelled; nothing was changed.'; exit 0; fi
    exit "$status"
  }
fi

(( UNINSTALL )) || handle_removed_bar
choose_theme_dir
if ! checks; then
  DONE=1   # nothing was touched; the exit handler must not try to roll back
  echo >&2
  echo "==> Cannot install yet. Nothing was changed." >&2
  for p in "${PROBLEMS[@]}"; do echo "    - $p" >&2; done
  exit 1
fi

# Optional: the plugins shell out to these. None is fatal, so this only names what goes empty,
# instead of leaving a blank widget with no explanation.
OPTIONAL_DEPS=(
  "hyprctl:gaps for the floating bar and the keyboard device list"
  "xkbcli:exotic layouts in the keyboard widget"
  "curl:weather in the clock"
  "timedatectl:timezone list for the world clock"
  "omarchy-reminder:reminder indicator"
  "omarchy-update-available:system update indicator"
  "omarchy-voxtype-status:dictation indicator"
)
for d in "${OPTIONAL_DEPS[@]}"; do
  command -v "${d%%:*}" >/dev/null || warn "${d%%:*} not found - ${d#*:} will be empty"
done
if (( ${#WARNINGS[@]} )) && ! (( DRY )); then
  say "Optional dependencies missing (the theme installs anyway):"
  for d in "${WARNINGS[@]}"; do echo "    $d"; done
fi

# Uninstall runs from here so every helper above is defined.
if (( UNINSTALL )); then DONE=1; uninstall; exit 0; fi

SNAP="$(mktemp -d)"
trap on_exit EXIT

ok=1
if (( ! DRY )); then
  if [[ -t 1 ]] && command -v gum >/dev/null 2>&1; then gum style --foreground 42 '[✓] Preparation checks passed'
  else printf '[✓] Preparation checks passed\n'; fi
fi
phase=1; phases=9
run_install_phase 'Install plugins' apply_plugins "$phase" "$phases" || ok=0
(( ok )) && { ((phase++)); run_install_phase 'Create the colour baseline' apply_baseline "$phase" "$phases" || ok=0; }
(( ok )) && { ((phase++)); run_install_phase 'Copy theme files' apply_theme_copy "$phase" "$phases" || ok=0; }
(( ok )) && { ((phase++)); run_install_phase 'Install Hyprland settings' apply_hypr "$phase" "$phases" || ok=0; }
(( ok )) && { ((phase++)); run_install_phase 'Install crash handling' apply_dropin "$phase" "$phases" || ok=0; }
(( ok )) && { ((phase++)); run_install_phase 'Configure the Omarchy shell' apply_shell_json "$phase" "$phases" || ok=0; }
(( ok )) && { ((phase++)); run_install_phase 'Enable plugins and arrange widgets' apply_enable "$phase" "$phases" || ok=0; }
(( ok )) && { ((phase++)); run_install_phase 'Apply desktop extras' apply_extras "$phase" "$phases" || ok=0; }
if (( ok )); then ((phase++)); run_install_phase 'Verify installation' verify_all "$phase" "$phases" || ok=0; fi

if (( ! ok )); then
  report_failure
  exit 1
fi

DONE=1
record_install_state || true
if (( ${#WARNINGS[@]} )); then
  say "Installed, with warnings (nothing is broken by these):"
  for d in "${WARNINGS[@]}"; do echo "    $d"; done
fi
if (( RESTART )) && (( ! DRY )); then
  say "Restarting the shell"
  if ! omarchy restart shell; then
    echo "    The shell did not restart; run 'omarchy restart shell' to see the theme." >&2
  fi
fi
if (( ACTIVATE_THEME )) && (( ! DRY )); then
  say 'Activating Orbital theme'
  if ! omarchy theme set orbital; then
    echo "    Installation succeeded, but activation failed. Run 'omarchy theme set orbital' to activate it later." >&2
  fi
else
  say 'Orbital is installed; the current theme remains active.'
  say 'To activate it later, run: omarchy theme set orbital'
fi
if [[ -t 0 && -t 1 ]] && (( ! DRY )) && [[ ${ORBITAL_INSTALL_NO_WAIT:-} != 1 ]] && [[ -n ${WAYLAND_DISPLAY:-} ]]; then
  say "Opening Orbital Settings"
  omarchy-shell shell summon orbital.settings '{}' >/dev/null 2>&1 || true
fi
echo "    Optional: set your avatar with  ~/.config/omarchy/plugins/orbital.account/orbital-avatar <image>"
