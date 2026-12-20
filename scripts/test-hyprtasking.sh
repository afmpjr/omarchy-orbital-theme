#!/usr/bin/env bash
# Isolated unit & contract tests for hypr/orbital-hyprtasking.lua and bin/orbital-hyprtasking.
# Uses mktemp sandbox and stubbed hyprctl / Lua mocks; never touches live Hyprland.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
LUA_MOD="$REPO/hypr/orbital-hyprtasking.lua"
HELPER="$REPO/bin/orbital-hyprtasking"

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

PASS=0
ok() {
  echo "ok   - $*"
  PASS=$((PASS + 1))
}
bad() {
  echo "FAIL - $*" >&2
  exit 1
}

export HOME="$T/home"
mkdir -p "$HOME/.local/state/omarchy" "$HOME/.local/share/orbital-hyprtasking" "$HOME/.local/bin" "$HOME/.config/hypr" "$T/bin"

LUA_BIN="$(command -v lua || command -v luajit || true)"
[[ -n $LUA_BIN ]] || bad "lua/luajit not found"

# --- Lua harness helper -------------------------------------------------------
cat > "$T/run_lua_case.lua" <<'EOF'
local mod_path = arg[1]
local mode = arg[2]

local calls = {
  loads = {},
  configs = {},
  unbinds = {},
  binds = {},
  toggles = {},
  prints = {},
}

