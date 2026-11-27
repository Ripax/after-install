-- Environment variables and startup behavior.

-- Hyprcursor (Native Wayland / Hyprland)
hl.env("HYPRCURSOR_THEME", "Qogir-cursors")
hl.env("HYPRCURSOR_SIZE", "24")

-- XCursor (Fallback for GTK, XWayland, and older apps)
hl.env("XCURSOR_THEME", "Qogir-cursors")
hl.env("XCURSOR_SIZE", "24")

-- Apply immediately on startup
hl.exec_cmd("hyprctl setcursor Qogir-cursors 24")


hl.on("hyprland.start", function()
    hl.exec_cmd([[sh -c 'if awww query >/dev/null 2>&1; then exit; fi; awww-daemon >/dev/null 2>&1 &; for i in $(seq 1 50); do if awww query >/dev/null 2>&1; then awww img "$HOME/Pictures/wallpapers/wallhaven-gjxzk7.jpg" --transition-type none; exit; fi; sleep 0.1; done']])
    hl.exec_cmd("env QT_QPA_PLATFORMTHEME=gtk3 quickshell --no-duplicate --path /home/rion/.config/quickshell")
end)
