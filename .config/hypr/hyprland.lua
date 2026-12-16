-- Hyprland Lua configuration entrypoint.
-- Feature-specific settings live in modules/.

local modules = {
	"modules.monitor",
	"modules.environment",
	"modules.permissions",
	"modules.appearance",
	"modules.input",
	"modules.keybindings",
	"modules.custom-keybindings",
	"modules.rules",
	"modules.zoomrules",
}

for _, module in ipairs(modules) do
	local ok, err = pcall(require, module)
	if not ok then
		local message = "Failed to load " .. module .. ": " .. tostring(err)
		print(message)
		local quoted_message = "'" .. message:gsub("'", "'\\''") .. "'"
		pcall(hl.exec_cmd, "notify-send -- 'Hyprland configuration error' " .. quoted_message)
	end
end
do local config = os.getenv("XDG_CONFIG_HOME"); if not config or config == "" then config = os.getenv("HOME") .. "/.config" end; dofile(config .. "/hypr/modules/webapp-shortcuts.lua") end -- Web App Studio managed shortcut loader v1
