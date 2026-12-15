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