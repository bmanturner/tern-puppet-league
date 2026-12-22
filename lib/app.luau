--!strict
-- Everything the plugin decides: which screen a pane shows, what a click asks of the helper, how
-- far the player is on the ladder. It reaches the outside only through `io`, so tests can run it.

local botname = require("./botname")
local coach = require("./coach")
local ladder = require("./ladder")
local scores = require("./scores")
local views = require("./views")

export type Answer = (ok: boolean, data: any) -> ()
export type Io = {
	post: (path: string, body: any, cb: Answer) -> (),
	get: (path: string, cb: Answer) -> (),
	list: (path: string) -> { string },
	read: (path: string) -> string,
	write: (path: string, text: string) -> (),
	exists: (path: string) -> boolean,
	mkdir: (path: string) -> (),
	-- Moves a file or folder, never onto an existing one; `done` hears whether it moved.
	rename: (old: string, new: string, done: (ok: boolean) -> ()) -> (),
	-- Moves a file or folder to the Trash; `done` hears whether it is gone.
	trash: (path: string, done: (ok: boolean) -> ()) -> (),
	kv_get: (key: string) -> any,
	kv_set: (key: string, value: any) -> (),
	-- Open a file for editing, show it in its folder, put text on the clipboard.
	open: (path: string) -> (),
	reveal: (path: string) -> (),
	copy: (text: string) -> (),
	-- Show the AI agent working in a folder, or open one, and give it the message of a coach
	-- `request` if there is one; ask for the running agents, which arrive through `agents`.
	agent: (dir: string, request: string?) -> (),
	ask_agents: () -> (),
	random: (n: number) -> number, -- 1 to `n`
	-- Plays `games` matches between two bots, apart from the helper that runs the matches on screen.
	-- `other` may be a beaten bot of the ladder.
	run_test: (bot: string, other: string, games: number, cb: Answer) -> (),
	-- Installs Puppet League again from `source`, which reloads the plugin; `done` hears of a failure.
	update: (source: string, done: (ok: boolean, why: string) -> ()) -> (),
	-- Draw every pane again; store every pane's state.
	render: () -> (),
	save: () -> (),
	plugin_dir: string,
	data_dir: string,
	version: string, -- the helper's
}

local TEST_GAMES = 20
local STATUS = {
	connecting = "Starting helper…",
	["missing-helper"] = "The helper program is missing: install Puppet League again",
	["helper-failed"] = "Helper did not start; see Tern's daemon log",
}

local app = {}

