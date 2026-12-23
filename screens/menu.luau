-- The menu: the ladder as a road (art/road.luau), the next thing to do, and the other screens as picture tiles.
local w = require("widgets")

local TICK = 40 -- ms
local art, road -- loaded once the pane is up, each in a tick of its own: see ui.luau
local W -- the scene's width in px, known once the pane has said so; kept for the next visit
local now -- the view on screen
local scene -- the road drawn from it
local clock, tick = 0, 0 -- ticks since the plugin loaded, and since the captures on show began
local capture -- the captures being shown, as "from-to"
local taken -- the towers that the still part shows as the player's

-- The pane has no size API: a scroller nobody sees says how wide it is whenever it is sent to its end.
local function probe(ui)
	ui.scroll("sh.probe", 99999, 99999)
end

local function draw_front(ui)
	local items = {}
	road.front(items, scene, clock, tick)
	ui.canvas("sh.folk", items)
end

local function draw_back(ui)
	taken = road.taken(scene, tick)
	local items = {}
	road.back(items, scene, taken)
	ui.canvas("sh.land", items)
end

local PX = 2.5 -- of the pictures on the tiles
local function portraits(items, kinds, foe)
	for i, kind in kinds do
		art.portrait(items, kind, if foe and i == 2 then "foe" else "you", (i - 1) * 46, 0, PX)
	end
end
local PICTURES = {
	fight = function(items)
		portraits(items, { "assassin", "tank" }, true)
	end,
	bots = function(items, view)
		local team = view.team or { "ranger", "healer" }
		portraits(items, { team[1], team[2] })
	end,
	puppets = function(items, view)
		portraits(items, view.newest)
	end,
	replays = function(items)
		art.put(items, "rubble", "you", 44, 42, 2.2)
	end,
}

local function draw_tiles(ui)
	for n = 2, #now.items - 1 do
		local items = {}
		PICTURES[now.items[n].value](items, now)
		ui.canvas(`sh.tile{n}.art`, items)
	end
end

local function build(ui)
	if W and road then
		scene = road.new(W, now.team, now.name, now.rungs, now.beaten, now.from)
		draw_back(ui)
		draw_front(ui)
	end
end

local function step(ui)
	if not art then
		art = require("art")
		return
	elseif not road then
		road = require("road")
		draw_tiles(ui)
		return
	elseif not scene then
		build(ui)
		return
	end
	clock += 1
	local busy = not road.settled(scene, tick)
	tick += 1
	-- Tern stops a pane whose callback takes 50 ms, so the two drawings never share a tick.
	if busy and road.taken(scene, tick) ~= taken then
		draw_back(ui)
	elseif busy or clock % 6 == 0 then
		draw_front(ui)
	end
end

return {
	render = function(ui, parent, view)
		now = view
		local showing = if view.from < view.beaten then `{view.from}-{view.beaten}` else nil
		if showing ~= capture then
			capture, tick = showing, 0
		end
		w.el(ui, "sh.menu", parent, "div", "mn")
		if view.update then
			w.el(ui, "sh.update", "sh.menu", "div", "mn-update")
			w.el(ui, "sh.update.words", "sh.update", "div", "mn-title", view.update)
			w.button(ui, "sh.update.changes", "sh.update", "What's new", "sh-btn", "changes")
			w.button(ui, "sh.update.go", "sh.update", "Update", "sh-btn mn-upgo", "update")
		end
		w.el(ui, "sh.scene", "sh.menu", "div", "mn-scene")
		w.el(ui, "sh.probe", "sh.scene", "div", "bb-probe")
		w.el(ui, "sh.probe2", "sh.probe", "div", "bb-probe2")
		w.el(ui, "sh.land", "sh.scene", "div", "bb-layer")
		w.el(ui, "sh.folk", "sh.scene", "div", "bb-layer mn-folk")
		ui.bind("sh.folk", "click")

		local main = view.items[1]
		w.el(ui, "sh.next", "sh.menu", "div", "mn-next")
		w.el(ui, "sh.next.words", "sh.next", "div", "mn-words")
		w.el(ui, "sh.next.title", "sh.next.words", "div", "mn-title", main.title)
		w.el(ui, "sh.next.note", "sh.next.words", "div", "sh-note", main.note)
		if view.last then
			w.button(ui, "sh.last", "sh.next", "Last match", "sh-btn", "go", "match")
		end
		local ladder = view.items[#view.items]
		w.button(ui, "sh.ladder", "sh.next", nil, "sh-btn", ladder.event, ladder.value)
		w.el(ui, "sh.ladder.label", "sh.ladder", "span", "mn-label", ladder.label)
		w.el(ui, "sh.ladder.key", "sh.ladder", "span", "mn-hint", tostring(#view.items))
		w.button(ui, "sh.go", "sh.next", nil, "mn-go", main.event, main.value)
		w.el(ui, "sh.go.label", "sh.go", "span", "mn-label", main.label)
		w.el(ui, "sh.go.key", "sh.go", "span", "mn-hint", "1")

		w.el(ui, "sh.tiles", "sh.menu", "div", "mn-tiles")
		for n = 2, #view.items - 1 do
			local item = view.items[n]
			local key = `sh.tile{n}`
			w.button(ui, key, "sh.tiles", nil, "mn-tile", item.event, item.value)
			w.el(ui, key .. ".art", key, "span", "mn-art")
			w.el(ui, key .. ".words", key, "span", "mn-words")
			w.el(ui, key .. ".name", key .. ".words", "span", "mn-title", item.label)
			w.el(ui, key .. ".note", key .. ".words", "span", "sh-note", item.note)
			w.el(ui, key .. ".key", key, "span", "mn-key", tostring(n))
		end

		scene = nil
		if road then
			draw_tiles(ui)
			build(ui)
		end
		ui.bind("sh.probe", "scroll")
		local ticking = w.clock(ui, "sh.scene")
		ui.after(16, w.live(probe), ticking)
		ui.every(500, w.live(probe), ticking)
		ui.every(TICK, w.live(step), ticking)
	end,

	-- The event was the menu's own when this returns true; what it asks for goes out from here.
	event = function(ui, ev)
		if ev.key == "sh.probe" then
			local width = w.width(ev, W, 480)
			if width then
				W = width
				build(ui)
			end
			return true
		elseif ev.key == "sh.folk" then
			local main = now.items[1]
			if ev.ev == "hit" and main.event == "climb" then
				ui.send("sh.folk", main.event, main.value)
			end
			return true
		end
		return false
	end,
}
