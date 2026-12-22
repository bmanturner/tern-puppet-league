--!strict
-- Which turn is on screen, what just happened on it, and the words for that. Draws nothing.
-- A unit row is { id, side, kind, x, y, hp, max_hp, level }; kinds 0-3, 8 and 9 are puppets, 4-5 soldiers,
-- 6 a tower, 7 a base. A hit is { attacker, target } with a third value, 1, when an ability did it.

export type Row = { number }
export type Event = { kind: string, unit: Row?, killer: number?, id: number? }
export type Turn = {
	id: number,
	tick: number,
	state: string,
	winner: number?,
	ended_by: string?,
	w: number,
	h: number,
	units: { Row },
	by: { [number]: Row },
	hits: { Row },
	fallen: { [number]: number },
	stunned: { [number]: boolean },
	sides: { { any } },
	bots: { string },
	cut: boolean,
}
export type Play = {
	delay: number,
	queue: { Turn },
	last: Turn?,
	now: Turn?,
	before: Turn?,
	events: { Event },
	elapsed: number,
	ended: boolean,
	paused: boolean,
	turn_ms: number,
	mine: number?,
}

local play = {}

-- How many turns the camera looks ahead.
play.AHEAD = 15
-- A longer gap between two turns is a skip; over a shorter one, turns that got lost, units slide.
local GAP = 10
-- The pane has no clock, and its ticks last longer than they claim. So the match plays this much faster for each turn
-- that waits beyond the delay, and stays level with the turns that come in.
local CATCH_UP = 0.1

local PUPPET_KIND = { tank = 0, ranger = 1, healer = 2, assassin = 3, mage = 8, catcher = 9 }
local NAMES = { [0] = "tank", "ranger", "healer", "assassin", "soldiers", "soldiers", "tower", "base", "mage", "catcher" }

function play.is_puppet(kind: number): boolean
	return kind <= 3 or kind >= 8
end

function play.is_building(kind: number): boolean
	return kind == 6 or kind == 7
end

function play.new(delay: number): Play
	return {
		delay = delay,
		queue = {},
		last = nil, -- the newest turn pushed, queued or on screen
		now = nil,
		before = nil,
		events = {},
		elapsed = 0,
		ended = false,
		paused = false,
		turn_ms = 100,
		mine = nil,
	}
end

local function turn_of(match: any, cut: boolean): Turn
	local by, fallen, stunned = {}, {}, {}
	for _, row in match.units do
		by[row[1]] = row
	end
	for _, row in match.fallen do
		fallen[row[1]] = row[2]
	end
	for _, id in match.stunned or {} do
		stunned[id] = true
	end
	return {
		id = match.id,
		tick = match.tick,
		state = match.state,
		winner = match.winner,
		ended_by = match.ended_by,
		w = match.w,
		h = match.h,
		units = match.units,
		by = by,
		hits = match.hits,
		fallen = fallen,
		stunned = stunned,
		sides = match.sides,
		bots = match.bots,
		cut = cut,
	}
end

-- Leaves only the newest `count` queued turns; what came before them is not shown.
local function keep(p: Play, count: number)
	local n = #p.queue
	if n == 0 then
		return
	end
	p.queue = table.move(p.queue, n - count + 1, n, 1, {})
	p.queue[1].cut = true
end

function play.push(p: Play, match: any)
	p.paused = match.paused == true
	p.turn_ms = match.turn_ms or 100
	p.mine = match.mine
	local last = p.last
	if last and match.id == last.id and match.tick == last.tick then
		last.state, last.winner, last.ended_by = match.state, match.winner, match.ended_by
		return
	end
	if not last or match.id ~= last.id or match.tick < last.tick then
		p.queue, p.events = {}, {}
		p.now, p.before = nil, nil
		p.elapsed, p.ended = 0, false
		last = nil
	end
	local cut = last == nil or match.tick > last.tick + GAP
	if cut then
		p.queue = {}
	end
	local turn = turn_of(match, cut)
	table.insert(p.queue, turn)
	p.last = turn
	if #p.queue > p.delay + 10 then
		keep(p, p.delay + 1)
	end
end

-- The kind of unit that took a puppet down: the puppet whose kills went up, else whoever hit it last.
local function killer(before: Turn, now: Turn, victim: Row): number?
	local side = 3 - victim[2]
	for i, line in now.sides[side] do
		if line.kills > before.sides[side][i].kills then
			return PUPPET_KIND[line.puppet]
		end
	end
	for _, turn in { now, before } do
		for _, hit in turn.hits do
			if hit[2] == victim[1] then
				local unit = turn.by[hit[1]] or before.by[hit[1]]
				-- Heals are hits too.
				if unit and unit[2] == side then
					return unit[3]
				end
			end
		end
	end
	return nil
