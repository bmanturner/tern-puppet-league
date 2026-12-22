-- How a match went: the difference between the two sides' building health over time, and below it a row for each side with
-- the puppets and buildings it lost. Draws only.
local art = require("art")
local scenery = require("scenery")

local chart = {}

chart.HEIGHT = 136 -- as in result.css

local MID, TALL = 42, 36 -- the line of no difference, and the most the curve rises above or falls below it
local ROW, PITCH = 86, 17 -- the top of the first row, and from one to the next
local COL = 4 -- px of a column
local FALL = { you = "--bb-you-ghost2", foe = "--bb-foe-ghost2" } -- the line where a building fell
local FULL = 400 -- a smaller difference than this never fills the height

-- The difference at `turn`, between the two readings around it. `at` is where to begin to look.
local function reading(points, turn, at)
	while at < #points and points[at + 1][1] < turn do
		at += 1
	end
	local a, b = points[at], points[math.min(at + 1, #points)]
	if b[1] == a[1] or turn <= a[1] then
		return a[2], at
	end
	return a[2] + (b[2] - a[2]) * math.min(1, (turn - a[1]) / (b[1] - a[1])), at
end

local function curve(items, width, story)
	local most = FULL
	for _, point in story.points do
		most = math.max(most, math.abs(point[2]))
	end
	local area, edge, at = { {}, {} }, { {}, {} }, 1
	for i = 0, width // COL - 1 do
		local value
		value, at = reading(story.points, (i + 0.5) * COL / width * story.turns, at)
		local tall = math.floor(math.abs(value) / most * TALL / 2 + 0.5) * 2
		if value ~= 0 then
			tall = math.max(tall, 2)
			local side = if value > 0 then 1 else 2
			scenery.add(area[side], i * COL, if side == 1 then MID - tall else MID, COL, tall)
			scenery.add(edge[side], i * COL, if side == 1 then MID - tall else MID + tall - 2, COL, 2)
		end
	end
	for side, inks in { { "--bb-you-ghost2", "--bb-you" }, { "--bb-foe-ghost2", "--bb-foe" } } do
		scenery.paths(items, area[side], inks[1])
		scenery.paths(items, edge[side], inks[2])
	end
	table.insert(items, { "rect", 0, MID, width, 1, fill = "--t3" })
end

-- One side's losses, side by side where they would cover each other.
local function losses(items, width, story, side, team)
	local ink, y, marks, free = art.inks(team).c, ROW + (side - 1) * PITCH, {}, 0
	for _, loss in story.lost do
		if loss[2] == side then
			local building = loss[3] == "tower" or loss[3] == "base"
			local w = if loss[3] == "base" then 18 elseif building then 14 else 6
			local x = loss[1] / story.turns * width
			if building then
				table.insert(items, { "rect", math.min(x, width - 1), 0, 1, ROW - 4, fill = FALL[team] })
			end
			local left = math.max(free, x - w / 2)
			free = left + w + 2
			table.insert(marks, { left = left, w = w, kind = loss[3], building = building })
		end
	end
	local limit = width
	for i = #marks, 1, -1 do -- back from the right edge
		local mark = marks[i]
		mark.left = math.min(mark.left, limit - mark.w)
		limit = mark.left - 2
	end
	for _, mark in marks do
		if mark.building then
			table.insert(items, { "rect", mark.left, y, mark.w, 14, fill = ink })
			art.draw(items, "icon_" .. mark.kind, art.inks(team), mark.left + 2, y + 2, 2, false, "--bg-3")
		else
			art.draw(items, "icon_dead", art.inks(team), mark.left, y + 2, 2, false, ink)
		end
	end
end

-- `story` is `{ turns =, points = { { turn, difference } }, lost = { { turn, side, kind } } }`.
function chart.draw(items, width, story)
	curve(items, width, story)
	losses(items, width, story, 1, "you")
	losses(items, width, story, 2, "foe")
	local every = if width >= 480 then 300 else 600
	for turn = 0, story.turns, every do
		local x = turn / story.turns * width
		if x < width - 26 then
			table.insert(items, { "text", if turn == 0 then 0 else x - 11, chart.HEIGHT - 3, string.format("%d:%02d", turn // 600, turn // 10 % 60), size = 11, ink = "--t3", weight = 400 })
		end
	end
end

return chart
