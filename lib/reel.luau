--!strict
-- What the story of a saved match says about any of its turns.

local reel = {}

reel.COLUMNS = 48 -- of a match's curve in the list

local BEFORE = 10 -- a key moment is this many turns before what happens at it
local REST = 100 -- turns
local SOON = 20 -- what happens this many turns after a moment still belongs to it

-- Side 1's building health minus side 2's, after `turn`.
function reel.lead(story: any, turn: number): number
	local lead = 0
	for _, reading in story.health do
		if reading[1] > turn then
			break
		end
		lead = reading[2] - reading[3]
	end
	return lead
end

-- The turns worth stopping at, in order: the start, and shortly before each loss.
function reel.moments(story: any): { number }
	local moments = { 0 }
	for _, loss in story.lost do
		local turn = loss[1] - BEFORE
		if turn >= moments[#moments] + BEFORE then
			table.insert(moments, turn)
		end
	end
	return moments
end

-- Where to open a match of `turns` turns: before the last tower fell, or else before the last loss that leaves
-- something to watch.
function reel.best(story: any, turns: number): number
	local tower, other = 0, 0
	for _, loss in story.lost do
		if loss[3] == "tower" then
			tower = loss[1]
		elseif loss[1] <= turns - REST then
			other = loss[1]
		end
	end
	return math.max(0, (if tower > 0 then tower else other) - BEFORE)
end

-- What is lost right after `turn`: `{ turn, side, kind }` of the biggest loss, if any, and how many others there are.
function reel.next_loss(story: any, turn: number): ({ any }?, number)
	local main: { any }?, count = nil, 0
	local function weight(loss: { any }): number
		return if loss[3] == "base" then 2 elseif loss[3] == "tower" then 1 else 0
	end
	for _, loss in story.lost do
		if loss[1] > turn and loss[1] <= turn + SOON then
			count += 1
			if not main or weight(loss) > weight(main) then
				main = loss
			end
		end
	end
	return main, math.max(0, count - 1)
end

-- The leads at the middle of each of COLUMNS equal parts of a match of `turns` turns.
function reel.curve(story: any, turns: number): { number }
	local curve = {}
	for i = 1, reel.COLUMNS do
		table.insert(curve, reel.lead(story, (i - 0.5) / reel.COLUMNS * turns))
	end
	return curve
end

return reel
