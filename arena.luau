--!nonstrict
-- The arena: draws the match with the sprites of art.luau, one turn after the other as play.luau hands them out.
-- The shell (ui.luau) loads it with `require("arena")` and owns everything around it.
--
-- Lane units are the simulation's. "Ground" px are CSS px along the lane; the screen shows them from `view.left` on.
-- A unit row is { id, side, kind, x, y, hp, max_hp, level }. Side 1 is always on the left.
local art = require("art")
local camera = require("camera")
local fx = require("effects")
local play = require("play")
local scenery = require("scenery")
local widgets = require("widgets")

local H, CARDH = 393, 56 -- as in arena.css
local TICK = 16 -- ms

local PUPPETS = 3 -- on each side
local NAMES = { [0] = "tank", "ranger", "healer", "assassin", "melee", "gunner", "tower", "base", "mage", "catcher" }
local MAGE, CATCHER = 8, 9
local is_puppet, is_building = play.is_puppet, play.is_building
local TALL = { [0] = 19, 19, 22, 18, 12, 13, 37, 53, 19, 18 } -- sprite heights, in sprite pixels
local HALF = { [6] = 12, [7] = 20 } -- half a building's width, in sprite pixels
local TOWER_X = { 900, 3100 }

local TEAM = { "you", "foe" }
local INK = { art.inks("you"), art.inks("foe") }
-- A ghost is the sprite without its dark lines, in one see-through ink.
local function ghost(ink)
	return { a = ink, b = ink, c = ink, d = ink, h = ink, s = ink, w = ink, l = ink, j = ink, g = ink }
end
local GHOST = {
	{ ghost("--bb-you-ghost"), ghost("--bb-you-ghost2"), ghost("--bb-you-ghost3") },
	{ ghost("--bb-foe-ghost"), ghost("--bb-foe-ghost2"), ghost("--bb-foe-ghost3") },
}

local MODE_TEXT = { follow = "Whole lane", lane = "Follow action" } -- the button names the other view

local mode -- "follow" or "lane"
local pref -- the last remembered mode the model showed
local filling -- the look-ahead is being built up while the match plays on slowly
local p -- the playback (play.luau)
local W, view -- nil until the pane's width is measured
local cam -- the camera (camera.luau); nil in the whole-lane view
local scrolled -- how far the ground canvas is scrolled, in px
local now, before -- the turn on screen and the one it slides from
local clock, dirty -- ticks spent unpaused; something changed that a paused arena must still draw
local shown, off, facing, struck, graves, ruins, effects, alarm, shots
local hooks -- unit id -> the hook that caught it: who threw it, where it struck, and how many turns ago
local banners, banner
local land -- where the sides' land meets, in ground px; nil when the ground must be laid again
local bare -- the ground is laid anew but not drawn yet
local carded, names, tagged -- what the cards, names and tags show

local function mode_of(value)
	return if value == "lane" then "lane" else "follow"
end

local function reset(model)
	pref = model.prefs and model.prefs.camera
	mode, filling = mode_of(pref), false
	p = play.new(if mode == "follow" then play.AHEAD else 0)
	W, view, now, before = nil, nil, nil, nil
	cam, scrolled = nil, 0
	clock, dirty = 0, false
	shown, off, facing, struck, graves, ruins, effects, alarm, shots = {}, {}, {}, {}, {}, {}, {}, {}, {}
	hooks = {}
	banners, banner = {}, nil
	land, bare = nil, false
	carded, names, tagged = {}, {}, nil
end

-- ---------------------------------------------------------------- the view: every number that depends on size or camera
local function across(v, y)
	-- The middle of the lane, where the fighting is, gets more of the height than its edges.
	local o = 2 * y / v.h - 1
	return (v.feet + v.deep) / 2 + math.sign(o) * math.abs(o) ^ 0.72 * (v.deep - v.feet) / 2
end

-- The whole lane at once.
local function lane_view(width)
	local wide = width >= 800
	local px, pad = if wide then 2 else 1.5, if wide then 16 else 6
	local top, bottom = 52, H - CARDH - 12
	local v = {
		class = "bb-lane",
		h = p.last.h,
		px = px, -- CSS px per sprite pixel
		ui = px, -- CSS px per pixel of bars and badges
		k = (width - 2 * pad) / p.last.w, -- CSS px per lane unit
		left = -pad, -- the ground px at the left edge of the screen
		origin = -pad, -- the ground px at the left edge of the ground canvas
		ground = width, -- the ground canvas's width
		top = top,
		land = top + 26, -- where the ground meets the trees
		bottom = bottom,
		feet = top + 42, -- where feet stand at the lane's far edge
		deep = bottom - 14, -- and at its near one
		tufts = if wide then 46 else 34,
		pebbles = 2, -- one in so many is drawn
		apart = { 8.5, 7.5 }, -- half the room a puppet takes, in sprite pixels
		bars = { [6] = 20, [7] = 30 }, -- how wide a building's health bar is
		barh = 2,
		signs = { { text = "YOU", x = -5.5, up = 63 } }, -- by side, over or beside the base; in sprite pixels
		collapse = { long = 38, bits = 16, reach = 34 },
		score = { long = if wide then { 76, 76 } else { 38, 38 }, x = 13, y = 33, clock = 7 }, -- the tower and the base are equally strong
		plates = false, -- puppets carry badges that stack, not plain bars
		strip = nil, -- the top of the whole lane drawn small, for a camera that sees only a part of it
		draw_every = 2, -- ticks
	}
	v.wall = across(v, 450) + 10 * px -- where buildings touch the ground
	v.lane = { across(v, 215), across(v, 720) } -- the trodden band
	return v
end

