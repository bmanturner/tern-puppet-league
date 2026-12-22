-- The pictures of the Replays screen: a saved match stopped at one turn, on a frame of film as wide as the pane, and for
-- each match in the list a strip of film with its curve. Draws only; sizes in CSS px.
local art = require("art")
local camera = require("camera")
local effects = require("effects")
local scenery = require("scenery")

local film = {}

film.HEIGHT = 196 -- as in replays.css
film.STRIP = { 300, 38 } -- a strip's width and height, as in replays.css

local EDGE = 14 -- the band with the holes, above and below the picture
local LAND, FEET, DEEP = 78, 104, 172 -- where the ground starts, and where feet stand at the lane's far and near edge
local NAMES = { [0] = "tank", "ranger", "healer", "assassin", "melee", "gunner", "tower", "base", "mage", "catcher" }
local TALL = { [0] = 19, 19, 22, 18, 12, 13, 37, 53, 19, 18 } -- sprite heights, in sprite pixels
local TOWER_X = { 900, 3100 }
local TEAM = { "you", "foe" }
local FULL = 900 -- a smaller lead than this never fills a strip's height

local function is_building(kind)
	return kind == 6 or kind == 7
end

local function holes(items, width, y, step, w, h, ink)
	for x = step / 3, width - w, step do
		table.insert(items, { "rect", math.floor(x), y, w, h, fill = ink })
	end
end

-- The lane is as wide as in the arena's close view; its middle gets more of the height.
local function depth(still, y)
	local o = 2 * y / 900 - 1
	return (FEET + DEEP) / 2 + math.sign(o) * math.abs(o) ^ 0.72 * (DEEP - FEET) / 2
end

-- The unit that is about to be lost, or else where the arena's camera would look.
local function middle(still, by, focus, half)
	for _, u in still.units do
		if focus and u[2] == focus.side and NAMES[u[3]] == focus.kind then
			return math.clamp(u[4], half, still.w - half)
		end
	end
	local turn = { tick = still.tick, units = still.units, hits = still.hits, by = by }
	local cam = camera.new(half, still.w)
	camera.turn(cam, turn, turn)
	return cam.goal
end

-- Moves those apart that would hide each other.
local function spread(list, px)
	for _ = 1, 3 do
		for i, a in list do
			for j = i + 1, #list do
				local b = list[j]
				local rx, ry = (a.room + b.room) * px, (a.room + b.room) * 0.8 * px
				local dx, dy = (b.x - a.x) / rx, (b.y - a.y) / ry
				local d = math.sqrt(dx * dx + dy * dy)
				if d < 1 then
					if d < 0.05 then
						dx, dy, d = 0.03, if i % 2 == 0 then 0.04 else -0.04, 0.05
					end
					local push = (1 - d) / d / 2
					a.x -= dx * push * rx
					b.x += dx * push * rx
					a.y = math.clamp(a.y - dy * push * ry, FEET, DEEP)
					b.y = math.clamp(b.y + dy * push * ry, FEET, DEEP)
				end
			end
		end
	end
end

local function draw_units(items, still, by, px, k)
	local aims, stunned = {}, {}
	for _, hit in still.hits do
		aims[hit[1]] = by[hit[2]]
	end
	for _, id in still.stunned or {} do
		stunned[id] = true
	end
	local list, wall = {}, depth(still, 450) - 4
	for side, x in TOWER_X do
		if not by[6 + side] then
			art.put(items, "rubble", TEAM[side], x * k, wall, px, side == 2)
		end
	end
	for _, u in still.units do
		if is_building(u[3]) then
			local part, x = u[6] / u[7], u[4] * k
			local pose = if u[3] == 7 or part > 0.6 then 0 elseif part > 0.25 then 1 else 2
			art.put(items, NAMES[u[3]] .. pose, TEAM[u[2]], x, wall, px, u[2] == 2)
			art.bar(items, x - 18, wall - (TALL[u[3]] + 4) * px, 24, 2, part, TEAM[u[2]], 1.5)
		else
			local small = u[3] == 4 or u[3] == 5
			table.insert(list, { x = u[4] * k, y = depth(still, u[5]), room = if small then 5 else 9, small = small, unit = u })
		end
	end
	spread(list, px)
	table.sort(list, function(a, b)
		return if a.y == b.y then a.unit[1] < b.unit[1] else a.y < b.y
	end)
	for _, at in list do
		local u = at.unit
		local team, aim = TEAM[u[2]], aims[u[1]]
		local flip = if aim then aim[4] < u[4] else u[2] == 2
		local pose = if aim then 2 else 0
		if at.small then
			art.draw(items, if team == "you" then "ringysmall" else "ringfsmall", art.inks(team), at.x, at.y + px, px)
			art.put(items, NAMES[u[3]] .. pose, team, at.x, at.y, px, flip)
		else
			art.puppet(items, NAMES[u[3]], team, at.x, at.y, px, pose, flip)
		end
	end
	for _, at in list do -- above everybody
		local u = at.unit
		if not at.small then
			local top = at.y - (TALL[u[3]] + 4) * px
			art.bar(items, at.x - 12, top, 16, 2, u[6] / u[7], TEAM[u[2]], 1.5)
			if stunned[u[1]] then
				effects.stars(items, at.x, top + 3 * px, 0.4, px)
			end
		end
	end
