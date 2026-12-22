-- The battlefield's scenery and dust, for the arena and the menu. Everything is added to a canvas item list, in CSS px;
-- `px` is CSS px per sprite pixel.
local art = require("art")

local scenery = {}

local DUST = { h = "--bb-dust-lit", r = "--bb-dust", q = "--bb-dust-dim" }
local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }

-- A fixed number from 0 to 1 for every `i`, so that the scenery looks random but never changes.
local function hash(i)
	local v = math.sin(i * 127.1) * 43758.5453
	return v - math.floor(v)
end
scenery.hash = hash

local function snap(v)
	return math.floor(v * 2 + 0.5) / 2
end

-- Adds a rectangle to a list that `paths` draws.
local function add(list, x, y, w, h)
	table.insert(list, string.format("M%g %gh%gv%gh%gz", snap(x) * 100, snap(y) * 100, w * 100, h * 100, -w * 100))
end
scenery.add = add

-- One path item takes only so much data, so a long list of cells becomes several.
local function paths(items, list, ink)
	for i = 1, #list, 90 do
		table.insert(items, { "path", table.concat(list, "", i, math.min(#list, i + 89)), fill = ink })
	end
end
scenery.paths = paths

-- Each side's tint, meeting at `edge` in an ordered dither of cells `g` px wide.
function scenery.land(items, edge, long, top, bottom, g)
	local x0 = math.floor((edge - 12 * g) / g) * g
	table.insert(items, { "rect", 0, top, x0, bottom - top, fill = "--bb-you-land" })
	table.insert(items, { "rect", x0 + 24 * g, top, math.max(0, long - x0 - 24 * g), bottom - top, fill = "--bb-foe-land" })
	local you, foe = {}, {}
	for row = 0, math.ceil((bottom - top) / g) - 1 do
		local y = top + row * g
		for col = 0, 23 do
			local mine = 1 - (col + 0.5) / 24
			local at = (BAYER[row % 4 * 4 + col % 4 + 1] + 0.5) / 16
			add(if mine > at then you else foe, x0 + col * g, y, g, math.min(g, bottom - y))
		end
	end
	paths(items, you, "--bb-you-land")
	paths(items, foe, "--bb-foe-land")
end

-- The trodden band from y0 to y1, its edges stepped.
function scenery.lane(items, long, y0, y1, px)
	local list = {}
	local high = math.floor((y1 - y0) / px)
	local x, i = 0, 0
	while x < long do
		i += 1
		local w = (6 + math.floor(hash(i) * 12)) * px
		local a, b = math.floor(hash(i + 50) * 3), math.floor(hash(i + 90) * 3)
		add(list, x, y0 + a * px, w, (high - a - b) * px)
		x += w
	end
	paths(items, list, "--bb-lane")
end

-- A line of pines, two deep, that stand on `base`.
function scenery.trees(items, long, base, px)
	for layer = 1, 2 do
		local trees = {}
		local tx, k = -6, 0
		while tx < long do
			k += 1
			local r = hash(k * 5 + layer * 77)
			local tiers = (if layer == 1 then 3 else 2) + math.floor(r * 2)
			local foot = base + (layer - 1) * 2 * px
			for t = 0, tiers - 1 do -- each tier flares wider than the next one starts
				for r2 = 0, 3 do
					local w = 1 + math.floor(t * 1.5) * 2 + r2 * 2
					add(trees, tx - w * px / 2, foot - ((tiers - t) * 4 - r2) * px, w * px, px)
				end
			end
			tx += (tiers * 3 + 2 + math.floor(hash(k * 11 + layer) * (if layer == 1 then 5 else 22))) * px
		end
		paths(items, trees, if layer == 1 then "--bb-tree" else "--bb-tree2")
	end
end

-- Bits that fly out from x, y as `t` goes from 0 to 1; `seed` picks their directions.
function scenery.spray(items, seed, x, y, t, count, reach, lift, inks, px)
	for i = 1, count do
		local a = hash(i * 13 + seed) * math.pi * 2
		local far = (0.45 + 0.55 * hash(i * 29)) * reach
		local s = if t < 0.6 then 2 else 1
		art.cell(items, x + math.cos(a) * far * t, y + math.sin(a) * far * t * 0.6 - lift * t * (1 - t) * 4, s, s, inks[i % #inks + 1], px)
	end
end

-- A cloud of dust standing on x, y.
function scenery.puff(items, x, y, t, px, flip)
	art.draw(items, `puff{math.clamp(math.floor(t * 3), 0, 2)}`, DUST, x, y, px, flip)
end

-- The dust along the foot of a building that falls or rises.
function scenery.dust(items, x, y, t, px)
	for i, d in { { -15, 0 }, { 14, 1 }, { -6, 5 }, { 7, 7 }, { 0, -2 } } do
		local late = math.clamp(t * 1.25 - i * 0.05, 0, 0.99)
		scenery.puff(items, x + d[1] * px * (0.7 + 0.6 * t), y + (3 - d[2] * (0.6 + t)) * px, late, px, i % 2 == 0)
	end
end

-- A building `tall` px high whose lowest `down` px are under the ground at y.
function scenery.sunk(items, name, team, x, y, down, tall, px)
	local inner = {}
	art.put(inner, name, team, x, y + down, px, team == "foe")
	table.insert(items, { "clip", x - 30 * px, y - tall - 4, 60 * px, tall + 4, inner })
end

-- A building going down behind its own dust while blocks fly. Keep `seed` the same throughout, even when x moves.
function scenery.collapse(items, name, team, seed, x, y, t, tall, bits, reach, px)
	scenery.sunk(items, name, team, x, y, tall * t ^ 1.4, tall, px)
	scenery.spray(items, seed, x, y, t, bits, reach, 30 * px, { "--bb-stone", "--bb-stone2", art.inks(team).c }, px)
	scenery.dust(items, x, y, t, px)
end

return scenery
