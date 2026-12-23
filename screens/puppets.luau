-- The puppets: a line-up to choose from, a training ground where the chosen one shows its attack and ability
-- (art/drill.luau), its numbers next to everyone else's, and the code that uses the ability.
local art = require("art")
local drill = require("drill")
local w = require("widgets")

local TICK = 40 -- ms
local BARW, BARH = 200, 10 -- as in puppets.css
local KEYWORDS = { ["local"] = true, ["if"] = true, ["and"] = true, ["then"] = true, ["continue"] = true, ["end"] = true }

local W -- the training ground's width in px, known once the pane has said so; kept for the next visit
local now -- the view on screen
local scene
local tick = 0 -- since the move on show began
local level, move = 1, 2 -- what the player chose; both stay when another puppet is picked
local grown = {} -- how long each bar is now, on its way to what it shows

-- The pane has no size API: a scroller nobody sees says how wide it is whenever it is sent to its end.
local function probe(ui)
	ui.scroll("sh.probe", 99999, 99999)
end

local function draw_front(ui)
	local items = {}
	drill.front(items, scene, tick)
	ui.canvas("sh.folk", items)
end

local function build(ui)
	if W then
		scene = drill.new(W, now.puppet.kind, now.puppet.moves[move], level, now.reach)
		local items = {}
		drill.back(items, scene)
		ui.canvas("sh.land", items)
		draw_front(ui)
	end
end

local function draw_bar(ui, i)
	local shown = now.puppet.stats[i].levels[level]
	local items = {
		{ "rect", 0, 2, BARW, BARH - 4, fill = "--bb-track" },
		{ "rect", 0, 2, math.floor(grown[i] * BARW + 0.5), BARH - 4, fill = "--bb-you" },
	}
	for _, other in shown.others do
		table.insert(items, { "rect", math.clamp(math.floor(other * BARW + 0.5) - 1, 0, BARW - 2), 0, 2, BARH, fill = "--t2" })
	end
	ui.canvas(`sh.stat{i}.bar`, items)
end

-- Everything that the level or the move changes.
local function draw_choice(ui)
	for n = 1, now.levels do
		ui.classes(`sh.level{n}`, if n == level then "sh-btn sh-on" else "sh-btn")
		ui.attr(`sh.level{n}`, "aria-pressed", tostring(n == level))
	end
	for i in now.puppet.moves do
		ui.classes(`sh.move{i}`, if i == move then "sh-btn sh-on" else "sh-btn")
		ui.attr(`sh.move{i}`, "aria-pressed", tostring(i == move))
	end
	local on = now.puppet.moves[move]
	ui.text("sh.move.name", on.name)
	ui.text("sh.move.pace", on.pace)
	ui.text("sh.move.says", on.says[level])
	for i, stat in now.puppet.stats do
		local shown = stat.levels[level]
		ui.text(`sh.stat{i}.value`, shown.value)
		ui.text(`sh.stat{i}.gain`, shown.gain)
		ui.text(`sh.stat{i}.rank`, shown.rank)
		draw_bar(ui, i)
	end
	build(ui)
end

local function step(ui)
	for i, stat in now.puppet.stats do
		local to = stat.levels[level].part
		if grown[i] ~= to then
			local left = to - grown[i]
			grown[i] = if math.abs(left) < 0.004 then to else grown[i] + left * 0.25
			draw_bar(ui, i)
		end
	end
	if scene then
		tick += 1
		draw_front(ui)
	end
end

-- A button that this screen answers itself.
local function choice(ui, key, parent, label)
	w.el(ui, key, parent, "button", "sh-btn", label)
	ui.bind(key, "click")
end

local function draw_code(ui, code)
	w.el(ui, "sh.code", "sh.bot", "div", "hr-code")
	for n, line in code:split("\n") do
		local row = `sh.code{n}`
		w.el(ui, row, "sh.code", "div", "hr-line")
		local i = 0
		-- Runs of keywords and of everything else, spaces included.
		local run, keyword = "", nil
		local function flush()
			if run ~= "" then
				i += 1
				w.el(ui, `{row}.{i}`, row, "span", if keyword then "hr-word" else "hr-plain", run)
			end
			run = ""
		end
		for part in line:gmatch("%S+%s*") do
			local is = KEYWORDS[part:match("%S+")] == true
			if is ~= keyword then
				flush()
				keyword = is
			end
			run ..= part
		end
		flush()
	end
end

