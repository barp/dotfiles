-- Learn how to configure Hyprland: https://wiki.hypr.land/Configuring/Start/

-- Omarchy's bootstrap keeps path setup out of this user config.
dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Disable all Omarchy default bindings. Add your own in hypr/bindings.lua.
-- omarchy_default_bindings = false
--
-- Or disable only bindings for Omarchy's preinstalled apps/web apps while
-- keeping core window-manager bindings:
-- omarchy_preinstalled_bindings = false

-- Load Omarchy defaults.
-- Your own gestures replace Omarchy's defaults.
omarchy_default_gestures = false

require("default.hypr.omarchy")

-- Put your personal overrides in these files. They're loaded after Omarchy's
-- defaults so package updates can improve the defaults without rewriting your
-- ~/.config/hypr files.
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")

-- Toggle config flags dynamically.
require("default.hypr.toggles")

-- Add any other personal Hyprland configuration below.
-- o.window("qemu", { workspace = "5" })

-- Video decode: use Mesa's radeonsi VA-API driver on the AMD iGPU instead of
-- the nvidia-vaapi-driver shim that Omarchy's default/hypr/nvidia.lua selects.
-- That shim (libva-nvidia-driver 0.0.17) deadlocks on H.264 here, which froze
-- H.264 video in Chrome/Slack (Patreon, X, Vimeo) while VP9/AV1 sites like
-- YouTube kept working. NVIDIA's own decode paths (NVDEC/cuvid/VDPAU) are fine,
-- so this is a shim bug, not a driver bug. Chrome already renders on the AMD
-- node (--render-node-override=/dev/dri/renderD129), which radeonsi decodes
-- H.264/VP9/AV1 on correctly.
-- Only VA-API video decode is affected: Vulkan/OpenGL/CUDA and games are not
-- (__GLX_VENDOR_LIBRARY_NAME stays "nvidia").
hl.env("LIBVA_DRIVER_NAME", "radeonsi")

-- Sentence-miner word picker: a transient review dialog, not a tiled window.
-- Floats centered so it lands over the game without reflowing the workspace.
o.window({ class = "^dev\\.local\\.sentence-miner\\.picker$" }, {
  float = true,
  center = true,
  size = { 860, 820 },
})

-- Keep the screensaver and idle lock away while a game is up. Omarchy ships
-- idle_inhibit only for the Steam client, RetroArch, Moonlight and GeForce NOW,
-- so Proton/native games (class steam_app_<id>) still idled out mid-session.
-- "always" rather than "fullscreen": a borderless-windowed game counts too.
o.window({ class = "^steam_app_\\d+$" }, { idle_inhibit = "always" })
o.window({ class = "^gamescope$" }, { idle_inhibit = "always" })

-- A2Tools DPS meter: an overlay, so it must float above the game rather than
-- tile beside it, and stay put when the workspace changes. Rule shape is from
-- the project's own Linux docs (docs/linux.md).
-- The -default-opacity tag is ours: Omarchy dims unfocused windows to 0.96, and
-- an overlay is unfocused by definition, so it would never render at full
-- strength. The meter has its own transparency setting; let that own it.
o.window({ class = "^(a2tools\\-dps\\-meter)$" }, {
  float       = true,
  pin         = true,
  no_blur     = true,
  border_size = 0,
  tag         = "-default-opacity",
  opacity     = "1 1",
})

-- SUPER + drag moves (left button) or resizes (right button) the focused
-- window. On a fullscreen game that drops fullscreen and leaves a small
-- floating window, and SUPER is held constantly while playing -- sentence
-- mining lives on SUPER+M -- so a stray click during that lands as a drag.
--
-- Hyprland has no "immovable" window rule, so the binds themselves are
-- switched off while a game holds focus and switched back on when it doesn't.
-- Rebound here rather than reused because o.bind() does not hand back the
-- keybind object, and set_enabled() needs it.
hl.unbind("SUPER + mouse:272")
hl.unbind("SUPER + mouse:273")

local drag_binds = {
  hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "Move window" }),
  hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Resize window" }),
}

local function sync_drag_binds()
  local win = hl.get_active_window()
  local class = win and win.class or ""
  local is_game = class:match("^steam_app_%d+$") ~= nil or class == "gamescope"

  for _, bind in ipairs(drag_binds) do
    bind:set_enabled(not is_game)
  end
end

-- workspace.active covers leaving a game's workspace; window.active covers
-- alt-tabbing within one and the game exiting.
hl.on("window.active", sync_drag_binds)
hl.on("workspace.active", sync_drag_binds)
sync_drag_binds()
