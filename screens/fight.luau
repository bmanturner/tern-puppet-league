-- Any two bots against each other: the two teams face off (art/faceoff.luau), a quick test fills a bar match by match,
-- and tiles choose the bots.
local art = require("art")
local faceoff = require("faceoff")
local w = require("widgets")

local TICK = 40 -- ms
local BARH = 16 -- as in fight.css
local PX = 1.5 -- of the portraits on the tiles
local SIDES = { "left", "right" } -- also the events a click on a tile sends

local W -- the scene's width in px, known once the pane has said so; kept for the next visit
local now -- the view on screen
local clock = 0
local since = { 0, 0 } -- ticks since each team came out
local charge -- ticks since Fight was pressed

-- The pane has no size API: a scroller nobody sees says how wide it is whenever it is sent to its end.
local function probe(ui)
	ui.scroll("sh.probe", 99999, 99999)
end

local function draw_front(ui)
	if W then
		local items = {}
		local left, right = now.left.chosen, now.right.chosen
		faceoff.front(items, W, { left and left.team, right and right.team }, since, charge, clock)
		ui.canvas("sh.folk", items)
	end
end

-- Wins from the left, losses from the right, draws beside the wins; what is not played yet stays open.
local function draw_bar(ui)
	if not W then
		return
	end
	local test, items = now.test, {}
	local games = if test then test.games else 20
	local step = (W - 32) / games
	for i = 1, games do
		local ink = "--bb-track"
		if test and i <= test.wins[1] then
			ink = if test.old then "--bb-you-ghost2" else "--bb-you"
		elseif test and i <= test.wins[1] + test.draws then
			ink = "--t3"
		elseif test and i > games - test.wins[2] then
			ink = if test.old then "--bb-foe-ghost2" else "--bb-foe"
		end
		table.insert(items, { "rect", (i - 1) * step + 1, 0, step - 2, BARH, fill = ink })
	end
	ui.canvas("sh.bar", items)
end

local function build(ui)
	if W then
		local items = {}
		faceoff.back(items, W)
		ui.canvas("sh.land", items)
		draw_front(ui)
		draw_bar(ui)
	end
end

local function set_button(ui, key, label, class, event)
	ui.text(key, label)
	ui.classes(key, if event then class else class .. " sh-off")
	w.actions[key] = if event then { event, "" } else nil
end

-- Everything that changes without new tiles.
local function draw_choice(ui)
	local test = now.test
	for _, side in SIDES do
		local chosen = now[side].chosen
		ui.text(`sh.{side}.name`, if chosen then chosen.name else "")
		ui.text(`sh.{side}.about`, if chosen then chosen.about else "")
		for i, row in now[side].rows do
			local class = if row.on then `fg-tile fg-on fg-{side}` else "fg-tile"
			ui.classes(`sh.{side}.tiles.{i}`, if row.error or row.locked then class .. " sh-off" else class)
			ui.attr(`sh.{side}.tiles.{i}`, "aria-pressed", tostring(row.on))
		end
	end
	ui.classes("sh.score", if test and test.old then "fg-score fg-old" else "fg-score")
	ui.text("sh.score.left", if test then test.left else "")
	ui.text("sh.score.right", if test then test.right else "")
	ui.text("sh.score.note", if test then test.note else "Test plays 20 quick matches between these two")
	draw_bar(ui)
	set_button(ui, "sh.go", "Fight", "sh-btn fg-go", if now.can_fight then "fight" else nil)
	if test and test.running then
		set_button(ui, "sh.test", "Stop", "sh-btn fg-test", "test_stop")
	else
		set_button(ui, "sh.test", if test then "Test again" else "Test", "sh-btn fg-test", if now.can_fight then "test" else nil)
	end
end

local function draw_tiles(ui, side)
	local grid = `sh.{side}.tiles`
	w.el(ui, grid, `sh.{side}`, "div", "fg-tiles")
	for i, row in now[side].rows do
		local key = `{grid}.{i}`
		w.button(ui, key, grid, nil, "fg-tile", if row.error or row.locked then nil else side, row.path)
		if row.error or row.locked then
			ui.attr(key, "title", row.error or "Beat it on the ladder first")
		end
		w.el(ui, key .. ".art", key, "span", "fg-art")
		local items = {}
		for n, kind in row.team or {} do
			art.portrait(items, kind, if side == "left" then "you" else "foe", (n - 1) * 29, 0, PX)
		end
		if not row.team then
			art.put(items, "grave", "you", 12, 25, PX)
		end
		ui.canvas(key .. ".art", items)
		w.el(ui, key .. ".line", key, "span", "fg-line")
		w.el(ui, key .. ".name", key .. ".line", "span", "fg-name", row.name)
		if row.error then
			w.el(ui, key .. ".note", key .. ".line", "span", "sh-bad", "does not load")
		elseif row.locked then
			w.el(ui, key .. ".note", key .. ".line", "span", "sh-note", "locked")
		elseif row.own then
			w.el(ui, key .. ".note", key .. ".line", "span", "sh-note", "yours")
		end
		for corner = 1, 4 do
			w.el(ui, `{key}.corner{corner}`, key, "i", `hr-corner hr-corner{corner}`)
		end
	end
end