-- A part of the lane, close up, where the camera looks. `left` is set at every drawing.
local function follow_view(width)
	local wide = width >= 800
	local px, k = if wide then 3 else 2, if wide then 0.6 else 0.4
	local top, strip = if wide then 34 else 50, H - CARDH - 33
	local bottom = strip - 4
	local land_top = top + (if wide then 64 else 44)
	local v = {
		class = "bb-follow",
		h = p.last.h,
		px = px,
		ui = if wide then 2 else 1.5,
		k = k,
		left = 0,
		origin = 0,
		ground = p.last.w * k,
		top = top,
		land = land_top,
		bottom = bottom,
		feet = land_top + (if wide then 34 else 30),
		deep = bottom - 5 * px,
		tufts = 130,
		pebbles = 1,
		apart = { 10, 8.5 },
		bars = { [6] = 24, [7] = 34 },
		barh = 3,
		signs = { { text = "YOU", x = -20, up = 34 }, { text = "FOE", x = 9, up = 34 } },
		collapse = { long = 60, bits = 18, reach = 38 },
		score = if wide
			then { long = if width >= 930 then { 41, 41 } else { 25, 25 }, x = 215, y = 12, clock = 6 } -- clear of the clock
			else { long = { 38, 38 }, x = 13, y = 33, clock = 7 },
		plates = true,
		strip = strip,
		draw_every = 1,
	}
	v.wall = across(v, 450) - 4
	v.lane = { across(v, 170), across(v, 760) }
	return v
end

local function view_of(width)
	return if mode == "follow" then follow_view(width) else lane_view(width)
end

-- ---------------------------------------------------------------- drawing
local function snap(v)
	return math.floor(v * 2 + 0.5) / 2
end

local function cell(items, x, y, w, h, ink, px)
	art.cell(items, x, y, w, h, ink, px or view.px)
end

-- Lane units to ground px, and to px down the screen.
local function sx(x)
	return x * view.k
end
local function sy(y)
	return across(view, y)
end

-- ---------------------------------------------------------------- the ground: drawn once, and again when a tower falls
local function draw_ground(ui, edge)
	local px, long, top, bottom = view.px, view.ground, view.land, view.bottom
	local l0, l1 = view.lane[1], view.lane[2]
	local hash, add = scenery.hash, scenery.add
	local items = {}
	scenery.land(items, edge, long, top, bottom, px * 2)
	scenery.lane(items, long, l0, l1, px)
	-- Tufts off the lane, pebbles on it.
	local detail = {}
	for k = 1, view.tufts do
		local tx, ty = hash(k * 3) * long, top + 8 + hash(k * 7 + 1) * (bottom - top - 16)
		if ty <= l0 - 8 or ty >= l1 + 8 then
			add(detail, tx, ty, px, 2 * px)
			add(detail, tx + 2 * px, ty - px, px, 3 * px)
			add(detail, tx + 4 * px, ty, px, 2 * px)
		elseif k % view.pebbles == 0 then
			add(detail, tx, ty, 2 * px, px)
			add(detail, tx + 4 * px, ty + 2 * px, px, px)
		end
	end
	scenery.paths(items, detail, "--bb-grass")
	scenery.trees(items, long, top, px)
	ui.canvas("arena.ground", items)
end

local function lay_ground()
	local mine, theirs = now.by[7], now.by[8]
	local edge = sx(if (mine == nil) == (theirs == nil) then 2000 elseif mine then 3050 else 950)
	if land ~= edge then
		land, bare = edge, true
	end
end

-- ---------------------------------------------------------------- effects, placed in ground px
-- With `on`, the effect stays that far `up` from the unit's feet.
local function effect(kind, x, y, side, long, data, on, up)
	local e = { kind = kind, x = x, y = y, side = side, long = long, age = 0, data = data, on = on, up = up }
	table.insert(effects, e)
	return e
end

local function spray(items, e, x, y, t, count, reach, lift, inks)
	scenery.spray(items, math.floor(e.x), x, y, t, count, reach, lift, inks, view.px)
end

-- A puppet's death takes two seconds, in front of everyone: a white flash, a ring and dust in its team's ink,
-- its ghost going up, and the stone dropping where it stood.
local function draw_death(items, e, x, y)
	local px, age, inks, flip = view.px, e.age, INK[e.side], e.side == 2
	local name = `{NAMES[e.data]}0{if flip then "f" else "y"}`
	if age < 40 then
		local t = age / 40
		local reach = (8 + 24 * (1 - (1 - t) ^ 2)) * px
		for i = 0, 19 do
			-- Yours a full ring, theirs a broken one, like the rings they stood on.
			if e.side == 1 or i % 4 < 2 then
				local a = i / 20 * math.pi * 2
				local n = if t < 0.5 then 2 else 1
				cell(items, x + math.cos(a) * reach, y - 8 * px + math.sin(a) * reach * 0.6, n, n, inks.c)
			end
		end
	end
	if age < 8 then
		art.draw(items, name, inks, x, y, px, flip, "--bb-bright")
	elseif age < 44 then
		local t = (age - 8) / 36
		spray(items, e, x, y - 8 * px, t, 10, 30 * px, 12 * px, { inks.c, inks.d, inks.a })
		scenery.puff(items, x, y, t, px)
	end
	if age >= 14 and age < 110 then
		local t = (age - 14) / 96
		art.draw(items, name, GHOST[e.side][if t < 0.5 then 1 elseif t < 0.8 then 2 else 3], x, y - (14 + 26 * t) * px, px, flip)
	end
end

-- The fireball flies while the age is below zero, then bursts as wide as the enemies it hit.
local function draw_blast(items, e, x, y)
	local px = view.px
	if e.age < 0 then
		local from = shown[e.data.from]
		if from then
			local t = 1 + e.age / e.data.fly
			local x0, y0 = from.x - view.left, from.y - 7 * px
			x0 += (if x < x0 then -12 else 12) * px -- out of the mage's hand
			fx.fireball(items, x0, y0, x, y - 7 * px, t, px)
		end
		return
	end
	fx.burst(items, math.floor(e.x), x, y, e.age / e.long, e.data.reach, TEAM[e.side], px)