end

-- `still` is what the helper answers to /replays/still, or nil while it is not here yet.
function film.draw(items, width, still, focus)
	table.insert(items, { "rect", 0, 0, width, film.HEIGHT, fill = "--bg-4" })
	holes(items, width, 4, 24, 11, 6, "--l3")
	holes(items, width, film.HEIGHT - 10, 24, 11, 6, "--l3")
	if not still then
		return
	end
	local by = {}
	for _, u in still.units do
		by[u[1]] = u
	end
	local px = if width >= 800 then 2.5 else 2
	local k = px / 5 -- px of a lane unit, as in the arena's close view
	local long = still.w * k
	local left = math.floor(middle(still, by, focus, math.min(width / k, still.w) / 2) * k - width / 2 + 0.5)
	local mine, theirs = by[7], by[8]
	local edge = if (mine == nil) == (theirs == nil) then 2000 elseif mine then 3050 else 950
	local field, bottom = {}, film.HEIGHT - EDGE
	scenery.trees(field, long, LAND, px)
	scenery.land(field, edge * k, long, LAND, bottom, px * 2)
	scenery.lane(field, long, depth(still, 170), depth(still, 760), px)
	draw_units(field, still, by, px, k)
	table.insert(items, { "rect", 0, EDGE, width, bottom - EDGE, fill = "--bg-3" })
	table.insert(items, { "clip", 0, EDGE, width, bottom - EDGE, { { "transform", { 1, 0, 0, 1, -left, 0 }, field } } })
end

-- A match in the list: who was ahead over its length, and lines where buildings fell.
function film.strip(items, curve, falls)
	local width, height = film.STRIP[1], film.STRIP[2]
	table.insert(items, { "rect", 0, 0, width, height, fill = "--bg-4" })
	holes(items, width, 1, 10, 5, 2, "--l3")
	holes(items, width, height - 3, 10, 5, 2, "--l3")
	local most, pad, mid = FULL, 6, height / 2
	for _, lead in curve do
		most = math.max(most, math.abs(lead))
	end
	local col = (width - 2 * pad) / #curve
	local area, line = { {}, {} }, { {}, {} }
	for i, lead in curve do
		if lead ~= 0 then
			local side, x = if lead > 0 then 1 else 2, pad + (i - 1) * col
			local tall = math.max(2, math.floor(math.abs(lead) / most * 6.5 + 0.5) * 2)
			scenery.add(area[side], x, if side == 1 then mid - tall else mid, col, tall)
			scenery.add(line[side], x, if side == 1 then mid - tall else mid + tall - 2, col, 2)
		end
	end
	for side, inks in { { "--bb-you-ghost2", "--bb-you" }, { "--bb-foe-ghost2", "--bb-foe" } } do
		scenery.paths(items, area[side], inks[1])
		scenery.paths(items, line[side], inks[2])
	end
	table.insert(items, { "rect", pad, mid, width - 2 * pad, 1, fill = "--t3" })
	for _, fall in falls do
		local x = math.min(pad + fall.at * (width - 2 * pad), width - pad - 2)
		table.insert(items, { "rect", x, 5, 2, height - 10, fill = if fall.side == 1 then "--bb-you" else "--bb-foe" })
	end
end

return film
