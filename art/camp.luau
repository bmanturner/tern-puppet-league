-- A bot's camp on My teams: its three puppets around a fire. Draws only.
local art = require("art")
local scenery = require("scenery")

local camp = {}

camp.WIDTH, camp.HEIGHT = 214, 122 -- as in mybots.css

local LAND, FEET, PX = 40, 92, 2
local MID = camp.WIDTH / 2
local SPOTS = { { 0, -12 }, { -60, 2 }, { 60, 2 } } -- the one behind the fire first

-- What stands still. Nobody lives in a `dark` camp.
function camp.back(items, dark)
	scenery.trees(items, camp.WIDTH, LAND, 2)
	table.insert(items, { "rect", 0, LAND, camp.WIDTH, camp.HEIGHT - LAND, fill = if dark then "--bb-lane" else "--bb-you-land" })
	scenery.lane(items, camp.WIDTH, 62, 110, 2)
end

-- An exclamation mark in a speech bubble.
local function call(items, x, y)
	art.cell(items, x, y, 11, 10, "--ansi3", PX)
	art.cell(items, x + 2 * PX, y + 10 * PX, 2, 2, "--ansi3", PX)
	art.cell(items, x + 5 * PX, y + 2 * PX, 1.5, 4, "--tv-bg", PX)
	art.cell(items, x + 5 * PX, y + 7 * PX, 1.5, 1.5, "--tv-bg", PX)
end

-- What moves, `clock` ticks of 40 ms in. The puppets train while the agent is at work; `state` is Tern's word for it.
function camp.front(items, team, state, clock)
	if not team then -- the bot does not load
		for _, at in SPOTS do
			art.put(items, "grave", "you", MID + at[1], FEET + at[2], PX)
		end
		return
	end
	for i, at in SPOTS do
		local kind = team[if i == 1 then 3 else i - 1]
		local trains = state == "working" and (clock // 12 + i) % 3 == 0
		local pose = if trains then 2 else (clock + i * 7) // 18 % 2
		art.puppet(items, kind, "you", MID + at[1], FEET + at[2], PX, pose, false)
	end
	art.draw(items, `fire{clock // 6 % 2}`, art.inks("you"), MID, FEET + 16, PX)
	if state == "waiting_input" then
		call(items, camp.WIDTH - 40, 8 + clock // 18 % 2 * 2)
	end
end

return camp
