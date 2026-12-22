-- Diver: three puppets move together and hunt one enemy puppet at a time, a ranger before anybody else.
-- The tank runs the prey down while the assassin trails out of reach; stun and leap then land together.
-- A dive is almost never called off. Openings go into the tower and the base; otherwise they farm or rest.
puppets = { "assassin", "tank", "healer" }

local COMMIT, BREAK = 0.95, 0.1 -- odds at which a dive starts and is called off: turning back loses more than going on
local STICK = 2 -- how much better another prey must be to change to it
local OPENING = 1 -- what razing a building is worth, in damage per turn

local diving = false
local RANGER = 6 -- how much more a ranger is worth than its damage: free to shoot from afar, it decides every fight
local focus -- id of the prey
local resting = {} -- puppet id -> true while it heals at the base
local seen = {} -- enemy puppet id -> where it was last turn

local function rate(unit)
	return if unit.attack_every and unit.attack_every > 0 then unit.damage / unit.attack_every else 0
end

local function burst(puppet)
	return if puppet.ability.ready_in <= 10 then puppet.ability.power else 0
end

local function total(units, place, reach, measure)
	local sum = 0
	for _, unit in units do
		if unit:distance(place) < reach then
			sum += measure(unit)
		end
	end
	return sum
end

-- What a group can deal before it is gone, when its softest members fall first.
local function strength(units, place, reach, support, taken)
	local order = table.clone(units)
	table.sort(order, function(a, b)
		return rate(a) * b.hp > rate(b) * a.hp
	end)
	local health, sum = -taken, 0
	for _, unit in order do
		if unit:distance(place) < reach then
			health += unit.hp
			sum += rate(unit) * math.max(0, health)
		end
	end
	return sum + support * math.max(0, health)
end

-- Above 1 when our side should win a fight around the target.
local function odds(game, team, target)
	local function support(soldiers, tower)
		local fire = total(soldiers, target, 350, rate) / 2
		return if tower and tower:in_range(target) then fire + rate(tower) else fire
	end
	local ours, theirs = support(game.soldiers, game.tower), support(game.enemy_soldiers, game.enemy_tower)
	return strength(team, target, 900, ours, total(game.enemy_puppets, target, 700, burst))
		/ math.max(1, strength(game.enemy_puppets, target, 700, theirs, total(team, target, 900, burst)))
end

-- Turns until a puppet can hit a unit, seen from how that unit moved last turn.
local function way(puppet, foe)
	local gap = puppet:distance(foe) - puppet.range
	if gap > 0 and foe.kind == "assassin" then
		return 60 -- as fast as we are: only a prey while it stays in reach
	end
	local old, flight = seen[foe.id], 0
	if old then
		local before = math.sqrt((puppet.x - old.x) ^ 2 + (puppet.y - old.y) ^ 2) - puppet.radius - foe.radius
		flight = math.max(0, puppet:distance(foe) - before)
	end
	return math.max(0, gap) / math.max(2, puppet.speed - flight)
end

-- The prey: the most danger removed for the time it costs. A building counts once we stand before it.
local function pick(game, team, building)
	local list = game.enemy_puppets
	if total(team, building, 400, rate) > 0 then
		-- Whoever is too far to defend it does not call us back.
		list = { building }
		for _, foe in game.enemy_puppets do
			if foe:distance(building) < 900 then
				table.insert(list, foe)
			end
		end
	end
	local best, best_score
	for _, foe in list do
		local fire, work = 0, foe.hp
		for _, puppet in team do
			fire += rate(puppet)
			work += rate(puppet) * way(puppet, foe) - (if puppet.kind == "healer" then 0 else burst(puppet))
		end
		local danger = rate(foe) + (if foe.ability then foe.ability.power / 100 else OPENING)
		if foe.kind == "ranger" then
			danger *= RANGER
		end
		local score = danger * fire / math.max(50, work) * (if foe.id == focus then STICK else 1)
		if not best or score > best_score then
			best, best_score = foe, score
		end
	end
	return best
end

-- The assassin trails out of reach until the tank has caught the prey, so that both strike at once.
local function trails(game, puppet, prey)
	local tank
	for _, friend in game.puppets do
		tank = if friend.kind == "tank" then friend else tank
	end
	return puppet.kind == "assassin"
		and tank
		and prey.kind == "ranger"
		and prey.hp > puppet.ability.power + puppet.damage
		and tank:distance(prey) > (if tank.ability.ready_in == 0 then tank.ability.range + 40 else tank.range + 60)
		and puppet:distance(prey) > puppet.range
		and tank:distance(puppet) < 800
end

