--!strict
-- What each screen shows, as ready strings: the pane (screens/) only lays them out. It draws a
-- screen anew when its view changes.

local botname = require("./botname")
local coach = require("./coach")
local examples = require("./examples")
local puppets = require("./puppets")
local ladder = require("./ladder")
local reel = require("./reel")
local scores = require("./scores")
local text = require("./text")

-- `about` comes with the ladder's beaten bots.
export type Bot = { path: string, name: string, puppets: { string }?, error: string?, about: string? }
-- A live agent; `state` is Tern's word for it.
export type Agent = { cwd: string, state: string }
-- What every arena pane shares. A missing field has not arrived from the helper yet.
export type Data = {
	catalog: any,
	bots: { examples: { Bot }, mine: { Bot } }?,
	replays: { any }?,
	keep: number, -- how many the helper keeps
	foreign: number, -- how many more replays are saved that only another version can play
	snapshot: any,
	beaten: number,
	captured: number, -- how many of the beaten ones the menu has shown falling
	bots_dir: string,
	agents: { Agent },
	codes: { [string]: string }, -- the digest of each bot's file, by path
	tested: string?, -- the digests of the two bots in the last quick test
	-- My teams: each bot's score, by path; the game's digest; and the test that runs.
	scores: { [string]: scores.Score },
	game: string,
	testing: { path: string, code: string, wins: { number } }?,
	climbs: Climbs,
	-- A newer version on GitHub: its number, its changelog page, what installs it.
	update: { version: string, changes: string, source: string, running: boolean? }?,
}
-- The last match against one of the ladder's bots. `code` and `game` tell the versions apart, as in a score.
export type Try = { bot: string, code: string, game: string, hash: string, winner: number, tick: number }
-- By the opponent's name: which bot took its tower, and the last match against it.
export type Climbs = { won: { [string]: string }, last: { [string]: Try } }
-- What one pane remembers.
export type State = {
	screen: string,
	puppet: string,
	left: string?,
	right: string?,
	climber: string?,
	back: string,
	reset_armed: boolean?,
	-- Replays: the filter, the chosen match, the turn it is stopped at (none: the best one), what it looked like then,
	-- and whether Delete was clicked once.
	filter: string,
	replay: string?,
	turn: number?,
	still: any,
	clear_armed: boolean?,
	-- My teams: why the last request was refused, the bot being renamed, and how many bots were
	-- created here (the pane empties its name field when this changes).
	problem: string?,
	renaming: string?,
	drafts: number,
}

local views = {}

local function find(list: { Bot }, path: string?): Bot?
	for _, bot in list do
		if bot.path == path then
			return bot
		end
	end
	return nil
end

local function named(list: { Bot }, name: string): Bot?
	for _, bot in list do
		if bot.name == name then
			return bot
		end
	end
	return nil
end

-- Whether `path` is a bot of the ladder that is still to be beaten. The helper refuses to play freely with it.
function views.locked(data: Data, path: string?): boolean
	local rung = ladder.rung_at(path)
	return rung ~= nil and rung > data.beaten
end

-- The screen and bots in effect: a remembered bot may be gone, and a match may not exist yet.
function views.picks(state: State, data: Data): { screen: string, left: string?, right: string?, climber: string? }
	local bots = data.bots or { examples = {}, mine = {} }
	local own: string?
	for _, bot in bots.mine do
		if bot.puppets then
			own = bot.path
			break
		end
	end
	local function or_default(path: string?, default: string): string?
		if not views.locked(data, path) and (find(bots.mine, path) or find(bots.examples, path)) then
			return path
		end
		local bot = named(bots.examples, default)
		return if bot then bot.path else nil
	end
	local no_match = not (data.snapshot and data.snapshot.match)
	return {
		screen = if state.screen == "match" and no_match then "menu" else state.screen,
		left = or_default(state.left or own, "battering_ram"),
		right = or_default(state.right, "brawler"),
		climber = if find(bots.mine, state.climber) then state.climber else own,
	}
end

local SCREENS: { [string]: (State, Data, any) -> any } = {}

