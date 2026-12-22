--!strict
-- Finds or starts the helper program and keeps one stream of match state open to it.
--
-- The helper outlives a plugin reload, so the plugin talks to it over local HTTP: the callbacks of
-- a spawned child's pipes are gone after a reload, while the child is not.

local ndjson = require("./ndjson")

local HELPER = "bin/puppet-helper"
-- The helper version this plugin talks to; one of another version is replaced.
local VERSION = "0.10.0"
local START_POLL_MS = 300
local START_TRIES = 10
local RECONNECT_MS = 500

export type Status = "connecting" | "ready" | "missing-helper" | "helper-failed"
export type Answer = (ok: boolean, data: any) -> ()
export type Client = {
	connect: () -> (),
	get: (path: string, cb: Answer) -> (),
	post: (path: string, body: any, cb: Answer) -> (),
}

local helper = { VERSION = VERSION }

-- `wanted` says whether anyone still looks at the state: once not, the stream closes, and the
-- helper ends by itself a little later.
function helper.new(on_snapshot: (any) -> (), on_status: (Status) -> (), wanted: () -> boolean): Client
	local active = false -- a stream is open or being opened
	local tries = 0 -- attempts left to reach a helper just started

	-- The running helper's port and token, from the file it writes.
	local function address(): any
		local ok, info = pcall(function()
			return tern.json.decode(tern.fs.read(tern.plugin.data .. "/helper.json") :: string)
		end)
		return if ok and type(info) == "table" and info.port and info.token then info else nil
	end

	local open: () -> ()

	local function retry(ms: number)
		tern.timer(ms, function()
			if wanted() then
				open()
			else
				active = false
			end
		end)
	end

	local function start()
		if not tern.fs.exists(HELPER) then
			active = false
			on_status("missing-helper")
			return
		end
		tries = START_TRIES
		tern.process.spawn({ HELPER, "serve", "--data-dir", tern.plugin.data }, {
			cwd = ".",
			exit = function(result)
				if result.status ~= 0 then
					tern.log.warn(`helper ended with status {result.status}: {result.stderr}`)
				end
			end,
		})
		retry(START_POLL_MS)
	end

	-- No helper answered: start one, or keep waiting for the one just started.
	local function unreachable()
		if tries == 0 then
			start()
		elseif tries == 1 then
			tries = 0
			active = false
			on_status("helper-failed")
		else
			tries -= 1
			retry(START_POLL_MS)
		end
	end

	open = function()
		local info = address()
		if not info then
			unreachable()
			return
		elseif info.version ~= VERSION then
			-- Left running by an earlier version of the plugin.
			if tries == 0 then
				tern.process.run({ "kill", tostring(info.pid) }, function() end)
			end
			unreachable()
			return
		end
		local buffer, heard = "", false
		tern.fetch(`http://127.0.0.1:{info.port}/stream`, {
			headers = { ["x-token"] = info.token },
			timeout_ms = 3600000,
			stream = function(chunk)
				local lines
				buffer, lines = ndjson.feed(buffer, chunk)
				-- Each line is the whole state, so only the newest matters.
				local newest = lines[#lines]
				if newest then
					local ok, snapshot = pcall(tern.json.decode, newest)
					if ok then
						if not heard then
							heard = true
							tries = 0
							on_status("ready")
						end
						on_snapshot(snapshot)
					else
						tern.log.warn(`helper sent a line that is not JSON: {snapshot}`)
					end
				end
				return wanted()
			end,
		}, function()
			if not wanted() then
				active = false
			elseif heard then
				on_status("connecting")
				retry(RECONNECT_MS)
			else
				unreachable()
			end
		end)
	end

	local function request(method: string, path: string, body: any, cb: Answer)
		local info = address()
		if not info then
			cb(false, { error = "the helper is not running" })
			return
		end
		tern.fetch(`http://127.0.0.1:{info.port}{path}`, {
			method = method,
			headers = { ["x-token"] = info.token, ["content-type"] = "application/json" },
			body = if body then tern.json.encode(body) else nil,
		}, function(result)
			local ok, data = pcall(tern.json.decode, result.body)
			cb(result.status == 200, if ok and type(data) == "table" then data else { error = result.error })
		end)
	end

	return {
		connect = function()
			if not active then
				active = true
				tries = 0
				on_status("connecting")
				open()
			end
		end,

		get = function(path, cb)
			request("GET", path, nil, cb)
		end,

		post = function(path, body, cb)
			request("POST", path, body, cb)
		end,
	}
end

return helper