end

local function events_between(before: Turn, now: Turn): { Event }
	local events: { Event } = {}
	for _, unit in before.units do
		local after, kind = now.by[unit[1]], unit[3]
		if after then
			if play.is_puppet(kind) and after[8] > unit[8] then
				table.insert(events, { kind = "level", id = unit[1] })
			end
		elseif play.is_puppet(kind) then
			table.insert(events, { kind = "death", unit = unit, killer = killer(before, now, unit) })
		elseif kind <= 5 then
			table.insert(events, { kind = "gone", unit = unit })
		else
			table.insert(events, { kind = "fall", unit = unit })
		end
	end
	return events
end

-- How long the turn on screen lasts: turns lost before it lend it their time.
local function length(p: Play): number
	local turns = if p.before and p.now then p.now.tick - p.before.tick else 1
	return p.turn_ms * math.max(1, turns)
end

-- True when a new turn came on screen.
function play.advance(p: Play, ms: number): boolean
	local now, last, head = p.now, p.last, p.queue[1]
	-- A pause stops time, but a first turn or a cut still comes on screen.
	if p.paused and now and not (head and head.cut) then
		return false
	end
	local spare = if now and last then last.tick - now.tick - p.delay else 0 -- turns that need not wait
	p.elapsed += ms * (1 + CATCH_UP * math.max(0, spare - 1))
	local long = length(p)
	local due = p.elapsed >= long
	if head then
		local ready = spare > 0 or (last :: Turn).state ~= "running"
		if now and not head.cut and not (due and ready) then
			return false
		end
		table.remove(p.queue, 1)
	elseif now and due and now.state ~= "running" and not p.ended then
		-- The match ended on a turn already on screen: show it again, without its hits, for the end.
		head = table.clone(now)
		head.hits, head.cut = {}, false
		p.last = head
	else
		return false
	end

	local before = if head.cut then nil else now
	p.before, p.now = before, head
	p.elapsed -= long
	-- Below 0 when the turn did not have to wait its time out.
	if p.elapsed < 0 or p.elapsed >= p.turn_ms then
		p.elapsed = 0
	end
	p.events = if before then events_between(before, head) else {}
	if head.state ~= "running" and not p.ended then
		p.ended = true
		table.insert(p.events, { kind = "end" })
	end
	return true
end

-- How far units have moved from `before` to `now`.
function play.progress(p: Play): number
	return if p.before then math.min(1, p.elapsed / length(p)) else 1
end

function play.ahead(p: Play): Turn?
	return p.queue[math.min(#p.queue, play.AHEAD)] or p.now
end

function play.set_delay(p: Play, delay: number)
	if delay < p.delay then
		keep(p, 1)
	end
	p.delay = delay
end

-- ---------------------------------------------------------------- texts
-- With `mine`, side 1 is the viewer's.

function play.result_text(now: Turn, mine: number?): (string, number)
	local winner, by = now.winner :: number, now.ended_by
	if winner == 0 then
		local why = if by == "base"
			then ": both bases destroyed"
			elseif by == "forfeit" then ": both scripts kept failing"
			else ": time ran out, all even"
		return "Draw" .. why, 0
	end
	local text = if not mine then `{now.bots[winner]} wins` elseif winner == 1 then "You win" else "You lose"
	if by == "base" then
		text ..= ": base destroyed"
	elseif by == "time" then
		text ..= ": time ran out"
	elseif by == "forfeit" then
		local loser = if not mine then `{now.bots[3 - winner]}'s` elseif winner == 1 then "their" else "your"
		text ..= `: {loser} script kept failing`
	end
	return text, winner
end

function play.banner(event: Event, now: Turn, mine: number?): { text: string, side: number, big: boolean }?
	if event.kind ~= "death" and event.kind ~= "fall" then
		return nil
	end
	local unit = event.unit :: Row
	local side = unit[2]
	local by, name = 3 - side, NAMES[unit[3]]
	local function owner(of: number, first: boolean): string
		if not mine then
			return `{now.bots[of]}'s`
		elseif of == 1 then
			return if first then "Your" else "your"
		end
		return if first then "Their" else "their"
	end
	if event.kind == "fall" then
		return { text = `{owner(side, true)} {name} has fallen`, side = by, big = true }
	end
	local text = if event.killer
		then `{owner(by, true)} {NAMES[event.killer]} took down {owner(side, false)} {name}`
		else `{owner(side, true)} {name} is down`
	return { text = text, side = by, big = false }
end

return play
