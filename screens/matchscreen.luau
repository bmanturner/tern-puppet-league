-- The match screen: controls above the arena, the result once the match is over, the bots' errors.

local arena = require("arena")
local art = require("art")
local chart = require("chart")
local victory = require("victory")
local w = require("widgets")

local SPEEDS = { 1, 2, 4 }
local TICK = 40 -- ms
local CHART_PAD = 28 -- beside the chart, as in result.css

local screen = {}

local model
local shown_bar -- signature of the controls on screen
local shown_result -- id of the match whose result is on screen or about to be
local W -- the result's width in px, known once the pane has said so; kept for the next match
local tick = 0 -- since the result appeared

-- True when it drew the controls anew.
local function draw_bar(ui, bar)
	local sig = w.sig(bar)
	if sig == shown_bar then
		return false
	end
	shown_bar = sig
	w.remove(ui, "sh.m.controls")
	w.el(ui, "sh.m.controls", "sh.m.bar", "div", "sh-bar")
	if not bar.finished then
		local label = if bar.paused then "Resume" else "Pause"
		w.button(ui, "sh.m.controls.pause", "sh.m.controls", label, "sh-btn", "control", label:lower())
		for _, speed in SPEEDS do
			local class = if speed == bar.speed then "sh-btn sh-on" else "sh-btn"
			w.button(ui, `sh.m.controls.x{speed}`, "sh.m.controls", `{speed}×`, class, "control", `speed={speed}`)
		end
		w.button(ui, "sh.m.controls.skip", "sh.m.controls", "Skip to end", "sh-btn", "control", "skip")
	end
	if bar.title then
		w.el(ui, "sh.m.controls.title", "sh.m.controls", "span", "sh-title", bar.title)
	end
	if bar.replay then
		w.el(ui, "sh.m.controls.replay", "sh.m.controls", "span", "sh-note", "Replay")
	end
	ui.text("sh.m.keys", if not bar.finished then "" elseif bar.replay then "Enter or W watch again" else "Enter goes on · R rematch · W replay")
	return true
end

-- ---------------------------------------------------------------- the result
local function draw_moving(ui)
	local result = model.view.result
	if W and result then
		local items = {}
		victory.front(items, W, result.scene, tick)
		ui.canvas("sh.r.folk", items)
	end
end

local function draw_ladder(ui, ladder)
	local items = {}
	victory.ladder(items, ladder, tick)
	ui.canvas("sh.r.towers", items)
end

-- What depends on the width.
local function build(ui)
	local result = model.view.result
	if W and result then
		local land, chart_items = {}, {}
		victory.back(land, W, result.scene)
		ui.canvas("sh.r.land", land)
		draw_moving(ui)
		chart.draw(chart_items, W - CHART_PAD, result.story)
		ui.canvas("sh.r.chart", chart_items)
	end
end

-- The pane has no size API: a scroller nobody sees says how wide it is whenever it is sent to its end.
local function probe(ui)
	ui.scroll("sh.r.probe", 99999, 99999)
end

local function step(ui)
	tick += 1
	if tick % 6 == 0 or victory.busy(tick) then
		draw_moving(ui)
	end
	local ladder = model.view.result and model.view.result.ladder
	if ladder and victory.capturing(ladder, tick) then
		draw_ladder(ui, ladder)
	end
end

local function draw_card(ui, key, parent, card, team)
	w.el(ui, key, parent, "div", "rs-card")
	w.el(ui, key .. ".top", key, "div", "rs-top")
	w.el(ui, key .. ".pic", key .. ".top", "div", "rs-pic")
	local items = {}
	art.portrait(items, card.kind, team, 0, 0, 2)
	ui.canvas(key .. ".pic", items)
	w.el(ui, key .. ".who", key .. ".top", "div", "rs-who")
	w.el(ui, key .. ".name", key .. ".who", "div", "rs-name", card.name)
	w.el(ui, key .. ".level", key .. ".who", "div", if card.best then "sh-note rs-best" else "sh-note", if card.best then `★ {card.level}` else card.level)
	w.el(ui, key .. ".counts", key, "div", "rs-counts")
	for n, count in card.counts do
		w.el(ui, `{key}.count{n}`, key .. ".counts", "div", "")
		w.el(ui, `{key}.n{n}`, `{key}.count{n}`, "div", "rs-count", tostring(count[1]))
		w.el(ui, `{key}.what{n}`, `{key}.count{n}`, "div", "rs-what", count[2])
	end
end

