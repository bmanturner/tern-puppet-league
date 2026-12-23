-- Puppet League, the pane: shows one screen at a time and turns clicks and keys into events for
-- lib/app. The arena (arena.luau) is drawn by the match screen.

local w = require("widgets")

-- What each screen needs, its own module last. They are loaded when it is first shown, one per tick: Tern stops a pane
-- whose callback takes 50 ms, and on a busy machine loading everything at once does. A screen is rebuilt whenever its
-- view changes, unless it has an `update` of its own.
local MODULES = {
	menu = { "menu" }, -- loads its art itself, after its words are up
	puppets = { "sprites", "art", "scenery", "effects", "drill", "puppets" },
	fight = { "sprites", "art", "scenery", "faceoff", "fight" },
	bots = { "sprites", "art", "scenery", "camp", "mybots" },
	ladder = { "sprites", "art", "scenery", "road", "mountain", "ladder" },
	replays = { "sprites", "art", "scenery", "effects", "chart", "film", "replays" },
	match = { "sprites", "art", "scenery", "effects", "arena", "road", "victory", "chart", "matchscreen" },
}
local loaded = {} -- screen name -> its module
-- The keys each screen takes besides Escape. A key left alone keeps its usual use: Space presses the
-- focused button.
local KEYS = {
	menu = { "1", "2", "3", "4", "5", "6" },
	puppets = { "1", "2", "3", "4", "5", "6" },
	fight = { "enter", "t", "r" },
	ladder = { "up", "down", "left", "right", "enter" },
	replays = { "up", "down", "left", "right", "enter" },
	bots = { "n", "up", "down", "a", "f", "t" },
	match = { "space", "f", "e", "r", "w" },
}
local NEXT_SPEED = { [1] = 2, [2] = 4, [4] = 1 }

local model = {} -- the newest that is on screen
local waiting -- a newer one whose screen is still loading
local screen, shown -- the screen on show and its view's signature
local pressed -- the button clicked last

-- Keys arrive only while the focus is in the pane, and a button that is gone took it along.
local function refocus(ui)
	ui.focus(if w.actions[pressed] then pressed else "sh.root")
end

local function show(ui, m)
	model = m
	local same = m.screen == screen
	if m.screen == "match" then
		if same then
			if loaded.match.update(ui, m) then
				refocus(ui)
			end
			return
		end
	else
		local sig = w.sig(m.view)
		if same and sig == shown then
			return
		end
		shown = sig
		if same and loaded[screen].update then
			if loaded[screen].update(ui, m.view) then
				refocus(ui)
			end
			return
		end
	end
	if not same then
		for _, key in KEYS[screen] or {} do
			ui.shortcut("sh.root", key)
		end
		for _, key in KEYS[m.screen] or {} do
			ui.shortcut("sh.root", key, key)
		end
		screen = m.screen
	end
	w.shown += 1
	ui.remove("sh.screen")
	table.clear(w.actions)
	w.el(ui, "sh.screen", "sh.body", "div", "sh-screen")
	if screen == "match" then
		loaded.match.mount(ui, "sh.screen", m)
	else
		loaded[screen].render(ui, "sh.screen", m.view)
	end
	if not same then
		pressed = nil
	end
	refocus(ui)
end

-- Loads the parts of the screen that waits, from the `n`th on, and shows it; the old one stays up meanwhile.
local function load(ui, name, n)
	if not waiting or waiting.screen ~= name then
		return
	end
	local parts = MODULES[name]
	local part = require(parts[n])
	if n < #parts then
		ui.after(1, function(ui)
			load(ui, name, n + 1)
		end, "sh.root")
	else
		loaded[name] = part
		ui.after(1, function(ui)
			if waiting and waiting.screen == name then
				local m = waiting
				waiting = nil
				show(ui, m)
			end
		end, "sh.root")
	end
end

local function update(ui, m)
	if not m then
		return -- seen on an overloaded machine: Tern mounts the pane before the host half has answered
	end
	local own = loaded[screen]
	local hold = if own and own.hold and m.screen ~= screen then own.hold() else 0 -- it still has something to show
	if loaded[m.screen] and hold == 0 then
		waiting = nil
		show(ui, m)
	else
		local started = waiting and waiting.screen == m.screen
		waiting = m
		if not started then
			ui.after(math.max(1, hold), function(ui)
				load(ui, m.screen, 1)
			end, "sh.root")
		end
	end
	ui.text("sh.foot", m.foot)
end

-- What a key does on the screen on show, as an event and its value.
local function key_action(key)
	local bar = if screen == "match" then model.view.bar else nil
	if key == "escape" then
		return "back", ""
	elseif screen == "menu" then
		local item = model.view.items[tonumber(key)]
		if item then
			return item.event, item.value
		end
	elseif screen == "puppets" then
		local tab = not model.view.loading and model.view.tabs[tonumber(key)]
		if tab then
			return "puppet", tab.kind
		end
	elseif bar and not bar.finished then
		if key == "space" then
			return "control", if bar.paused then "resume" else "pause"
		elseif key == "f" then
			return "control", `speed={NEXT_SPEED[bar.speed]}`
		elseif key == "e" then
			return "control", "skip"
		end
	elseif bar then
		for _, button in model.view.result.buttons do
			if button.key == key then
				return button.ev, button.value
			end
		end
	end
	return nil
end

return {
	mount = function(ui, m)
		w.el(ui, "sh.root", "", "section", "sh-pane bb-inks")
		ui.attr("sh.root", "tabindex", "0")
		w.el(ui, "sh.body", "sh.root", "div", "sh-body")
		w.el(ui, "sh.foot", "sh.root", "div", "sh-note sh-foot")
		ui.shortcut("sh.root", "escape", "escape")
		update(ui, m)
		-- Right after opening, the focus may still be on what opened the pane.
		ui.after(300, function()
			ui.focus("sh.root")
		end, "sh.root")
	end,

	update = update,

	-- `ui.send` works only in here; elsewhere it raises "UI send requires an event handler".
	event = function(ui, ev)
		local own = loaded[screen]
		if own and own.event and own.event(ui, ev) then
			return
		elseif ev.ev == "shortcut" then
			local event, value = key_action(ev.value)
			if event then
				ui.send("sh.root", event, value)
			end
		elseif ev.ev == "click" and w.actions[ev.key] then
			pressed = ev.key
			ui.send(ev.key, w.actions[ev.key][1], w.actions[ev.key][2])
		end
	end,
}
