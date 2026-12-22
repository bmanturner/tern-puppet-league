-- The training ground of the puppets page: one puppet uses its attack or its ability on a dummy, over and over, with the
-- arena's effects. Draws only. Distances are to scale, the same for every puppet, so reaches can be compared.
local art = require("art")
local effects = require("effects")
local scenery = require("scenery")

local drill = {}

drill.HEIGHT = 230

local TOP, LANE0, LANE1, FEET, RULER = 84, 120, 184, 164, 206
local PUPPET = 100 -- how wide a puppet is, in lane units
local TURN = 2.5 -- ticks of 40 ms in a turn
-- An ability: a moment of quiet, the ability, and time to look at what it did.
local START, LONG, BACK = 20, 110, 24
local FLY, BURST, PULL = 8, 14, 10 -- slower than in a match, to be seen
local SOLDIERS = { { 0, 0 }, { -75, 12 }, { 80, 9 } } -- around the target of a blast: lane units, then px down

-- `move` is one of the page's moves (lib/puppets.luau) and `reach` the longest range of all puppets.
function drill.new(width, kind, move, level, reach)
	local k = (width - 36) / (reach + 2 * PUPPET)
	local x = 18 + PUPPET / 2 * k
	return {
		w = width,
		kind = kind,
		move = move,
		level = level,
		k = k,
		px = math.clamp(math.floor(PUPPET * k / 22 * 2 + 0.5) / 2, 1.5, 4),
		x = x,
		to = x + (PUPPET + move.range) * k, -- where the target stands
	}
end

-- What stands still.
function drill.back(items, d)
	scenery.trees(items, d.w, TOP, 2)
	table.insert(items, { "rect", 0, TOP, d.w, drill.HEIGHT - TOP, fill = "--bb-you-land" })
	scenery.lane(items, d.w, LANE0, LANE1, 2)
	-- Ranges count from edge to edge, so the ruler does too.
	local x0, long = d.x + PUPPET / 2 * d.k, d.move.range * d.k
	local str = `reach {d.move.range}`
	local wide = #str * 6.4
	local inside = long > wide + 40
	local gap = if inside then wide + 12 else 0
	table.insert(items, { "rect", x0, RULER, (long - gap) / 2, 2, fill = "--bb-you" })
	table.insert(items, { "rect", x0 + (long + gap) / 2, RULER, (long - gap) / 2, 2, fill = "--bb-you" })
	table.insert(items, { "rect", x0 - 1, RULER - 5, 2, 12, fill = "--bb-you" })
	table.insert(items, { "rect", x0 + long - 1, RULER - 5, 2, 12, fill = "--bb-you" })
	local left = if inside then x0 + (long - wide) / 2 else x0 + long + 8
	table.insert(items, { "text", left, RULER + 5, str, size = 12, ink = "--bb-you", weight = 600 })
end

local function idle(tick, i)
	return (tick + i * 7) // 18 % 2
end

local function tall(kind, team, px)
	return select(2, art.size(kind .. "0", team, px))
end

