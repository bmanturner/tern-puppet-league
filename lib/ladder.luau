--!strict
-- The ladder: eight bots, weakest first, beaten one after the other. They are inside the helper, which also counts the
-- beaten ones and lets nobody play freely with the others.

local ladder = {}

-- Changing the list starts every player over.
ladder.RUNGS = { "farmer", "wall", "phalanx", "rushers", "angler", "combo", "conqueror", "harpoon" }
-- The helper plays every challenge with this seed, so trying again with the same bot gives the same match.
ladder.SEED = 1

-- What the helper calls a rung's bot in place of a path.
function ladder.path(rung: number): string
	return `ladder:{ladder.RUNGS[rung]}`
end

-- The rung of the bot at `path`; nil for a file.
function ladder.rung_at(path: string?): number?
	local name = if path then path:match("^ladder:(.+)$") else nil
	return if name then table.find(ladder.RUNGS, name) else nil
end

function ladder.tag(rung: number): string
	return `ladder:{rung}`
end

-- The rung a match was played for, or nil.
function ladder.rung_of(tag: string?): number?
	local rung = if tag then tag:match("^ladder:(%d+)$") else nil
	return if rung then tonumber(rung) else nil
end

return ladder
