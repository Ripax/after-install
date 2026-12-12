local handlers, rules, calls, windows = {}, {}, {}, {}
local active, last, floatChangesFocus

local function dispatcher(kind)
	return function(args)
		return { kind = kind, args = args }
	end
end

hl = {
	window_rule = function(rule) rules[rule.name] = rule end,
	timer = function() return { set_enabled = function() end } end,
	on = function(event, callback)
		handlers[event] = handlers[event] or {}
		table.insert(handlers[event], callback)
	end,
	get_windows = function() return windows end,
	get_window = function(selector) return windows[selector] end,
	get_active_window = function() return active end,
	get_last_window = function() return last end,
	exec_cmd = function() end,
	dispatch = function(call)
		table.insert(calls, call)
		if call.kind == "float" then
			call.args.window.floating = call.args.action == "set"
			if floatChangesFocus then active = last end
		elseif call.kind == "focus" then
			active = call.args.window
		end
	end,
	dsp = {
		focus = dispatcher("focus"),
		window = {
			float = dispatcher("float"), resize = dispatcher("resize"),
			center = dispatcher("center"), tag = dispatcher("tag"),
			pin = dispatcher("pin"), move = dispatcher("move"),
			alter_zorder = dispatcher("zorder"), close = dispatcher("close"),
		},
	},
}

dofile("modules/zoomrules.lua")

local function window(address, title, floating)
	return {
		address = address, stable_id = address, class = "zoom", title = title,
		initial_title = title, mapped = true, floating = floating, xwayland = true,
		pid = 1, size = { x = 800, y = 600 }, at = { x = 0, y = 0 }, workspace = { id = 1 },
	}
end

local function add(window)
	table.insert(windows, window)
	windows["address:" .. window.address] = window
end

local function open(window)
	for _, callback in ipairs(handlers["window.open"]) do callback(window) end
end

local function resetCalls() calls = {} end

local home = window("home", "Zoom Workplace - Licensed account", false)
home.initial_title = "Zoom Workplace"
add(home)
local dialog = window("dialog", "Zoom Workplace", false)
add(dialog)
active, last, floatChangesFocus = dialog, home, true
open(dialog)
assert(dialog.floating and active == dialog, "floating a focused dialog must retain focus")
assert(#calls == 2 and calls[1].kind == "float" and calls[2].kind == "focus")
assert(not rules["zoom-popup-pending"], "unclassified windows must not be hidden or unfocusable")

resetCalls()
open(home)
assert(not home.floating and #calls == 0, "account window must remain tiled")

local meeting = window("meeting", "Meeting", false)
add(meeting)
open(meeting)
assert(not meeting.floating and #calls == 0, "meeting window must remain tiled")

local search = window("search", "Zoom Workplace", true)
add(search)
active, last, floatChangesFocus = search, home, false
open(search)
assert(#calls == 0, "unclassified dialogs must not be resized or tagged")
hyprlifeZoomPopupClassified(search.address, search.stable_id, nil)
assert(#calls == 0 and active == search, "non-toast classification must leave the dialog alone")

local toast = window("toast", "Zoom Workplace", true)
add(toast)
active, last = toast, meeting
open(toast)
hyprlifeZoomPopupClassified(toast.address, toast.stable_id, meeting.address)
assert(active == meeting, "confirmed toast must restore the previous focus")
assert(rules["zoom-chat-no-focus"].no_focus, "confirmed toasts must not take focus")
local tagged = false
for _, call in ipairs(calls) do
	if call.kind == "tag" and call.args.window == toast and call.args.tag == "+zoom-chat" then tagged = true end
end
assert(tagged, "confirmed toast must receive the chat tag")

local laterToast = window("later-toast", "Zoom Workplace", true)
add(laterToast)
active, last = laterToast, meeting
open(laterToast)
active = home
hyprlifeZoomPopupClassified(laterToast.address, laterToast.stable_id, meeting.address)
assert(active == home, "classification must not override a later focus change")

local staleToast = window("stale-toast", "Zoom Workplace", true)
add(staleToast)
active, last = staleToast, meeting
open(staleToast)
meeting.stable_id = "reused"
hyprlifeZoomPopupClassified(staleToast.address, staleToast.stable_id, meeting.address)
assert(active == staleToast, "classification must not focus a reused window address")

print("Zoom rule event tests passed")