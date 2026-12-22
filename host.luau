--!strict
-- Puppet League, host half: connects the panes, the helper and Tern to lib/app, which decides
-- everything. All match state lives in the helper, so a plugin reload loses nothing.

local app = require("./lib/app")
local helper = require("./lib/helper")
local update = require("./lib/update")

local LINUX = tern.runtime.os == "linux"

local blocks: { [any]: BlockCx } = {}
local acting: BlockCx? = nil -- the pane whose event is being handled
local acting_window: string? = nil -- the window that sent the event

-- Sends the window half (window.luau) a request: only it can see and open agents.
local function ask_window(request: string)
	(acting :: BlockCx):open("tern-puppet-league://" .. request, { window = acting_window })
end

local function render()
	for _, cx in blocks do
		cx:render()
	end
end

local client: helper.Client

local game = app.new({
	post = function(path, body, cb)
		client.post(path, body, cb)
	end,
	get = function(path, cb)
		client.get(path, cb)
	end,
	list = tern.fs.list,
	read = tern.fs.read,
	write = tern.fs.write,
	exists = tern.fs.exists,
	mkdir = tern.fs.mkdir,
	rename = function(old, new, done)
		local cx, window = acting, acting_window
		tern.process.run({ "mv", "-n", old, new }, function()
			-- What follows still belongs to the pane that asked.
			acting, acting_window = cx, window
			-- `mv -n` also succeeds when it moved nothing.
			done(tern.fs.exists(new) and not tern.fs.exists(old))
		end)
	end,
	trash = function(path, done)
		local cx, window = acting, acting_window
		-- `run` raises when a program is missing; `env` only fails, and the bot is still there.
		local command = if LINUX then { "/usr/bin/env", "gio", "trash", path } else { "/usr/bin/env", "/usr/bin/trash", path }
		tern.process.run(command, function()
			acting, acting_window = cx, window
			done(not tern.fs.exists(path))
		end)
	end,
	kv_get = tern.kv.get,
	kv_set = tern.kv.set,
	open = function(path)
		(acting :: BlockCx):open(path)
	end,
	copy = function(text)
		(acting :: BlockCx):copy(text)
	end,
	reveal = function(path)
		local folder = path:match("^(.*)/") :: string
		local command = if LINUX then { "/usr/bin/env", "xdg-open", folder } else { "open", "-R", path }
		tern.process.run(command, function() end)
	end,
	agent = function(dir, request)
		local function encode(text: string): string
			return (text:gsub("[^%w%-%._~]", function(char: string): string
				return string.format("%%%02X", char:byte())
			end))
		end
		local message = if request then `&coach={encode(request)}` else ""
		ask_window(`agent/{(acting :: BlockCx).pane}?dir={encode(dir)}{message}`)
	end,
	ask_agents = function()
		ask_window("agents")
	end,
	random = function(n)
		return math.random(n)
	end,
	run_test = function(bot, other, games, cb)
		local argv = { "bin/puppet-helper", "test", bot, other, "--games", tostring(games), "--seed", "1" }
		-- Where the helper keeps which of the ladder's bots are beaten.
		table.insert(argv, "--data-dir")
		table.insert(argv, tern.plugin.data)
		tern.process.run(argv, { cwd = ".", timeout_ms = 120_000 }, function(result)
			if result.status == 0 then
				cb(true, tern.json.decode(result.stdout))
			else
				-- "side 1: …" when the bot does not load
				local why = result.stderr:gsub("^side 1: ", ""):gsub("%s+$", "")
				cb(false, { error = if result.timed_out then "it took too long" else why })
			end
		end)
	end,
	update = function(source, done)
		-- The daemon's PATH may lack the `tern` command; these are where Tern puts it.
		local cx, window = acting, acting_window
		local home = tern.getenv("HOME") or ""
		local path = `{tern.getenv("PATH") or "/usr/bin:/bin"}:/Applications/Tern.app/Contents/MacOS:{home}/.local/bin:/usr/local/bin:/opt/homebrew/bin`
		tern.process.run(
			{ "/usr/bin/env", "tern", "plugin", "install", source, "--force" },
			{ env = { PATH = path }, timeout_ms = 180_000 },
			function(result)
				-- What follows still belongs to the pane that asked.
				acting, acting_window = cx, window
				local why = if result.timed_out then "it took too long" else result.stderr:match("[^\n]+") or "it failed"
				done(result.status == 0, why)
			end
		)
	end,
	render = render,
	save = function()
		for _, cx in blocks do
			cx:save()
		end
	end,
	plugin_dir = tern.plugin.dir,
	data_dir = tern.plugin.data,
	version = helper.VERSION,
})

client = helper.new(function(snapshot)
	game.snapshot(snapshot)
	render()
end, function(status)
	game.status(status)
	render()
end, function()
	return next(blocks) ~= nil
end)

-- Offers a newer version, when this copy came from GitHub. GitHub is asked at most once a day.
local function check_for_update()
	local record = tern.plugin.dir .. "/.tern-origin.json"
	if not tern.fs.exists(record) then
		return
	end
	local ok, parsed = pcall(tern.json.decode, tern.fs.read(record))
	local origin = if ok then update.origin(parsed) else nil
	local own = update.version(tern.fs.read(tern.plugin.dir .. "/plugin.toml"))
	if not (origin and own) then
		return
	end
	local function offer(latest: string?)
		if latest and update.newer(latest, own :: string) then
			game.offer_update({ version = latest, changes = origin.changes, source = origin.source })
		end
	end
	local known = tern.kv.get("update")
	local now = os.time()
	if type(known) == "table" and type(known.at) == "number" and now - known.at < update.EVERY then
		offer(known.latest)
		return
	end
	tern.fetch(origin.manifest, { timeout_ms = 15_000 }, function(result)
		local latest = if result.status == 200 then update.version(result.body) else nil
		-- Offline, try again at the next start; a private or moved repository answers 404 for a day.
		if result.status == 200 or result.status == 404 then
			tern.kv.set("update", { at = now, latest = latest })
		end
		offer(latest)
	end)
end
check_for_update()

-- The window half reports the running agents.
tern.on("message", function(ev: HostMessage): any
	game.agents(ev.data.agents)
	return true
end)

tern.block.define("arena", {
	init = function(cx, _args, saved)
		blocks[cx.pane] = cx
		client.connect()
		return game.init(saved)
	end,

	save = game.save,
	model = game.model,

	unmount = function(_, cx)
		blocks[cx.pane] = nil
	end,

	event = function(state, ev, cx)
		acting, acting_window = cx, ev.window
		game.event(state, ev)
		render()
		cx:save()
	end,

	title = function()
		return "Puppet League"
	end,
})