local orig_print = print
_G.print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do
    parts[#parts + 1] = tostring(select(i, ...))
  end
  table.insert(calls.prints, table.concat(parts, " "))
end

_G.hl = {
  plugin = {
    load = function(path)
      table.insert(calls.loads, path)
      if mode == "loaded" or mode == "no_helper" or mode == "two_pass" then
        _G.hl.plugin.hyprtasking = {
          toggle = function(target)
            table.insert(calls.toggles, target)
          end,
        }
      end
      -- In "fail_exit" mode, hl.plugin.load runs but leaves hl.plugin.hyprtasking nil.
    end,
  },
  config = function(tbl)
    table.insert(calls.configs, tbl)
  end,
  unbind = function(keys)
    table.insert(calls.unbinds, keys)
  end,
  bind = function(keys, dispatcher, opts)
    table.insert(calls.binds, { keys = keys, dispatcher = dispatcher, opts = opts })
  end,
  dsp = {
    exec_cmd = function(cmd)
      return { exec = cmd }
    end,
  },
}

_G.o = {
  shell_quote = function(v)
    return "'" .. tostring(v):gsub("'", "'\\''") .. "'"
  end,
  cmd_present = function(cmd)
    if mode == "no_helper" then
      return false
    end
    return cmd == "orbital-hyprtasking"
  end,
  bind = function(keys, desc, dispatcher, opts)
    table.insert(calls.binds, { keys = keys, desc = desc, dispatcher = dispatcher, opts = opts })
  end,
}

dofile(mod_path)
if mode == "two_pass" then
  -- Simulate Hyprland's second config pass after plugin load, with hl.plugin.hyprtasking already populated.
  dofile(mod_path)
end

-- Emit deterministic summary lines for shell assertions
orig_print("SUMMARY loads=" .. #calls.loads .. " configs=" .. #calls.configs .. " unbinds=" .. #calls.unbinds .. " binds=" .. #calls.binds)
for _, m in ipairs(calls.prints) do orig_print("PRINT " .. m) end
for _, p in ipairs(calls.loads) do orig_print("LOAD " .. p) end
for _, u in ipairs(calls.unbinds) do orig_print("UNBIND " .. u) end
for _, b in ipairs(calls.binds) do
  local dtype = type(b.dispatcher)
  local dval = dtype == "string" and b.dispatcher or dtype
  orig_print("BIND keys=" .. tostring(b.keys) .. " desc=" .. tostring(b.desc) .. " disp=" .. dval)
  if dtype == "function" then
    b.dispatcher()
  end
end
for _, t in ipairs(calls.toggles) do orig_print("TOGGLE " .. tostring(t)) end
local cfg = calls.configs[1]
if cfg and cfg.plugin and cfg.plugin.hyprtasking then
  local h = cfg.plugin.hyprtasking
  orig_print(string.format("CFG layout=%s bg=0x%08x gestures=%s jump=%s reload=%s label=0x%08x",
    tostring(h.layout),
    h.bg_color or 0,
    tostring(h.gestures and h.gestures.enabled),
    tostring(h.jump and h.jump.enabled),
    tostring(h.close_overview_on_reload),
    h.jump and h.jump.label_color or 0))
end
EOF

reset_home() {
  rm -rf "$HOME/.local/state/omarchy"/* "$HOME/.local/share/orbital-hyprtasking"/* "$HOME/.local/bin"/* "$HOME/.config/hypr"/*
}

# 1. Missing .so: passive no-op
reset_home
out="$("$LUA_BIN" "$T/run_lua_case.lua" "$LUA_MOD" "loaded")"
grep -q '^SUMMARY loads=0 configs=0 unbinds=0 binds=0$' <<<"$out" || bad "missing .so should be passive: $out"
ok "Lua guard: missing .so is passive and leaves SUPER+TAB untouched"

# 2. ABI fail_exit: .so exists, load runs, plugin table stays nil
reset_home
touch "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
out="$("$LUA_BIN" "$T/run_lua_case.lua" "$LUA_MOD" "fail_exit")"
grep -q '^SUMMARY loads=1 configs=0 unbinds=0 binds=0$' <<<"$out" || bad "fail_exit should skip config/binds: $out"
ok "Lua guard: ABI fail_exit leaves startup and fallback SUPER+TAB intact"

# 3. Loaded plugin + custom accent + helper bind
reset_home
touch "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
printf '{"name":"#12AB34","border":"rgba(12ab3444)"}\n' > "$HOME/.local/state/omarchy/orbital-accent.json"
printf '#!/bin/sh\n' > "$HOME/.local/bin/orbital-hyprtasking"
chmod +x "$HOME/.local/bin/orbital-hyprtasking"
out="$("$LUA_BIN" "$T/run_lua_case.lua" "$LUA_MOD" "loaded")"
grep -q '^SUMMARY loads=1 configs=1 unbinds=1 binds=1$' <<<"$out" || bad "loaded summary mismatch: $out"
grep -q '^CFG layout=grid bg=0xff0a1422 gestures=0 jump=0 reload=1 label=0xff12ab34$' <<<"$out" || bad "loaded config mismatch: $out"
grep -q "^UNBIND SUPER + TAB$" <<<"$out" || bad "expected SUPER + TAB unbind: $out"
grep -q "BIND keys=SUPER + TAB .*disp='.*/orbital-hyprtasking' auto" <<<"$out" || bad "expected helper bind: $out"
ok "Lua config: Orbital palette, gestures=0, jump=0, close_overview_on_reload=1, SUPER+TAB bound"

# 4. Accent fallback (#39A9FF) when orbital-accent.json absent
reset_home
touch "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
out="$("$LUA_BIN" "$T/run_lua_case.lua" "$LUA_MOD" "loaded")"
grep -q 'label=0xff39a9ff$' <<<"$out" || bad "expected #39A9FF fallback accent: $out"
ok "Lua accent: falls back to #39A9FF when orbital-accent.json is missing"

# 5. macos-like preset conflict guard
reset_home
touch "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
printf 'macos-like\n' > "$HOME/.config/hypr/keybindings-preset"
out="$("$LUA_BIN" "$T/run_lua_case.lua" "$LUA_MOD" "loaded")"
grep -q 'skipping SUPER + TAB bind to preserve Cmd+Tab' <<<"$out" || bad "expected macos-like warning: $out"
grep -q '^SUMMARY loads=1 configs=1 unbinds=0 binds=0$' <<<"$out" || bad "macos-like should skip SUPER+TAB bind: $out"
ok "Lua guard: macos-like preset preserves Cmd+Tab on SUPER+TAB"

# 6. macos-like allows custom hotkey
reset_home
touch "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
printf 'macos-like\n' > "$HOME/.config/hypr/keybindings-preset"
printf '{"enabled":true,"hotkey":"SUPER + GRAVE","layout":"linear"}\n' > "$HOME/.local/state/omarchy/orbital-hyprtasking.json"
out="$("$LUA_BIN" "$T/run_lua_case.lua" "$LUA_MOD" "loaded")"
grep -q '^UNBIND SUPER + GRAVE$' <<<"$out" || bad "expected custom hotkey unbind: $out"
grep -q 'BIND keys=SUPER + GRAVE ' <<<"$out" || bad "expected custom hotkey bind: $out"
grep -q 'CFG layout=linear ' <<<"$out" || bad "expected linear initial layout: $out"
ok "Lua hotkey: custom hotkey works under macos-like preset"

# 7. enabled=false in state JSON returns early
reset_home
touch "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
printf '{"enabled":false}\n' > "$HOME/.local/state/omarchy/orbital-hyprtasking.json"
out="$("$LUA_BIN" "$T/run_lua_case.lua" "$LUA_MOD" "loaded")"
grep -q '^SUMMARY loads=0 configs=0 unbinds=0 binds=0$' <<<"$out" || bad "enabled=false should skip load/bind: $out"
ok "Lua state: enabled=false disables module cleanly"

# 8. Missing helper binary falls back to Lua toggle('cursor')
reset_home
touch "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
out="$("$LUA_BIN" "$T/run_lua_case.lua" "$LUA_MOD" "no_helper")"
grep -q '^TOGGLE cursor$' <<<"$out" || bad "missing helper should fall back to toggle('cursor'): $out"
ok "Lua fallback: missing helper invokes hl.plugin.hyprtasking.toggle('cursor')"

# 8b. Two-pass reload regression (ST-560): hl.plugin.load must run on pass 2 even when hl.plugin.hyprtasking is populated
reset_home
touch "$HOME/.local/share/orbital-hyprtasking/libhyprtasking.so"
out="$("$LUA_BIN" "$T/run_lua_case.lua" "$LUA_MOD" "two_pass")"
grep -q '^SUMMARY loads=2 configs=2 unbinds=2 binds=2$' <<<"$out" || bad "two-pass reload must call hl.plugin.load on every pass (ST-560): $out"
ok "Lua reload (ST-560): 2-pass reload keeps calling hl.plugin.load when hl.plugin.hyprtasking is already populated"

# --- bin/orbital-hyprtasking stubbed hyprctl tests ----------------------------
cat > "$T/bin/hyprctl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
LOG="$HOME/hyprctl-calls.log"
if [[ ${1:-} == "-j" ]]; then
  shift
  case "${1:-}" in
    cursorpos)
      cat "$HOME/mock-cursorpos.json"
      ;;
    monitors)
      cat "$HOME/mock-monitors.json"
      ;;
    workspaces)
      cat "$HOME/mock-workspaces.json"
      ;;
    getoption)
      printf '{"option":"%s","str":"%s","set":true}\n' "${2:-}" "${MOCK_CURRENT_LAYOUT:-grid}"
      ;;
    *)
      echo "{}"
      ;;
  esac
  exit 0
