-- The saved matches: the chosen one stopped at a turn on the big screen (art/film.luau), its story as the control that
-- picks the turn, and the list with a strip of film for each.
local art = require("art")
local chart = require("chart")
local film = require("film")
local w = require("widgets")

local PAD = 28 -- beside the chart, as in result.css
local COL = 4 -- px of the chart that choose one turn
local LOSSES = 84 -- where the chart's rows of losses begin
local NEAR = 8 -- px around a loss that choose the moment before it
local BATCH = 5 -- rows made at once; Tern stops a pane that takes too long
local PX = 1.5 -- of the portraits
local BUTTONS = { "sh.go", "sh.more" }

local W -- the big screen's width, known once the pane has said so; kept for the next visit
local now -- the view on show
local turn -- the chosen turn; ahead of the view until the app has answered
local made -- how many rows of the list are there already

local function narrow()
	return W ~= nil and W < 760
end

-- The pane has no size API: a scroller nobody sees says how wide it is whenever it is sent to its end.
local function probe(ui)
	ui.scroll("sh.probe", 99999, 99999)
end

-- ---------------------------------------------------------------- the big screen
-- The marker at the chosen turn, and what a click on each part of the chart chooses.
local function draw_mark(ui)
	if not W then
		return
	end
	local width, story, items = W - PAD, now.big.story, {}
	for i = 0, width // COL - 1 do
		local x = (i + 0.5) * COL
		local at = math.floor(x / width * story.turns)
		local near = at
		for _, loss in story.lost do
			if math.abs(loss[1] / story.turns * width - x) <= NEAR then
				near = math.max(0, loss[1] - 10)
			end
		end
		table.insert(items, { "rect", i * COL, 0, COL, LOSSES, fill = "--bb-clear", hit = tostring(at) })
		table.insert(items, { "rect", i * COL, LOSSES, COL, chart.HEIGHT - LOSSES, fill = "--bb-clear", hit = tostring(near) })
	end
	local x = math.clamp(math.floor(turn / story.turns * width), 4, width - 5)
	table.insert(items, { "rect", x - 1, 0, 2, chart.HEIGHT - 16, fill = "--t1" })
	table.insert(items, { "rect", x - 4, 0, 8, 4, fill = "--t1" })
	table.insert(items, { "rect", x - 2, 4, 4, 2, fill = "--t1" })
	ui.canvas("sh.mark", items)
end

local function draw_film(ui)
	if W then
		local items = {}
		film.draw(items, W, now.big.still, now.big.focus)
		ui.canvas("sh.film.art", items)
	end
end

local function draw_chart(ui)
	if W then
		local items = {}
		chart.draw(items, W - PAD, now.big.story)
		ui.canvas("sh.chart", items)
	end
end

local function draw_words(ui)
	local big = now.big
	ui.text("sh.film.one", big.names[1])
	ui.text("sh.film.two", big.names[2])
	ui.text("sh.film.line", big.line)
	ui.text("sh.film.clock", big.clock)
	ui.text("sh.film.caption", big.caption)
	ui.text("sh.hint2", big.hint)
	for i, key in BUTTONS do
		local button = big.buttons[i]
		ui.classes(key, if not button then "ld-gone" elseif i == 1 then "sh-btn fg-go rp-go" else "sh-btn rp-more")
		ui.text(key, if button then button.label else "")
		w.actions[key] = if button then { button.ev, button.value } else nil
	end
end

local function make_big(ui)
	w.el(ui, "sh.film", "sh.big", "div", "rp-film")
	w.el(ui, "sh.film.art", "sh.film", "div", "bb-layer")
	w.el(ui, "sh.film.left", "sh.film", "div", "rp-left")
	w.el(ui, "sh.film.names", "sh.film.left", "div", "rp-names")
	w.el(ui, "sh.film.one", "sh.film.names", "span", "rp-you")
	w.el(ui, "sh.film.vs", "sh.film.names", "span", "sh-note", "vs")
	w.el(ui, "sh.film.two", "sh.film.names", "span", "rp-foe")
	w.el(ui, "sh.film.line", "sh.film.left", "div", "rp-small")
	w.el(ui, "sh.film.right", "sh.film", "div", "rp-right")
	w.el(ui, "sh.film.clock", "sh.film.right", "div", "rp-clock")
	w.el(ui, "sh.film.caption", "sh.film.right", "div", "rp-small")
	w.el(ui, "sh.story", "sh.big", "div", "rs-story")
	w.el(ui, "sh.chartbox", "sh.story", "div", "rs-chart")
	w.el(ui, "sh.chart", "sh.chartbox", "div", "bb-layer")
	w.el(ui, "sh.mark", "sh.chartbox", "div", "bb-layer rp-mark")
	ui.bind("sh.mark", "click")
	w.el(ui, "sh.act", "sh.big", "div", "rp-act")
	for _, key in BUTTONS do
		w.button(ui, key, "sh.act", "", "sh-btn", "none")
	end
	w.el(ui, "sh.hint", "sh.act", "div", "rp-hint")
	w.el(ui, "sh.hint1", "sh.hint", "div", "sh-line", "Click the chart to start anywhere.")
	w.el(ui, "sh.hint2", "sh.hint", "div", "sh-note")
