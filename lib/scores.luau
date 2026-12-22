--!strict
-- How well each of the player's bots does against the practice bots and the ladder's beaten ones: a few matches with
-- each, counted. A score belongs
-- to one version of the bot and of the game; once either has changed it is shown as out of date.

local ladder = require("./ladder")

-- `code` and `game` tell the versions apart; `wins` are of GAMES matches with each of the first of `rungs`: all that
-- were open then.
export type Score = { code: string, game: string, rungs: string, wins: { number } }

local scores = {}

scores.GAMES = 5
-- Open to everybody from the start. The helper's `gauntlet` plays the same ones.
scores.PRACTICE = { "brawler", "battering_ram", "raider", "diver", "siege" }
-- Everybody a score can count: the practice bots, then the ladder from the first rung up.
scores.OPPONENTS = table.clone(scores.PRACTICE)
table.move(ladder.RUNGS, 1, #ladder.RUNGS, #scores.PRACTICE + 1, scores.OPPONENTS)

-- Changes when the text does (Adler-32 and the length).
function scores.digest(text: string): string
	local a, b = 1, 0
	for i = 1, #text do
		a = (a + text:byte(i)) % 65521
		b = (b + a) % 65521
	end
	return `{#text}-{a}-{b}`
end

-- The opponents a score was made with.
function scores.rungs(): string
	return table.concat(scores.OPPONENTS, " ")
end

-- How many of the OPPONENTS may be tested against.
function scores.open(beaten: number): number
	return #scores.PRACTICE + beaten
end

-- What a bot's card says. `testing` are the wins so far while the test runs.
function scores.card(score: Score?, code: string?, game: string, beaten: number, testing: { number }?): any
	local open = scores.open(beaten)
	local known = score ~= nil and score.rungs == scores.rungs()
	local wins: { number } = testing or (if score and known then score.wins else {})
	local towers, good, won, count = {}, 0, 0, 0
	for i, name in scores.OPPONENTS do
		local these: number? = if i <= open then wins[i] else nil
		local better = these ~= nil and these * 2 > scores.GAMES
		towers[i] = { name = name, wins = these, won = better, locked = if i > open then true else nil }
		count += if these then 1 else 0
		good += if better then 1 else 0
		won += these or 0
	end
	local total = `{won} of {count * scores.GAMES} matches won`
	if testing then
		return { title = `Testing… {count} of {open}`, note = if count > 0 then total else "", towers = towers }
	elseif not score then
		return { title = "Not tested yet", note = "Test takes a few seconds", towers = towers }
	elseif not known then
		return { title = "Not tested yet", note = "There are new opponents", towers = towers }
	end
	local why = if score.code ~= code
		then "Edited since: test again"
		elseif score.game ~= game then "The game has changed: test again"
		else nil
	return {
		title = if why then `Beat {good} of {count}` else `Beats {good} of {count}`,
		note = why or total,
		old = if why then true else nil,
		towers = towers,
	}
end

return scores
