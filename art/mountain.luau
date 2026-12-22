-- The Ladder screen's pictures: a mountain with one ledge for each opponent, and an opponent's team up close.
-- Draws only.
--
-- A climb is what `mountain.new` returns. Ledges up to `won` are the player's, whose team camps on the last of them; the
-- next opponent waits one ledge up and the others stand in the dark. With `fresh` the last ledge is still the foe's when
-- the clock starts: its tower falls and rises in the player's colour, then the team climbs the stairs to it.
local art = require("art")
local road = require("road")
local scenery = require("scenery")

local mountain = {}

mountain.HEIGHT = 610 -- as in ladder.css
mountain.STAGE, mountain.STAGEW = 150, 640

local SKY, GROUND = 104, 50 -- above the last ledge, and below the first
local TOWER = 1.5 -- px of the towers
local FLIP = 45 -- ticks of 40 ms until a captured ledge changes colour
local WALK = 50 -- how long the climb takes after the capture
local PEAK = { -78, 78, 112 } -- where a team stands beside the castle on the top

local ROCK = {
	won = { "--bb-you-rock", "--bb-you-lip" },
	next = { "--bb-foe-rock", "--bb-foe-lip" },
	locked = { "--bb-dark-rock", "--bb-dark-lip" },
}

local function text(items, str, x, y, size, ink, weight, right)
	local left = if right then x - #str * size * 0.55 else x
	table.insert(items, { "text", left, y, str, size = size, ink = ink, weight = weight or 400 })
end

-- A check mark, and beside it the bot that took the tower, if that is known.
local function taker(items, name, x, y, right)
	name = name or ""
	local left = if right then x - #name * 6.05 - 15 else x
	for i, dy in { 0, 1, 2, 1, 0, -1 } do
		art.cell(items, left + (i - 1) * 1.5, y - 7 + dy * 1.5, 1, 2, "--bb-heal", 1.5)
	end
	text(items, name, left + 13, y, 11, "--bb-heal", 600)
end

-- `team` is the puppets of the player's bot, or nil; `rungs` is { { name =, team =, by = } }.
function mountain.new(width, rungs, won, fresh, team)
	local count = #rungs
	local m = {
		w = width,
		rungs = rungs,
		won = won,
		fresh = fresh and won > 0,
		team = team,
		row = (mountain.HEIGHT - SKY - GROUND) // count,
		ground = mountain.HEIGHT - GROUND,
		ledges = {},
	}
	local wide = math.min(width - 36, 620)
	local step = math.min(17, (wide - 190) / 2 / count)
	for i = 0, count do
		local half = wide / 2 - math.max(0, i - 1) * step
		local ledge = {
			left = width / 2 - half,
			right = width / 2 + half,
			y = m.ground - i * m.row,
			side = if i % 2 == 1 then -1 else 1, -- where the tower stands
		}
		ledge.x = if i == count then width / 2 elseif ledge.side < 0 then ledge.left + 34 else ledge.right - 34
		m.ledges[i] = ledge
	end
	m.ledges[0].x = width - 58
	return m
end

function mountain.taken(m, tick)
	return if m.fresh and tick < FLIP then m.won - 1 else m.won
end

-- True once nothing but the idle movements is left.
function mountain.settled(m, tick)
	return not m.fresh or tick > road.CAPTURE + WALK
end

local function place(i, won)
	return if i <= won then "won" elseif i == won + 1 then "next" else "locked"
end

-- The stairs up to ledge `i`: where they start on the ledge below, and where they end.
local function stairs(m, i)
	local ledge = m.ledges[i]
	local reach = math.min(168, (ledge.right - ledge.left) * 0.4)
	local top = if ledge.side < 0 then ledge.right - reach else ledge.left + reach
	return top - ledge.side * m.row * 0.75, top
end

