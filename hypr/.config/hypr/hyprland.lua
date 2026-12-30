-- Hyprland — Catppuccin Mocha, minimal. The sway setup's keys and tools, on
-- Hyprland 0.57+ (Lua config). Reload: Super+Shift+c (it also reloads on save).
-- Check without a session: Hyprland --verify-config -c ~/.config/hypr/hyprland.lua
-- Wiki: https://wiki.hypr.land/configuring/

-- Modules (mocha.lua, canvas.lua, local.lua) sit next to this file.
local dir = os.getenv("HOME") .. "/.config/hypr/"
package.path = dir .. "?.lua;" .. package.path
local c = require("mocha")
local canvas = require("canvas")

local function rgba(hex, alpha) return "rgba(" .. hex .. (alpha or "ff") .. ")" end

-- ── Programs ────────────────────────────────────────────────────────────────
local mod     = "SUPER"
local term    = "alacritty"
local menu    = "fuzzel"
local lock    = "pidof hyprlock || hyprlock"
-- wallpaper, powermenu and screenshot are the sway scripts (linked from
-- sway/), which check which compositor they run under.
local scripts = dir .. "scripts/"
local brightness = "~/.config/waybar/scripts/brightness.sh"

-- ── Monitors ────────────────────────────────────────────────────────────────
-- Every screen at its preferred mode. Per-machine layout goes in local.lua
-- (untracked, see the end of this file); list outputs with `hyprctl monitors`.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

-- ── Environment ─────────────────────────────────────────────────────────────
hl.env("XCURSOR_THEME", "catppuccin-mocha-mauve-cursors")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
-- Qt apps: Wayland first, themed by qt6ct + Kvantum (the qt package).
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
-- fcitx5 (Vietnamese through Lotus). Native Wayland GTK apps use text-input-v3,
-- so GTK_IM_MODULE stays unset; these cover XWayland, Qt, SDL and GLFW apps.
hl.env("XMODIFIERS", "@im=fcitx")
hl.env("QT_IM_MODULE", "fcitx")
hl.env("SDL_IM_MODULE", "fcitx")
hl.env("GLFW_IM_MODULE", "ibus")

-- ── Autostart ───────────────────────────────────────────────────────────────
-- Hyprland starts hyprland-session.target and graphical-session.target itself.
hl.on("hyprland.start", function()
    hl.exec_cmd("waybar -c ~/.config/waybar/hyprland.jsonc -s ~/.config/waybar/hyprland.css")
    hl.exec_cmd("mako")
    hl.exec_cmd("hyprpaper")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("fcitx5 -d --replace")
    hl.exec_cmd("nm-applet --indicator")
    hl.exec_cmd("blueman-applet")
    hl.exec_cmd("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")
    -- Mount USB drives when plugged in (/run/media/$USER/<label>), with a mako
    -- notification; no tray icon. Needs the udiskie package.
    hl.exec_cmd("udiskie --automount --notify --no-tray")
    -- Clipboard history for Super+c, text and images.
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
    -- GTK apps read their theme from gsettings on Wayland. Set at each login,
    -- since another desktop (Plasma) may have changed it.
    hl.exec_cmd("gsettings set org.gnome.desktop.interface gtk-theme 'catppuccin-mocha-mauve-standard+default'"
        .. " && gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'"
        .. " && gsettings set org.gnome.desktop.interface icon-theme 'Papirus-Dark'"
        .. " && gsettings set org.gnome.desktop.interface cursor-theme 'catppuccin-mocha-mauve-cursors'"
        .. " && gsettings set org.gnome.desktop.interface cursor-size 24")
    hl.exec_cmd(scripts .. "wallpaper")
end)

-- Today's wallpaper (one image per date from ~/Pictures/wallpapers). Checked
-- every 10 min so it changes soon after midnight; a no-op when it hasn't.
-- Made only with a real session: --verify-config has no monitors, and a
-- timer there crashes it. The global keeps a reload from adding a second one.
local function wallpaper_timer()
    if WALLPAPER_TIMER or #hl.get_monitors() == 0 then return end
    WALLPAPER_TIMER = hl.timer(function() hl.dispatch(hl.dsp.exec_cmd(scripts .. "wallpaper")) end,
        { timeout = 600000, type = "repeat" })
end
hl.on("hyprland.start", wallpaper_timer)
hl.on("config.reloaded", wallpaper_timer)

