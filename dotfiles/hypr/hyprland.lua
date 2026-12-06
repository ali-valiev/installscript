-- Rice: Gruvbox Dark Hard, taken from the user's dwm/dmenu (suckless) themes.
-- machine.lua is written by the installer.
local m    = require("machine")
local mod  = "SUPER"
local term = "alacritty"
local menu = "fuzzel"

-- Palette (base16 Gruvbox Dark Hard; dwm used bg0, fg, bg3, fg-light, black)
local c = {
    bg0 = "1d2021", bg1 = "3c3836", bg2 = "504945", bg3 = "665c54",
    fg  = "d5c4a1", fg_light = "fbf1c7", black = "000000",
}

local GAPS = 7   -- dwm gappx; Super+= / Super+- change it, Super+Shift+= resets

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
if m.nvidiaOnly then
    hl.env("LIBVA_DRIVER_NAME", "nvidia")
    hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
end

hl.on("hyprland.start", function()
    hl.exec_cmd("waybar")
    hl.exec_cmd("mako")
    hl.exec_cmd("python3 ~/.config/hypr/scripts/layoutnotify.py")   -- popup on Alt+Shift layout switch
    hl.exec_cmd("sh ~/.config/hypr/scripts/wallpaper.sh")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("nm-applet --indicator")
    hl.exec_cmd("systemctl --user start hyprpolkitagent")
    hl.exec_cmd("wl-paste --watch cliphist store")
end)

hl.config({
    general = {
        gaps_in = math.ceil(GAPS / 2), gaps_out = GAPS, border_size = 2, layout = "master",
        resize_on_border = true,   -- floating windows: drag edges to resize
        col = {
            active_border   = "rgb(" .. c.fg_light .. ")",
            inactive_border = "rgb(" .. c.bg3 .. ")",
        },
    },
    decoration = {
        rounding = 6,
        shadow = { enabled = true, range = 10, render_power = 3, color = 0x88000000 },
        blur   = { enabled = true, size = 5, passes = 2 },
    },
    -- dwm tile with attachaside: master left (55%), new windows go to the top of the stack
    master = { mfact = 0.55, new_status = "slave", new_on_top = true },
    animations = { enabled = false },   -- snappy: no animations at all
    input = {
        kb_layout = m.kbLayouts, kb_options = "grp:alt_shift_toggle",
        follow_mouse = 1,
        touchpad = { natural_scroll = true },
    },
    misc = { disable_hyprland_logo = true, background_color = "rgb(" .. c.bg0 .. ")" },
})

hl.layer_rule({ match = { namespace = "waybar" }, blur = true, ignore_alpha = 0.5 })   -- ignore_alpha: no blur left behind when the bar is hidden

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

local function run(keys, cmd, opts) hl.bind(keys, hl.dsp.exec_cmd(cmd), opts) end

run(mod .. " + Return", term)
run(mod .. " + Space",  menu)
run(mod .. " + E",      m.fileManager)
run(mod .. " + Escape", "hyprlock")
run(mod .. " + SHIFT + Q", "sh ~/.config/hypr/scripts/powermenu.sh")
run(mod .. " + A",         "sh ~/.config/hypr/scripts/volumemenu.sh")
run(mod .. " + B",         "pkill -SIGUSR1 -x waybar")   -- hide/show the bar, as in dwm
run(mod .. " + SHIFT + B", "sh ~/.config/hypr/scripts/wallpaper.sh")   -- new random wallpaper, as in dwm
run(mod .. " + C",      "cliphist list | fuzzel --dmenu | cliphist decode | wl-copy")
run(mod .. " + SHIFT + S", "sh -c 'area=$(slurp) && grim -g \"$area\" -t ppm - | satty --filename - --copy-command wl-copy --early-exit'")
hl.bind(mod .. " + Q",         hl.dsp.window.close())
hl.bind(mod .. " + V",         hl.dsp.window.float({ action = "toggle" }))
hl.bind(mod .. " + F",         hl.dsp.window.fullscreen())
hl.bind(mod .. " + SHIFT + M", hl.dsp.exit())

-- Like dwm: J/K next/previous window, H/L master width, Shift+Return swaps with master
hl.bind(mod .. " + J",            hl.dsp.layout("cyclenext"))
hl.bind(mod .. " + K",            hl.dsp.layout("cycleprev"))
hl.bind(mod .. " + H",            hl.dsp.layout("mfact -0.05"), { repeating = true })
hl.bind(mod .. " + L",            hl.dsp.layout("mfact +0.05"), { repeating = true })
hl.bind(mod .. " + SHIFT + Return", hl.dsp.layout("swapwithmaster auto"))
for key, dir in pairs({ left = "left", down = "down", up = "up", right = "right" }) do
    hl.bind(mod .. " + " .. key, hl.dsp.focus({ direction = dir }))   -- arrows: focus by direction
