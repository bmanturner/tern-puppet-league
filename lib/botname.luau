--!strict
-- A bot's name is its folder's name: `<bots>/<Name>/bot.luau`. Bots from before that are loose
-- files, `<bots>/<name>.luau`. These rules read and check the names.

local LONGEST = 24

local botname = {}

function botname.trim(raw: string): string
	return raw:match("^%s*(.-)%s*$") :: string
end

-- The bot name behind an entry of the bots folder.
function botname.of_entry(entry: string): string
	return entry:match("^(.*)%.luau$") or entry
end

-- The folder of the bot at `path`; nil for a loose file.
function botname.folder(path: string, bots_dir: string): string?
	local dir = path:match("^(.*)/[^/]*$")
	return if dir ~= bots_dir then dir else nil
end

-- Whether `path` is `dir` or lies below it.
function botname.inside(path: string, dir: string): boolean
	return path == dir or path:sub(1, #dir + 1) == dir .. "/"
end

-- Why `name` cannot be used, or nil when it can. `entries` are the names in the bots folder; upper
-- and lower case count as the same, as they do on a Mac's disk.
function botname.problem(name: string, entries: { string }): string?
	if name == "" then
		return "Type a name first."
	elseif #name > LONGEST then
		return `Use at most {LONGEST} characters.`
	elseif not name:find("^[A-Za-z0-9 _%-]+$") then
		return "Use only the letters A to Z, digits, spaces, - and _."
	elseif not name:find("^[A-Za-z0-9]") then
		return "Start the name with a letter or a digit."
	end
	for _, entry in entries do
		if botname.of_entry(entry):lower() == name:lower() then
			return `You already have a team called {botname.of_entry(entry)}.`
		end
	end
	return nil
end

return botname