local function strike(game, puppet, prey)
	-- One more step and the tank can stun the runner, which is worth more than a hit now.
	local stuns = puppet.kind == "tank" and puppet.ability.ready_in == 0 and prey.kind == "ranger" and puppet:distance(prey) < puppet.ability.range + 40
	if trails(game, puppet, prey) then
		local near = puppet:weakest(puppet:targets(game.enemy_puppets))
		if near and puppet.attack_in == 0 then
			puppet:attack(near)
		elseif puppet:distance(prey) > prey.range + 55 then
			puppet:move_to(prey)
		else
			puppet:move_away(prey)
		end
	elseif puppet.kind ~= "healer" and puppet:can_use_ability(prey) and (puppet.kind == "assassin" or prey.stunned_for <= 1) then
		puppet:use_ability(prey)
	elseif puppet.attack_in > 0 or stuns then
		-- The healer runs between its shots, the others stick to the prey.
		local chaser = puppet:nearest(game.enemy_puppets)
		if puppet.kind == "healer" and chaser and puppet:distance(chaser) < 250 then
			puppet:move_away(chaser)
		else
			puppet:move_to(prey)
		end
	elseif puppet:distance(prey) > puppet.range + puppet.speed then
		-- Still on the way: a ready attack should not go to waste.
		puppet:attack(puppet:weakest(puppet:targets(game.enemy_puppets)) or puppet:targets()[1] or prey)
	else
		puppet:attack(prey)
	end
end

local function mend(game, puppet)
	local best
	for _, friend in game.puppets do
		local useful = friend.max_hp - friend.hp >= puppet.ability.power and puppet:can_use_ability(friend)
		if useful and (not best or friend.hp / friend.max_hp < best.hp / best.max_hp) then
			best = friend
		end
	end
	puppet:use_ability(best)
	return best ~= nil
end

local function farm(game, puppet)
	local front = (game.tower or game.base).x
	for _, soldier in game.soldiers do
		front = if #game.puppets >= #game.enemy_puppets then math.max(front, soldier.x) else front
	end
	local danger, soldier = puppet:nearest(game.enemy_puppets), puppet:nearest(game.enemy_soldiers)
	local prey = puppet:last_hits()[1] or puppet:weakest(puppet:targets())
	if not puppet:safe_from_tower() or (danger and danger:in_range(puppet, 80) and puppet.x > 700) then
		puppet:retreat()
	elseif prey and puppet.attack_in == 0 then
		puppet:attack(prey)
	elseif soldier and math.abs(soldier.x - front) < 350 and puppet.kind ~= "healer" then
		puppet:attack(soldier)
	else
		puppet:move_to(front - (if puppet.kind == "healer" then 350 else 150), 450)
	end
end

function tick(game)
	local building = game.enemy_tower or game.enemy_base
	local team, contact = {}, false
	for _, puppet in game.puppets do
		if puppet.hp < puppet.max_hp * 0.3 then
			resting[puppet.id] = true
		elseif puppet.hp > puppet.max_hp * 0.8 then
			resting[puppet.id] = nil
		end
		if diving or not resting[puppet.id] then
			table.insert(team, puppet)
			contact = contact or #puppet:threats(game.enemy_puppets) > 0
		end
	end
	local prey = pick(game, team, building)
	focus = prey and prey.id
	local lead = game.base.hp - game.enemy_base.hp
	if lead == 0 then
		lead = (if game.tower then game.tower.hp else 0) - (if game.enemy_tower then game.enemy_tower.hp else 0)
	end
	-- Behind with little time left, any odds will do. In contact, only hopeless odds turn us away.
	local needed = if lead <= 0 and game.turns_left < 400 then 0 elseif diving or contact then BREAK else COMMIT
	-- A prey this close to death is worth finishing at any odds.
	local chaser = prey and prey:nearest(team)
	if chaser and prey.kind ~= "tower" and prey.hp <= 2 * chaser.damage and chaser:distance(prey) < 200 then
		needed = 0
	end
	diving = #team > 0 and (not prey or odds(game, team, prey) >= needed)

	for _, puppet in game.puppets do
		if puppet.kind == "healer" and mend(game, puppet) then
			continue
		elseif diving and prey and puppet:distance(building) < 700 and puppet:distance(prey) > 250 then
			puppet:attack(building)
		elseif not diving and resting[puppet.id] then
			puppet:retreat()
		elseif not diving then
			farm(game, puppet)
		elseif prey and (puppet:distance(prey) < 900 or prey.x < building.x - 700) then
			strike(game, puppet, prey)
		else
			puppet:attack(building)
		end
	end
	for _, foe in game.enemy_puppets do
		seen[foe.id] = foe
	end
end
