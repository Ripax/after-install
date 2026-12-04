-- Main modifier and all keyboard, mouse, and media bindings.

local apps = require("modules.apps")
local main_mod = "SUPER"

hl.bind(main_mod .. " + RETURN", hl.dsp.exec_cmd(apps.terminal))
hl.bind(main_mod .. " + Q", hl.dsp.window.close())
hl.bind(main_mod .. " + M", hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))
hl.bind(main_mod .. " + E", hl.dsp.exec_cmd(apps.file_manager))
hl.bind(main_mod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(main_mod .. " + R", hl.dsp.exec_cmd(apps.menu))
hl.bind(main_mod .. " + P", hl.dsp.window.pseudo())
hl.bind(main_mod .. " + J", hl.dsp.layout("togglesplit"))

hl.bind(main_mod .. " + left", hl.dsp.focus({ direction = "left" }))
hl.bind(main_mod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(main_mod .. " + up", hl.dsp.focus({ direction = "up" }))
hl.bind(main_mod .. " + down", hl.dsp.focus({ direction = "down" }))

for i = 1, 10 do
    local key = i % 10
    hl.bind(main_mod .. " + " .. key, hl.dsp.focus({ workspace = i }))
    hl.bind(main_mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- hl.bind(main_mod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

hl.bind(main_mod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(main_mod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))
hl.bind(main_mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(main_mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })
hl.bind("mouse:277", hl.dsp.focus({ workspace = "e+1" }))

-- system controls (volume, brightness, media)
-- hl.bind(main_mod .. " + F", hl.dsp.exec_cmd("qs ipc call launcher toggle"))

hl.bind(main_mod .. " + F", hl.dsp.exec_cmd("qs ipc call applauncher toggle"))
hl.bind(main_mod .. " + ALT + C", hl.dsp.exec_cmd("qs ipc call clock-widget toggle"))
hl.bind(main_mod .. " + A",       hl.dsp.exec_cmd("qs ipc call controlpanel toggle"))
hl.bind(main_mod .. " + D",       hl.dsp.exec_cmd("qs ipc call systemMonitor-widget toggle"))
hl.bind(main_mod .. " + Escape",  hl.dsp.exec_cmd("qs ipc call powermenu toggle"))

-- Games open
hl.bind(main_mod .. " + G",       hl.dsp.exec_cmd("kitty --class game-launcher --title \"Game Launcher\" game"))

-- Print screen
hl.bind("PRINT", hl.dsp.exec_cmd('mkdir -p "$HOME/Pictures/screenshots" && hyprshot -m output -o "$HOME/Pictures/screenshots"'))
hl.bind(main_mod .. " + S", hl.dsp.exec_cmd('mkdir -p "$HOME/Pictures/screenshots" && hyprshot -m region -o "$HOME/Pictures/screenshots"'))
hl.bind(main_mod .. " + SHIFT + S", hl.dsp.exec_cmd('mkdir -p "$HOME/Pictures/screenshots" && hyprshot -m window -o "$HOME/Pictures/screenshots"'))

-- Change wallpaper
hl.bind(main_mod .. " + SHIFT + W", hl.dsp.exec_cmd("~/tools/bin/change-wallpaper"))

-- start office
hl.bind(main_mod .. " + O",       hl.dsp.exec_cmd("kitty --class office-launcher --title \"Office Launcher\" ~/tools/bin/work"))

-- ComfyUI 
-- hl.bind(main_mod .. " + C",       hl.dsp.exec_cmd("kitty --class comfyui-manager --title \"comfyui\" --override initial_window_width=135c --override initial_window_height=25c ~/MyWorks/bash/bin/comfy-manager"))


hl.bind("mouse_right", hl.dsp.exec_cmd("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%-"))
hl.bind("mouse_left", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+"))

-- Cycle forward and backward through windows
hl.bind("ALT + Tab", hl.dsp.window.cycle_next())
hl.bind("ALT + SHIFT + Tab", hl.dsp.window.cycle_next({ next = false }))

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true, repeating = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%+"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%-"), { locked = true, repeating = true })

hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("mouse:275", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("mouse:278", hl.dsp.exec_cmd("playerctl previous"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