local function draw_result(ui)
	local result = model.view.result
	if not result or result.id ~= shown_result then
		return -- another match began while the arena finished drawing
	end
	tick = 0
	w.el(ui, "sh.r", "sh.m.result", "div", "rs")
	w.el(ui, "sh.r.scene", "sh.r", "div", "rs-scene")
	w.el(ui, "sh.r.probe", "sh.r.scene", "div", "bb-probe")
	w.el(ui, "sh.r.probe2", "sh.r.probe", "div", "bb-probe2")
	w.el(ui, "sh.r.land", "sh.r.scene", "div", "bb-layer")
	w.el(ui, "sh.r.folk", "sh.r.scene", "div", "bb-layer")
	w.el(ui, "sh.r.line", "sh.r.scene", "div", "rs-line", result.line)

	local ladder = result.ladder
	w.el(ui, "sh.r.next", "sh.r", "div", if not ladder then "rs-plain" elseif result.lost then "rs-next rs-lost" else "rs-next")
	if ladder then
		w.el(ui, "sh.r.words", "sh.r.next", "div", "rs-words")
		w.el(ui, "sh.r.title", "sh.r.words", "div", "rs-title", ladder.title)
		w.el(ui, "sh.r.note", "sh.r.words", "div", "sh-note", ladder.note)
		w.el(ui, "sh.r.towers", "sh.r.next", "div", "rs-towers")
		draw_ladder(ui, ladder)
	end
	w.el(ui, "sh.r.act", "sh.r.next", "div", "rs-act")
	for i, button in result.buttons do
		local class = if i == #result.buttons then "sh-btn rs-main" else "sh-btn"
		w.button(ui, `sh.r.button{i}`, "sh.r.act", button.label, class, button.ev, button.value)
	end

	w.el(ui, "sh.r.story", "sh.r", "div", "rs-story")
	w.el(ui, "sh.r.head", "sh.r.story", "div", "rs-head")
	w.el(ui, "sh.r.how", "sh.r.head", "span", "rs-title", "How it went")
	w.el(ui, "sh.r.what", "sh.r.head", "span", "sh-note rs-note", result.story.note)
	w.el(ui, "sh.r.chart", "sh.r.story", "div", "rs-chart")

	w.el(ui, "sh.r.teams", "sh.r", "div", "rs-teams")
	for side, team in { "you", "foe" } do
		w.el(ui, `sh.r.team{side}`, "sh.r.teams", "div", `rs-team rs-team-{side}`)
		for i, card in result.sides[side] do
			draw_card(ui, `sh.r.card{side}{i}`, `sh.r.team{side}`, card, team)
		end
	end

	build(ui)
	ui.bind("sh.r.probe", "scroll")
	local ticking = w.clock(ui, "sh.r")
	ui.after(16, w.live(function(ui)
		probe(ui)
		ui.focus(`sh.r.button{#result.buttons}`) -- so that Enter goes on
	end), ticking)
	ui.every(500, w.live(probe), ticking)
	ui.every(TICK, w.live(step), ticking)
end

-- True when buttons were taken away, so the focus may need a new place.
function screen.update(ui, m)
	model = m
	local changed = draw_bar(ui, m.view.bar)
	ui.text("sh.m.errors", table.concat(m.view.errors, "\n"))
	arena.update(ui, m)
	local id = if m.view.result then m.view.result.id else nil
	if id ~= shown_result then
		shown_result = id
		changed = true
		w.remove(ui, "sh.r")
		if id then
			-- The arena may still be showing how the match ended.
			local delay = arena.result_delay_ms or 0
			if delay > 0 then
				ui.after(delay, w.live(draw_result), w.clock(ui, "sh.m.result"))
			else
				draw_result(ui)
			end
		end
	end
	return changed
end

function screen.mount(ui, parent, m)
	model, shown_bar, shown_result = m, nil, nil
	w.el(ui, "sh.m.bar", parent, "div", "sh-bar")
	w.button(ui, "sh.back", "sh.m.bar", "Back", "sh-btn", "back")
	w.el(ui, "sh.m.keys", "sh.m.bar", "div", "sh-note rs-keys")
	w.el(ui, "sh.m.result", parent, "div", "sh-slot")
	w.el(ui, "sh.arena", parent, "div", "sh-arena")
	w.el(ui, "sh.m.errors", parent, "div", "sh-errors")
	arena.mount(ui, "sh.arena", m)
	screen.update(ui, m)
end

-- True when the event was the screen's own.
function screen.event(ui, ev)
	if ev.key == "sh.r.probe" then
		local width = w.width(ev, W, 320)
		if width then
			W = width
			build(ui)
		end
		return true
	end
	return arena.event(ui, ev)
end

return screen