fi

printf '%s\n' "$*" >> "$LOG"
if [[ ${1:-} == "eval" ]] && [[ ${MOCK_PLUGIN_LOADED:-1} == "0" ]]; then
  echo 'error: hyprtasking plugin is not loaded' >&2
  exit 7
fi
exit 0
STUB
chmod +x "$T/bin/hyprctl"

export PATH="$T/bin:$PATH"

write_mock_scene() {
  local cursor="$1" monitors="$2" workspaces="$3"
  printf '%s\n' "$cursor" > "$HOME/mock-cursorpos.json"
  printf '%s\n' "$monitors" > "$HOME/mock-monitors.json"
  printf '%s\n' "$workspaces" > "$HOME/mock-workspaces.json"
  : > "$HOME/hyprctl-calls.log"
}

# 9. auto mode: 1920x1080 scale 1.0 with 3 occupied normal workspaces (+ special & empty) -> linear, keyword BEFORE toggle('cursor')
reset_home
write_mock_scene \
  '{"x":500,"y":500}' \
  '[{"id":0,"name":"DP-1","width":1920,"height":1080,"scale":1,"transform":0,"x":0,"y":0,"focused":true}]' \
  '[{"id":1,"name":"1","monitorID":0,"windows":2},{"id":2,"name":"2","monitorID":0,"windows":1},{"id":3,"name":"3","monitorID":0,"windows":1},{"id":4,"name":"4","monitorID":0,"windows":0},{"id":null,"name":"special:qconsole","monitorID":0,"windows":1},{"id":-99,"name":"special:scratchpad","monitorID":0,"windows":2}]'

