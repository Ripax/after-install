-- Personal keyboard and mouse bindings.

local main_mod = "SUPER"
local alt_mod = "ALT"

hl.bind(main_mod .. " + SHIFT + P", hl.dsp.exec_cmd("kitty --class kitty --title shambhu-aur-install shambhu-aur-install"))
hl.bind("mouse:277",                hl.dsp.focus({ workspace = "e+1" }))

hl.bind(main_mod .. " + F",         hl.dsp.exec_cmd("qs ipc call applauncher toggle"))
hl.bind(main_mod .. " + L",         hl.dsp.exec_cmd("qs ipc call lockscreen lock"))
hl.bind(alt_mod .. " + C",          hl.dsp.exec_cmd("qs ipc call clock-widget toggle"))
hl.bind(main_mod .. " + A",         hl.dsp.exec_cmd("kitty --class webapp-installer --title \"Webapp Installer\" --override remember_window_size=no --override tab_bar_min_tabs=2 --override initial_window_width=115c --override initial_window_height=23c webapp"))
hl.bind(main_mod .. " + SHIFT + A", hl.dsp.exec_cmd("qs ipc call controlpanel toggle"))
hl.bind(main_mod .. " + Escape",    hl.dsp.exec_cmd("qs ipc call powermenu toggle"))

-- Games open
hl.bind(main_mod .. " + G",         hl.dsp.exec_cmd("kitty --class game-launcher --title \"Game Launcher\" game"))

-- Print screen
hl.bind(main_mod .. " + S",         hl.dsp.exec_cmd("ht-shot region"))
hl.bind(main_mod .. " + SHIFT + S", hl.dsp.exec_cmd("ht-shot window"))

-- Change wallpaper
hl.bind(main_mod .. " + SHIFT + W", hl.dsp.exec_cmd("change-wallpaper"))

-- start office
hl.bind(main_mod .. " + O",         hl.dsp.exec_cmd("kitty --class office-launcher --title \"Office Launcher\" work"))

hl.bind("mouse_right",              hl.dsp.exec_cmd("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%-"))
hl.bind("mouse_left",               hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+"))

-- Cycle forward and backward through windows
hl.bind("ALT + Tab",                hl.dsp.window.cycle_next())
hl.bind("ALT + SHIFT + Tab",        hl.dsp.window.cycle_next({ next = false }))

hl.bind("mouse:275",                hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("mouse:278",                hl.dsp.exec_cmd("playerctl previous"), { locked = true })