end

-- Floating mode, per workspace: Super+T switches the focused workspace between tiling and
-- floating. Floating: windows stay where they were; drag with Super+left mouse, resize from
-- the edges or with Super+right mouse. New windows on that workspace open floating.
local float_ws = {}

local function float_in_place(boxes)   -- boxes taken before any window floats (the rest re-tile)
    for _, b in ipairs(boxes) do
        local sel = "address:" .. b.address
        hl.dispatch(hl.dsp.window.float({ action = "enable", window = sel }))
        hl.dispatch(hl.dsp.window.resize({ x = b.w, y = b.h, exact = true, window = sel }))
        hl.dispatch(hl.dsp.window.move({ x = b.x, y = b.y, exact = true, window = sel }))
    end
end

local function toggle_float_mode()
    local ws = hl.get_active_workspace()
    if not ws then return end
    float_ws[ws.id] = not float_ws[ws.id] or nil
    local boxes = {}
    for _, w in ipairs(hl.get_workspace_windows(ws.id)) do
        if float_ws[ws.id] and not w.floating then
            boxes[#boxes + 1] = { address = w.address, x = w.at.x, y = w.at.y, w = w.size.x, h = w.size.y }
        elseif not float_ws[ws.id] and w.floating then
            hl.dispatch(hl.dsp.window.float({ action = "disable", window = "address:" .. w.address }))
        end
    end
    float_in_place(boxes)
end

local function float_if_mode(w)   -- new or moved-in window: floating, 60% x 65% of the screen, centred
    if not (w and w.workspace and float_ws[w.workspace.id] and not w.floating) then return end
    local sel = "address:" .. w.address
    hl.dispatch(hl.dsp.window.float({ action = "enable", window = sel }))
    local mon = w.monitor or hl.get_active_monitor()
    if mon and mon.width then
        hl.dispatch(hl.dsp.window.resize({ x = math.floor(mon.width * 0.6), y = math.floor(mon.height * 0.65),
                                           exact = true, window = sel }))
    end
    hl.dispatch(hl.dsp.window.center({ window = sel }))
end
hl.on("window.open", float_if_mode)
hl.on("window.move_to_workspace", float_if_mode)
hl.bind(mod .. " + T", toggle_float_mode)

-- 9 workspaces (Waybar shows them as I..IX)
for i = 1, 9 do
    hl.bind(mod .. " + " .. i,         hl.dsp.focus({ workspace = i }))
    hl.bind(mod .. " + SHIFT + " .. i, hl.dsp.window.move({ workspace = i, follow = false }))
end

-- Gaps, like dwm's fullgaps patch: windows and screen edges are GAPS apart
local function set_gaps(g)
    g = math.max(0, math.min(g, 60))
    hl.config({ general = { gaps_out = g, gaps_in = math.ceil(g / 2) } })
end
local function gaps_now()
    local v = hl.get_config("general.gaps_out")
    return type(v) == "table" and v.top or v
end
hl.bind(mod .. " + equal",         function() set_gaps(gaps_now() + 1) end, { repeating = true })
hl.bind(mod .. " + minus",         function() set_gaps(gaps_now() - 1) end, { repeating = true })
hl.bind(mod .. " + SHIFT + equal", function() set_gaps(GAPS) end)

hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Lid closed: screen off, everything keeps running (logind ignores the lid)
hl.bind("switch:on:Lid Switch",  hl.dsp.dpms({ action = "off" }), { locked = true })
hl.bind("switch:off:Lid Switch", hl.dsp.dpms({ action = "on" }),  { locked = true })

local held = { locked = true, repeating = true }
run("XF86AudioRaiseVolume",  "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+", held)
run("XF86AudioLowerVolume",  "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-", held)
run("XF86AudioMute",         "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle", { locked = true })
run("XF86MonBrightnessUp",   "brightnessctl -e4 -n2 set 5%+", held)
run("XF86MonBrightnessDown", "brightnessctl -e4 -n2 set 5%-", held)
run("XF86AudioPlay",         "playerctl play-pause", { locked = true })
run("XF86AudioNext",         "playerctl next", { locked = true })
run("XF86AudioPrev",         "playerctl previous", { locked = true })
