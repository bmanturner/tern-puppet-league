-- Draws the pixel sprites of sprites.luau into a canvas item list, in the theme's inks.
-- Any screen may use it; the canvas needs an ancestor with class `bb-inks` (art.css).
-- A team is "you" or "foe". Positions are CSS px, `px` is CSS px per sprite pixel, and a sprite stands with its feet
-- at the position.
local sprites = require("sprites")

local art = {}

art.PUPPETS = { "tank", "ranger", "healer", "assassin", "mage", "catcher" }
art.PORTRAIT = 17 -- a portrait's width and height, in sprite pixels

-- Ink letter -> colour. Every token is spelled out so that a text search finds it.
local INK = {
	you = {
		o = "--bb-line",
		c = "--bb-you",
		d = "--bb-you-dark",
		a = "--bb-you-steel",
		b = "--bb-you-steel2",
		h = "--bb-bright",
		w = "--bb-wood",
		s = "--bb-skin",
		e = "--bb-line",
		v = "--bb-bright",
		g = "--bb-heal",
		r = "--bb-stone",
		q = "--bb-stone2",
		k = "--bb-hole",
		f = "--ansi3",
		t = "--t1",
		l = "--bb-blade",
		j = "--bb-horn",
	},
	foe = {
		o = "--bb-line",
		c = "--bb-foe",
		d = "--bb-foe-dark",
		a = "--bb-foe-steel",
		b = "--bb-foe-steel2",
		h = "--bb-bright",
		w = "--bb-wood",
		s = "--bb-skin",
		e = "--bb-line",
		v = "--bb-bright",
		g = "--bb-heal",
		r = "--bb-stone",
		q = "--bb-stone2",
		k = "--bb-hole",
		f = "--ansi3",
		t = "--t1",
		l = "--bb-blade",
		j = "--bb-horn",
	},
}
local SUFFIX = { you = "y", foe = "f" }
local CROP = { [0] = { -7, -20 }, { -7, -19 }, { -7, -22 }, { -4, -18 }, { -5, -20 }, { -4, -19 } } -- a portrait's left column and top row

-- The canvas draws an unknown ink in the text colour without a word, so a missing letter must fail here.
for name, parts in sprites do
	for _, part in parts do
		local letter = part[1]
		if not INK.you[letter] then
			error("art: sprite " .. name .. " uses ink '" .. letter .. "', which art.luau does not map")
		end
	end
end

-- Shared: do not change the table.
function art.inks(team)
	return INK[team]
end

-- [ink map, or the single ink] -> sprite name -> path items. Kept for good, so build an ink map once, not once per frame.
local cache = {}
local function parts_of(name, inks, only)
	local by_name = cache[only or inks]
	if not by_name then
		by_name = {}
		cache[only or inks] = by_name
	end
	local items = by_name[name]
	if not items then
		items = {}
		for _, part in sprites[name] do
			local ink = only or inks[part[1]]
			if ink then
				table.insert(items, { "path", part[2], fill = ink })
			end
		end
		by_name[name] = items
	end
	return items
end

local function snap(v)
	return math.floor(v * 2 + 0.5) / 2
end

-- A sprite by its full name ("icon_tower", "gravey"). Parts whose letter `inks` lacks are left out; `only` paints
-- every part in that one ink.
function art.draw(items, name, inks, x, y, px, flip, only)
	table.insert(items, { "transform", { if flip then -px else px, 0, 0, px, snap(x), snap(y) }, parts_of(name, inks, only) })
end

-- A team's sprite, such as "tank0": pose 0 stands, 1 walks, 2 attacks.
function art.put(items, name, team, x, y, px, flip)
	art.draw(items, name .. SUFFIX[team], INK[team], x, y, px, flip)
end

-- A puppet on its team's ring, as in the arena; the ring is 22 sprite pixels wide. It may jump `up` px high.
function art.puppet(items, kind, team, x, y, px, pose, flip, up)
	if team == "you" then
		art.draw(items, "fillpuppet", INK.you, x, y + px, px, false, "--bb-you-soft")
	end
	art.draw(items, if team == "you" then "ringypuppet" else "ringfpuppet", INK[team], x, y + px, px)
	art.put(items, kind .. pose, team, x, y - (up or 0), px, flip)
end

-- A puppet's bust in a square of art.PORTRAIT sprite pixels whose top left corner is at x, y. The foe's looks left.
function art.portrait(items, puppet, team, x, y, px)
	local crop, box, inner = CROP[table.find(art.PUPPETS, puppet) - 1], art.PORTRAIT * px, {}
	local foe = team == "foe"
	art.put(inner, puppet .. "0", team, if foe then x + box + crop[1] * px else x - crop[1] * px, y - crop[2] * px, px, foe)
	table.insert(items, { "clip", x, y, box, box, inner })
end

local boxes = {} -- full sprite name -> { left, top, width, height } in sprite pixels

-- Width and height of a team's sprite, then where its feet are inside that box, seen from the top left; not mirrored.
function art.size(name, team, px)
	local full = name .. SUFFIX[team]
	local box = boxes[full]
	if not box then
		local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
		for _, part in sprites[full] do
			for x, y, w, h in part[2]:gmatch("M(-?%d+) (-?%d+)h(%d+)v(%d+)") do
				local x0, y0 = tonumber(x), tonumber(y)
				left, top = math.min(left, x0), math.min(top, y0)
				right, bottom = math.max(right, x0 + tonumber(w)), math.max(bottom, y0 + tonumber(h))
			end
		end
		box = { left / 100, top / 100, (right - left) / 100, (bottom - top) / 100 }
		boxes[full] = box
	end
	return box[3] * px, box[4] * px, -box[1] * px, -box[2] * px
end

-- A rectangle of w by h sprite pixels.
function art.cell(items, x, y, w, h, ink, px)
	table.insert(items, { "rect", snap(x), snap(y), w * px, h * px, fill = ink })
end

-- Pixel lettering from its top left corner: digits, ":" and, unless `big`, the capitals of YOU and FOE.
function art.label(items, text, x, y, ink, px, big)
	for i = 1, #text do
		local ch = text:sub(i, i)
		art.draw(items, (if big then "big_" else "sm_") .. (if ch == ":" then "colon" else ch), INK.you, x, y, px, false, ink)
		x += (if ch == ":" then 4 elseif big then 6 else 4) * px
	end
end

-- A health bar, `part` (0 to 1) full: yours unbroken, the foe's notched. `mirror` fills it from the right.
function art.bar(items, x, y, w, h, part, team, px, mirror)
	x, y = snap(x), snap(y)
	table.insert(items, { "rect", x - px, y - px, (w + 2) * px, (h + 2) * px, fill = "--bb-line" })
	table.insert(items, { "rect", x, y, w * px, h * px, fill = "--bb-track" })
	local n = if part > 0 then math.max(1, math.floor(w * part + 0.5)) else 0
	local left = if mirror then x + (w - n) * px else x
	table.insert(items, { "rect", left, y, n * px, h * px, fill = INK[team].c })
	if team == "foe" then
		for i = 4, w - 1, 5 do
			table.insert(items, { "rect", x + i * px, y, px, h * px, fill = "--bb-line" })
		end
	end
end

return art
