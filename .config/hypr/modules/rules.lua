-- Window, layer, and workspace rules.

hl.window_rule({
    name = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

local opacity_blur_excluded_classes = {
    "^pcoip-client$",
    "^zoom$",
    "^vlc$"
}

for index, class in ipairs(opacity_blur_excluded_classes) do
    hl.window_rule({
        name = "opacity-blur-exclusion-" .. index,
        match = { class = class },
        opacity = "1.0 override 1.0 override 1.0 override",
        no_blur = true,
    })
end

hl.window_rule({
    name = "float-thunar-rename",
    match = { class = "^[Tt]hunar$", title = "^Rename .+" },
    float = true,
})

hl.window_rule({
    name = "float-thunar-dialogs",
    match = { class = "^[Tt]hunar$", title = "^(Rename .+|File Operation Progress)$" },
    float = true,
})

hl.window_rule({
    name = "float-file-roller",
    match = { class = "^org[.]gnome[.]FileRoller$" },
    float = true,
})

hl.window_rule({
    name = "float-satty",
    match = { class = "^com[.]gabm[.]satty$" },
    float = true,
})

hl.window_rule({
    name = "float-shambhu-aur-install",
    match = { class = "^kitty$", title = "^shambhu-aur-install$" },
    float = true,
})

hl.window_rule({
    name = "fix-xwayland-drags",
    match = {
        class = "^$",
        title = "^$",
        xwayland = true,
        float = true,
        fullscreen = false,
        pin = false,
    },
    no_focus = true,
})

hl.window_rule({
    name = "move-hyprland-run",
    match = { class = "hyprland-run" },
    move = "20 monitor_h-120",
    float = true,
})

hl.window_rule({
    name = "float-game-launcher",
    match = { class = "^game-launcher$" },
    float = true,
    center = true,
    size = "960 450",
})

hl.window_rule({
    name = "float-office-launcher",
    match = { class = "^office-launcher$" },
    float = true,
})

hl.window_rule({
    name = "float-webapp-installer",
    match = { class = "^webapp-installer$" },
    float = true,
})

hl.window_rule({
    name = "float-comfyui-manager",
    match = { class = "^comfyui-manager$" },
    float = true,
})

-- hl.window_rule({
--     name = "float-zoom",
--     match = { class = "^zoom$" },
--     float = true,
-- })

-- hl.window_rule({
--     name = "pin-zoom-annotate-toolbar",
--     match = { class = "^zoom$", title = "^annotate_toolbar$" },
--     pin = true,
--     no_blur = true,
--     border_size = 0,
-- })

hl.window_rule({
    name = "float-chromium-google-sign-in",
    match = { class = "^chromium$", title = "^Sign in - Google Accounts - Chromium$" },
    float = true,
    center = true,
})

hl.window_rule({
    name = "float-firefox-google-sign-in",
    match = { class = "^firefox$", title = "^Sign in - Google Accounts.*Mozilla Firefox$" },
    float = true,
})

hl.window_rule({
    name = "float-imv",
    match = { class = "^imv$" },
    float = true,
})

hl.window_rule({
    name = "float-dneg-vpn-settings",
    match = { class = "^dneg-vpn$", title = "^DNEG VPN Settings — DNEG VPN$" },
    float = true,
})
