-- The menu's picture: the ladder as a road from the player's camp to the last opponent's castle. Draws only.
--
-- A road is what `road.new` returns. Towers up to `won` are the player's, the one after it is the next opponent and the
-- others stand in the dark. With `from` below `won`, the towers in between are still the foe's when the clock starts;
-- they fall one after the other and rise again in the player's colour.
local art = require("art")
local scenery = require("scenery")

local road = {}

road.HEIGHT = 290
road.CAPTURE = 75 -- ticks of 40 ms that a capture takes

local TOP, LANE0, LANE1, FEET = 170, 222, 266, 240
local TOWER, BASE = 37, 53 -- sprite heights, in sprite pixels
-- One capture, in ticks of 40 ms: a moment of quiet, the fall, the rise; then the next one begins.
local FALL, RISE, DONE, EACH = 15, 45, road.CAPTURE, 60
local STEP_OUT = 25 -- how long the next team takes to walk out

local function text(items, str, x, y, size, ink, weight)
	table.insert(items, { "text", x - #str * size * 0.27, y, str, size = size, ink = ink, weight = weight or 400 })
end

-- `team` is the puppets of the player's bot, or nil; `rungs` is { { name =, puppets = } }.
function road.new(width, team, name, rungs, won, from)
	local wide = width >= 820
	local r = {
		w = width,
		wide = wide,
		team = team,
		name = name,
		rungs = rungs,
		won = won,
		from = from or won,
		camp = if wide then 290 else 210,
		px = if wide then 2 else 1.5,
		x = {}, -- the middle of each stop
		edge = {}, -- where the land meets after so many wins
	}
	local count = #rungs
	local lit = if won < count then (if wide then 170 else 130) else 0
	local step = (width - r.camp - lit - 24) / (if lit > 0 then count - 1 else count)
	r.step = step
	r.tower = if step >= 44 then 1.5 else 1
	r.lit = lit
	local x = r.camp
	for i = 1, count do
		r.edge[i - 1] = x
		local w = if i == won + 1 then lit else step
		r.x[i] = x + w / 2
		x += w
	end
	r.edge[count] = width + 200
	return r
end

-- How many towers are the player's after so many ticks, for the parts that change only then.
function road.taken(r, tick)
	return math.clamp(r.from + (tick - RISE + EACH) // EACH, r.from, r.won)
end

-- True once nothing but the idle movements is left.
function road.settled(r, tick)
	return r.from == r.won or tick > (r.won - r.from) * EACH + DONE + STEP_OUT
end

local function building(r, i)
	local last = i == #r.rungs
	return if last then "base" else "tower", (if last then BASE else TOWER) * r.tower
end

local function label(items, r, i, ink)
	local name = r.rungs[i].name
	if #name * 6 <= r.step + 8 then
		text(items, name, r.x[i], 283, 11, ink)
	end
end

local function check(items, x, y)
	for i, dy in { 0, 1, 2, 1, 0, -1 } do
		art.cell(items, x + (i - 3.5) * 2, y + dy * 2, 1, 2, "--bb-heal", 2)
	end
end

-- What stands still, once `taken` towers are the player's.
function road.back(items, r, taken)
	local w = r.w
	local stars = {}
	for i = 1, w // 16 do
		scenery.add(stars, scenery.hash(i) * w, 4 + scenery.hash(i + 99) * 100, 2, 2)
	end
	scenery.paths(items, stars, "--bb-star")
	local big = if r.wide then 5 else 3
	local left = math.floor(w / 2 - 77 * big / 2)
	for i, word in { "title_puppet", "title_league" } do
		local x, team = left + (i - 1) * 42 * big, if i == 1 then "you" else "foe"
		art.draw(items, word, art.inks(team), x, 20 + big // 2, big, false, art.inks(team).d)
		art.draw(items, word, art.inks(team), x, 20, big, false, art.inks(team).c)
	end
	scenery.trees(items, w, TOP, 2)
	scenery.land(items, r.edge[taken], w, TOP, road.HEIGHT, 4)
	scenery.lane(items, w, LANE0, LANE1, 2)
	art.put(items, "base0", "you", r.camp * 0.21, FEET - 4, r.px)
	for i in r.rungs do
		local kind = building(r, i)
		if i <= r.from then
			art.put(items, kind .. "0", "you", r.x[i], FEET, r.tower)
		elseif i > r.won + 1 then
			art.draw(items, kind .. "0f", art.inks("foe"), r.x[i], FEET, r.tower, true, "--bb-unlit")
		end
		if i ~= r.won + 1 then
			label(items, r, i, if i <= r.won then "--t2" else "--t3")
		end
	end
end

-- Everyone shifts from foot to foot in their own time.
local function idle(clock, i)
	return (clock + i * 7) // 18 % 2
end

local function camp(items, r, clock)
	local mid, px = r.camp * (if r.wide then 0.71 else 0.66), r.px
	if r.team then
		text(items, r.name, mid, TOP - 8, 13, "--bb-you", 600)
		for i, at in { { 0, -12 }, { -28, 2 }, { 28, 2 } } do -- the one behind the fire first
			local kind = r.team[if i == 1 then #r.team elseif i == 2 then 1 else 2]
			art.puppet(items, kind, "you", mid + at[1] * px, FEET + at[2] * px * 0.5, px, idle(clock, i), false)
		end
	else
		text(items, "Your team camps here", mid, FEET - 14, 12, "--t2")
	end
	art.draw(items, `fire{clock // 6 % 2}`, art.inks("you"), mid, FEET + 10 * px, px)
end

-- A building ("tower" or "base") that becomes the player's, `t` ticks after it began. Keep `seed` the same throughout.
function road.capture(items, kind, seed, x, y, t, px)
	local tall = (if kind == "base" then BASE else TOWER) * px
	local broken = if kind == "base" then "base0" else "tower2"
	if t < FALL then
		art.put(items, broken, "foe", x, y, px, true)
	elseif t < RISE then
		scenery.collapse(items, broken, "foe", seed, x, y, (t - FALL) / (RISE - FALL), tall, 18, 38 * px, px)
	else
		local part = math.min(1, (t - RISE) / (DONE - RISE))
		scenery.sunk(items, kind .. "0", "you", x, y, tall * (1 - part) ^ 2, tall, px)
		if part < 1 then
			scenery.dust(items, x, y, part, px)
		end
	end
end

local function opponent(items, r, clock, part)
	local i = r.won + 1
	local kind, tall = building(r, i)
	local rung, px = r.rungs[i], 1.5
	local half = r.lit / 2
	local x, tower = r.x[i], r.x[i] + half * 0.55
	if part <= 0 then
		art.draw(items, kind .. "0f", art.inks("foe"), tower, FEET, px, true, "--bb-unlit")
		return
	end
	local x0, x1, y0, y1 = x - half + 2, x + half - 2, 180, 286
	table.insert(items, { "rect", x0, y0, x1 - x0, y1 - y0, fill = "--bb-foe-soft", hit = "next" })
	for _, corner in { { x0, y0, 1, 1 }, { x1, y0, -1, 1 }, { x0, y1, 1, -1 }, { x1, y1, -1, -1 } } do
		local cx, cy, dx, dy = corner[1], corner[2], corner[3], corner[4]
		table.insert(items, { "rect", math.min(cx, cx + 14 * dx), math.min(cy, cy + 2 * dy), 14, 2, fill = "--bb-foe" })
		table.insert(items, { "rect", math.min(cx, cx + 2 * dx), math.min(cy, cy + 14 * dy), 2, 14, fill = "--bb-foe" })
	end
	art.put(items, kind .. "0", "foe", tower, FEET, if kind == "base" then 1.2 else px, true)
	table.insert(items, { "text", x0 + 8, y0 + 17, rung.name, size = 14, ink = "--bb-foe", weight = 700 })
	for n, at in { { -0.38, 6 }, { 0.12, 6 }, { -0.13, 20 } } do
		local to = x + at[1] * half * 1.6
		local kind_of = rung.puppets[n]
		if kind_of then
			local pose = if part < 1 then clock // 5 % 2 else idle(clock, n + 3)
			art.puppet(items, kind_of, "foe", tower + (to - tower) * part, FEET + at[2] * part, px, pose, true)
		end
	end
end

-- What moves: `clock` counts ticks for the idle movements, `tick` since the captures began.
function road.front(items, r, clock, tick)
	for i = 1, r.from do
		check(items, r.x[i], FEET - select(2, building(r, i)) - 12)
	end
	for i = r.from + 1, r.won do
		local t = tick - (i - r.from - 1) * EACH
		road.capture(items, (building(r, i)), i, r.x[i], FEET, t, r.tower)
		if t >= DONE then
			check(items, r.x[i], FEET - select(2, building(r, i)) - 12)
		end
	end
	if r.won < #r.rungs then
		local wait = if r.from == r.won then -STEP_OUT else (r.won - r.from) * EACH + DONE - EACH
		opponent(items, r, clock, math.clamp((tick - wait) / STEP_OUT, 0, 1))
	end
	camp(items, r, clock)
end

return road
