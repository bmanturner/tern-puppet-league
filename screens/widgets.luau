-- The few building blocks every screen is made of.

local widgets = {}

-- What a click on each button sends: key -> { event, value }.
widgets.actions = {}

function widgets.el(ui, key, parent, tag, class, text)
	ui.el(key, parent, tag)
	ui.classes(key, class)
	if text then
		ui.text(key, text)
	end
end

-- Without an `event` the button is off.
function widgets.button(ui, key, parent, label, class, event, value)
	widgets.el(ui, key, parent, "button", if event then class else class .. " sh-off", label)
	ui.bind(key, "click")
	widgets.actions[key] = if event then { event, value or "" } else nil
end

-- Takes away a node and everything in it; its buttons' keys must start with `key` and a dot.
function widgets.remove(ui, key)
	ui.remove(key)
	for name in table.clone(widgets.actions) do
		if name:sub(1, #key + 1) == key .. "." then
			widgets.actions[name] = nil
		end
	end
end

-- A new node inside `parent` to own timers, which end when it goes. Never tie a timer to a node that a rebuild makes
-- anew under its old key: Tern then stops the new timer along with the old one.
local clocks = 0
function widgets.clock(ui, parent)
	clocks += 1
	local key = `sh.clock{clocks}`
	widgets.el(ui, key, parent, "i", "sh-clock")
	return key
end

-- How many times the shell has replaced the screen.
widgets.shown = 0

-- `fn` for a timer of the screen that is up now; it does nothing once another screen took its place. Tern collects all
-- timers that are due and then runs them, so one whose node an earlier one removed still runs, and would draw on it.
function widgets.live(fn)
	local made = widgets.shown
	return function(ui)
		if widgets.shown == made then
			fn(ui)
		end
	end
end

-- The new width that a probe's event reports, or nil when it is no news. While screens change places the probe can
-- report zero, and pictures cannot be drawn in no room: below `least` px they are cut off instead.
function widgets.width(ev, known, least)
	if ev.ev ~= "scroll" or ev.clientWidth <= 0 then
		return nil
	end
	local width = math.max(ev.clientWidth, least)
	return if width ~= known then width else nil
end

-- A screen's first line: its title and the way back.
function widgets.head(ui, parent, title)
	widgets.el(ui, "sh.head", parent, "div", "sh-bar")
	widgets.button(ui, "sh.back", "sh.head", "Back", "sh-btn", "back")
	widgets.el(ui, "sh.title", "sh.head", "div", "sh-title", title)
end

-- A string that is the same for equal values.
function widgets.sig(value)
	if type(value) ~= "table" then
		return tostring(value)
	end
	local keys = {}
	for key in value do
		table.insert(keys, key)
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for _, key in keys do
		table.insert(parts, `{key}={widgets.sig(value[key])}`)
	end
	return `\{{table.concat(parts, "\n")}\}`
end

return widgets