-- The one thing to do next. Without an `event` it is not known yet.
local function next_step(data: Data, climber: Bot?): any
	local bots = data.bots
	local match = data.snapshot and data.snapshot.match
	local rung = data.beaten + 1
	local name = ladder.RUNGS[rung]
	local progress = `{data.beaten} of {#ladder.RUNGS} beaten`
	if match and match.state == "running" then
		return {
			event = "go",
			value = "match",
			label = "Return to match",
			title = `{match.bots[1]} vs {match.bots[2]}`,
			note = if match.replay then "The replay is still running" else "The match is still running",
		}
	elseif not bots then
		return { label = "Challenge", title = "Getting ready…", note = progress }
	elseif #bots.mine == 0 then
		return {
			event = "go",
			value = "bots",
			label = "Create your first team",
			title = "Build a team and take the road",
			note = "Name it, and your agent opens with a team that already fights",
		}
	elseif not climber then
		return {
			event = "go",
			value = "bots",
			label = "See what is wrong",
			title = "Your team does not load",
			note = progress,
		}
	elseif name then
		local foe = named(bots.examples, name)
		return {
			event = "climb",
			value = tostring(rung),
			label = `Challenge {name}`,
			title = `Next on the ladder: {name}`,
			note = if foe and foe.puppets then `{text.team(foe.puppets)} · {progress}` else progress,
		}
	end
	return { event = "go", value = "fight", label = "Fight", title = "The whole road is yours", note = progress }
end

