-- The ladder as a mountain to climb (art/mountain.luau): the opponents ledge by ledge, a card about the chosen one, and
-- the bot that climbs.
local art = require("art")
local mountain = require("mountain")
local w = require("widgets")

local TICK = 40 -- ms
local PX = 1.5 -- of the portraits on the tiles
local BUTTONS = { "sh.go", "sh.more" }

local W -- the mountain's width in px, known once the pane has said so; kept for the next visit
local now -- the view on screen
local chosen -- the rung whose card is open
local seen -- how many beaten rungs the player has seen here; a new one falls before their eyes
local scene -- the climb drawn from the view
local clock, tick = 0, 0 -- ticks since the plugin loaded, and since the scene was made
local taken -- the ledges that the still part shows as the player's

-- The pane has no size API: a scroller nobody sees says how wide it is whenever it is sent to its end.
local function probe(ui)
	ui.scroll("sh.probe", 99999, 99999)
end

local function draw_front(ui)
	local items = {}
	mountain.front(items, scene, clock, tick, chosen)
	ui.canvas("sh.folk", items)
end

local function draw_back(ui)
	taken = mountain.taken(scene, tick)
	local items = {}
	mountain.back(items, scene, taken)
	ui.canvas("sh.land", items)
end

local function build(ui, fresh)
	if W then
		scene, tick = mountain.new(W, now.rungs, now.beaten, fresh, now.team), 0
		draw_back(ui)
		draw_front(ui)
	end
end

local function draw_foe(ui)
	local items = {}
	mountain.stage_front(items, now.rungs[chosen], clock)
	ui.canvas("sh.foe.folk", items)
end

local function step(ui)
	clock += 1
	local busy = scene and not mountain.settled(scene, tick)
	tick += 1
	if busy and mountain.taken(scene, tick) ~= taken then
		draw_back(ui)
	elseif scene and (busy or clock % 6 == 0) then
		draw_front(ui)
	end
	if clock % 6 == 3 then
		draw_foe(ui)
	end
end