-- ── Look ────────────────────────────────────────────────────────────────────
hl.config({
    general = {
        gaps_in     = 4,
        gaps_out    = 8,
        -- No borders: the focused window is marked by its shadow instead.
        border_size = 0,
        resize_on_border = true,  -- grabs just outside the edge
        layout = "dwindle",
    },

    decoration = {
        rounding       = 10,
        rounding_power = 2,
        -- Only the focused window casts a shadow: black, very faint (about 20%).
        shadow = {
            enabled      = true,
            range        = 28,
            render_power = 2,  -- 1 softest … 4 sharpest
            color        = rgba("000000", "33"),
            color_inactive = rgba("000000", "00"),
        },
        -- Frosted glass behind see-through windows (alacritty) and layers.
        blur = {
            enabled  = true,
            size     = 10,
            passes   = 4,
            vibrancy = 0.17,
            popups   = true,
        },
    },

    group = {
        groupbar = {
            font_family  = "JetBrainsMono Nerd Font",
            font_size    = 11,
            height       = 18,
            rounding     = 6,
            gradients    = false,  -- flat tabs: no gradients anywhere
            text_color   = rgba(c.crust),
            text_color_inactive = rgba(c.text),
            col = {
                active   = rgba(c.mauve, "dd"),
                inactive = rgba(c.surface0, "dd"),
            },
        },
    },

    misc = {
        force_default_wallpaper  = 0,
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        background_color         = rgba(c.base),
        focus_on_activate        = true,
    },

    ecosystem = {
        no_update_news   = true,
        no_donation_nag  = true,
    },

    dwindle = { preserve_split = true },

    input = {
        kb_layout    = "us",
        repeat_delay = 300,
        repeat_rate  = 40,
        follow_mouse = 1,
        touchpad = { natural_scroll = true, tap_to_click = true },
    },

    binds = {
        -- Arrow focus walks through a group's tabs before leaving it.
        movefocus_cycles_groupfirst = true,
    },
})

