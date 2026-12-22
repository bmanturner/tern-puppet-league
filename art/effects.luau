-- What attacks and abilities look like, for the arena and the puppets page. Everything is added to a canvas item list, in
-- CSS px; `px` is CSS px per sprite pixel, `t` goes from 0 to 1, and `team` is whose effect it is.
local art = require("art")
local scenery = require("scenery")

local effects = {}

local cell = art.cell

function effects.spark(items, x, y, t, team, px)
	local far = (3 + 5 * t) * px
	local s = if t < 0.5 then 2 else 1
	for i, d in { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } } do
		cell(items, x + d[1] * far, y + d[2] * far * 0.8, s, s, if i % 2 == 0 then art.inks(team).c else "--bb-bright", px)
	end
end

function effects.heal(items, x, y, t, px)
	local up = y - 10 * t * px
	cell(items, x - px, up - 3 * px, 2, 6, "--bb-heal", px)
	cell(items, x - 3 * px, up - px, 6, 2, "--bb-heal", px)
end

function effects.arrow(items, x, y, right, px)
	cell(items, x - 4 * px, y, 8, 1, "--bb-wood", px)
	cell(items, x + (if right then 3 else -5) * px, y - px / 2, 2, 2, "--bb-bright", px)
end

function effects.bolt(items, x, y, ink, px)
	cell(items, x - 2 * px, y - px, 4, 2, ink, px)
	cell(items, x - px, y - 2 * px, 2, 4, ink, px)
	cell(items, x - px, y - px, 2, 2, "--bb-bright", px)
end

-- A mage's fireball on its way from x0, y0 to x1, y1.
function effects.fireball(items, x0, y0, x1, y1, t, px)
	for i = 0, 2 do
		local back = math.max(0, t - i * 0.12)
		local s = 4 - i
		cell(items, x0 + (x1 - x0) * back - s / 2 * px, y0 + (y1 - y0) * back - s / 2 * px, s, s, if i == 0 then "--bb-bright" else "--ansi3", px)
	end
end

-- The fireball bursting `reach` px wide around the feet at x, y. Keep `seed` the same throughout, even when x moves.
function effects.burst(items, seed, x, y, t, reach, team, px)
	reach *= 1 - (1 - t) ^ 3
	local n = if t < 0.6 then 2 else 1
	for i = 0, 27 do
		local a = i / 28 * math.pi * 2
		local cos, sin = math.cos(a), math.sin(a) * 0.5
		-- Yours a full ring, theirs a broken one.
		if team == "you" or i % 4 < 2 then
			cell(items, x + cos * reach, y - 4 * px + sin * reach, n, n, art.inks(team).c, px)
		end
		cell(items, x + cos * reach * 0.8, y - 4 * px + sin * reach * 0.8, n, n, "--ansi3", px)
	end
	scenery.spray(items, seed, x, y - 5 * px, t, 14, reach, 8 * px, { "--ansi3", "--bb-bright" }, px)
end

-- A catcher's chain from its hand at x0, y0 to the claw at x1, y1; `dir` is 1 to the right, -1 to the left.
function effects.hook(items, x0, y0, x1, y1, dir, px)
	local eye = x1 - dir * 9 * px
	local links = math.floor((eye - x0) * dir / (3 * px))
	for i = 0, links - 1 do
		local t = i / links
		cell(items, x0 + (eye - x0) * t - (if dir < 0 then 2 * px else 0), y0 + (y1 - y0) * t + i % 2 * px, 2, 1, "--bb-blade", px)
	end
	art.draw(items, "claw", art.inks("you"), x1, y1, px, dir < 0)
end

-- Three stars circle the head at x, y of whoever is stunned; `angle` turns them.
function effects.stars(items, x, y, angle, px)
	for i = 0, 2 do
		local a = angle + i * math.pi * 2 / 3
		local x1, y1 = x + math.cos(a) * 9 * px, y + math.sin(a) * 2.5 * px
		cell(items, x1 - 1.5 * px, y1, 3, 1, "--ansi3", px)
		cell(items, x1 - 0.5 * px, y1 - px, 1, 3, "--ansi3", px)
	end
end

return effects