return {
	render = function(ui, parent, view)
		w.head(ui, parent, "Puppets")
		if view.loading then
			w.el(ui, "sh.wait", parent, "div", "sh-note", "Loading…")
			return
		end
		local puppet = view.puppet
		if not now or now.puppet.kind ~= puppet.kind then
			tick = 0
		end
		now, scene = view, nil
		level = math.min(level, view.levels)

		w.el(ui, "sh.levels", "sh.head", "div", "hr-levels")
		w.el(ui, "sh.levels.name", "sh.levels", "span", "sh-note", "Level")
		for n = 1, view.levels do
			choice(ui, `sh.level{n}`, "sh.levels", tostring(n))
			ui.attr(`sh.level{n}`, "aria-label", `Level {n}`)
		end

		w.el(ui, "sh.puppets", parent, "div", "hr")
		w.el(ui, "sh.tabs", "sh.puppets", "div", "hr-tabs")
		for n, tab in view.tabs do
			local key = `sh.tab.{tab.kind}`
			w.button(ui, key, "sh.tabs", nil, if tab.on then "hr-tab hr-on" else "hr-tab", "puppet", tab.kind)
			w.el(ui, key .. ".art", key, "span", "hr-art")
			local items = {}
			art.puppet(items, tab.kind, "you", 26, 42, 2, 0, false)
			ui.canvas(key .. ".art", items)
			w.el(ui, key .. ".words", key, "span", "mn-words")
			w.el(ui, key .. ".name", key .. ".words", "span", "sh-name", tab.name)
			w.el(ui, key .. ".key", key .. ".words", "span", "sh-note", tostring(n))
			if tab.on then
				ui.attr(key, "aria-current", "true")
				for corner = 1, 4 do
					w.el(ui, `{key}.corner{corner}`, key, "i", `hr-corner hr-corner{corner}`)
				end
			end
		end

		w.el(ui, "sh.show", "sh.puppets", "div", "hr-show")
		w.el(ui, "sh.scene", "sh.show", "div", "hr-scene")
		w.el(ui, "sh.probe", "sh.scene", "div", "bb-probe")
		w.el(ui, "sh.probe2", "sh.probe", "div", "bb-probe2")
		w.el(ui, "sh.land", "sh.scene", "div", "bb-layer")
		w.el(ui, "sh.folk", "sh.scene", "div", "bb-layer")
		w.el(ui, "sh.moves", "sh.scene", "div", "hr-moves")
		for i, on in puppet.moves do
			choice(ui, `sh.move{i}`, "sh.moves", on.name)
		end

		w.el(ui, "sh.about", "sh.show", "div", "hr-about")
		w.el(ui, "sh.name", "sh.about", "div", "hr-name", puppet.name)
		w.el(ui, "sh.role", "sh.about", "div", "sh-line", puppet.role)
		w.el(ui, "sh.move", "sh.about", "div", "hr-move")
		w.el(ui, "sh.move.name", "sh.move", "span", "mn-title")
		w.el(ui, "sh.move.pace", "sh.move", "span", "sh-note")
		w.el(ui, "sh.move.says", "sh.about", "div", "sh-line hr-says")
		for _, side in { { "good", "Good at", puppet.good }, { "weak", "Weak at", puppet.weak } } do
			local key = "sh." .. side[1]
			w.el(ui, key, "sh.about", "div", "hr-side hr-" .. side[1])
			w.el(ui, key .. ".title", key, "div", "sh-note", side[2])
			w.el(ui, key .. ".words", key, "div", "sh-line", side[3])
		end

		w.el(ui, "sh.stats", "sh.puppets", "div", "hr-stats")
		for i, stat in puppet.stats do
			local key = `sh.stat{i}`
			grown[i] = grown[i] or 0
			w.el(ui, key, "sh.stats", "div", "hr-stat")
			w.el(ui, key .. ".label", key, "span", "sh-name hr-label", stat.label)
			w.el(ui, key .. ".value", key, "span", "hr-value")
			w.el(ui, key .. ".gain", key, "span", "sh-good hr-gain")
			w.el(ui, key .. ".bar", key, "span", "hr-bar")
			w.el(ui, key .. ".rank", key, "span", "sh-note hr-rank")
		end
		w.el(ui, "sh.marks", "sh.puppets", "div", "sh-note", "Marks on the bars: the other puppets at the same level. Speed is per turn, a tenth of a second. A puppet is 100 wide.")

		w.el(ui, "sh.bot", "sh.puppets", "div", "hr-bot")
		w.el(ui, "sh.bot.words", "sh.bot", "div", "hr-paste")
		w.el(ui, "sh.bot.title", "sh.bot.words", "div", "sh-name", "In your team's script")
		w.el(ui, "sh.bot.note", "sh.bot.words", "div", "sh-note", "Paste it first in the loop over your puppets; the code calls them puppets")
		draw_code(ui, puppet.code)
		w.button(ui, "sh.copy", "sh.bot", "Copy", "sh-btn", "copy", puppet.code)

		draw_choice(ui)
		ui.bind("sh.probe", "scroll")
		local ticking = w.clock(ui, "sh.scene")
		ui.after(16, w.live(probe), ticking)
		ui.every(500, w.live(probe), ticking)
		ui.every(TICK, w.live(step), ticking)
	end,

	-- The event was this screen's own when this returns true.
	event = function(ui, ev)
		if ev.key == "sh.probe" then
			local width = w.width(ev, W, 320)
			if width then
				W = width
				build(ui)
			end
			return true
		elseif ev.ev ~= "click" then
			return false
		end
		local to_level, to_move = ev.key:match("^sh%.level(%d+)$"), ev.key:match("^sh%.move(%d+)$")
		if to_level then
			level = tonumber(to_level)
		elseif to_move then
			move, tick = tonumber(to_move), 0
		else
			return false
		end
		draw_choice(ui)
		return true
	end,
}
