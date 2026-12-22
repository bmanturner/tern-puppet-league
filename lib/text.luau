--!strict
-- How times, results and puppet lists read on every screen.

local text = {}

-- "m:ss" of a turn number.
function text.clock(tick: number): string
	local seconds = tick // 10
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

function text.age(seconds: number): string
	if seconds < 60 then
		return "just now"
	elseif seconds < 3600 then
		return `{seconds // 60} min ago`
	elseif seconds < 86400 then
		return `{seconds // 3600} h ago`
	end
	return `{seconds // 86400} d ago`
end

-- "power_shot" -> "Power shot"
function text.cap(name: string): string
	return name:sub(1, 1):upper() .. name:sub(2):gsub("_", " ")
end

-- { "tank", "ranger", "healer" } -> "Tank, Ranger, Healer"
function text.team(puppets: { string }): string
	local names = {}
	for _, puppet in puppets do
		table.insert(names, text.cap(puppet))
	end
	return table.concat(names, ", ")
end

-- How a finished match ended, without the time.
function text.ending(match: any): string
	local winner, by = match.winner, match.ended_by
	if by == "base" then
		return if winner == 0 then "both bases destroyed" else "base destroyed"
	elseif by == "forfeit" then
		return if winner == 0 then "both scripts kept failing" else `{match.bots[3 - winner]}'s script kept failing`
	end
	return if winner == 0 then "time ran out, all even" else "time ran out"
end

-- A finished match's headline and the reason below it.
function text.result(match: any): (string, string)
	local winner = match.winner
	local headline = if winner == 0
		then "Draw"
		elseif match.mine == 1 then if winner == 1 then "You won" else "You lost"
		else `{match.bots[winner]} won`
	local comma = if match.ended_by == "forfeit" then "," else ""
	return headline, `{text.ending(match)}{comma} at {text.clock(match.tick)}`
end

-- How the last match against one of the ladder's bots went.
function text.last_try(last: any): string
	local verb = if last.winner == 1 then "won" elseif last.winner == 2 then "lost" else "drew"
	return `{last.bot} {verb} after {text.clock(last.tick)}`
end

function text.count(n: number, one: string, more: string): string
	return `{n} {if n == 1 then one else more}`
end

-- What there is to say about a quick test besides the wins.
function text.test_note(test: any): string
	if test.state == "running" then
		return `{test.played} of {test.games} quick matches`
	end
	local note = if test.state == "stopped"
		then `Stopped after {test.played} of {test.games}`
		else `{test.played} quick matches`
	if test.draws > 0 then
		note ..= " · " .. text.count(test.draws, "draw", "draws")
	end
	for side = 1, 2 do
		if test.faults[side] > 0 then
			note ..= ` · {test.bots[side]} lost {text.count(test.faults[side], "turn", "turns")} to errors`
		end
	end
	return note
end

return text
