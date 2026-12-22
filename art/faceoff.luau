-- The Fight screen's picture: two teams in front of their castles, facing each other. Draws only.
local art = require("art")
local scenery = require("scenery")

local faceoff = {}

faceoff.HEIGHT = 236 -- as in fight.css
faceoff.MEET = 14 -- ticks of 40 ms until charging teams meet

local LAND, LANE0, LANE1, FEET = 84, 132, 204, 176
-- Distances from the middle as parts of half the width, the puppet in front first, and px down the lane.
local SPOTS = { { 0.225, 6 }, { 0.43, 18 }, { 0.615, 2 } }
local CASTLE, CHARGE = 0.88, 0.16
local WALK = 14 -- ticks from the castle to a spot
local LETTERS = {
	{ "#...#", "#...#", "#...#", ".#.#.", ".#.#.", ".#.#.", "..#.." },
	{ ".####", "#....", "#....", ".###.", "....#", "....#", "####." },
}

local function versus(items, mid, px)
	for pass, ink in { "--t3", "--t1" } do
		for n, rows in LETTERS do
			for r, row in rows do
				for c = 1, 5 do
					if row:sub(c, c) == "#" then
						local x, y = mid + (n * 6 - 12 + c - 0.5) * px, 118 + r * px + (if pass == 1 then px * 0.8 else 0)
						art.cell(items, x, y, 1, 1, ink, px)
					end
				end
			end
		end
	end
end

-- What stands still.
function faceoff.back(items, width)
	local mid, wide = width / 2, width >= 820
	scenery.trees(items, width, LAND, 2)
	scenery.land(items, mid, width, LAND, faceoff.HEIGHT, 4)
	scenery.lane(items, width, LANE0, LANE1, 2)
	local px = if wide then 2 else 1.5
	art.put(items, "base0", "you", mid * (1 - CASTLE), FEET - 6, px)
	art.put(items, "base0", "foe", mid * (1 + CASTLE), FEET - 6, px, true)
	versus(items, mid, if wide then 5 else 3)
end

local function ease(t)
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- True while somebody walks or charges, so that every tick must be drawn.
function faceoff.busy(since, charge)
	return since[1] <= WALK or since[2] <= WALK or charge ~= nil
end

-- What moves. `teams` are the puppets of both sides (false for a bot that does not load), `since` the ticks since each
-- came out of its castle, and `charge` those since Fight was pressed, if it was. Teams that charged for nothing
-- walk back.
function faceoff.front(items, width, teams, since, charge, clock)
	local mid, px = width / 2, if width >= 820 then 3 else 2
	for side, team in { "you", "foe" } do
		local dir = if side == 1 then -1 else 1
		local out = ease(since[side] / WALK)
		local rush = 0
		if charge then
			rush = if charge < 40 then ease(charge / faceoff.MEET) else 1 - ease((charge - 40) / WALK)
		end
		for _, i in { 3, 1, 2 } do -- the lowest on the screen last
			local spot = SPOTS[i]
			local x = mid + dir * mid * (CASTLE + (spot[1] - CASTLE) * out - CHARGE * rush)
			local y = FEET + spot[2]
			local kind = teams[side] and teams[side][i]
			if not kind then
				if out > 0.5 then
					art.put(items, "grave", team, x, y, px)
				end
				continue
			end
			local pose = (clock + i * 7 + side * 5) // 18 % 2
			if charge and charge > 6 and charge < 40 then
				pose = 2
			elseif out < 1 or charge then
				pose = clock // 4 % 2
			end
			art.puppet(items, kind, team, x, y, px, pose, side == 2)
		end
	end
end

return faceoff