-- `items` are in the order of the keys 1 to 6: the next step, the tiles, the ladder.
function SCREENS.menu(_state, data, picks)
	local bots = data.bots
	local climber = if bots then find(bots.mine, picks.climber) else nil
	local rungs = {}
	for i, name in ladder.RUNGS do
		local bot = if bots then named(bots.examples, name) else nil
		rungs[i] = { name = name, puppets = bot and bot.puppets or {} }
	end
	local own = if bots then #bots.mine else 0
	local saved = if data.replays then #data.replays else 0
	local kinds = if data.catalog then data.catalog.puppets else {}
	local newest = {}
	for i = math.max(1, #kinds - 1), #kinds do
		table.insert(newest, kinds[i].kind)
	end
	local match = data.snapshot and data.snapshot.match
	return {
		team = climber and climber.puppets,
		name = climber and climber.name,
		rungs = rungs,
		beaten = data.beaten,
		from = math.min(data.captured, data.beaten),
		newest = newest, -- the last two puppets of the catalog
		last = match ~= nil and match.state ~= "running",
		update = if data.update then `Puppet League {data.update.version} is out` else nil,
		items = {
			next_step(data, climber),
			{ event = "go", value = "fight", label = "Fight", note = "Any two teams" },
			{ event = "go", value = "bots", label = "My teams", note = if own == 1 then "1 team" else `{own} teams` },
			{ event = "go", value = "puppets", label = "Puppets", note = "See what each can do" },
			{ event = "go", value = "replays", label = "Replays", note = `{saved} saved` },
			{ event = "go", value = "ladder", label = "Ladder" },
		},
	}
end

function SCREENS.puppets(state, data)
	local catalog = data.catalog
	if not catalog then
		return { loading = true }
	end
	local tabs, chosen = {}, nil
	for _, puppet in catalog.puppets do
		local on = puppet.kind == state.puppet
		table.insert(tabs, { kind = puppet.kind, name = text.cap(puppet.kind), on = on })
		if on then
			chosen = puppet
		end
	end
	return {
		tabs = tabs,
		levels = catalog.max_level,
		reach = puppets.reach(catalog),
		puppet = puppets.page(chosen, catalog),
	}
end

-- One side of a fight: the bots to choose from, and the chosen one.
local function corner(data: Data, own_first: boolean, picked: string?): any
	local known = data.bots or { examples = {}, mine = {} }
	local list, chosen = {}, nil
	local function add(bots: { Bot }, own: boolean, locked: boolean?)
		for _, bot in bots do
			if views.locked(data, bot.path) ~= (locked == true) then
				continue
			end
			local on = bot.path == picked
			table.insert(list, { path = bot.path, name = bot.name, team = bot.puppets, error = bot.error, own = own, on = on, locked = locked })
			if on then
				chosen = {
					path = bot.path,
					name = bot.name,
					team = bot.puppets,
					about = if bot.error then "Does not load" elseif own then "Your team" else bot.about or examples[bot.name] or "Example team",
				}
			end
		end
	end
	if own_first then
		add(known.mine, true)
	end
	add(known.examples, false)
	if not own_first then
		add(known.mine, true)
	end
	add(known.examples, false, true)
	return { rows = list, chosen = chosen }
end

function SCREENS.fight(_state, data, picks)
	local bots = data.bots
	if not bots then
		return { loading = true }
	end
	local function loads(path: string?): boolean
		local bot = find(bots.mine, path) or find(bots.examples, path)
		return bot ~= nil and bot.puppets ~= nil
	end
	-- The helper keeps the last test, whichever two bots it was of.
	local last = data.snapshot and data.snapshot.test
	local test
	if last and last.files[1] == picks.left and last.files[2] == picks.right then
		local codes = `{data.codes[picks.left :: string]} {data.codes[picks.right :: string]}`
		local running = last.state == "running"
		local old = not running and data.tested ~= codes
		-- "Losses" are the player's; between two bots of the same kind both sides count wins.
		local yours = find(bots.mine, picks.left) ~= nil and find(bots.mine, picks.right) == nil
		test = {
			running = running,
			old = old,
			games = last.games,
			wins = last.wins,
			draws = last.draws,
			left = text.count(last.wins[1], "win", "wins"),
			right = if yours then text.count(last.wins[2], "loss", "losses") else text.count(last.wins[2], "win", "wins"),
			note = if old then "The teams have changed since: test again" else text.test_note(last),
		}
	end
	return {
		left = corner(data, true, picks.left),
		right = corner(data, false, picks.right),
		can_fight = loads(picks.left) and loads(picks.right),
		test = test,
	}
end

-- What an agent in a bot's folder does, the busiest first when there are several.
local AGENT_STATES = {
	{ state = "working", label = "Agent is working" },
	{ state = "waiting_input", label = "Agent is waiting for you" },
	{ state = "idle", label = "Agent is idle" },
}

local function agent_in(dir: string, agents: { Agent }): { state: string, label: string }?
	for _, known in AGENT_STATES do
		for _, agent in agents do
			if agent.state == known.state and botname.inside(agent.cwd, dir) then
				return known
			end
		end
	end
	return nil
end

function SCREENS.bots(state, data)
	local list = {}
	local testing: any = data.testing
	for _, bot in if data.bots then data.bots.mine else {} do
		local own_folder = botname.folder(bot.path, data.bots_dir)
		local tested = testing ~= nil and testing.path == bot.path
		table.insert(list, {
			path = bot.path,
			dir = own_folder or data.bots_dir,
			name = bot.name,
			team = bot.puppets,
			puppets = if bot.puppets then text.team(bot.puppets) else nil,
			error = bot.error,
			agent = if own_folder then agent_in(own_folder, data.agents) else nil,
			score = if bot.puppets
				then scores.card(data.scores[bot.path], data.codes[bot.path], data.game, data.beaten, if tested then testing.wins else nil)
				else nil,
			-- One test at a time; a click on the running one stops it.
			test = if tested then "score_stop" elseif testing or not bot.puppets then nil else "score",
		})
	end
	return {
		loading = if data.bots then nil else true,
		folder = data.bots_dir,
		rows = list,
		games = scores.GAMES,
		practice = #scores.PRACTICE,
		rest = data.beaten < #ladder.RUNGS, -- some opponents are still locked
		empty = if data.bots then #list == 0 else false,
		problem = state.problem,
		renaming = state.renaming,
		drafts = state.drafts,
	}
end

-- One opponent's card. Every ladder match is the same again until the bot changes: after a
-- lost one the way on is the bot's agent.
local function opponent(data: Data, n: number, climber: Bot?): any
	local name = ladder.RUNGS[n]
	local foe = if data.bots then named(data.bots.examples, name) else nil
	local place = if n <= data.beaten then "won" elseif n == data.beaten + 1 then "next" else "locked"
	local last = data.climbs.last[name]
	if last and last.game ~= data.game then
		last = nil :: any
	end
	local again = place ~= "locked" and last ~= nil and climber ~= nil and last.code == data.codes[climber.path]
	local stuck = again and last.winner ~= 1 and place ~= "won"

	local note = if stuck and climber
		then `{climber.name} has not changed since, so it would end the same way.`
		elseif place == "locked" then `Beat {ladder.RUNGS[data.beaten + 1]} first.`
		else ""
	-- The first is the main button.
	local buttons = {}
	if climber and place ~= "locked" then
		local label = if place == "won" then "Play again" else `Challenge {name}`
		if stuck then
			table.insert(buttons, { ev = "coach", value = coach.value("review", climber.path, last.hash), label = "Review with agent" })
			label = "Try anyway"
		end
		table.insert(buttons, { ev = "climb", value = tostring(n), label = label })
	end

	local test -- only with a beaten one
	if climber and place == "won" then
		local testing: any = data.testing
		local wins = if testing and testing.path == climber.path then testing.wins else nil
		local card = scores.card(data.scores[climber.path], data.codes[climber.path], data.game, data.beaten, wins)
		local won: number? = card.towers[#scores.PRACTICE + n].wins
		test = {
			label = `{climber.name}'s test`,
			wins = won,
			games = scores.GAMES,
			old = card.old,
			note = if not won then "not tested yet" else `won {won} of {scores.GAMES}{if card.old then ", before it changed" else ""}`,
		}
	end
	return {
		name = name,
		place = place,
		team = foe and foe.puppets or {},
		puppets = if foe and foe.puppets then text.team(foe.puppets) else "",
		about = if place == "won" then foe and foe.about or "" else "Beat it to learn how it fights",
		at = `{n} of {#ladder.RUNGS}`,
		by = data.climbs.won[name],
		test = test,
		last = if last then text.last_try(last) else nil,
		last_label = "Last try",
		note = note,
		buttons = buttons,
	}
end

function SCREENS.ladder(state, data, picks)
	local bots = data.bots or { examples = {}, mine = {} }
	local climbers = {}
	for _, bot in bots.mine do
		if bot.puppets then
			local score = scores.card(data.scores[bot.path], data.codes[bot.path], data.game, data.beaten)
			table.insert(climbers, {
				path = bot.path,
				name = bot.name,
				team = bot.puppets,
				on = bot.path == picks.climber,
				note = score.title:lower(),
			})
		end
	end
	local climber = find(bots.mine, picks.climber)
	if climber and not climber.puppets then
		climber = nil
	end
	local rungs = {}
	for n in ladder.RUNGS do
		rungs[n] = opponent(data, n, climber)
	end
	local total = #ladder.RUNGS
	return {
		loading = not data.bots,
		climbers = climbers,
		-- Why nobody can climb.
		nobody = if climber
			then nil
			elseif #bots.mine == 0 then "You need a team of your own to climb."
			elseif #climbers == 0 then "None of your teams loads."
			else "Your chosen team does not load. Pick another one.",
		team = climber and climber.puppets,
		rungs = rungs,
		beaten = data.beaten,
		count = if data.beaten == total then "The whole ladder is yours" else `{data.beaten} of {total} beaten`,
		reset_label = if data.beaten == 0
			then nil
			elseif state.reset_armed then "Click again to erase your progress"
			else "Start over",
	}
end

-- A saved match in the fields of a snapshot's.
local function as_match(saved: any): any
	return {
		bots = saved.bots,
		winner = saved.winner,
		ended_by = saved.ended_by,
		tick = saved.ticks,
		mine = if saved.mine then 1 else nil,
	}
end

-- Replays: which matches each filter lets through.
local FILTERS: { { value: string, label: string, fits: (any, { [string]: boolean }) -> boolean } } = {
	{
		value = "all",
		label = "All",
		fits = function()
			return true
		end,
	},
	{
		value = "own",
		label = "My teams",
		fits = function(saved, own)
			return saved.mine == true or own[saved.bots[1]] or own[saved.bots[2]] or false
		end,
	},
	{
		value = "won",
		label = "Won",
		fits = function(saved)
			return saved.mine == true and saved.winner == 1
		end,
	},
	{
		value = "lost",
		label = "Lost",
		fits = function(saved)
			return saved.mine == true and saved.winner == 2
		end,
	},
}

-- The saved matches on show, the chosen one and the turn it is stopped at.
function views.reel(state: State, data: Data): ({ any }, any, number)
	local own = {}
	for _, bot in if data.bots then data.bots.mine else {} do
		own[bot.name] = true
	end
	local list, chosen = {}, nil
	for _, filter in FILTERS do
		if filter.value == state.filter then
			for _, saved in data.replays or {} do
				if filter.fits(saved, own) then
					table.insert(list, saved)
					chosen = if saved.id == state.replay then saved else chosen
				end
			end
		end
	end
	if chosen then
		return list, chosen, math.clamp(state.turn or reel.best(chosen.story, chosen.ticks), 0, chosen.ticks - 1)
	end
	chosen = list[1]
	return list, chosen, if chosen then reel.best(chosen.story, chosen.ticks) else 0
end

-- What is going on at `turn` of a saved match.
local function caption(saved: any, turn: number): string
	local loss, others = reel.next_loss(saved.story, turn)
	if loss then
		local more = if others > 0 then `, and {others} more` else ""
		return `{saved.bots[loss[2]]}'s {loss[3]} falls{more}`
	end
	local lead = reel.lead(saved.story, turn)
	if lead == 0 then
		return "Buildings are even"
	elseif saved.mine then
		return if lead > 0 then "Your buildings are healthier" else "Their buildings are healthier"
	end
	return `{saved.bots[if lead > 0 then 1 else 2]}'s buildings are healthier`
end

-- The chosen match on the big screen.
local function big_screen(state: State, saved: any, turn: number): any
	local headline, reason = text.result(as_match(saved))
	local points = {}
	for _, reading in saved.story.health do
		table.insert(points, { reading[1], reading[2] - reading[3] })
	end
	local still, loss = state.still, reel.next_loss(saved.story, turn)
	local buttons = { { ev = "watch", value = saved.id, label = if turn == 0 then "Watch" else "From the start" } }
	if turn > 0 then
		table.insert(buttons, 1, { ev = "watch", value = `{saved.id} {turn}`, label = `Watch from {text.clock(turn)}` })
	end
	return {
		id = saved.id,
		names = saved.bots,
		line = `{headline} · {reason}`,
		turn = turn,
		clock = text.clock(turn),
		caption = caption(saved, turn),
		focus = if loss then { side = loss[2], kind = loss[3] } else nil,
		still = if still and still.id == saved.id and still.tick == turn then still else nil,
		moments = reel.moments(saved.story),
		story = { turns = saved.ticks, points = points, lost = saved.story.lost },
		hint = `The curve is {if saved.mine then "your" else `{saved.bots[1]}'s`} lead in tower and base health. Crosses are lost puppets, squares are buildings.`,
		buttons = buttons,
	}
end

function SCREENS.replays(state, data)
	if not data.replays then
		return { loading = true }
	end
	local list, chosen, turn = views.reel(state, data)
	local rows, filters = {}, {}
	for _, saved in list do
		local falls = {}
		for _, loss in saved.story.lost do
			if loss[3] == "tower" or loss[3] == "base" then
				table.insert(falls, { at = loss[1] / saved.ticks, side = loss[2] })
			end
		end
		local match = as_match(saved)
		table.insert(rows, {
			id = saved.id,
			names = saved.bots,
			teams = saved.puppets,
			winner = saved.winner,
			result = if saved.mine
				then if saved.winner == 1 then "Won" elseif saved.winner == 2 then "Lost" else "Draw"
				else (text.result(match)),
			ending = text.ending(match),
			clock = text.clock(saved.ticks),
			age = text.age(saved.age_s),
			curve = reel.curve(saved.story, saved.ticks),
			falls = falls,
			on = saved == chosen,
		})
	end
	for _, filter in FILTERS do
		table.insert(filters, { value = filter.value, label = filter.label, on = filter.value == state.filter })
	end
	local foreign = data.foreign
	return {
		count = `{#data.replays} saved`,
		empty = if #data.replays == 0
			then "No replays yet. Every finished match is saved here."
			elseif #rows == 0 then "None of the saved matches is like that."
			else nil,
		filters = if #data.replays > 0 then filters else {},
		rule = `Every finished match is saved. The newest {data.keep} stay.`,
		rows = rows,
		big = if chosen then big_screen(state, chosen, turn) else nil,
		foreign = if foreign > 0
			then {
				note = `{text.count(foreign, "older replay", "older replays")} can't be played with today's rules.`,
				label = if state.clear_armed then "Click again to delete" else "Delete",
			}
			else nil,
	}
end

-- The winners' puppet with the most kills, then last hits, as its place in the team.
local function best(lines: { any }): number?
	local at: number? = nil
	local kills, hits = 0, 0
	for i, line in lines do
		if line.kills > kills or (line.kills == kills and line.last_hits > hits) then
			at, kills, hits = i, line.kills, line.last_hits
		end
	end
	return at
end

-- What the match did to the ladder. The menu has not shown a new tower fall yet.
local function ladder_news(match: any, rung: number, data: Data): any
	local total = #ladder.RUNGS
	local won, name = match.winner == 1, ladder.RUNGS[rung]
	local fresh = won and rung == data.beaten and rung > data.captured
	return {
		title = if fresh and rung == total
			then "The whole ladder is yours"
			elseif won then `{name}'s tower is yours`
			elseif rung <= data.beaten then `{name}'s tower stays yours`
			else `{name}'s tower still stands`,
		note = `Ladder: {data.beaten} of {total} beaten`,
		beaten = data.beaten,
		total = total,
		fresh = if fresh then rung else nil,
	}
end

local function story(match: any): any
	local points = {}
	for _, reading in match.story.health do
		table.insert(points, { reading[1], reading[2] - reading[3] })
	end
	local minus = if match.mine == 1 then "yours minus theirs" else `{match.bots[1]} minus {match.bots[2]}`
	return {
		turns = match.tick,
		points = points,
		lost = match.story.lost,
		note = `Tower and base health, {minus} · below: puppets and buildings lost`,
	}
end

local function result(match: any, data: Data): any
	local headline, reason = text.result(match)
	local winner, mine = match.winner, match.mine == 1
	local sides, teams, broken = {}, {}, { false, false }
	for side = 1, 2 do
		local star = if side == winner then best(match.sides[side]) else nil
		local cards, team = {}, {}
		for i, line in match.sides[side] do
			table.insert(team, line.puppet)
			table.insert(cards, {
				kind = line.puppet,
				name = text.cap(line.puppet),
				level = `level {line.level}`,
				best = i == star,
				counts = { { line.kills, "kills" }, { line.deaths, "deaths" }, { line.last_hits, "last hits" } },
			})
		end
		table.insert(teams, team)
		table.insert(sides, cards)
	end
	for _, loss in match.story.lost do
		if loss[3] == "base" then
			broken[loss[2]] = true
		end
	end

	local rung = if match.replay then nil else ladder.rung_of(match.tag)
	-- The last one is the main button, which Enter presses.
	local buttons = {}
	local function button(event: string, label: string, value: string?, key: string?)
		table.insert(buttons, { ev = event, value = value or "", label = label, key = key })
	end
	local watch = if match.replay then "Watch again" else "Watch replay"
	if match.replay then
		button("watch", watch, match.hash, "w")
	elseif rung and winner == 1 and rung < #ladder.RUNGS then
		button("rematch", "Rematch", nil, "r")
		button("watch", watch, match.hash, "w")
		button("next", `Next: {ladder.RUNGS[rung + 1]}`)
	elseif mine and winner ~= 1 then
		button("rematch", "Rematch", nil, "r")
		button("watch", watch, match.hash, "w")
		button("coach", "Review with agent", coach.value("review", match.files[1], match.hash))
	else
		button("watch", watch, match.hash, "w")
		button("rematch", "Rematch", nil, "r")
	end
	local lost = mine and winner == 2
	return {
		id = match.id,
		line = `{headline} · {reason}`,
		lost = lost,
		scene = {
			word = if winner == 0 then "draw" elseif lost then "defeat" else "victory",
			winner = winner,
			teams = teams,
			broken = broken,
			confetti = winner ~= 0 and not lost,
		},
		sides = sides,
		ladder = if rung then ladder_news(match, rung, data) else nil,
		story = story(match),
		buttons = buttons,
	}
end

SCREENS["match"] = function(_state, data)
	local match = data.snapshot.match
	local errors = {}
	for side = 1, 2 do
		if match.faults[side] > 0 then
			-- A replay knows how many turns failed, not why.
			local last = match.last_fault[side]
			local why = if last == "" then "" else ` · last: {last}`
			table.insert(errors, `{match.bots[side]}: {match.faults[side]} failed turns{why}`)
		end
	end
	local finished = match.state == "finished"
	return {
		bar = {
			paused = match.paused == true,
			speed = match.speed,
			replay = match.replay == true,
			finished = finished,
			title = if finished then `{match.bots[1]} vs {match.bots[2]}` else nil,
		},
		errors = errors,
		result = if finished then result(match, data) else nil,
	}
end

-- The view of `picks.screen` (from `views.picks`).
function views.model(state: State, data: Data, picks: any): any
	return SCREENS[picks.screen](state, data, picks)
end

return views