-- The chosen opponent.
local function draw_card(ui)
	local card = now.rungs[chosen]
	local items = {}
	mountain.stage_back(items, card, chosen == #now.rungs)
	ui.canvas("sh.foe.land", items)
	draw_foe(ui)
	ui.classes("sh.card", `ld-card ld-{card.place}`)
	ui.text("sh.foe.name", card.name)
	ui.text("sh.foe.at", card.at)
	ui.text("sh.foe.about", card.about)
	ui.text("sh.foe.puppets", card.puppets)
	local test = card.test
	ui.classes("sh.test", if test then (if test.old then "ld-fact ld-old" else "ld-fact") else "ld-gone")
	if test then
		ui.text("sh.test.label", test.label)
		ui.text("sh.test.note", test.note)
		for i = 1, test.games do
			ui.classes(`sh.test.pip{i}`, if test.wins and i <= test.wins then "ld-pip ld-hit" else "ld-pip")
		end
	end
	ui.classes("sh.last", if card.last then "ld-fact" else "ld-gone")
	ui.text("sh.last.label", card.last_label)
	ui.text("sh.last.note", card.last or "")
	ui.classes("sh.why", if card.note == "" then "ld-gone" else "sh-note")
	ui.text("sh.why", card.note)
	for i, key in BUTTONS do
		local button = card.buttons[i]
		ui.classes(key, if not button then "ld-gone" elseif i == 1 then "sh-btn fg-go ld-go" else "sh-btn ld-more")
		ui.text(key, if button then button.label else "")
		w.actions[key] = if button then { button.ev, button.value } else nil
	end
end

local function choose(ui, rung)
	rung = math.clamp(rung, 1, #now.rungs)
	if rung ~= chosen then
		chosen = rung
		draw_card(ui)
		if scene then
			draw_front(ui)
		end
	end
end

local function draw_tiles(ui)
	w.el(ui, "sh.who.tiles", "sh.who", "div", "fg-tiles")
	for i, row in now.climbers do
		local key = `sh.who.tiles.{i}`
		w.button(ui, key, "sh.who.tiles", nil, if row.on then "fg-tile fg-on fg-left" else "fg-tile", "climber", row.path)
		ui.attr(key, "aria-pressed", tostring(row.on))
		w.el(ui, key .. ".art", key, "span", "fg-art")
		local items = {}
		for n, kind in row.team do
			art.portrait(items, kind, "you", (n - 1) * 29, 0, PX)
		end
		ui.canvas(key .. ".art", items)
		w.el(ui, key .. ".line", key, "span", "fg-line")
		w.el(ui, key .. ".name", key .. ".line", "span", "fg-name", row.name)
		w.el(ui, key .. ".note", key .. ".line", "span", "sh-note", row.note)
		for corner = 1, 4 do
			w.el(ui, `{key}.corner{corner}`, key, "i", `hr-corner hr-corner{corner}`)
		end
	end
end

-- The words that change with the progress.
local function draw_progress(ui)
	ui.text("sh.count", now.count)
	ui.classes("sh.nobody", if now.nobody then "sh-line" else "ld-gone")
	ui.text("sh.nobody", now.nobody or "")
	ui.classes("sh.reset", if now.reset_label then "sh-btn" else "ld-gone")
	ui.text("sh.reset", now.reset_label or "")
	w.actions["sh.reset"] = if now.reset_label then { "reset", "" } else nil
end

local function next_rung(view)
	return math.min(view.beaten + 1, #view.rungs)
end

-- Everything below the title, once the bots are known.
local function draw_all(ui, view)
	local fresh = seen ~= nil and view.beaten == seen + 1
	if not chosen or view.beaten ~= seen then
		chosen = next_rung(view)
	end
	now, seen, scene = view, view.beaten, nil

	w.el(ui, "sh.scene", "sh.ladder", "div", "ld-scene")
	w.el(ui, "sh.probe", "sh.scene", "div", "bb-probe")
	w.el(ui, "sh.probe2", "sh.probe", "div", "bb-probe2")
	w.el(ui, "sh.land", "sh.scene", "div", "bb-layer")
	w.el(ui, "sh.folk", "sh.scene", "div", "bb-layer ld-folk")
	ui.bind("sh.folk", "click")

	w.el(ui, "sh.side", "sh.ladder", "div", "ld-side")
	w.el(ui, "sh.card", "sh.side", "div", "ld-card")
	w.el(ui, "sh.foe", "sh.card", "div", "ld-stage")
	w.el(ui, "sh.foe.land", "sh.foe", "div", "ld-layer")
	w.el(ui, "sh.foe.folk", "sh.foe", "div", "ld-layer")
	w.el(ui, "sh.about", "sh.card", "div", "ld-about")
	w.el(ui, "sh.foe.line", "sh.about", "div", "ld-line")
	w.el(ui, "sh.foe.name", "sh.foe.line", "span", "ld-name")
	w.el(ui, "sh.foe.at", "sh.foe.line", "span", "sh-note")
	w.el(ui, "sh.foe.about", "sh.about", "div", "sh-line")
	w.el(ui, "sh.foe.puppets", "sh.about", "div", "sh-note")
	w.el(ui, "sh.test", "sh.about", "div", "ld-fact")
	w.el(ui, "sh.test.label", "sh.test", "span", "sh-note ld-label")
	w.el(ui, "sh.test.pips", "sh.test", "span", "ld-pips")
	local test = view.rungs[1].test
	for i = 1, if test then test.games else 0 do
		w.el(ui, `sh.test.pip{i}`, "sh.test.pips", "i", "ld-pip")
	end
	w.el(ui, "sh.test.note", "sh.test", "span", "ld-says")
	w.el(ui, "sh.last", "sh.about", "div", "ld-fact")
	w.el(ui, "sh.last.label", "sh.last", "span", "sh-note ld-label")
	w.el(ui, "sh.last.note", "sh.last", "span", "ld-says")
	w.el(ui, "sh.why", "sh.about", "div", "sh-note")
	w.el(ui, "sh.act", "sh.about", "div", "ld-act")
	for _, key in BUTTONS do
		w.button(ui, key, "sh.act", "", "sh-btn", "none")
	end

	w.el(ui, "sh.who", "sh.side", "div", "ld-who")
	w.el(ui, "sh.who.head", "sh.who", "div", "fg-colhead")
	w.el(ui, "sh.who.title", "sh.who.head", "span", "mn-title", "Who climbs")
	w.button(ui, "sh.who.bots", "sh.who.head", "My teams", "sh-btn", "go", "bots")
	w.el(ui, "sh.nobody", "sh.who", "div", "sh-line")
	draw_tiles(ui)
	w.el(ui, "sh.end", "sh.side", "div", "ld-end")
	w.el(ui, "sh.end.note", "sh.end", "span", "sh-note", "Win one match to take a tower. Any of your teams can climb.")
	w.button(ui, "sh.reset", "sh.end", "", "sh-btn", "reset")

	draw_progress(ui)
	draw_card(ui)
	build(ui, fresh)
	ui.bind("sh.probe", "scroll")
	local ticking = w.clock(ui, "sh.scene")
	ui.after(16, w.live(probe), ticking)
	ui.every(500, w.live(probe), ticking)
	ui.every(TICK, w.live(step), ticking)
end

local screen = {}

function screen.render(ui, parent, view)
	w.head(ui, parent, "Ladder")
	w.el(ui, "sh.count", "sh.head", "span", "sh-note")
	w.el(ui, "sh.keys", "sh.head", "div", "sh-note fg-keys", "↑ ↓ look around · ← → choose a team · Enter go")
	w.el(ui, "sh.ladder", parent, "div", "ld")
	if view.loading then
		now = nil
		w.el(ui, "sh.wait", "sh.ladder", "div", "sh-note", "Loading…")
	else
		draw_all(ui, view)
	end
end

-- Returns whether the pane should put the focus back: a rebuilt tile may have held it.
function screen.update(ui, view)
	local before = now
	if not before or (before.rungs[1].test == nil) ~= (view.rungs[1].test == nil) then
		for _, key in if before then { "sh.scene", "sh.side" } else { "sh.wait" } do
			w.remove(ui, key)
		end
		draw_all(ui, view)
		return true
	end
	now = view
	local moved = view.beaten ~= before.beaten
	if moved then
		seen, chosen = view.beaten, next_rung(view)
	end
	local rebuilt = w.sig(before.climbers) ~= w.sig(view.climbers)
	if rebuilt then
		w.remove(ui, "sh.who.tiles")
		draw_tiles(ui)
	end
	draw_progress(ui)
	draw_card(ui)
	if moved or w.sig(before.team) ~= w.sig(view.team) then
		build(ui, false)
	end
	return rebuilt
end

-- The event was this screen's own when this returns true.
function screen.event(ui, ev)
	if ev.key == "sh.probe" then
		local width = w.width(ev, W, 320)
		if width and now then
			W = width
			build(ui, false)
		end
		return true
	elseif not now then
		return false
	elseif ev.key == "sh.folk" then
		local rung = tonumber(ev.value)
		if ev.ev == "hit" and rung then
			choose(ui, rung)
		end
		return true
	elseif ev.ev == "shortcut" and ev.value ~= "escape" then
		if ev.value == "up" or ev.value == "down" then
			choose(ui, chosen + (if ev.value == "up" then 1 else -1))
		elseif ev.value == "enter" then
			local action = w.actions["sh.go"]
			if action then
				ui.send("sh.root", action[1], action[2])
			end
		else
			for i, row in now.climbers do
				local other = now.climbers[i + (if ev.value == "right" then 1 else -1)]
				if row.on and other then
					ui.send("sh.root", "climber", other.path)
				end
			end
		end
		return true
	end
	return false
end

return screen
