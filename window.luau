--!strict
-- Puppet League, window half: the palette command that opens the arena, and the AI agents that work
-- on the player's bots. Only this half sees agents and opens panes, so the host half asks for both
-- by opening `tern-puppet-league://` links.

local coach = require("./lib/coach")

local ARENA = tern.plugin.id .. ".arena"

tern.command({
	id = "open",
	title = "Puppet League: Open arena",
	run = function(cx)
		cx:new_block(ARENA, nil, "beside")
	end,
})

-- Tells the host half which agents run where.
local function send_agents(cx: WindowCx)
	local agents = {}
	for _, agent in cx.agents:list() do
		table.insert(agents, { cwd = agent.cwd, state = agent.state })
	end
	-- A lost report needs no answer: the next change sends the whole list again.
	pcall(function()
		cx.hosts:send(nil, { agents = agents }):next(function() end)
	end)
end

for _, name in { "agent_state", "agent_finished", "pane_closed" } do
	tern.on(name, function(_ev: any, cx: WindowCx)
		send_agents(cx)
	end)
end

local function is_arena(cx: WindowCx, pane: number?): boolean
	local info = if pane then cx.session:pane(pane) else nil
	return info ~= nil and info.kind == "plugin" and info.block == ARENA
end

-- Shows the agent that already runs in `dir`, or opens one beside the arena `pane`, and gives it
-- `say`, a message from the player, if there is one.
local function show_agent(cx: WindowCx, pane: number, dir: string, say: string?)
	for _, agent in cx.agents:list() do
		if agent.state ~= "exited" and agent.cwd == dir then
			cx.layout:focus(agent.pane)
			if say then
				local ok = pcall(function()
					cx.agents:ask(agent.pane, say)
				end)
				if not ok then
					cx:toast("error", "The message could not be sent", "Your agent may still have one waiting.")
				end
			end
			return
		end
	end
	local command = cx.settings:get("agent_command")
	if type(command) ~= "string" or command == "" then
		command = "omp"
	end
	local ok, opened = pcall(function(): number?
		if say then
			-- A new agent opens beside the focused pane; the message waits until it can take it.
			cx.layout:focus(pane)
			return cx.agents:start({ prompt = say, cwd = dir, command = command, how = "split" })
		end
		return cx.layout:split(pane, "right", { cwd = dir, command = command }, { focus = true })
	end)
	if not ok or opened == nil then
		cx:toast("error", "The agent could not be opened", if ok then nil else tostring(opened))
	end
end

local function decode(encoded: string): string
	return (encoded:gsub("%%(%x%x)", function(hex: string): string
		return string.char(tonumber(hex, 16) :: number)
	end))
end

tern.route.link(function(link: LinkRequest, cx: WindowCx): RouteDecision?
	local request = link.url:match("^tern%-puppet%-league://(.*)$")
	if not request then
		return nil
	end
	if request == "agents" then
		send_agents(cx)
		return { handled = true }
	end
	local pane, encoded, rest = request:match("^agent/(%d+)%?dir=([^&]+)(.*)$")
	if pane and encoded then
		local asked = rest:match("^&coach=(.+)$")
		-- Any page or terminal can hold such a link; only one that names an open arena counts. A remote
		-- host numbers its panes differently, so there the pane the link came from decides.
		local named = tonumber(pane)
		local arena = if is_arena(cx, named) then named elseif is_arena(cx, link.pane) then link.pane else nil
		if arena then
			show_agent(cx, arena, decode(encoded), if asked then coach.message(decode(asked)) else nil)
		else
			cx:toast("error", "The agent could not be opened", "Its Puppet League pane is not in this window.")
		end
	end
	return { handled = true }
end)