end

local function draw_effect(items, e)
	if e.age < 0 and e.kind ~= "blast" then
		return
	end
	local on = e.on and shown[e.on]
	if on then
		e.x, e.y = on.x, on.y - e.up
	end
	local px, x, y = view.px, e.x - view.left, e.y
	local t = e.age / e.long
	local inks = INK[e.side]
	if e.kind == "death" then
		draw_death(items, e, x, y)
	elseif e.kind == "blast" then
		draw_blast(items, e, x, y)
	elseif e.kind == "spark" then
		fx.spark(items, x, y, t, TEAM[e.side], px)
	elseif e.kind == "heal" then
		fx.heal(items, x, y, t, px)
	elseif e.kind == "puff" then
		spray(items, e, x, y - 5 * px, t, 5, 12 * px, 6 * px, { inks.c, "--bb-dust-lit" })
	elseif e.kind == "level" then
		for i = 0, 1 do
			local up = y - (8 * t + 4 * i) * px
			cell(items, x - px, up, 2, 1, inks.c)
			cell(items, x - 3 * px, up + px, 2, 1, inks.c)
			cell(items, x + px, up + px, 2, 1, inks.c)
		end
	elseif e.kind == "collapse" then
		local name = if e.data == 6 then "tower2" else "base0"
		scenery.collapse(items, name, TEAM[e.side], math.floor(e.x), x, y, t, TALL[e.data] * px, view.collapse.bits, view.collapse.reach * px, px)
	end
end

-- ---------------------------------------------------------------- hooks
-- The match moves a caught unit in a single turn. Here the hook takes one turn to fly out and two to pull,
-- which ends while the unit is still stunned.
local HOOK_OUT, HOOK_LONG = 1, 3

local function throwing(id)
	for _, hook in hooks do
		if hook.by == id then
			return true
		end
	end
	return false
end

-- How far a caught unit has been pulled, 0 to 1.
local function pulled(hook)
	local t = math.clamp((hook.turns - HOOK_OUT) / (HOOK_LONG - HOOK_OUT), 0, 1)
	return t * t * (3 - 2 * t)
end

local function draw_hooks(items)
	local px = view.px
	for id, hook in hooks do
		local a, b = shown[hook.by], shown[id]
		if a then
			local bx, by
			if b then
				bx, by = b.x, b.y
			else -- the hook killed it, and comes back empty
				bx, by = sx(hook.x), sy(hook.y)
				local t = pulled(hook)
				bx, by = bx + (a.x - bx) * t, by + (a.y - by) * t
			end
			local dir = if bx < a.x then -1 else 1
			local x0, y0 = a.x - view.left + dir * 8 * px, a.y - 7 * px
			local out = math.min(1, hook.turns / HOOK_OUT)
			local x1 = x0 + (bx - view.left + dir * 3 * px - x0) * out
			local y1 = y0 + (by - 8 * px - y0) * out
			fx.hook(items, x0, y0, x1, y1, dir, px)
		end
	end
end

-- Three stars circle the head of whoever is stunned.
local function draw_stars(items)
	local px = view.px
	for id in now.stunned do
		local at, hook = shown[id], hooks[id]
		if at and not (hook and hook.turns < HOOK_OUT) then
			local y = at.y - (TALL[at.unit[3]] - 2) * px
			fx.stars(items, at.x - view.left, y, clock / 14, px)
		end
	end
end

-- ---------------------------------------------------------------- units
local function pose(u)
	local id, kind = u[1], u[3]
	if kind == 6 then
		local part = u[6] / u[7]
		return if part > 0.6 then 0 elseif part > 0.25 then 1 else 2
	elseif kind == 7 then
		return clock // 40 % 2
	elseif kind == CATCHER and throwing(id) then
		return 3
	elseif now.state == "running" then -- nobody goes on fighting or walking once it is over
		if (struck[id] or 0) > 0 then
			return 2
		elseif now.stunned[id] then
			return 0
		end
		local was = before and before.by[id]
		if was and math.abs(u[4] - was[4]) + math.abs(u[5] - was[5]) > 6 then
			return (clock + id * 5) // 12 % 2
		end
	end
	return if is_puppet(kind) then (clock + id * 17) // 45 % 2 else 0
end

-- Everyone passes in front of a building, never on top of it.
local function clear_wall(x, y)
	for id = 7, 10 do
		local b = now.by[id]
		if b then
			local half = HALF[b[3]] * view.px
			local t = math.clamp((half * 1.2 - math.abs(x - sx(b[4]))) / (half * 0.4), 0, 1)
			y += math.max(0, view.wall + 3 * view.px - y) * t
		end
	end
	return y
end