end

local function draw_big(ui)
	turn = now.big.turn
	draw_words(ui)
	draw_film(ui)
	draw_chart(ui)
	draw_mark(ui)
end

-- ---------------------------------------------------------------- the list
local function row_class(row)
	return `rp-row rp-won{row.winner}{if row.on then " fg-on" else ""}`
end

local function make_row(ui, i)
	local row, key = now.rows[i], `sh.rows.{i}`
	w.button(ui, key, "sh.rows", nil, row_class(row), "replay", row.id)
	ui.attr(key, "aria-pressed", tostring(row.on))
	ui.attr(key, "aria-label", `{row.names[1]} vs {row.names[2]}, {row.result}, {row.age}`)
	w.el(ui, key .. ".who", key, "span", "rp-who")
	for side, team in { "you", "foe" } do
		local items = {}
		for n, kind in row.teams[side] do
			art.portrait(items, kind, team, (n - 1) * 28, 0, PX)
		end
		local face, name = `{key}.team{side}`, `{key}.name{side}`
		if side == 1 then
			w.el(ui, face, key .. ".who", "span", "rp-team")
			w.el(ui, name, key .. ".who", "span", "rp-name", row.names[1])
			w.el(ui, key .. ".vs", key .. ".who", "span", "sh-note", "vs")
		else
			w.el(ui, name, key .. ".who", "span", "rp-name rp-second", row.names[2])
			w.el(ui, face, key .. ".who", "span", "rp-team")
		end
		ui.canvas(face, items)
	end
	w.el(ui, key .. ".strip", key, "span", "rp-strip")
	local items = {}
	film.strip(items, row.curve, row.falls)
	ui.canvas(key .. ".strip", items)
	w.el(ui, key .. ".end", key, "span", "rp-end")
	w.el(ui, key .. ".result", key .. ".end", "span", "rp-result", row.result)
	w.el(ui, key .. ".ending", key .. ".end", "span", "sh-note rp-cut", row.ending)
	w.el(ui, key .. ".clock", key, "span", "rp-long", row.clock)
	w.el(ui, key .. ".age", key, "span", "sh-note rp-age", row.age)
	for corner = 1, 4 do
		w.el(ui, `{key}.corner{corner}`, key, "i", `hr-corner hr-corner{corner}`)
	end
end

local function chosen_row()
	for i, row in now.rows do
		if row.on then
			return i
		end
	end
	return 1
end

local function reveal(ui)
	if chosen_row() <= made then
		ui.scroll_into_view(`sh.rows.{chosen_row()}`, "nearest")
	end
end

local function make_rows(ui)
	for _ = 1, BATCH do
		if made < #now.rows then
			made += 1
			make_row(ui, made)
			if made > 1 and now.rows[made].on then
				reveal(ui)
			end
		end
	end
end

local function make_list(ui)
	made = 0
	w.el(ui, "sh.rows", "sh.list", "div", "rp-rows")
	make_rows(ui)
end

-- What the rows show apart from which one is chosen.
local function list_sig(view)
	local rows = {}
	for i, row in view.rows do
		rows[i] = table.clone(row)
		rows[i].on = nil
	end
	return w.sig(rows)
end

-- ---------------------------------------------------------------- the rest
local function draw_filters(ui)
	for _, filter in now.filters do
		local key = "sh.filters." .. filter.value
		ui.classes(key, if filter.on then "sh-btn rp-on" else "sh-btn")
		ui.attr(key, "aria-pressed", tostring(filter.on))
	end
end

local function draw_foreign(ui)
	local foreign = now.foreign
	ui.classes("sh.foreign", if foreign then "sh-bar" else "ld-gone")
	ui.text("sh.foreign.note", if foreign then foreign.note else "")
	ui.text("sh.foreign.clear", if foreign then foreign.label else "")
	w.actions["sh.foreign.clear"] = if foreign then { "clear", "" } else nil
end