-- The bots on offer, whichever is chosen.
local function offer(view)
	local list = {}
	for _, row in view.left.rows do
		table.insert(list, { row.path, row.name, row.team or false, row.error or false, row.locked or false })
	end
	return w.sig(list)
end

local function step(ui)
	clock += 1
	since[1] += 1
	since[2] += 1
	if charge then
		charge += 1
		if charge > 60 then -- the fight was refused
			charge = nil
		end
	end
	if clock % 6 == 0 or faceoff.busy(since, charge) then
		draw_front(ui)
	end
end

-- Everything below the title, once the bots are known.
local function draw_all(ui, view)
	now, since, charge = view, { 0, 0 }, nil
	w.el(ui, "sh.scene", "sh.fight", "div", "fg-scene")
	w.el(ui, "sh.probe", "sh.scene", "div", "bb-probe")
	w.el(ui, "sh.probe2", "sh.probe", "div", "bb-probe2")
	w.el(ui, "sh.land", "sh.scene", "div", "bb-layer")
	w.el(ui, "sh.folk", "sh.scene", "div", "bb-layer")
	w.el(ui, "sh.names", "sh.scene", "div", "fg-names")
	for _, side in SIDES do
		local key = `sh.{side}.who`
		w.el(ui, key, "sh.names", "div", `fg-who fg-{side}`)
		w.el(ui, `sh.{side}.name`, key, "div", "fg-title")
		w.el(ui, `sh.{side}.about`, key, "div", "sh-note")
	end

	w.el(ui, "sh.score", "sh.fight", "div", "fg-score")
	w.el(ui, "sh.score.head", "sh.score", "div", "fg-head")
	w.el(ui, "sh.score.left", "sh.score.head", "span", "fg-count fg-left")
	w.el(ui, "sh.score.note", "sh.score.head", "span", "sh-note fg-note")
	w.el(ui, "sh.score.right", "sh.score.head", "span", "fg-count fg-right")
	w.el(ui, "sh.bar", "sh.score", "div", "fg-bar")

	w.el(ui, "sh.act", "sh.fight", "div", "fg-act")
	w.button(ui, "sh.go", "sh.act", "Fight", "sh-btn fg-go", "fight")
	w.button(ui, "sh.test", "sh.act", "Test", "sh-btn fg-test", "test")

	w.el(ui, "sh.cols", "sh.fight", "div", "fg-cols")
	for n, side in SIDES do
		w.el(ui, `sh.{side}`, "sh.cols", "div", "fg-col")
		w.el(ui, `sh.{side}.head`, `sh.{side}`, "div", "fg-colhead")
		w.el(ui, `sh.{side}.title`, `sh.{side}.head`, "span", "mn-title", if n == 1 then "Your side" else "Opponent")
		if n == 2 then
			w.button(ui, "sh.random", `sh.{side}.head`, "Random", "sh-btn", "random")
		end
		draw_tiles(ui, side)
	end

	draw_choice(ui)
	build(ui)
	ui.bind("sh.probe", "scroll")
	local ticking = w.clock(ui, "sh.scene")
	ui.after(16, w.live(probe), ticking)
	ui.every(500, w.live(probe), ticking)
	ui.every(TICK, w.live(step), ticking)
end

local screen = {}

function screen.render(ui, parent, view)
	w.head(ui, parent, "Fight")
	w.el(ui, "sh.keys", "sh.head", "div", "sh-note fg-keys", "Enter fight · T test · R random opponent")
	w.el(ui, "sh.fight", parent, "div", "fg")
	if view.loading then
		now = nil
		w.el(ui, "sh.wait", "sh.fight", "div", "sh-note", "Loading…")
	else
		draw_all(ui, view)
	end
end

-- Returns whether the pane should put the focus back: a rebuilt tile may have held it.
function screen.update(ui, view)
	local before = now
	if not before then
		ui.remove("sh.wait")
		draw_all(ui, view)
		return true
	end
	now = view
	local rebuilt = offer(before) ~= offer(view)
	if rebuilt then
		for _, side in SIDES do
			w.remove(ui, `sh.{side}.tiles`)
			draw_tiles(ui, side)
		end
	end
	for n, side in SIDES do
		local old, new = before[side].chosen, view[side].chosen
		if (old and old.path) ~= (new and new.path) then
			since[n] = 0
		end
	end
	draw_choice(ui)
	draw_front(ui)
	return rebuilt
end

-- How long the picture still needs before another screen may take its place, in ms: the teams meet first.
function screen.hold()
	return if charge and charge < faceoff.MEET then (faceoff.MEET - charge) * TICK else 0
end

-- The event was this screen's own when this returns true.
function screen.event(ui, ev)
	if ev.key == "sh.probe" then
		local width = w.width(ev, W, 320)
		if width then
			W = width
			build(ui)
		end
		return true
	elseif not now then
		return false
	elseif ev.ev == "click" and ev.key == "sh.go" and now.can_fight then
		charge = charge or 0
	elseif ev.ev == "shortcut" then
		local key = if ev.value == "enter" then "sh.go" elseif ev.value == "t" then "sh.test" else "sh.random"
		local action = w.actions[key]
		if ev.value == "escape" then
			return false
		elseif action then
			if key == "sh.go" then
				charge = charge or 0
			end
			ui.send("sh.root", action[1], action[2])
		end
		return true
	end
	return false
end

return screen