MOCK_CURRENT_LAYOUT=grid "$HELPER" auto
mapfile -t calls < "$HOME/hyprctl-calls.log"
[[ ${#calls[@]} -eq 2 ]] || bad "expected 2 mutating hyprctl calls, got ${#calls[@]}: ${calls[*]}"
[[ ${calls[0]} == "keyword plugin:hyprtasking:layout linear" ]] || bad "first call must set layout linear: ${calls[0]}"
[[ ${calls[1]} == *'toggle("cursor")'* ]] || bad "second call must toggle('cursor'): ${calls[1]}"
[[ ${calls[1]} != *'all'* ]] || bad "must never use toggle('all'): ${calls[1]}"
ok "Helper auto: <=4 occupied normal workspaces on 1920x1080 selects linear before toggle('cursor')"

# 10. auto mode: >4 occupied normal workspaces -> grid (skips redundant keyword when already grid)
write_mock_scene \
  '{"x":500,"y":500}' \
  '[{"id":0,"name":"DP-1","width":1920,"height":1080,"scale":1,"transform":0,"x":0,"y":0,"focused":true}]' \
  '[{"id":1,"name":"1","monitorID":0,"windows":1},{"id":2,"name":"2","monitorID":0,"windows":1},{"id":3,"name":"3","monitorID":0,"windows":1},{"id":4,"name":"4","monitorID":0,"windows":1},{"id":5,"name":"5","monitorID":0,"windows":1}]'

layout="$(MOCK_CURRENT_LAYOUT=grid "$HELPER" --print-layout auto)"
[[ $layout == "grid" ]] || bad "expected grid for 5 workspaces, got $layout"
MOCK_CURRENT_LAYOUT=grid "$HELPER" auto
mapfile -t calls < "$HOME/hyprctl-calls.log"
[[ ${#calls[@]} -eq 1 ]] || bad "expected 1 hyprctl call when layout already grid, got ${#calls[@]}"
[[ ${calls[0]} == *'toggle("cursor")'* ]] || bad "expected toggle('cursor'): ${calls[0]}"
ok "Helper auto: >4 occupied workspaces selects grid and avoids redundant keyword reload"

# 11. Narrow display (1366x768) & scaled display (1920x1080 @ 1.5 -> 1280 logical) -> fallback grid (#152)
write_mock_scene \
  '{"x":200,"y":200}' \
  '[{"id":0,"name":"eDP-1","width":1366,"height":768,"scale":1,"transform":0,"x":0,"y":0,"focused":true}]' \
  '[{"id":1,"name":"1","monitorID":0,"windows":1},{"id":2,"name":"2","monitorID":0,"windows":1}]'
layout="$("$HELPER" --print-layout auto)"
[[ $layout == "grid" ]] || bad "expected grid fallback on 1366x768 (#152), got $layout"

write_mock_scene \
  '{"x":200,"y":200}' \
  '[{"id":0,"name":"eDP-1","width":1920,"height":1080,"scale":1.5,"transform":0,"x":0,"y":0,"focused":true}]' \
  '[{"id":1,"name":"1","monitorID":0,"windows":1}]'
layout="$("$HELPER" --print-layout auto)"
[[ $layout == "grid" ]] || bad "expected grid fallback on 1920x1080@1.5x (#152), got $layout"
ok "Helper safeguard (#152): narrow/scaled displays fall back to grid"

# 12. Multi-monitor cursor selection & transform=1 (rotated 1080x1920 -> 1920 logical width)
write_mock_scene \
  '{"x":2000,"y":400}' \
  '[{"id":0,"name":"eDP-1","width":1366,"height":768,"scale":1,"transform":0,"x":0,"y":0,"focused":true},{"id":1,"name":"DP-2","width":1080,"height":1920,"scale":1,"transform":1,"x":1366,"y":0,"focused":false}]' \
  '[{"id":1,"name":"1","monitorID":0,"windows":1},{"id":2,"name":"2","monitorID":0,"windows":1},{"id":3,"name":"3","monitorID":0,"windows":1},{"id":4,"name":"4","monitorID":0,"windows":1},{"id":5,"name":"5","monitorID":0,"windows":1},{"id":6,"name":"6","monitorID":1,"windows":1},{"id":7,"name":"7","monitorID":1,"windows":1}]'
status_json="$(MOCK_PLUGIN_LOADED=1 "$HELPER" --status)"
jq -e '.monitorId == 1 and .logicalWidth == 1920 and .occupied == 2 and .layout == "linear" and .pluginLoaded == true' <<<"$status_json" >/dev/null \
  || bad "unexpected multi-monitor status JSON: $status_json"
if grep -qE 'keyword|toggle' "$HOME/hyprctl-calls.log"; then
  bad "--status must not mutate hyprctl: $(cat "$HOME/hyprctl-calls.log")"
fi
ok "Helper multi-monitor: cursor monitor selection + rotated transform=1 + --status verified"

# 13. Explicit overrides & invalid argument rejection
[[ $("$HELPER" --print-layout grid) == "grid" ]] || bad "explicit grid failed"
[[ $("$HELPER" --print-layout linear) == "linear" ]] || bad "explicit linear failed"
set +e
"$HELPER" bogus >/dev/null 2>&1
rc=$?
set -e
[[ $rc -eq 2 ]] || bad "invalid mode should exit 2, got $rc"
ok "Helper CLI: explicit grid/linear overrides and exit 2 on invalid mode"

echo "orbital test-hyprtasking: OK ($PASS assertions)"
