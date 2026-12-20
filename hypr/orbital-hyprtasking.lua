-- Orbital Hyprtasking: passive integration for the optional external
-- orbital-hyprtasking / raybbian/hyprtasking Hyprland plugin.
--
-- Hard constraints:
--   - Zero C++/binary vendoring and zero auto-build/hyprpm calls.
--   - Strictly passive: if the .so is absent, fails ABI check (fail_exit), or is
--     disabled in state, return cleanly without breaking startup or SUPER+TAB.

local function trim(s)
  if type(s) ~= "string" then
    return ""
  end
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function read_file(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  return content
end

local function file_readable(path)
  local f = io.open(path, "r")
  if f then
    f:close()
    return true
  end
  return false
end

local function parse_json_bool(raw, key)
  local val = raw:match('"' .. key .. '"%s*:%s*(%a+)')
  if val == "true" then
    return true
  elseif val == "false" then
    return false
  end
  return nil
end

local function parse_json_string(raw, key)
  return raw:match('"' .. key .. '"%s*:%s*"([^"\r\n]*)"')
end

local function normalize_chord(chord)
  local cleaned = trim(chord):upper():gsub("%s*%+%s*", "+"):gsub("%s+", " ")
  return cleaned
end

local function resolve_accent_hex(home)
  local fallback = "39A9FF"
  local raw = read_file(home .. "/.local/state/omarchy/orbital-accent.json")
  if not raw then
    return fallback
  end

  local name = parse_json_string(raw, "name")
  if name then
    local hex = name:match("^#(%x%x%x%x%x%x)$")
    if hex then
      return hex:upper()
    end
    if name:lower() == "blue" then
      return fallback
    end
  end

  local border = raw:match('"border"%s*:%s*"rgba%((%x%x%x%x%x%x)%x%x%)"')
  if border then
    return border:upper()
  end

  return fallback
end

local function read_state(home)
  local cfg = {
    enabled = true,
    hotkey = "SUPER + TAB",
    layout = "auto",
    override_macos_tab = false,
  }

  local state_path = os.getenv("ORBITAL_HYPRTASKING_STATE")
  if not state_path or state_path == "" then
    state_path = home .. "/.local/state/omarchy/orbital-hyprtasking.json"
  end

  local raw = read_file(state_path)
  if not raw then
    return cfg
  end

  local enabled = parse_json_bool(raw, "enabled")
  if enabled ~= nil then
    cfg.enabled = enabled
  end

  local hotkey = parse_json_string(raw, "hotkey")
  if hotkey and trim(hotkey) ~= "" then
    cfg.hotkey = trim(hotkey)
  end

  local layout = parse_json_string(raw, "layout")
  if layout == "auto" or layout == "grid" or layout == "linear" then
    cfg.layout = layout
  end

  local override_macos = parse_json_bool(raw, "override_macos_tab")
  if override_macos ~= nil then
    cfg.override_macos_tab = override_macos
  end

  return cfg
end

local function is_macos_preset(home)
  local raw = read_file(home .. "/.config/hypr/keybindings-preset")
  if not raw then
    return false
  end
  return trim(raw):lower() == "macos-like"
end

local function resolve_helper_command(home)
  local local_bin = home .. "/.local/bin/orbital-hyprtasking"
  if file_readable(local_bin) then
    return local_bin
  end
  if o and type(o.cmd_present) == "function" and o.cmd_present("orbital-hyprtasking") then
    return "orbital-hyprtasking"
  end
  return nil
end

local function init_orbital_hyprtasking()
  local home = os.getenv("HOME") or ""
  local cfg = read_state(home)

  if not cfg.enabled then
    return
  end

  if not (hl and hl.plugin) then
    return
  end

  local so_path = os.getenv("ORBITAL_HYPRTASKING_SO")
  if not so_path or so_path == "" then
    so_path = home .. "/.local/share/orbital-hyprtasking/libhyprtasking.so"
  end

  -- Register the plugin on every config pass: Hyprland's CPluginSystem unloads
  -- any loaded .so omitted on a subsequent reload pass, causing a reload loop.
  if file_readable(so_path) and type(hl.plugin.load) == "function" then
    pcall(hl.plugin.load, so_path)
  end

  -- Mandatory passive guard: if the plugin is absent or failed ABI init
  -- (fail_exit), leave Hyprland startup and default SUPER+TAB untouched.
  if not hl.plugin.hyprtasking then
    return
  end

  local accent_hex = resolve_accent_hex(home)
  local initial_layout = (cfg.layout == "linear" or cfg.layout == "grid") and cfg.layout or "grid"

  hl.config({
    plugin = {
      hyprtasking = {
        layout = initial_layout,
        bg_color = 0xff0A1422,
        gap_size = 10,
        border_size = 2,
        exit_on_hovered = 0,
        warp_on_move_window = 1,
        close_overview_on_reload = 1,
        -- Disable built-in gestures to avoid collision with Omarchy gestures.lua
        -- and Orbital's 4-finger swipe in hypr/orbital-gestures.lua.
        gestures = {
          enabled = 0,
        },
        -- Keep jump labels disabled by default (upstream #139), styled with Orbital palette.
        jump = {
          enabled = 0,
          show_workspace_names = 0,
          label_color = tonumber("ff" .. accent_hex, 16),
          label_background = 0xcc0A1422,
          label_size = 32,
        },
        grid = {
          rows = 3,
          cols = 3,
          loop = 0,
          layers = 1,
          loop_layers = 1,
          gaps_use_aspect_ratio = 1,
        },
        linear = {
          blur = 1,
          height = 300,
          scroll_speed = 1.0,
          top = 0,
        },
      },
    },
  })

  if is_macos_preset(home) and normalize_chord(cfg.hotkey) == "SUPER+TAB" and not cfg.override_macos_tab then
    print("[orbital-hyprtasking] macos-like keybindings preset is active; skipping SUPER + TAB bind to preserve Cmd+Tab")
    return
  end

  local action
  local helper = resolve_helper_command(home)
  if helper then
    local quoted = (o and type(o.shell_quote) == "function") and o.shell_quote(helper) or ("'" .. helper:gsub("'", "'\\''") .. "'")
    action = quoted .. " " .. cfg.layout
  else
    action = function()
      hl.plugin.hyprtasking.toggle("cursor")
    end
  end

  if type(hl.unbind) == "function" then
    hl.unbind(cfg.hotkey)
  end

  if o and type(o.bind) == "function" then
    o.bind(cfg.hotkey, "Workspace overview (Orbital Hyprtasking)", action)
  elseif type(hl.bind) == "function" then
    local dispatcher = type(action) == "string" and hl.dsp and hl.dsp.exec_cmd and hl.dsp.exec_cmd(action) or action
    hl.bind(cfg.hotkey, dispatcher, { description = "Workspace overview (Orbital Hyprtasking)" })
  end
end

init_orbital_hyprtasking()
