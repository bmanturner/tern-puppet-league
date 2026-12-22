--!strict
-- What the game says to a team's agent on the player's behalf. Each message is about how to work,
-- never about how to play: the plan is the player's, and finding out what works is the agent's.
--
-- Only a request travels to the window, `kind|hash`, and the window writes the message from it, so a
-- crafted link cannot make an agent read text of its own choosing.

local coach = {}

-- A request: its kind, and the id of a saved match or "".
function coach.request(kind: string, hash: string?): string
	return `{kind}|{hash or ""}`
end

-- What a coach button sends: a request and the bot's path.
function coach.value(kind: string, path: string, hash: string?): string
	return `{coach.request(kind, hash)}|{path}`
end

-- The request and the bot's path in a coach button's value.
function coach.parse(value: string): (string?, string?)
	local request, path = value:match("^(%a+|%x*)|(.+)$")
	return request, path
end

-- The message for a request; nil for one the game does not send.
function coach.message(request: string): string?
	local kind, hash = request:match("^(%a+)|(%x*)$")
	if kind == "start" then
		return "I just created this team. Read AGENTS.md and NOTES.md. Find out what I know about the game first, explain what I need, then ask me how it should fight before you write any code."
	elseif kind == "review" then
		local match = if hash ~= "" and #(hash :: string) <= 32
			then `the saved match \`{hash}.json\``
			else "this team's newest saved match"
		return `Review {match} (see "Saved matches" in AGENTS.md). Tell me in a few lines where it turned and what you think caused it, then propose one change and wait for my OK.`
	elseif kind == "test" then
		return "Run the gauntlet, compare it with the last result in NOTES.md, and tell me in a few lines what got better and what got worse."
	elseif kind == "plan" then
		return "In a few plain sentences: what is this team's plan right now, how is it doing, and what are you least sure about?"
	end
	return nil
end

return coach
