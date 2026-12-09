-- SANDEVISTAN / STEALTH: per-mode look and motion for Hyprland.
--
-- Installed to ~/.config/hypr/sandevistan-mode.lua and loaded at the end of
-- ~/.config/hypr/hyprland.lua, after Omarchy's defaults, the theme and your own
-- files, so it only adjusts what the active mode is about and leaves
-- everything else as you set it. sdvctl writes the mode to
-- ~/.local/state/sandevistan/look and reloads Hyprland under the transition's
-- cover. Settings this file doesn't mention stay exactly as you set them; set
-- `look = false` for a mode (sdvctl config) to keep your own look in it.
--
-- Remove the dofile line from hyprland.lua (or run the uninstaller) to drop it.

local home = os.getenv("HOME") or ""
local state = os.getenv("XDG_STATE_HOME")
if not state or state == "" then state = home .. "/.local/state" end

-- sdvctl writes the active mode's look here: "sandevistan", "stealth", or
-- "none" when that mode's `look` setting is off.
local mode = "sandevistan"
local f = io.open(state .. "/sandevistan/look", "r")
if not f then f = io.open(state .. "/sandevistan/mode", "r") end -- before the first switch
if f then
  local m = (f:read("*l") or ""):gsub("%s+", "")
  f:close()
  if m == "stealth" or m == "sandevistan" or m == "none" then mode = m end
end

-- The transition overlay: no compositor fade of its own (it animates itself).
hl.layer_rule({ match = { namespace = "^sandevistan-fx$" }, no_anim = true, animation = "none" })

if mode == "none" then
  -- This mode keeps your own Hyprland look.
elseif mode == "sandevistan" then
  -- Unleashed: snappier motion with a hint of overshoot, workspaces that
  -- slide, a living gradient border that slowly rotates around the focused
  -- window, and a low orange glow beneath it. The rotating border redraws
  -- continuously, which is why it belongs to this mode and not to Stealth.
  hl.curve("sdvSnap", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })
  hl.curve("sdvOut", { type = "bezier", points = { { 0.16, 1 }, { 0.3, 1 } } })
  hl.curve("sdvLinear", { type = "bezier", points = { { 0, 0 }, { 1, 1 } } })

  hl.animation({ leaf = "windows", enabled = true, speed = 3.0, bezier = "sdvSnap" })
  hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.2, bezier = "sdvSnap", style = "popin 78%" })
  hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.5, bezier = "sdvOut", style = "popin 78%" })
  hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.6, bezier = "sdvSnap" })
  hl.animation({ leaf = "workspaces", enabled = true, speed = 2.4, bezier = "sdvOut", style = "slidefade 14%" })
  hl.animation({ leaf = "border", enabled = true, speed = 3.0, bezier = "sdvOut" })
  hl.animation({ leaf = "borderangle", enabled = true, speed = 80, bezier = "sdvLinear", style = "loop" })

  hl.config({
    general = {
      col = {
        active_border = { colors = { "rgba(ff4d00ff)", "rgba(ff3388ff)", "rgba(00e5ffee)", "rgba(ff4d00ff)" }, angle = 45 },
      },
    },
    decoration = {
      shadow = {
        enabled = true,
        range = 22,
        render_power = 3,
        color = "rgba(ff4d0038)",
        color_inactive = "rgba(00000000)",
      },
    },
  })
else
  -- Stealth: quiet, quick, almost imperceptible motion; no blur, no glow, no
  -- rotating border, nothing that keeps the compositor drawing when you
  -- aren't doing anything. A single thin steel line marks focus.
  hl.curve("stlQuiet", { type = "bezier", points = { { 0.25, 0.1 }, { 0.25, 1 } } })

  hl.animation({ leaf = "windows", enabled = true, speed = 2.2, bezier = "stlQuiet" })
  hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.2, bezier = "stlQuiet", style = "popin 96%" })
  hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.0, bezier = "stlQuiet", style = "popin 96%" })
  hl.animation({ leaf = "workspaces", enabled = false })
  hl.animation({ leaf = "borderangle", enabled = false })
  hl.animation({ leaf = "border", enabled = true, speed = 2.0, bezier = "stlQuiet" })

  hl.config({
    general = {
      col = {
        active_border = "rgba(6fa3b0cc)",
        inactive_border = "rgba(2b343d66)",
      },
    },
    decoration = {
      shadow = { enabled = false },
      blur = { enabled = false },
    },
  })
end