function app.new(io: Io)
	local own_dir, example_dir = io.data_dir .. "/bots", io.plugin_dir .. "/bots"
	-- Progress counts for the ladder it was made on.
	local rungs = table.concat(ladder.RUNGS, " ")
	if io.kv_get("ladder_bots") ~= rungs then
		io.kv_set("captured", nil)
		io.kv_set("climbs", nil)
		io.kv_set("ladder_bots", rungs)
	end
	local function digest(path: string): string
		return if io.exists(path) then scores.digest(io.read(path)) else ""
	end
	-- New rules and a changed ladder come with a new helper; the practice bots are files.
	local game = { io.version }
	for _, name in scores.PRACTICE do
		table.insert(game, digest(`{example_dir}/{name}.luau`))
	end
	local data: views.Data = {
		catalog = nil,
		bots = nil,
		replays = nil,
		foreign = 0,
		keep = 0,
		snapshot = nil,
		beaten = 0, -- until the helper says otherwise
		captured = io.kv_get("captured") or 0,
		bots_dir = own_dir,
		agents = {},
		scores = io.kv_get("scores") or {},
		codes = {},
		tested = io.kv_get("tested"),
		game = table.concat(game, " "),
		climbs = io.kv_get("climbs") or { won = {}, last = {} },
	}
	-- The bot that plays the newest ladder match, the version of it that started, and the match before.
	local climbing: { path: string, code: string, after: number? }? = nil
	local erased: number? = nil -- the match on show when the player started over: it does not count again
	-- Every pane's state, so that a moved bot stays picked in all of them.
	local states: { [views.State]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local moving = false -- a bot is being moved on disk
	-- Where the bots moved since the plugin started, old path to new; a finished match still has the old one.
	local moved: { [string]: string } = {}
	local function now_at(path: string): string
		while moved[path] do
			path = moved[path]
		end
		return path
	end
	local status = "connecting"
	local counted: any = nil -- the finished match whose replay the list was fetched for
	local notice: string? = nil -- why the last request failed, or what a click did
	local prefs: { [string]: string } = io.kv_get("prefs") or {}

	-- Runs `done` with a good answer; a refusal becomes the notice.
	local function answer(done: ((any) -> ())?): Answer
		return function(ok, reply)
			notice = if ok then nil else tostring(reply.error or "the helper did not answer")
			if ok and done then
				done(reply)
			end
			io.render()
		end
	end

	local function is_own(path: string?): boolean
		return path ~= nil and path:sub(1, #own_dir + 1) == own_dir .. "/"
	end

	-- Asks the helper which bots there are and what puppets they pick.
	local function scan()
		if status ~= "ready" then
			return
		end
		io.mkdir(own_dir)
		local paths = {}
		for _, entry in io.list(own_dir) do
			local bot = `{own_dir}/{entry}/bot.luau`
			if entry:match("%.luau$") then
				table.insert(paths, `{own_dir}/{entry}`)
			elseif io.exists(bot) then
				table.insert(paths, bot)
			end
		end
		for _, entry in io.list(example_dir) do
			if entry:match("%.luau$") then
				table.insert(paths, `{example_dir}/{entry}`)
			end
		end
		for rung in ladder.RUNGS do
			table.insert(paths, ladder.path(rung))
		end
		io.post("/bots", { paths = paths }, answer(function(reply)
			local bots = { examples = {}, mine = {} }
			for _, bot in reply.bots do
				table.insert(if is_own(bot.path) then bots.mine else bots.examples, bot)
			end
			data.bots = bots
			for _, bot in reply.bots do
				data.codes[bot.path] = digest(bot.path)
			end
			for path in table.clone(data.scores) do
				if not io.exists(path) then
					data.scores[path] = nil
				end
			end
		end))
	end

	-- Fetches what the pane's chosen replay looked like at the chosen turn.
	local function look(state: views.State)
		local _, saved, turn = views.reel(state, data)
		local still = state.still
		if saved and not (still and still.id == saved.id and still.tick == turn) then
			io.post("/replays/still", { id = saved.id, turn = turn }, answer(function(reply)
				-- Another may have been chosen meanwhile, and its answer be here already.
				local _, now, at = views.reel(state, data)
				if now and now.id == reply.id and at == reply.tick then
					state.still = reply
				end
			end))
		end
	end

	local function load_replays()
		io.get("/replays", answer(function(reply)
			data.replays, data.foreign, data.keep = reply.replays, reply.foreign, reply.keep
			for state in states do
				if state.screen == "replays" then
					look(state)
				end
			end
		end))
	end

	local function set_pref(name: string, value: string)
		prefs[name] = value
		io.kv_set("prefs", prefs)
	end

	local function set_captured(count: number)
		if count ~= data.captured then
			data.captured = count
			io.kv_set("captured", count)
		end
	end

	-- The menu shows a won tower fall until it is left.
	local function show(state: views.State, screen: string)
		if state.screen == "menu" and screen ~= "menu" and data.snapshot then
			set_captured(data.beaten)
		end
		state.screen = screen
		if screen == "menu" then
			load_replays() -- it says how many there are
		end
	end

	-- Starts a match and goes to it. `back` is the screen its Back button leads to.
	local function play(state: views.State, body: any, back: string)
		body.speed = tonumber(prefs.speed) or 1
		local before = data.snapshot and data.snapshot.match
		local climber = if ladder.rung_of(body.tag)
			then { path = body.bots[1], code = digest(body.bots[1]), after = before and before.id }
			else nil
		io.post("/match", body, answer(function()
			climbing = climber
			show(state, "match")
			state.back = back
			io.save()
		end))
	end

	local function climb(state: views.State, climber: string?, rung: number?, back: string)
		if climber and rung and ladder.RUNGS[rung] and rung <= data.beaten + 1 then
			play(state, {
				bots = { climber, ladder.path(rung) },
				tag = ladder.tag(rung),
				mine = true,
				seed = ladder.SEED,
			}, back)
		end
	end

	-- Remembers how a ladder match ended. The helper reports a finished match many times, and also after a
	-- plugin reload, when it is not known any more which version of the bot played.
	local function remember(match: any)
		local rung = ladder.rung_of(match.tag)
		local name = if rung then ladder.RUNGS[rung] else nil
		if not name or match.replay or match.state ~= "finished" then
			return
		end
		local climbs = data.climbs
		local known = if climbing and climbing.path == match.files[1] and climbing.after ~= match.id
			then climbing.code
			else nil
		local old = climbs.last[name]
		if not known and old and old.hash == match.hash then
			return
		elseif known then
			climbing = nil
		end
		local bot = match.bots[1]
		climbs.last[name] = {
			bot = bot,
			code = known or "",
			game = data.game,
			hash = match.hash,
			winner = match.winner,
			tick = match.tick,
		}
		if match.winner == 1 and not climbs.won[name] then
			climbs.won[name] = bot
		end
		io.kv_set("climbs", climbs)
	end

	local function go(state: views.State, screen: string)
		if screen == "replays" and state.screen ~= "match" then
			state.replay, state.turn = nil, nil -- a new visit begins with the newest
		end
		show(state, screen)
		state.problem, state.renaming = nil, nil
		notice = nil
		if screen == "replays" then
			load_replays()
		elseif screen == "menu" or screen == "fight" or screen == "bots" or screen == "ladder" then
			scan()
		end
		if screen == "bots" then
			io.ask_agents()
		end
	end

	-- Writes `file` of the templates into the bot folder `dir`.
	local function from_template(dir: string, file: string)
		local values: { [string]: string } = {
			NAME = dir:match("[^/]+$") :: string,
			HELPER = io.plugin_dir .. "/bin/puppet-helper",
			PLUGIN = io.plugin_dir,
			LOGS = io.data_dir .. "/logs",
			REPLAYS = io.data_dir .. "/replays",
			DATA = io.data_dir,
		}
		-- With a table, gsub inserts the values as they are, even with a `%` in them.
		local filled = io.read(`{io.plugin_dir}/templates/{file}`):gsub("@(%u+)@", values)
		io.write(`{dir}/{file}`, filled)
	end

	-- Opens the agent in a bot folder. Its instructions name paths and rules of this plugin version,
	-- so they are written again each time; the notes are the player's.
	local function open_agent(dir: string, request: string?)
		from_template(dir, "AGENTS.md")
		from_template(dir, "CLAUDE.md")
		if not io.exists(dir .. "/NOTES.md") then
			from_template(dir, "NOTES.md")
		end
		io.agent(dir, request)
	end

	-- The entries of the bots folder.
	local function entries(): { string }
		io.mkdir(own_dir)
		return io.list(own_dir)
	end

	local function new_bot(state: views.State, value: string)
		local name = botname.trim(value)
		state.problem = botname.problem(name, entries())
		if state.problem then
			return
		end
		local dir = `{own_dir}/{name}`
		io.mkdir(dir)
		from_template(dir, "bot.luau")
		state.drafts += 1
		scan()
		open_agent(dir, coach.request("start"))
	end

	-- Whether the player's bot at `path` can be worked on now; one that is gone becomes the problem.
	local function present(state: views.State, path: string): boolean
		if moving or not is_own(path) then
			return false
		elseif not io.exists(path) then
			state.problem, state.renaming = "That team is not there any more.", nil
			scan()
			return false
		end
		return true
	end

	-- The name of the player's bot at `path`.
	local function name_of(path: string): string
		return botname.of_entry((botname.folder(path, own_dir) or path):sub(#own_dir + 2))
	end

	-- Moves `old` (a file or a bot folder) to `new`; the bot's path goes from `path` to `new_path`.
	local function move(state: views.State, old: string, new: string, path: string, new_path: string, done: () -> ())
		moving = true
		io.rename(old, new, function(ok)
			moving = false
			if ok then
				moved[path], moved[new_path] = new_path, nil
				data.scores[new_path], data.scores[path] = data.scores[path], nil
				data.codes[new_path], data.codes[path] = data.codes[path], nil
				io.kv_set("scores", data.scores)
				local old_name, new_name = name_of(path), name_of(new_path)
				for rung, name in data.climbs.won do
					data.climbs.won[rung] = if name == old_name then new_name else name
				end
				for _, last in data.climbs.last do
					last.bot = if last.bot == old_name then new_name else last.bot
				end
				io.kv_set("climbs", data.climbs)
				if data.testing and data.testing.path == path then
					data.testing.path = new_path
				end
				for pane in states do
					pane.left = if pane.left == path then new_path else pane.left
					pane.right = if pane.right == path then new_path else pane.right
					pane.climber = if pane.climber == path then new_path else pane.climber
					pane.renaming = if pane.renaming == path then new_path else pane.renaming
				end
				state.problem = nil
				scan()
				done()
			else
				state.problem = "The team could not be moved."
			end
			io.save()
			io.render()
		end)
	end

	local function agent(state: views.State, path: string, request: string?)
		if not present(state, path) then
			return
		end
		local dir = botname.folder(path, own_dir)
		if dir then
			state.problem = nil
			open_agent(dir, request)
			return
		end
		-- A loose file moves into a folder of its own first.
		local file = path:sub(#own_dir + 2)
		local name, others = botname.of_entry(file), {}
		for _, entry in entries() do
			-- A move that failed left its folder empty; this one uses it.
			local left_over = entry == name and #io.list(`{own_dir}/{name}`) == 0
			if entry ~= file and not left_over then
				table.insert(others, entry)
			end
		end
		local problem = botname.problem(name, others)
		if problem then
			state.problem = `{file} needs another name first. {problem}`
			return
		end
		local own = `{own_dir}/{name}`
		io.mkdir(own)
		move(state, path, own .. "/bot.luau", path, own .. "/bot.luau", function()
			open_agent(own, request)
		end)
	end

	-- Whether an agent runs in the bot folder `dir`; a loose file has none.
	local function has_agent(dir: string?): boolean
		for _, running in data.agents do
			if dir and botname.inside(running.cwd, dir) then
				return true
			end
		end
		return false
	end

	local function rename(state: views.State, value: string)
		local path = state.renaming
		if not path or not present(state, path) then
			return
		end
		local name, dir = botname.trim(value), botname.folder(path, own_dir)
		if name == name_of(path) then
			state.problem, state.renaming = nil, nil
			return
		end
		state.problem = botname.problem(name, entries())
		if state.problem then
			return
		end
		if has_agent(dir) then
			state.problem = "Close the team's agent first, then rename it."
			return
		end
		local function renamed()
			state.renaming = nil
		end
		local new = `{own_dir}/{name}`
		if dir then
			move(state, dir, new, path, new .. "/bot.luau", renamed)
		else
			move(state, path, new .. ".luau", path, new .. ".luau", renamed)
		end
	end

	-- Puts a bot in the Trash: its folder, or the file of a loose one. The player has confirmed it.
	local function delete(state: views.State, path: string)
		if not present(state, path) then
			return
		end
		local dir = botname.folder(path, own_dir)
		if has_agent(dir) then
			state.problem = "Close the team's agent first, then delete it."
			return
		end
		moving = true
		io.trash(dir or path, function(ok)
			moving = false
			if ok then
				data.scores[path], data.codes[path] = nil, nil
				io.kv_set("scores", data.scores)
				if data.testing and data.testing.path == path then
					data.testing = nil
				end
				for pane in states do
					pane.left = if pane.left == path then nil else pane.left
					pane.right = if pane.right == path then nil else pane.right
					pane.climber = if pane.climber == path then nil else pane.climber
					pane.renaming = if pane.renaming == path then nil else pane.renaming
				end
				state.problem = nil
				scan()
			else
				state.problem = "The team could not be moved to the Trash."
			end
			io.save()
			io.render()
		end)
	end

	-- Tests the bot against the next open opponent, and so on to the last. Nothing is kept of a test that is
	-- stopped, fails or is cut off by a plugin reload.
	local function test_next(state: views.State, test: any)
		local n = #test.wins + 1
		if n > scores.open(data.beaten) then
			data.testing = nil
			data.scores[test.path] = { code = test.code, game = data.game, rungs = scores.rungs(), wins = test.wins }
			data.codes[test.path] = digest(test.path) -- its agent may have edited it meanwhile
			io.kv_set("scores", data.scores)
			return
		end
		local rung = n - #scores.PRACTICE
		local other = if rung > 0 then ladder.path(rung) else `{example_dir}/{scores.PRACTICE[n]}.luau`
		io.run_test(test.path, other, scores.GAMES, function(ok, reply)
			if data.testing ~= test then
				return
			elseif ok then
				table.insert(test.wins, reply.wins[1])
				test_next(state, test)
			else
				data.testing = nil
				state.problem = `The test stopped: {reply.error}`
				scan() -- the bot may not load any more
			end
			io.render()
		end)
	end

	local EVENTS: { [string]: (views.State, string) -> () } = {
		go = go,
		back = function(state)
			go(state, if state.screen == "match" then state.back else "menu")
		end,
		puppet = function(state, kind)
			state.puppet = kind
		end,
		left = function(state, path)
			state.left = path
		end,
		right = function(state, path)
			state.right = path
		end,
		climber = function(state, path)
			state.climber = path
		end,
		fight_with = function(state, path)
			state.left = path
			go(state, "fight")
		end,
		fight = function(state)
			local picks = views.picks(state, data)
			play(state, {
				bots = { picks.left, picks.right },
				tag = "fight",
				mine = is_own(picks.left) and not is_own(picks.right),
			}, "fight")
		end,
		test = function(state)
			local picks = views.picks(state, data)
			local left, right = picks.left, picks.right
			if left and right then
				data.codes[left], data.codes[right] = digest(left), digest(right)
				data.tested = `{data.codes[left]} {data.codes[right]}`
				io.kv_set("tested", data.tested)
				io.post("/test", { bots = { left, right }, games = TEST_GAMES }, answer())
			end
		end,
		random = function(state)
			local picks, others = views.picks(state, data), {}
			for _, bot in if data.bots then data.bots.examples else {} do
				if bot.puppets and bot.path ~= picks.right and not views.locked(data, bot.path) then
					table.insert(others, bot.path)
				end
			end
			if #others > 0 then
				state.right = others[io.random(#others)]
			end
		end,
		test_stop = function()
			io.post("/test/stop", {}, answer())
		end,
		changes = function()
			if data.update then
				io.open(data.update.changes)
			end
		end,
		update = function()
			local offer = data.update
			if not offer or offer.running then
				return
			end
			offer.running = true
			notice = "Updating…"
			-- Success reloads the plugin, which ends this one; only a failure comes back.
			io.update(offer.source, function(ok, why)
				offer.running = false
				if not ok then
					io.copy(`tern plugin install {offer.source} --force`)
					notice = `The update did not run ({why}). Its command is on your clipboard: paste it in a terminal.`
				end
				io.render()
			end)
		end,
		climb = function(state, value)
			local picks = views.picks(state, data)
			climb(state, picks.climber, tonumber(value), picks.screen)
		end,
		next = function(state)
			local match = data.snapshot.match
			climb(state, now_at(match.files[1]), ladder.rung_of(match.tag) :: number + 1, state.back)
		end,
		rematch = function(state)
			local match = data.snapshot.match
			play(state, {
				bots = { now_at(match.files[1]), now_at(match.files[2]) },
				tag = match.tag,
				mine = match.mine == 1,
				seed = if ladder.rung_of(match.tag) then ladder.SEED else nil,
			}, state.back)
		end,
		-- `value` is the replay's id and, after a space, the turn to start at.
		watch = function(state, value)
			local id, from = value:match("^(%x+) ?(%d*)$")
			if id then
				play(state, { replay = id, from = tonumber(from) }, if state.screen == "match" then state.back else state.screen)
			end
		end,
		filter = function(state, value)
			state.filter = value
			look(state)
		end,
		replay = function(state, id)
			state.replay, state.turn = id, nil
			look(state)
		end,
		turn = function(state, value)
			local _, saved = views.reel(state, data)
			if saved then
				state.replay, state.turn = saved.id, tonumber(value)
				look(state)
			end
		end,
		control = function(_, value)
			local speed = value:match("^speed=(%d)$")
			if speed then
				set_pref("speed", speed)
				io.post("/control", { speed = tonumber(speed) }, answer())
			elseif value == "skip" then
				io.post("/control", { skip = true }, answer())
			else
				io.post("/control", { paused = value == "pause" }, answer())
			end
		end,
		new_bot = new_bot,
		agent = function(state, path)
			agent(state, path)
		end,
		-- A message for the agent of a bot, which may have moved since it played. My teams says what
		-- is wrong when the agent cannot open.
		coach = function(state, value)
			local request, path = coach.parse(value)
			if not (request and path and coach.message(request)) then
				return
			end
			agent(state, now_at(path), request)
			if state.problem then
				show(state, "bots")
			end
		end,
		rename_start = function(state, path)
			state.problem, state.renaming = nil, path
			-- The check for a running agent needs a fresh list, also after a plugin reload.
			io.ask_agents()
		end,
		rename_cancel = function(state)
			state.problem, state.renaming = nil, nil
		end,
		rename = rename,
		-- The question is on show; the check for a running agent needs a fresh list.
		delete_start = function(state)
			state.problem = nil
			io.ask_agents()
		end,
		delete = delete,
		score = function(state, path)
			if not data.testing and present(state, path) then
				state.problem = nil
				local test = { path = path, code = digest(path), wins = {} }
				data.testing = test
				test_next(state, test)
			end
		end,
		score_stop = function()
			data.testing = nil
		end,
		edit = function(_, path)
			io.open(path)
		end,
		reveal = function(_, path)
			io.reveal(path)
		end,
		copy = function(_, value)
			io.copy(value)
			notice = "Copied"
		end,
		pref = function(_, value)
			local name, setting = value:match("^([%w_]+)=(.*)$")
			if name and setting then
				set_pref(name, setting)
			end
		end,
	}

	local function reset(state: views.State, armed: boolean?)
		if armed then
			io.post("/ladder/reset", {}, answer())
			set_captured(0)
			data.climbs = { won = {}, last = {} }
			io.kv_set("climbs", nil)
			local match = data.snapshot and data.snapshot.match
			erased = if match and match.state == "finished" then match.id else nil
		else
			state.reset_armed = true
		end
	end

	-- Deletes the replays that cannot be played any more.
	local function clear(state: views.State, armed: boolean?)
		if armed then
			io.post("/replays/clear", {}, answer(load_replays))
		else
			state.clear_armed = true
		end
	end

	-- How many agents work in each folder.
	local function working(agents: { views.Agent }): { [string]: number }
		local count = {}
		for _, running in agents do
			if running.state == "working" then
				count[running.cwd] = (count[running.cwd] or 0) + 1
			end
		end
		return count
	end

	-- The line at the foot of every screen; empty when there is nothing to say.
	local function foot(): string
		return if status ~= "ready" then STATUS[status] else notice or ""
	end

	return {
		-- A pane's state from what `save` returned before a reload, or a new one.
		init = function(saved: any): views.State
			local old = if type(saved) == "table" then saved else {}
			local state: views.State = {
				screen = old.screen or "menu",
				puppet = old.puppet or "tank",
				left = old.left,
				right = old.right,
				climber = old.climber,
				filter = old.filter or "all",
				replay = old.replay,
				turn = old.turn,
				back = old.back or "menu",
				drafts = 0,
			}
			states[state] = true
			return state
		end,

		save = function(state: views.State): any
			return {
				screen = state.screen,
				puppet = state.puppet,
				left = state.left,
				right = state.right,
				climber = state.climber,
				filter = state.filter,
				replay = state.replay,
				turn = state.turn,
				back = state.back,
			}
		end,

		event = function(state: views.State, ev: { ev: string, value: string })
			-- Erasing takes two clicks in a row.
			local reset_armed, clear_armed = state.reset_armed, state.clear_armed
			state.reset_armed, state.clear_armed = nil, nil
			if ev.ev == "reset" then
				reset(state, reset_armed)
			elseif ev.ev == "clear" then
				clear(state, clear_armed)
			elseif EVENTS[ev.ev] then
				EVENTS[ev.ev](state, ev.value)
			end
		end,

		model = function(state: views.State): any
			local picks = views.picks(state, data)
			local snapshot = data.snapshot
			return {
				screen = picks.screen,
				view = views.model(state, data, picks),
				match = if picks.screen == "match" then snapshot.match else nil,
				prefs = prefs,
				foot = foot(),
			}
		end,

		-- A newer version on GitHub, which the menu offers.
		offer_update = function(offer: { version: string, changes: string, source: string })
			data.update = { version = offer.version, changes = offer.changes, source = offer.source }
			io.render()
		end,

		-- Every agent Tern runs, as `{ cwd, state }`; only live ones in the bots folder count here.
		agents = function(list: { any })
			local now: { views.Agent } = {}
			for _, running in list do
				-- A missing field is Tern's JSON null, not nil.
				if type(running.cwd) == "string" and type(running.state) == "string" then
					local cwd = running.cwd:match("^(.-)/*$") :: string
					if running.state ~= "exited" and botname.inside(cwd, own_dir) then
						table.insert(now, { cwd = cwd, state = running.state })
					end
				end
			end
			table.sort(now, function(a, b)
				return if a.cwd == b.cwd then a.state < b.state else a.cwd < b.cwd
			end)
			local before = data.agents
			local changed = #now ~= #before
			for i, running in now do
				local old = before[i]
				changed = changed or old.cwd ~= running.cwd or old.state ~= running.state
			end
			if not changed then
				return
			end
			data.agents = now
			-- An agent that stopped working has probably changed its bot.
			local still = working(now)
			for cwd, count in working(before) do
				if (still[cwd] or 0) < count then
					scan()
					break
				end
			end
			io.render()
		end,

		-- The helper's newest snapshot.
		snapshot = function(snapshot: any)
			data.snapshot = snapshot
			local beaten = snapshot.ladder.beaten
			if beaten < data.captured then
				set_captured(beaten) -- started over, or the helper's record is gone
			end
			if beaten ~= data.beaten then
				data.beaten = beaten
				io.kv_set("captured", data.captured) -- the menu may only come after a restart
			end
			if not snapshot.match or snapshot.match.id == erased then
				return
			end
			remember(snapshot.match)
			local ended = if snapshot.match.state == "finished" then snapshot.match.id else nil
			if ended and ended ~= counted then
				load_replays()
			end
			counted = ended
		end,

		status = function(new: string)
			status = new
			if status == "ready" then
				io.get("/catalog", answer(function(reply)
					data.catalog = reply
				end))
				scan()
				load_replays()
			end
		end,
	}
end

return app
