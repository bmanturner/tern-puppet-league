--!strict
-- What a puppet page says. Every number on it comes from the helper's catalog.

local text = require("./text")

local WORDS: { [string]: { role: string, good: string, weak: string } } = {
	tank = {
		role = "Front line. The most health, and its slam stuns.",
		good = "Taking hits, holding enemies in place",
		weak = "Catching ranged puppets",
	},
	ranger = {
		role = "Long range. Starts weak and gains the most per level.",
		good = "Damage from behind the others, late in the match",
		weak = "Anything that reaches it",
	},
	healer = {
		role = "Keeps the others alive.",
		good = "Long fights",
		weak = "Fighting alone",
	},
	assassin = {
		role = "The fastest puppet. Leaps onto a target.",
		good = "Catching a weak puppet",
		weak = "Long fights next to a tank",
	},
	mage = {
		role = "Hits a whole group at once. Fragile.",
		good = "Enemies that stand close together, clearing soldiers",
		weak = "A single enemy, anything that reaches it",
	},
	catcher = {
		role = "Pulls an enemy out of its team.",
		good = "Catching puppets that stand without cover",
		weak = "Fighting alone, enemies who hide behind soldiers or a tank",
	},
}

-- What each ability does and on whom the training ground shows it. A blast is shown on soldiers.
type Ability = { says: (power: number, ability: any, stun: string) -> string, target: string?, list: string? }
local ABILITIES: { [string]: Ability } = {
	slam = {
		target = "assassin",
		says = function(power, _, stun)
			return `{power} damage to an enemy right beside it, which is stunned for {stun}.`
		end,
	},
	power_shot = {
		target = "tank",
		says = function(power)
			return `{power} damage to one enemy, from far away.`
		end,
	},
	mend = {
		target = "tank",
		says = function(power)
			return `Gives {power} health to a puppet of your team, or to itself.`
		end,
	},
	leap = {
		target = "ranger",
		says = function(power)
			return `Jumps to an enemy and deals {power} damage.`
		end,
	},
	blast = {
		list = "game.enemies",
		says = function(power, ability)
			return `{power} damage to an enemy and to every other one within {ability.radius} of it.`
		end,
	},
	hook = {
		target = "healer",
		says = function(power, _, stun)
			return `{power} damage to the first enemy in line, which is pulled in and stunned for {stun}.`
		end,
	},
}

local puppets = {}

local function ordinal(n: number): string
	return `{n}{({ "st", "nd", "rd" })[n] or "th"}`
end

-- Lines for the top of the loop over the bot's puppets. They do nothing for the other puppets, whose ability needs
-- another target or is not ready.
local function code(ability: any): string
	if ability.name == "mend" then
		return "local friend = puppet:weakest(game.puppets)\n"
			.. "if friend.hp < friend.max_hp and puppet:can_use_ability(friend) then puppet:use_ability(friend) continue end"
	end
	return `local foe = puppet:nearest({ABILITIES[ability.name].list or "game.enemy_puppets"})\n`
		.. "if puppet:can_use_ability(foe) then puppet:use_ability(foe) continue end"
end

-- A number of the puppet at every level, compared with the same number of the others.
local function stat(label: string, puppet: any, catalog: any, of: (puppet: any, level: number) -> number): any
	local most = 0
	for _, other in catalog.puppets do
		most = math.max(most, of(other, catalog.max_level))
	end
	local levels = {}
	for level = 1, catalog.max_level do
		local value, rank, others = of(puppet, level), 1, {}
		for _, other in catalog.puppets do
			if other ~= puppet then
				local theirs = of(other, level)
				table.insert(others, theirs / most)
				if theirs > value then
					rank += 1
				end
			end
		end
		local gain = if level > 1 then value - of(puppet, level - 1) else 0
		levels[level] = {
			value = tostring(value),
			gain = if gain > 0 then `+{gain}` else "",
			rank = `{ordinal(rank)} of {#catalog.puppets}`,
			part = value / most,
			others = others,
		}
	end
	return { label = label, levels = levels }
end

function puppets.page(puppet: any, catalog: any): any
	local words, ability = WORDS[puppet.kind], puppet.ability
	local about = ABILITIES[ability.name]
	local health = {}
	for _, other in catalog.puppets do
		health[other.kind] = other.health
	end
	local function seconds(turns: number): string
		return `{string.format("%.1f", turns / catalog.turns_per_second):gsub("%.0$", "")} s`
	end
	local stun = ability.stun
	local hits, does = {}, {}
	for level = 1, catalog.max_level do
		hits[level] = `{puppet.damage[level]} damage to one enemy.`
		does[level] = about.says(ability.power[level], ability, seconds(stun))
	end
	return {
		kind = puppet.kind,
		name = text.cap(puppet.kind),
		role = words.role,
		good = words.good,
		weak = words.weak,
		code = code(ability),
		-- For the training ground (art/drill.luau). `pull` is for how many ticks a hook holds its target before the stun.
		moves = {
			{
				id = "attack",
				name = "Attack",
				pace = `every {seconds(puppet.interval)}`,
				says = hits,
				power = puppet.damage,
				range = puppet.range,
				every = puppet.interval,
				target = "tank",
				health = health.tank,
				stun = 0,
				pull = 0,
			},
			{
				id = ability.name,
				name = text.cap(ability.name),
				pace = `every {seconds(ability.cooldown)}`,
				says = does,
				power = ability.power,
				range = ability.range,
				every = ability.cooldown,
				radius = ability.radius,
				target = about.target,
				health = if about.target then health[about.target] else nil,
				heals = ability.name == "mend" or nil,
				stun = stun,
				pull = if ability.name == "hook" then 10 else 0,
			},
		} :: { any },
		stats = {
			stat("Health", puppet, catalog, function(of, level)
				return of.health[level]
			end),
			stat("Damage", puppet, catalog, function(of, level)
				return of.damage[level]
			end),
			stat("Speed", puppet, catalog, function(of)
				return of.speed
			end),
			stat("Reach", puppet, catalog, function(of)
				return of.range
			end),
		},
	}
end

-- The longest range of all: the training ground makes room for it.
function puppets.reach(catalog: any): number
	local most = 0
	for _, puppet in catalog.puppets do
		most = math.max(most, puppet.range, puppet.ability.range)
	end
	return most
end

return puppets