-- Where each unit is drawn: its place on the lane, nudged so that nobody hides anybody. Soldiers give way.
local function arrange(done)
	local px, list, last = view.px, {}, shown
	shown = {}
	for _, u in now.units do
		local id, kind = u[1], u[3]
		local was = before and before.by[id] or u
		local x, y = sx(was[4] + (u[4] - was[4]) * done), sy(was[5] + (u[5] - was[5]) * done)
		local hook = hooks[id]
		if hook then
			local t = pulled(hook)
			x, y = sx(hook.x) * (1 - t) + x * t, sy(hook.y) * (1 - t) + y * t
		end
		local at = { x = x, y = y, unit = u }
		if is_building(kind) then
			at.y = view.wall
		else
			at.y = clear_wall(x, y)
			at.x0, at.y0 = at.x, at.y
			if is_puppet(kind) then
				at.rx, at.ry, at.soft = view.apart[1], view.apart[2], 0.15
			else
				at.rx, at.ry, at.soft = 6, 5, 1
			end
			table.insert(list, at)
		end
		shown[id] = at
	end
	for _, dead in graves do
		table.insert(list, { x = dead.x, y = dead.y, rx = 7, ry = 6, soft = 0 })
	end
	for _ = 1, 3 do
		for i = 1, #list do
			local a = list[i]
			for j = i + 1, #list do
				local b = list[j]
				local rx, ry = (a.rx + b.rx) * px, (a.ry + b.ry) * px
				local dx, dy = (b.x - a.x) / rx, (b.y - a.y) / ry
				local d = dx * dx + dy * dy
				local give = a.soft + b.soft
				if d < 1 and give > 0 then
					d = math.sqrt(d)
					if d < 0.05 then
						dx, dy, d = 0.03, if i % 2 == 0 then 0.04 else -0.04, 0.05
					end
					local push = (1 - d) / d / give
					a.x -= dx * push * rx * a.soft
					a.y -= dy * push * ry * a.soft
					b.x += dx * push * rx * b.soft
					b.y += dy * push * ry * b.soft
				end
			end
		end
	end
	for _, at in list do
		if at.unit then
			local id = at.unit[1]
			local ox, oy = at.x - at.x0, clear_wall(at.x, math.clamp(at.y, view.feet - 4, view.deep + 4)) - at.y0
			local o = off[id]
			if o and last[id] then -- the nudge itself moves smoothly
				o[1] += (ox - o[1]) * 0.15 * view.draw_every
				o[2] += (oy - o[2]) * 0.15 * view.draw_every
			else
				o = { ox, oy }
				off[id] = o
			end
			at.x, at.y = at.x0 + o[1], at.y0 + o[2]
		end
	end
end

-- A puppet's plate: a badge of its role in its team's ink, and its health. Plates stack rather than overlap.
local PLATE, PLATEH = 26, 9
local function plates(items, puppets)
	local px, dot = view.px, view.ui
	table.sort(puppets, function(a, b)
		return a.y > b.y
	end)
	local placed = {}
	for _, at in puppets do
		local u = at.unit
		local x, y = at.x - view.left - PLATE * dot / 2, at.y - (TALL[u[3]] + 2) * px - PLATEH * dot
		for _, other in placed do
			if math.abs(other[1] - x) < (PLATE + 1) * dot and math.abs(other[2] - y) < (PLATEH + 1) * dot then
				y = other[2] - (PLATEH + 1) * dot
			end
		end
		local o = off[u[1]]
		local up = at.y - y
		o[3] = if o[3] then o[3] + (up - o[3]) * 0.2 * view.draw_every else up
		y = math.max(at.y - o[3], view.top + 2)
		table.insert(placed, { x, y })
		local side = u[2]
		cell(items, x - dot, y - dot, PLATEH + 2, PLATEH + 2, "--bb-line", dot)
		cell(items, x, y, PLATEH, PLATEH, if side == 1 then "--bb-you" else "--bb-foe-dark", dot)
		art.draw(items, "icon_" .. NAMES[u[3]], INK[side], x + dot, y + dot, dot, false, if side == 1 then "--tv-bg" else "--bb-bright")
		art.bar(items, x + (PLATEH + 2) * dot, y + 3 * dot, PLATE - PLATEH - 2, 3, u[6] / u[7], TEAM[side], dot)
	end
end

-- A building being hit out of view: its icon at that edge of the view, with an arrow.
local function draw_alarms(items)
	local dot = view.ui
	for id in alarm do
		local u = now.by[id]
		if not u then
			continue
		end
		local x = sx(u[4]) - view.left
		if x > 0 and x < W then
			continue
		end
		local w, y = 19 * dot, view.wall - 20 * view.px
		local x0 = if x < 0 then 4 else W - 4 - w
		local ink = INK[u[2]].c
		cell(items, x0 - dot, y - dot, 21, 15, ink, dot)
		cell(items, x0, y, 19, 13, "--bg-3", dot)
		art.draw(items, "icon_arrow", INK[1], if x < 0 then x0 + 2 * dot else x0 + w - 2 * dot, y + 3 * dot, dot, x > 0, ink)
		local inside = x0 + (if x < 0 then 9 else 3) * dot
		art.draw(items, if u[3] == 7 then "icon_base" else "icon_tower", INK[1], inside, y + 2 * dot, dot, false, ink)
		cell(items, inside, y + 9 * dot, 7, 2, "--bb-track", dot)
		cell(items, inside, y + 9 * dot, math.max(1, math.floor(7 * u[6] / u[7] + 0.5)), 2, ink, dot)
	end
end

-- The whole lane, small, with a window where the camera looks.
local STRIPH = 22
local function draw_strip(items)
	local top, dot, k = view.strip, view.ui, W / now.w
	local edge = snap(land / view.k * k)
	table.insert(items, { "rect", 0, top, edge, STRIPH, fill = "--bb-you-soft" })
	table.insert(items, { "rect", edge, top, W - edge, STRIPH, fill = "--bb-foe-soft" })
	local x0, x1 = snap((cam.x - cam.half) * k), snap((cam.x + cam.half) * k)
	table.insert(items, { "rect", x0, top, x1 - x0, STRIPH, fill = "--bb-lens" })
	local mid = top + STRIPH / 2
	local row = { mid - 4, mid + 4 } -- yours above, theirs below, so that a mark never hides a foe's
	for side in ruins do
		art.draw(items, "icon_rubble", INK[side], TOWER_X[side] * k - 2.5 * dot, mid - dot, dot, false, "--t3")
	end
	for _, u in now.units do
		local side, kind = u[2], u[3]
		local ink = INK[side].c
		if is_building(kind) then
			local half = if kind == 7 then 3.5 else 2.5
			art.draw(items, if kind == 7 then "icon_base" else "icon_tower", INK[side], u[4] * k - half * dot, mid - 2.5 * dot, dot, false, if alarm[u[1]] then "--t1" else ink)
		elseif not is_puppet(kind) then
			cell(items, u[4] * k - 1.5, row[side] - 1.5, 1, 1, ink, 3)
		end
	end
	for _, dead in graves do
		art.draw(items, "icon_dead", INK[dead.side], dead.x / view.k * k - 1.5 * dot, mid - 2.5 * dot, dot, false, INK[dead.side].c)
	end
	for _, u in now.units do
		if is_puppet(u[3]) then
			art.put(items, "mark", TEAM[u[2]], u[4] * k, row[u[2]], dot)
		end
	end
	table.insert(items, { "rect", x0, top, x1 - x0, 2, fill = "--t1" })
	table.insert(items, { "rect", x0, top + STRIPH - 2, x1 - x0, 2, fill = "--t1" })
	table.insert(items, { "rect", x0, top, 2, STRIPH, fill = "--t1" })
	table.insert(items, { "rect", x1 - 2, top, 2, STRIPH, fill = "--t1" })
