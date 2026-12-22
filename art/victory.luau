-- The result's picture: the winners jump for joy in front of what is left of the other side. And the ladder below it, a
-- row of towers. Draws only.
local art = require("art")
local road = require("road")
local scenery = require("scenery")

local victory = {}

victory.HEIGHT = 196 -- as in result.css
victory.LADDER = { w = 272, h = 48 } -- as in result.css

local LAND, LANE0, LANE1, FEET = 84, 118, 172, 158
local CASTLE = 0.88 -- from the middle, as a part of half the width
local GRAVES = { { 0.47, 6 }, { 0.57, 16 }, { 0.67, 2 } }
local SPOTS = { { 0, 14 }, { -26, 4 }, { 26, 4 } } -- of the winners: sprite pixels from the middle, px down the lane
local DRAWN = { { 0.2, 4 }, { 0.37, 14 }, { 0.54, 2 } } -- of both teams after a draw
local WALK = 16 -- ticks of 40 ms until the winners stand in the middle
local PARTY = WALK + 150 -- and until they have calmed down

local function ease(t)
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- What stands still. `scene` is `{ word =, winner =, teams =, broken =, confetti = }`: "victory", "defeat" or "draw"; the
-- winning side or 0; each side's puppets; whether each side's base fell.
function victory.back(items, width, scene)
	local mid = width / 2
	scenery.trees(items, width, LAND, 1.5)
	if scene.winner == 0 then
		scenery.land(items, mid, width, LAND, victory.HEIGHT, 4)
	else
		local ink = if scene.winner == 1 then "--bb-you-land" else "--bb-foe-land"
		table.insert(items, { "rect", 0, LAND, width, victory.HEIGHT - LAND, fill = ink })
	end
	scenery.lane(items, width, LANE0, LANE1, 2)
	local px = if width >= 820 then 2 else 1.5
	for side, team in { "you", "foe" } do
		local dir = if side == 1 then -1 else 1
		local x = mid + dir * mid * CASTLE
		if scene.broken[side] then
			art.put(items, "rubble", team, x, FEET - 6, px * 1.3, side == 2)
		else
			art.put(items, "base0", team, x, FEET - 6, px, side == 2)
		end
		if scene.winner == 3 - side then
			for i in scene.teams[side] do
				art.put(items, "grave", team, mid + dir * mid * GRAVES[i][1], FEET + GRAVES[i][2], px * 1.2)
			end
		end
	end
end

local function word(items, width, scene, tick)
	local px = if width >= 820 then 6 else 4
	local team = if scene.winner == 2 then "foe" else "you"
	local inks = art.inks(team)
	local name = "title_" .. scene.word
	local x = math.floor(width / 2 - (#scene.word * 6 - 1) * px / 2)
	local y = 12 - 60 * (1 - ease(tick / 8))
	art.draw(items, name, inks, x, y + px // 2, px, false, if scene.winner == 0 then "--t3" else inks.d)
	art.draw(items, name, inks, x, y, px, false, if scene.winner == 0 then "--t1" else inks.c)
end

local function confetti(items, width, team, tick, px)
	local colours = { art.inks(team).c, "--ansi3", "--bb-heal", "--t2" }
	for i = 1, 44 do
		local t = (tick - WALK / 2 - scenery.hash(i + 7) * 80) / 60
		if t > 0 and t < 1 then
			local x = width * (0.25 + 0.5 * scenery.hash(i * 3)) + math.sin(t * 7 + i) * 8
			art.cell(items, x, -6 + (FEET + 20) * t, 1, 1, colours[i % 4 + 1], px + 1)
		end
	end
end

-- True while every tick must be drawn; later the puppets only shift from foot to foot.
function victory.busy(tick)
	return tick <= PARTY
end

-- What moves, `tick` ticks after the result appeared.
function victory.front(items, width, scene, tick)
	local mid, px = width / 2, if width >= 820 then 3 else 2
	word(items, width, scene, tick)
	if scene.winner == 0 then
		for side, team in { "you", "foe" } do
			local dir = if side == 1 then -1 else 1
			for _, i in { 3, 1, 2 } do -- the lowest on the screen last
				local x = mid + dir * mid * DRAWN[i][1]
				art.puppet(items, scene.teams[side][i], team, x, FEET + DRAWN[i][2], px, (tick + i * 7 + side * 5) // 18 % 2, side == 2)
			end
		end
		return
	end
	local team, dir = if scene.winner == 1 then "you" else "foe", if scene.winner == 1 then -1 else 1
	local out = ease(tick / WALK)
	for _, i in { 2, 3, 1 } do
		local home = mid + dir * mid * CASTLE
		local x = home + (mid - dir * SPOTS[i][1] * px - home) * out
		local up, pose = 0, (tick + i * 7) // 18 % 2
		if tick <= WALK then
			pose = tick // 4 % 2
		elseif tick < PARTY then
			up = math.max(0, math.sin((tick - WALK) * 0.42 + i * 2.1)) * 5 * px
			pose = if up > px then 1 else 0
		end
		art.puppet(items, scene.teams[scene.winner][i], team, x, FEET + SPOTS[i][2], px, pose, scene.winner == 2, up)
	end
	if scene.confetti then
		confetti(items, width, team, tick, if px == 3 then 3 else 2)
	end
end

-- The ladder's towers: `{ beaten =, total =, fresh = }`, where `fresh` is the one this match won, if it did.
function victory.ladder(items, ladder, tick)
	local step = victory.LADDER.w / ladder.total
	for i = 1, ladder.total do
		local x, y = (i - 0.5) * step, victory.LADDER.h - 5
		if i == ladder.fresh then
			road.capture(items, "tower", i, x, y, tick - WALK, 1)
		elseif i <= ladder.beaten then
			art.put(items, "tower0", "you", x, y, 1)
		else
			local ink = if i == ladder.beaten + 1 then "--bb-foe-ghost2" else "--bb-unlit"
			art.draw(items, "tower0f", art.inks("foe"), x, y, 1, true, ink)
		end
	end
end

-- True until the ladder's new tower stands.
function victory.capturing(ladder, tick)
	return ladder.fresh ~= nil and tick <= WALK + road.CAPTURE + 1
end

return victory