-- Animations: short and soft, nothing bouncy.
hl.config({ animations = { enabled = true } })
hl.curve("smooth", { type = "bezier", points = { {0.25, 1}, {0.5, 1} } })
hl.curve("linear", { type = "bezier", points = { {0, 0}, {1, 1} } })
hl.animation({ leaf = "global",     enabled = true, speed = 5, bezier = "smooth" })
hl.animation({ leaf = "windowsIn",  enabled = true, speed = 3, bezier = "smooth", style = "popin 90%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2, bezier = "linear", style = "popin 90%" })
hl.animation({ leaf = "fade",       enabled = true, speed = 3, bezier = "smooth" })
hl.animation({ leaf = "layers",     enabled = true, speed = 3, bezier = "smooth", style = "fade" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 3, bezier = "smooth", style = "slidefade 15%" })

-- ── Window rules ────────────────────────────────────────────────────────────
local function float(class, size)
    hl.window_rule({ match = { class = class }, float = true, center = true, size = size })
end
float("^(pavucontrol|org\\.pulseaudio\\.pavucontrol)$", { 800, 500 })
float("^(blueman-manager)$",                           { 700, 450 })
float("^(nm-connection-editor)$")
float("^(polkit-gnome-authentication-agent-1)$")
float("^(org\\.fcitx\\.fcitx5-config-qt)$")
hl.window_rule({ match = { modal = true }, float = true, center = true })

-- Don't lock or blank the screen while something is fullscreen.
hl.window_rule({ match = { class = ".*" }, idle_inhibit = "fullscreen" })
-- Apps asking to maximize themselves would ignore the tiling.
hl.window_rule({ match = { class = ".*" }, suppress_event = "maximize" })
-- Fix dragging issues with XWayland.
hl.window_rule({
    match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
    no_focus = true,
})

-- Frosted glass behind the bar, launcher and notifications.
hl.layer_rule({ match = { namespace = "^(waybar|waybar-control|launcher|notifications)$" }, blur = true, ignore_alpha = 0.1 })

-- ── Key bindings ────────────────────────────────────────────────────────────
-- Same keys as sway where they map; keep keymaps.toml (cheatsheet) in step.
local function bind(keys, dsp, opts) hl.bind(mod .. " + " .. keys, dsp, opts) end
local function run(cmd) return hl.dsp.exec_cmd(cmd) end

bind("Return", run(term))
bind("D",      run(menu))
bind("SPACE",  run(menu))
bind("Q",      hl.dsp.window.close())
bind("C",      run(scripts .. "clipboard"))

bind("SHIFT + C", hl.dsp.reload_config())
bind("SHIFT + L", run(lock))
bind("SHIFT + E", run(scripts .. "powermenu"))

-- Focus / move. In canvas and tile (canvas off) the window trades places with
-- its neighbour in the window order (left/up earlier, right/down later).
local swap = { left = "swapprev", up = "swapprev", right = "swapnext", down = "swapnext" }
for _, d in ipairs({ "left", "right", "up", "down" }) do
    bind(d, hl.dsp.focus({ direction = d }))
    bind("SHIFT + " .. d, function()
        if canvas.managed() then
            hl.dispatch(hl.dsp.layout(swap[d]))
        else
            hl.dispatch(hl.dsp.window.move({ direction = d }))
        end
    end)
end

-- Workspaces: Super+1..0 go, Super+Shift+1..0 send the window (and stay).
for i = 1, 10 do
    local key = i % 10
    bind(key,             hl.dsp.focus({ workspace = i }))
    bind("SHIFT + " .. key, hl.dsp.window.move({ workspace = i, follow = false }))
end
bind("TAB", hl.dsp.focus({ workspace = "previous" }))
bind("mouse_down", hl.dsp.focus({ workspace = "e+1" }))
bind("mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Layout (tile, i.e. canvas off; dwindle on special workspaces): pick where
-- the next window opens, or flip a split.
bind("B", hl.dsp.layout("preselect r"))
bind("V", hl.dsp.layout("preselect d"))
bind("E", hl.dsp.layout("togglesplit"))
bind("W", hl.dsp.group.toggle())                  -- tabs, like sway's tabbed
bind("F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
bind("SHIFT + F", hl.dsp.window.fullscreen({ mode = "maximized" }))
bind("SHIFT + SPACE", hl.dsp.window.float())

-- Canvas (canvas.lua): wide margins around this workspace's windows, sized
-- to the screen and the number of columns; Ctrl+Left/Right narrower / wider.
-- New workspaces open in canvas; Mod+g switches this one to tile and back,
-- keeping the window order.
bind("G", canvas.toggle)
bind("CTRL + left",  function() canvas.width(-1) end, { repeating = true })
bind("CTRL + right", function() canvas.width(1) end,  { repeating = true })

-- Mouse: Super+drag moves, Super+right-drag resizes.
bind("mouse:272", hl.dsp.window.drag(),   { mouse = true })
bind("mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Scratchpad
bind("SHIFT + minus", hl.dsp.window.move({ workspace = "special:scratch", follow = false }))
bind("minus",         hl.dsp.workspace.toggle_special("scratch"))

-- Resize mode
bind("R", hl.dsp.submap("resize"))
hl.define_submap("resize", function()
    local step = 20
    hl.bind("left",  hl.dsp.window.resize({ x = -step, y = 0, relative = true }), { repeating = true })
    hl.bind("right", hl.dsp.window.resize({ x =  step, y = 0, relative = true }), { repeating = true })
    hl.bind("up",    hl.dsp.window.resize({ x = 0, y = -step, relative = true }), { repeating = true })
    hl.bind("down",  hl.dsp.window.resize({ x = 0, y =  step, relative = true }), { repeating = true })
    hl.bind("Return", hl.dsp.submap("reset"))
    hl.bind("Escape", hl.dsp.submap("reset"))
end)

-- Screenshots: Print = region, Shift+Print = whole screen
hl.bind("Print",         run(scripts .. "screenshot region"))
hl.bind("SHIFT + Print", run(scripts .. "screenshot screen"))

-- Notifications
bind("N",         run("makoctl dismiss"))
bind("SHIFT + N", run("makoctl dismiss --all"))

-- Audio, brightness & media; these work on the lock screen too.
local held = { locked = true, repeating = true }
hl.bind("XF86AudioRaiseVolume",  run("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"), held)
hl.bind("XF86AudioLowerVolume",  run("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),        held)
hl.bind("XF86AudioMute",         run("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),       { locked = true })
hl.bind("XF86AudioMicMute",      run("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),     { locked = true })
-- Brightness: the laptop backlight, else the monitor over DDC/CI (HDMI/DP).
hl.bind("XF86MonBrightnessUp",   run(brightness .. " up"),                                held)
hl.bind("XF86MonBrightnessDown", run(brightness .. " down"),                              held)
bind("F2",                       run(brightness .. " up"),                                held)
bind("F1",                       run(brightness .. " down"),                              held)
hl.bind("XF86AudioPlay",  run("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPause", run("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioNext",  run("playerctl next"),       { locked = true })
hl.bind("XF86AudioPrev",  run("playerctl previous"),   { locked = true })

-- ── Machine-specific ────────────────────────────────────────────────────────
-- Monitors, input devices, extra rules: ~/.config/hypr/local.lua (untracked),
-- e.g. hl.monitor({ output = "HDMI-A-4", mode = "preferred", position = "0x0", scale = 1 })
local f = io.open(dir .. "local.lua")
if f then f:close(); require("local") end