-- What stands still, once `taken` ledges are the player's.
function mountain.back(items, m, taken)
	local stars = {}
	for i = 1, m.w // 12 do
		scenery.add(stars, scenery.hash(i) * m.w, 4 + scenery.hash(i + 99) * 260, 2, 2)
	end
	scenery.paths(items, stars, "--bb-star")
	scenery.trees(items, m.w, m.ground, 2)
	table.insert(items, { "rect", 0, m.ground, m.w, GROUND, fill = "--bb-you-land" })
	scenery.lane(items, m.w, m.ground + 12, m.ground + 40, 2)
	for i = 1, #m.rungs do
		local ledge, inks = m.ledges[i], ROCK[place(i, taken)]
		local wide, cracks, steps = ledge.right - ledge.left, {}, {}
		-- The sides are ragged, in blocks of 8 px.
		for r = 0, m.row - 1, 8 do
			local a = scenery.hash(i * 31 + r) * 3 // 1 * 4
			local b = scenery.hash(i * 17 + r + 5) * 3 // 1 * 4
			local high = math.min(8, m.row - r)
			table.insert(items, { "rect", ledge.left - a, ledge.y + r, wide + a + b, high, fill = inks[1] })
		end
		table.insert(items, { "rect", ledge.left, ledge.y, wide, 4, fill = inks[2] })
		for n = 1, 14 do
			local x = ledge.left + 8 + scenery.hash(i * 53 + n) * (wide - 28)
			scenery.add(cracks, x, ledge.y + 14 + scenery.hash(i * 11 + n * 3) * (m.row - 24) // 4 * 4, 8 + n % 2 * 4, 4)
		end
		scenery.paths(items, cracks, "--bb-lane")
		local from, to = stairs(m, i)
		local count = m.row // 8
		for n = 0, count - 1 do
			scenery.add(steps, to + (from - to) * n / count - 11, ledge.y + n * 8, 22, 4)
		end
		scenery.paths(items, steps, inks[2])
	end
	for i, rung in m.rungs do
		local ledge, is, last = m.ledges[i], place(i, taken), i == #m.rungs
		local kind = if last then "base0" else "tower0"
		if i == m.won and m.fresh then -- drawn in front, on its way over
		elseif is == "locked" then
			art.draw(items, kind .. "f", art.inks("foe"), ledge.x, ledge.y + 2, TOWER, true, "--bb-unlit")
		else
			art.put(items, kind, if is == "won" then "you" else "foe", ledge.x, ledge.y + 2, TOWER, is ~= "won")
		end
		local ink = if is == "won" then "--t2" elseif is == "next" then "--bb-foe" else "--t3"
		if last then
			local left = ledge.x - #rung.name * 3.6
			text(items, rung.name, left, ledge.y - 86, 13, ink, 600)
			if is == "won" then
				taker(items, rung.by, left + #rung.name * 7.2 + 14, ledge.y - 86, false)
			end
		else
			local x = ledge.x - ledge.side * 30
			text(items, rung.name, x, ledge.y - (if is == "locked" then 16 else 30), 13, ink, 600, ledge.side > 0)
			if is == "won" then
				taker(items, rung.by, x, ledge.y - 15, ledge.side > 0)
			end
		end
	end
	art.put(items, "base0", "you", m.ledges[0].x, m.ground + 40, 1.4)
end

-- Everyone shifts from foot to foot in their own time.
local function idle(clock, i)
	return (clock + i * 7) // 18 % 2
end

-- Where puppet `n` of the player's team stands on ledge `i`.
local function camp(m, i, n)
	local ledge = m.ledges[i]
	local wide = ledge.right - ledge.left
	if i == #m.rungs then
		return m.w / 2 + PEAK[n] * math.min(1, wide / 270), ledge.y + 1
	end
	local gap = math.clamp(wide / 12, 24, 40)
	return m.w / 2 - ledge.side * 10 + (2 - n) * gap, if i == 0 then ledge.y + 30 else ledge.y + 1
end

local function lerp(a, b, t)
	return a + (b - a) * t
end

local function climbers(items, m, clock, t)
	for n = 1, 3 do
		local x, y = camp(m, m.won, n)
		local pose, flip = idle(clock, n), false
		if t < 1 then
			-- To the stairs, up, and to the new camp; one after the other.
			local own = math.clamp(t * 1.3 - (n - 1) * 0.15, 0, 1)
			local x0, y0 = camp(m, m.won - 1, n)
			local from, to = stairs(m, m.won)
			local ahead = x
			if own < 0.3 then
				ahead = from
				x, y = lerp(x0, from, own / 0.3), y0
			elseif own < 0.7 then
				local up = (own - 0.3) / 0.4
				ahead = to + (to - from)
				x, y = lerp(from, to, up), lerp(y0, m.ledges[m.won].y + 1, up)
			else
				x = lerp(to, x, (own - 0.7) / 0.3)
			end
			flip = own < 1 and ahead < x
			pose = if own > 0 and own < 1 then clock // 4 % 2 else pose
		end
		art.puppet(items, m.team[n], "you", x, y, TOWER, pose, flip)
	end
end

-- What moves: `clock` counts ticks for the idle movements, `tick` since the capture began. `chosen` is framed.
function mountain.front(items, m, clock, tick, chosen)
	for i in m.rungs do
		local ledge = m.ledges[i]
		local y, tall = ledge.y - m.row + 3, m.row - 1
		if i == #m.rungs then
			y, tall = ledge.y - SKY + 4, SKY - 2
		end
		local team = if i <= mountain.taken(m, tick) then "you" else "foe"
		local ink, on = art.inks(team).c, i == chosen
		local x0, x1 = ledge.left + 3, ledge.right - 3
		local fill = if on then (if team == "you" then "--bb-you-soft" else "--bb-foe-soft") else "--bb-clear"
		table.insert(items, { "rect", x0, y, x1 - x0, tall, fill = fill, hit = tostring(i) })
		if on then
			for _, corner in { { x0, y, 1, 1 }, { x1, y, -1, 1 }, { x0, y + tall, 1, -1 }, { x1, y + tall, -1, -1 } } do
				local cx, cy, dx, dy = corner[1], corner[2], corner[3], corner[4]
				table.insert(items, { "rect", math.min(cx, cx + 12 * dx), math.min(cy, cy + 2 * dy), 12, 2, fill = ink })
				table.insert(items, { "rect", math.min(cx, cx + 2 * dx), math.min(cy, cy + 12 * dy), 2, 12, fill = ink })
			end
		end
	end
	if m.fresh then
		local ledge, last = m.ledges[m.won], m.won == #m.rungs
		road.capture(items, if last then "base" else "tower", m.won, ledge.x, ledge.y + 2, tick, TOWER)
	end
	local rung, settled = m.rungs[m.won + 1], mountain.settled(m, tick)
	if rung and settled then
		local ledge = m.ledges[m.won + 1]
		local wide = ledge.right - ledge.left
		for n, kind in rung.team do
			local x = if m.won + 1 == #m.rungs
				then m.w / 2 + PEAK[n] * math.min(1, wide / 270)
				else ledge.x - ledge.side * (math.min(120, wide * 0.36) + (n - 1) * math.clamp(wide / 13, 22, 36))
			art.puppet(items, kind, "foe", x, ledge.y + 1, 1.25, idle(clock, n + 3), ledge.side > 0)
		end
	end
	if m.team then
		climbers(items, m, clock, if m.fresh then math.clamp((tick - road.CAPTURE) / WALK, 0, 1) else 1)
	end
end

-- An opponent's team before its tower; `place` is "won", "next" or "locked".
function mountain.stage_back(items, rung, last)
	local w, top = mountain.STAGEW, 62
	scenery.trees(items, w, top, 2)
	local yours = rung.place == "won"
	table.insert(items, { "rect", 0, top, w, mountain.STAGE - top, fill = if yours then "--bb-you-land" else "--bb-foe-land" })
	scenery.lane(items, w, 84, 132, 2)
	local kind = if last then "base0" else "tower0"
	art.put(items, kind, if yours then "you" else "foe", w / 2 + 130, 118, if last then 1.6 else 2, not yours)
end

function mountain.stage_front(items, rung, clock)
	for n, kind in rung.team do
		local x = mountain.STAGEW / 2 + ({ -140, -50, 40 })[n]
		art.puppet(items, kind, "foe", x, if n == 2 then 126 else 116, 2.5, idle(clock, n), true)
	end
end

return mountain
