--!strict
-- Puppet League, host half: connects the panes, the helper and Tern to lib/app, which decides
-- everything. All match state lives in the helper, so a plugin reload loses nothing.

local app = require("./lib/app")
local helper = require("./lib/helper")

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