end

local function draw_grave(items, dead)
	if dead.age <= 12 then
		return
	end
	local px, dot, ink = view.px, view.ui, INK[dead.side].c
	local x = dead.x - view.left
	local fall = math.max(0, 1 - (dead.age - 12) / 10)
	art.put(items, "grave", TEAM[dead.side], x, dead.y - 24 * px * fall * fall, px)
	cell(items, x - 5 * px, dead.y, 10, 1, ink)
	local back = now.fallen[dead.id]
	if back and dead.age > 60 and now.state == "running" then
		local text = tostring(math.ceil(back / 10))
		local w = #text * 4 - 1
		cell(items, x - (w / 2 + 1) * dot, dead.y - 10 * px - 8 * dot, w + 2, 7, "--bg-3", dot)
		art.label(items, text, x - w * dot / 2, dead.y - 10 * px - 7 * dot, ink, dot)
	end
end

local function by_depth(a, b)
	return a.y < b.y
end

local function draw(ui)
	if cam then
		view.left = math.floor(cam.x * view.k - W / 2 + 0.5) -- ui.scroll takes whole px
	end
	local px, dot, left = view.px, view.ui, view.left
	if scrolled ~= left - view.origin then
		scrolled = left - view.origin
		ui.scroll("arena.stage", scrolled, 0)
	end
	local done = play.progress(p)
	arrange(done)
	local items, soldiers, puppets = {}, {}, {}
	for side in ruins do
		art.put(items, "rubble", TEAM[side], sx(TOWER_X[side]) - left, view.wall, px, side == 2)
	end
	for _, u in now.units do
		local at = shown[u[1]]
		local x, side, kind = at.x - left, u[2], u[3]
		if x < -30 * px or x > W + 30 * px then
			continue
		end
		if is_building(kind) then
			art.put(items, `{NAMES[kind]}{pose(u)}`, TEAM[side], x, at.y, px, side == 2)
			local w = view.bars[kind]
			art.bar(items, x - w * dot / 2, math.max(view.top + 4, at.y - (TALL[kind] + 4) * px), w, view.barh, u[6] / u[7], TEAM[side], dot)
			local sign = kind == 7 and p.mine == 1 and view.signs[side]
			if sign then
				art.label(items, sign.text, x + sign.x * px, at.y - sign.up * px, INK[side].c, px)
			end
		else
			table.insert(if is_puppet(kind) then puppets else soldiers, at)
		end
	end
	for _, e in effects do -- a falling building's dust must not hide who stands in front of it
		if e.kind == "collapse" then
			draw_effect(items, e)
		end
	end
	for _, at in soldiers do
		local side = at.unit[2]
		art.draw(items, if side == 1 then "ringysmall" else "ringfsmall", INK[side], at.x - left, at.y + px, px)
	end
	for _, at in puppets do
		local side = at.unit[2]
		if side == 1 then
			art.draw(items, "fillpuppet", INK[1], at.x - left, at.y + px, px, false, "--bb-you-soft")
		end
		art.draw(items, if side == 1 then "ringypuppet" else "ringfpuppet", INK[side], at.x - left, at.y + px, px)
	end
	for _, list in { soldiers, puppets } do
		table.sort(list, by_depth)
		for _, at in list do
			local u = at.unit
			local side, kind = u[2], u[3]
			local flip = facing[u[1]]
			if flip == nil then
				flip = side == 2
			end
			art.put(items, `{NAMES[kind]}{pose(u)}`, TEAM[side], at.x - left, at.y, px, flip)
			if not is_puppet(kind) and u[6] < u[7] then
				art.bar(items, at.x - left - 4 * px, at.y - (TALL[kind] + 2) * px, 8, 1, u[6] / u[7], TEAM[side], px)
			end
		end
	end
	draw_stars(items)
	draw_hooks(items)
	-- What the last turn shot, on its way.
	if done < 1 then
		for _, shot in shots do
			local a, b = shown[shot.from], shown[shot.to]
			local x = a.x + (b.x - a.x) * done - left
			local y0, y1 = a.y - shot.rise * px, b.y - shot.lift * px
			local y = y0 + (y1 - y0) * done
			if shot.arrow then
				fx.arrow(items, x, y, shot.right, px)
			else
				fx.bolt(items, x, y, shot.ink, px)
			end
		end
	end
	for _, e in effects do
		if e.kind ~= "death" and e.kind ~= "collapse" then
			draw_effect(items, e)
		end
	end
	if view.plates then
		plates(items, puppets)
	else
		for _, at in puppets do
			local u = at.unit
			art.bar(items, at.x - left - 8 * dot, at.y - (TALL[u[3]] + 5) * px, 16, 2, u[6] / u[7], TEAM[u[2]], dot)
		end
	end
	-- The dead come last: whoever killed them stands in the same spot.
	for _, dead in graves do
		draw_grave(items, dead)
	end
	for _, e in effects do
		if e.kind == "death" then
			draw_effect(items, e)
		end
	end
	if view.strip then
		draw_alarms(items)
		draw_strip(items)
	end
	ui.canvas("arena.view", items)