local function make_all(ui, view)
	now = view
	w.el(ui, "sh.all", "sh.rp", "div", if narrow() then "rp rp-narrow" else "rp")
	w.el(ui, "sh.probe", "sh.all", "div", "bb-probe rp-probe")
	w.el(ui, "sh.probe2", "sh.probe", "div", "bb-probe2")
	ui.text("sh.count", if view.count then view.count else "")
	if view.loading then
		w.el(ui, "sh.wait", "sh.all", "div", "sh-note", "Loading…")
		return
	end
	if view.big then
		w.el(ui, "sh.big", "sh.all", "div", "rp-big")
		make_big(ui)
		draw_big(ui)
	end
	if #view.filters > 0 then
		w.el(ui, "sh.filters", "sh.all", "div", "sh-bar")
		for _, filter in view.filters do
			w.button(ui, "sh.filters." .. filter.value, "sh.filters", filter.label, "sh-btn", "filter", filter.value)
		end
		w.el(ui, "sh.filters.rule", "sh.filters", "span", "sh-note fg-keys", view.rule)
		draw_filters(ui)
	end
	if view.empty then
		w.el(ui, "sh.empty", "sh.all", "div", "sh-line", view.empty)
	end
	w.el(ui, "sh.list", "sh.all", "div", "rp-list")
	make_list(ui)
	w.el(ui, "sh.foreign", "sh.all", "div", "sh-bar")
	w.el(ui, "sh.foreign.note", "sh.foreign", "span", "sh-note")
	w.button(ui, "sh.foreign.clear", "sh.foreign", "", "sh-btn", "clear")
	draw_foreign(ui)

	ui.bind("sh.probe", "scroll")
	local ticking = w.clock(ui, "sh.all")
	ui.after(16, w.live(probe), ticking)
	ui.every(500, w.live(probe), ticking)
	ui.every(40, w.live(make_rows), ticking)
end

local screen = {}

function screen.render(ui, parent, view)
	w.head(ui, parent, "Replays")
	w.el(ui, "sh.count", "sh.head", "span", "sh-note")
	w.el(ui, "sh.keys", "sh.head", "div", "sh-note fg-keys", "↑ ↓ choose · ← → moment · Enter watch")
	w.el(ui, "sh.rp", parent, "div", "rp-outer")
	make_all(ui, view)
end

-- Returns whether the pane should put the focus back: a rebuilt button may have held it.
function screen.update(ui, view)
	local before = now
	if before.loading or view.loading or view.empty ~= before.empty or (view.big == nil) ~= (before.big == nil) then
		ui.remove("sh.all")
		for key in table.clone(w.actions) do
			if key ~= "sh.back" then
				w.actions[key] = nil
			end
		end
		make_all(ui, view)
		return true
	end
	now = view
	ui.text("sh.count", view.count)
	draw_filters(ui)
	draw_foreign(ui)
	local rebuilt = list_sig(before) ~= list_sig(view)
	if rebuilt then
		w.remove(ui, "sh.rows")
		make_list(ui)
	end
	for i = 1, made do
		local row = view.rows[i]
		if rebuilt or row.on ~= before.rows[i].on then
			ui.classes(`sh.rows.{i}`, row_class(row))
			ui.attr(`sh.rows.{i}`, "aria-pressed", tostring(row.on))
		end
	end
	local big, old = view.big, before.big
	if big then
		turn = big.turn
		if w.sig(big) ~= w.sig(old) then
			draw_words(ui)
			draw_mark(ui)
			if big.still then -- until it is here, the last picture stays
				draw_film(ui)
			end
		end
		if big.id ~= old.id then
			draw_chart(ui)
			reveal(ui)
		end
	end
	return rebuilt
end

-- The key moment before or after the chosen turn.
local function jump(ui, dir)
	local to = turn
	for _, moment in now.big.moments do
		if dir < 0 and moment < turn then
			to = moment
		elseif dir > 0 and moment > turn then
			to = moment
			break
		end
	end
	if to ~= turn then
		turn = to
		draw_mark(ui)
		ui.send("sh.root", "turn", tostring(to))
	end
end

-- The event was this screen's own when this returns true.
function screen.event(ui, ev)
	if ev.key == "sh.probe" then
		local width = w.width(ev, W, 320)
		if width then
			W = width
			ui.classes("sh.all", if narrow() then "rp rp-narrow" else "rp")
			if now.big then
				draw_big(ui)
			end
		end
		return true
	elseif ev.key == "sh.mark" then
		if ev.ev == "hit" and tonumber(ev.value) then
			turn = tonumber(ev.value)
			draw_mark(ui)
			ui.send("sh.root", "turn", ev.value)
		end
		return true
	elseif ev.ev == "shortcut" and ev.value ~= "escape" then
		if not now.big then
			return true
		elseif ev.value == "left" or ev.value == "right" then
			jump(ui, if ev.value == "left" then -1 else 1)
		elseif ev.value == "enter" then
			ui.send("sh.root", w.actions["sh.go"][1], w.actions["sh.go"][2])
		else
			local row = now.rows[chosen_row() + (if ev.value == "up" then -1 else 1)]
			if row then
				ui.send("sh.root", "replay", row.id)
			end
		end
		return true
	end
	return false
end

return screen