-- The number of a hit, going up and out.
local function number(items, d, x, y, t, ink)
	if t >= 0 and t < 1 then
		local str = tostring(d.move.power[d.level])
		art.label(items, str, x - (#str * 4 - 1) * 1.5, y - 18 - 16 * t, ink, 3)
	end
end

-- The target: `hp` is the part of its health that is left, `hit` the ticks since it was hit.
local function target(items, d, x, pose, hp, hit, tick)
	local team = if d.move.heals then "you" else "foe"
	local kind, px = d.move.target, d.px
	art.puppet(items, kind, team, x, FEET, px, pose, true)
	local top = FEET - tall(kind, team, px)
	art.bar(items, x - 16, top - 10, 16, 2, hp, team, 2)
	if hit < 0 then
		return
	end
	if d.move.heals then
		for i = 0, 1 do
			local t = (hit - i * 5) / 12
			if t >= 0 and t < 1 then
				effects.heal(items, x + (i * 8 - 4) * px, FEET - 9 * px, t, px)
			end
		end
	elseif hit < 6 then
		effects.spark(items, x, FEET - 9 * px, hit / 6, "you", px)
	end
	if d.move.stun > 0 and hit < d.move.stun * TURN + d.move.pull then
		effects.stars(items, x, top + 2 * px, tick * 0.18, px)
	end
	number(items, d, x, top - 10, hit / 20, if d.move.heals then "--bb-heal" else "--t1")
end

local function draw_attack(items, d, tick)
	local move, px, kind = d.move, d.px, d.kind
	local every = move.every * TURN
	local n, t = tick // every, tick % every
	local shoots = kind == "ranger" or kind == "healer" or kind == "mage"
	local fly = if shoots then 4 else 1
	local health, power = move.health[d.level], move.power[d.level]
	-- Falls when its health is gone, and is a new one with the next hit.
	local hits = (if t >= fly then n + 1 else n) % math.ceil(health / power)
	target(items, d, d.to, idle(tick, 3), 1 - hits * power / health, if t >= fly then t - fly else -1, tick)
	art.puppet(items, kind, "you", d.x, FEET, px, if t < 9 then 2 else idle(tick, 0), false)
	if shoots and t < fly then
		local x, y = d.x + (d.to - d.x) * t / fly, FEET - 9 * px
		if kind == "ranger" then
			effects.arrow(items, x, y, true, px)
		else
			effects.bolt(items, x, y, if kind == "mage" then "--ansi3" else "--bb-you", px)
		end
	end
end

local function ease(t)
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local ABILITIES = {
	slam = function(items, d, t, tick)
		local px = d.px
		target(items, d, d.to, if t > 0 and t < d.move.stun * TURN then 0 else idle(tick, 3), d.after(t >= 1), t - 1, tick)
		art.puppet(items, d.kind, "you", d.x, FEET, px, if t >= 0 and t < 10 then 2 else idle(tick, 0), false)
		if t >= 1 and t < 14 then
			scenery.puff(items, d.to, FEET + 2 * px, (t - 1) / 13, px)
		end
	end,

	power_shot = function(items, d, t, tick)
		local px = d.px
		target(items, d, d.to, idle(tick, 3), d.after(t >= FLY), t - FLY, tick)
		art.puppet(items, d.kind, "you", d.x, FEET, px, if t >= 0 and t < 12 then 2 else idle(tick, 0), false)
		if t >= 0 and t < FLY then
			effects.arrow(items, d.x + (d.to - d.x) * t / FLY, FEET - 9 * px, true, px)
		end
	end,

	mend = function(items, d, t, tick)
		target(items, d, d.to, idle(tick, 3), d.after(t >= 2), t - 2, tick)
		art.puppet(items, d.kind, "you", d.x, FEET, d.px, if t >= 0 and t < 12 then 2 else idle(tick, 0), false)
	end,

	leap = function(items, d, t, tick)
		local beside = d.to - PUPPET * d.k
		local home = t - (LONG - START - BACK) -- walks back for the next round
		local x = d.x + (beside - d.x) * (if home > 0 then 1 - home / BACK else math.clamp(t / 5, 0, 1))
		target(items, d, d.to, idle(tick, 3), d.after(t >= 5), t - 5, tick)
		local pose = if home > 0 then tick // 5 % 2 elseif t >= 0 and t < 15 then 2 else idle(tick, 0)
		art.puppet(items, d.kind, "you", x, FEET, d.px, pose, home > 0)
	end,

	blast = function(items, d, t, tick)
		local px = d.px
		for i, at in SOLDIERS do
			local x, y = d.to + at[1] * d.k, FEET + at[2]
			art.draw(items, "ringfsmall", art.inks("foe"), x, y + px, px)
			art.put(items, "melee0", "foe", x, y, px, true)
		end
		art.puppet(items, d.kind, "you", d.x, FEET, px, if t >= 0 and t < 12 then 2 else idle(tick, 0), false)
		if t >= 0 and t < FLY then
			effects.fireball(items, d.x + 12 * px, FEET - 7 * px, d.to, FEET - 7 * px, t / FLY, px)
		elseif t >= FLY and t < FLY + BURST then
			effects.burst(items, 7, d.to, FEET, (t - FLY) / BURST, (d.move.radius + PUPPET / 4) * d.k * 1.25, "you", px)
		end
		for _, at in SOLDIERS do
			local x, y, hit = d.to + at[1] * d.k, FEET + at[2], t - FLY
			if hit >= 0 and hit < 6 then
				effects.spark(items, x, y - 6 * px, hit / 6, "you", px)
			end
			number(items, d, x, y - 13 * px, hit / 20, "--t1")
		end
	end,

	hook = function(items, d, t, tick)
		local px, beside = d.px, d.x + PUPPET * d.k
		local pull = (t - FLY) / PULL
		local home = t - (LONG - START - BACK)
		local x = d.to + (beside - d.to) * (if home > 0 then 1 - home / BACK else ease(pull))
		local held = t >= 0 and pull < 1
		art.puppet(items, d.kind, "you", d.x, FEET, px, if held then 3 else idle(tick, 0), false)
		target(items, d, x, if home > 0 then tick // 5 % 2 else 0, d.after(t >= FLY), t - FLY, tick)
		if held then
			local x0, y = d.x + 8 * px, FEET - 7 * px
			local out = math.min(1, t / FLY)
			effects.hook(items, x0, y, x0 + (x + 3 * px - x0) * out, y - px * out, 1, px)
		end
	end,
}

-- What moves, after `tick` ticks of 40 ms.
function drill.front(items, d, tick)
	local move = d.move
	if move.id == "attack" then
		draw_attack(items, d, tick)
		return
	end
	-- The part of the target's health that is left; a friend to mend starts out wounded.
	function d.after(done)
		local full = if move.heals then 0.4 else 1
		local health = move.health and move.health[d.level] or 1
		local change = if done then move.power[d.level] / health else 0
		return if move.heals then math.min(1, full + change) else math.max(0, full - change)
	end
	ABILITIES[move.id](items, d, tick % LONG - START, tick)
end

return drill