end

-- ---------------------------------------------------------------- the score and the puppet cards
local function draw_score(ui)
	local items, layout = {}, view.score
	local px = 2
	for side = 1, 2 do
		local x = layout.x
		local function place(w) -- the next `w` px outwards-in, as a left edge
			x += w
			return if side == 1 then x - w else W - x
		end
		for i, id in { 8 + side, 6 + side } do -- the base, then the tower
			local u, long = now.by[id], layout.long[3 - i]
			art.draw(items, if i == 1 then "icon_base" else "icon_tower", INK[side], place((if i == 1 then 7 else 5) * px), layout.y, px, false, INK[side].c)
			place(6)
			art.bar(items, place(long * px), layout.y + 1, long, 4, if u then u[6] / u[7] else 0, TEAM[side], px, side == 2)
			place(10)
		end
	end
	local seconds = now.tick // 10
	local text = string.format("%d:%02d", seconds // 60, seconds % 60)
	art.label(items, text, (W - (6 * #text - 3) * 3) / 2, layout.clock, "--t1", 3, true)
	ui.canvas("arena.score", items)
	local verdict, side = "", 0
	if p.ended then
		verdict, side = play.result_text(now, p.mine)
	end
	ui.text("arena.verdict", verdict)
	ui.classes("arena.verdict", if side == 1 then "bb-verdict bb-you" elseif side == 2 then "bb-verdict bb-foe" else "bb-verdict")
end

local function draw_cards(ui)
	local wide = W >= 800
	local margin, middle, gap = if wide then 12 else 6, if wide then 14 else 6, if wide then 6 else 4 -- as in arena.css
	local cardw = (W - 2 * margin - middle - 6 * gap) / 6
	local px = if wide then 2 else 1.5
	local box = art.PORTRAIT * px
	local barw = math.min(if wide then 48 else 36, math.floor((cardw - box - 18) / px))
	for side = 1, 2 do
		for i, line in now.sides[side] do
			local id = PUPPETS * (side - 1) + i
			local u = now.by[id]
			local fate = ""
			if not u then -- nobody comes back once the match is over
				fate = if now.state == "running" then `Back in {math.ceil((now.fallen[id] or 0) / 10)} s` else "Down"
			end
			-- Only a card that changed is drawn again.
			local state = `{line.puppet} {if u then math.floor(u[6] / u[7] * barw + 0.5) else fate} {line.level} {line.kills} {line.last_hits}`
			if carded[id] == state then
				continue
			end
			carded[id] = state
			local key, items = `arena.card{id}`, {}
			local x = if side == 1 then 5 else cardw - 5 - box
			if u then
				art.portrait(items, line.puppet, TEAM[side], x, 3, px)
				local at = if side == 1 then box + 13 else cardw - box - 13 - barw * px
				art.bar(items, at, 27, barw, 3, u[6] / u[7], TEAM[side], px, side == 2)
			else
				art.draw(items, "gravey", INK[side], x + box / 2, 36, px)
			end
			local name = line.puppet:sub(1, 1):upper() .. line.puppet:sub(2)
			ui.text(key .. "t", if cardw >= 150 then `{name} · level {line.level}` else `{name} L{line.level}`)
			ui.text(key .. "b", fate)
			ui.text(key .. "c", `{line.kills} K · {line.last_hits} LH`)
			ui.classes(key, `bb-card bb-card-{side}{if u then "" else " bb-dead"}`)
			ui.canvas(key .. "a", items)
		end
	end
end

-- ---------------------------------------------------------------- banners
local BANNER, FADE = 150, 12 -- ticks

local function banner_class(on)
	return `{if on then "bb-on " else ""}bb-by{banner.side}{if banner.big then " bb-big" else ""}`
end

local function run_banner(ui)
	if banner then
		banner.left -= if banners[1] then 2 else 1 -- one that waits halves this one's time
		if banner.left <= 0 and banner.on then
			banner.on = false
			ui.classes("arena.bannert", banner_class(false))
		elseif banner.left <= -FADE then
			banner = nil
		end
	elseif banners[1] then
		banner = table.remove(banners, 1)
		banner.left, banner.on = BANNER, true
		ui.text("arena.bannert", banner.text)
		ui.classes("arena.bannert", banner_class(true))
	end
end

local function announce(event)
	local news = play.banner(event, now, p.mine)
	if not news then
		return
	elseif news.big then
		if banner and not banner.big then
			banner.left = math.min(banner.left, 0)
		end
		table.insert(banners, 1, news)
	else
		table.insert(banners, news)
	end
end

-- ---------------------------------------------------------------- turns
local function happen(event)
	if event.kind == "level" then
		effect("level", 0, 0, now.by[event.id][2], 34, nil, event.id, 27 * view.px)
	elseif event.unit then
		local u = event.unit
		local id, side = u[1], u[2]
		local x = sx(u[4])
		if event.kind == "fall" then
			effect("collapse", x, view.wall, side, view.collapse.long, u[3])
		else
			local at = shown[id]
			local y
			if at then
				x, y = at.x, at.y
			else
				y = clear_wall(x, sy(u[5]))
			end
			if event.kind == "death" then
				effect("death", x, y, side, 120, u[3])
				table.insert(graves, { x = x, y = y, side = side, id = id, age = 0 })
			else
				effect("puff", x, y, side, 24)
			end
		end
	end
	announce(event)
end

-- A mage's blast; `rows` are its hits, the target it was aimed at first.
local function blast(rows)
	local mage = now.by[rows[1][1]]
	local aim = now.by[rows[1][2]] or before and before.by[rows[1][2]]
	if not mage or not aim then
		return
	end
	local reach = 110
	for _, hit in rows do
		local u = now.by[hit[2]] or before and before.by[hit[2]]
		if u then
			reach = math.max(reach, math.sqrt((u[4] - aim[4]) ^ 2 + (u[5] - aim[5]) ^ 2) + 50)
		end
	end
	struck[mage[1]] = 2
	if math.abs(aim[4] - mage[4]) > 40 then
		facing[mage[1]] = aim[4] < mage[4]
	end
	local fly = math.max(1, p.turn_ms // TICK)
	local at = shown[aim[1]]
	local x, y = sx(aim[4]), sy(aim[5])
	if at then
		x, y = at.x, at.y
	end
	effect("blast", x, y, mage[2], 34, { from = mage[1], fly = fly, reach = reach * view.k }, aim[1], 0).age = -fly
	for _, hit in rows do
		if now.by[hit[2]] then
			effect("spark", x, y, mage[2], 14, nil, hit[2], 8 * view.px).age = -fly
		end
	end
end

local function hook(by, id)
	local a, was = now.by[by], before and before.by[id]
	if a and was then
		hooks[id] = { by = by, x = was[4], y = was[5], turns = 0 }
		if math.abs(was[4] - a[4]) > 40 then
			facing[by] = was[4] < a[4]
		end
	end
end

local function strike(hit)
	local a, b = now.by[hit[1]], now.by[hit[2]]
	if not a or not b then
		return
	end
	local kind, target, side = a[3], b[3], a[2]
	struck[a[1]] = 2
	if math.abs(b[4] - a[4]) > 40 then
		facing[a[1]] = b[4] < a[4]
	end
	if is_building(target) then
		alarm[b[1]] = 20
	end
	local lift = if is_building(target) then 14 elseif is_puppet(target) then 9 else 6
	if kind == 1 or kind == 2 or kind == 5 or kind == 6 or kind == MAGE then
		table.insert(shots, {
			from = a[1],
			to = b[1],
			rise = if kind == 6 then 34 elseif is_puppet(kind) then 9 else 6,
			lift = lift,
			arrow = kind == 1,
			right = b[4] > a[4],
			ink = if kind == MAGE then "--ansi3" else INK[side].c,
		})
	end
	local heal = side == b[2]
	local e = effect(if heal then "heal" else "spark", sx(b[4]), view.wall - lift * view.px, side, if heal then 30 else 14, nil, b[1], lift * view.px)
	if kind == CATCHER and hit[3] == 1 then -- when the hook has flown there
		e.age = -(p.turn_ms // TICK)
	end
end

-- Points the camera at what matters on the turn on screen; a new one starts right there.
local function aim()
	cam = cam or camera.new(W / view.k / 2, now.w)
	camera.turn(cam, now, play.ahead(p), 100 / p.turn_ms)
	if not cam.x then -- one side has nothing left, so there is no action to find: show where its base stood
		cam.x = if now.by[10] then cam.half else now.w - cam.half
	end
end

-- The graves that still stand after a cut from `old` to `now`: of puppets who have been dead all along.
local function standing_graves(old)
	local kept = {}
	if old and old.id == now.id then
		for _, dead in graves do
			local was, is = old.fallen[dead.id], now.fallen[dead.id]
			if was and is and was - is == now.tick - old.tick then
				table.insert(kept, dead)
			end
		end
	end
	return kept
end

local function set_turn(ui)
	local old = now
	now, before = p.now, p.before
	shots = {}
	if not before then
		graves = standing_graves(old)
		if not old or old.id ~= now.id or now.tick < old.tick then -- after a skip in the same match the camera glides
			cam = nil
		end
		shown, off, facing, struck, ruins, effects, alarm = {}, {}, {}, {}, {}, {}, {}
		hooks = {}
		banners, banner = {}, nil
		ui.classes("arena.bannert", "")
	end
	for i = #graves, 1, -1 do
		if not now.fallen[graves[i].id] then
			table.remove(graves, i)
		end
	end
	for _, event in p.events do
		happen(event)
	end
	if before then
		for _, u in before.units do
			local id = u[1]
			local v = now.by[id]
			if not v then
				off[id] = nil
			elseif not is_building(u[3]) and math.abs(v[4] - u[4]) > 6 and (struck[id] or 0) <= 1 and not now.stunned[id] then
				facing[id] = v[4] < u[4]
			end
		end
	end
	for side = 1, 2 do
		if not now.by[6 + side] then
			ruins[side] = true
		end
	end
	for id, left in struck do
		struck[id] = left - 1
	end
	for id, left in alarm do
		alarm[id] = if left > 1 then left - 1 else nil
	end
	local blasts = {}
	for _, hit in now.hits do
		local by = now.by[hit[1]]
		if hit[3] == 1 and by and by[3] == MAGE then
			blasts[hit[1]] = blasts[hit[1]] or {}
			table.insert(blasts[hit[1]], hit)
		else
			strike(hit)
			if hit[3] == 1 and by and by[3] == CATCHER then
				hook(hit[1], hit[2])
			end
		end
	end
	for _, rows in blasts do
		blast(rows)
	end
	if view.strip then
		aim()
	end
	lay_ground()
	draw_score(ui)
	draw_cards(ui)
	dirty = true
end

local function set_view(ui, new)
	local old = view
	view = new
	ui.classes("arena", `bb-arena bb-inks {if W >= 800 then "bb-wide" else "bb-narrow"} {view.class}`)
	shown, off, effects, carded, land = {}, {}, {}, {}, nil
	if not view.strip then
		cam = nil
	elseif cam then
		camera.resize(cam, W / view.k / 2)
	end
	if not old then
		if p.now then
			set_turn(ui)
		end
	elseif now then
		for _, dead in graves do
			dead.x *= view.k / old.k
			dead.y = view.feet + (dead.y - old.feet) / (old.deep - old.feet) * (view.deep - view.feet)
		end
		if view.strip then
			aim()
		end
		lay_ground()
		draw_score(ui)
		draw_cards(ui)
		dirty = true
	end
end

local arena = {
	-- How long after the match is finished in the model its end comes on screen.
	result_delay_ms = 0,
}

local function set_mode(ui, new)
	if new == mode then
		return
	end
	mode = new
	filling = mode == "follow"
	if not filling then
		play.set_delay(p, 0)
	end
	arena.result_delay_ms = p.delay * p.turn_ms
	ui.text("arena.mode", MODE_TEXT[mode])
	if view then
		set_view(ui, view_of(W))
	end
end

-- Switching to the camera mid-match needs turns to look ahead at. Half speed gathers them; waiting would freeze the
-- picture for as long as the look-ahead is.
local function fill()
	local delay = math.min(#p.queue - 2, play.AHEAD)
	if delay > p.delay then
		play.set_delay(p, delay)
	end
	filling = p.delay < play.AHEAD
	return if filling and p.last.state == "running" then TICK / 2 else TICK
end

local function step(ui)
	local came = play.advance(p, if filling then fill() else TICK)
	if not view then
		return
	elseif came then
		set_turn(ui)
	elseif not now then
		return
	end
	if not p.paused then
		clock += 1
		for _, dead in graves do
			dead.age += 1
		end
		for i = #effects, 1, -1 do
			effects[i].age += 1
			if effects[i].age >= effects[i].long then
				table.remove(effects, i)
			end
		end
		for id, thrown in hooks do
			thrown.turns += TICK / p.turn_ms
			if thrown.turns >= HOOK_LONG then
				hooks[id] = nil
			end
		end
		run_banner(ui)
		if cam then
			camera.step(cam, TICK / 1000)
		end
		if clock % view.draw_every == 0 then
			dirty = true
		end
	end
	-- The two costliest drawings never share a tick: Tern stops a pane whose callback takes 50 ms.
	if bare then
		bare = false
		draw_ground(ui, land - view.origin)
	elseif dirty then
		dirty = false
		draw(ui)
	end
end

-- The pane has no size API: a scroller nobody sees says how wide it is whenever it is sent to its end.
local function probe(ui)
	ui.scroll("arena.probe", 99999, 99999)
end

function arena.update(ui, model)
	local match = model.match
	play.push(p, match)
	-- Only news counts: after a click the model shows the old choice for a while yet.
	local chosen = model.prefs and model.prefs.camera
	if chosen and chosen ~= pref then
		pref = chosen
		set_mode(ui, mode_of(chosen))
	end
	arena.result_delay_ms = p.delay * p.turn_ms
	for side = 1, 2 do
		if names[side] ~= match.bots[side] then
			names[side] = match.bots[side]
			ui.text(`arena.who{side}`, names[side])
		end
	end
	local mine = p.mine == 1
	if tagged ~= mine then
		tagged = mine
		for side = 1, 2 do
			ui.classes(`arena.tag{side}`, if mine then "bb-tag" else "bb-tag bb-off")
		end
	end
end

-- `parent` may be removed and the arena mounted again, at any point of a match.
function arena.mount(ui, parent, model)
	reset(model)
	local function el(key, under, class, tag)
		ui.el(key, under, tag or "div")
		ui.classes(key, class)
	end
	el("arena", parent, "bb-arena bb-inks")
	el("arena.probe", "arena", "bb-probe")
	el("arena.probe2", "arena.probe", "bb-probe2")
	el("arena.stage", "arena", "bb-stage")
	el("arena.ground", "arena.stage", "bb-ground")
	el("arena.view", "arena", "bb-layer")
	el("arena.score", "arena", "bb-layer")
	for side = 1, 2 do
		local name = `arena.name{side}`
		el(name, "arena", `bb-name bb-name-{side}`)
		el(`arena.tag{side}`, name, "bb-tag bb-off", "span")
		ui.text(`arena.tag{side}`, if side == 1 then "YOU" else "FOE")
		el(`arena.who{side}`, name, "bb-who", "span")
	end
	el("arena.verdict", "arena", "bb-verdict")
	el("arena.banner", "arena", "bb-banner")
	el("arena.bannert", "arena.banner", "", "span")
	el("arena.mode", "arena", "bb-mode", "button") -- after the layers that would cover it
	ui.text("arena.mode", MODE_TEXT[mode])
	ui.bind("arena.mode", "click")
	el("arena.cards", "arena", "bb-cards")
	for id = 1, 2 * PUPPETS do
		if id == PUPPETS + 1 then
			el("arena.gap", "arena.cards", "bb-gap")
		end
		local card = `arena.card{id}`
		el(card, "arena.cards", "bb-card")
		el(card .. "a", card, "bb-pic")
		el(card .. "t", card, "bb-line1")
		el(card .. "b", card, "bb-line1 bb-line2")
		el(card .. "c", card, "bb-line1 bb-line3")
	end
	arena.update(ui, model)
	ui.bind("arena.probe", "scroll")
	local ticking = widgets.clock(ui, "arena")
	ui.after(16, widgets.live(probe), ticking)
	ui.every(500, widgets.live(probe), ticking)
	ui.every(TICK, widgets.live(step), ticking)
end

-- True when the event was the arena's own.
function arena.event(ui, ev)
	local key = ev.key
	if not key or key:sub(1, 5) ~= "arena" then
		return false
	end
	if key == "arena.probe" and ev.ev == "scroll" and ev.clientWidth > 0 and ev.clientWidth ~= W then
		W = ev.clientWidth
		set_view(ui, view_of(W))
	elseif key == "arena.mode" and ev.ev == "click" then
		set_mode(ui, if mode == "follow" then "lane" else "follow")
		ui.send("arena.mode", "pref", "camera=" .. mode)
	end
	return true
end

return arena
