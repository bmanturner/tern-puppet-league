-- As soon as all three are fit they push as one pack, tank first, and nobody turns back before all are dead or
-- unfit: at a building they hit it, whoever shoots at them, and only answer two melee puppets at once. In between they
-- compare the health and damage of both sides around the front, and fight, or take last hits near their soldiers.
puppets = { "tank", "ranger", "assassin" }

-- Walking home and healing takes longer than coming back from the dead, so nobody leaves an attack.
local REST_BELOW, REST_UNTIL = 0.15, 0.4
local BRAVE, SCARED = 1, 0.5 -- strength ratio that starts an attack, and below which it stops
local CHASE = 60 -- turns a puppet may cost; dearer ones are left alone for the tower
local LAST = 0.7 -- share of its expected life a team may plan for a siege
local resting = {} -- puppet id -> true
local attacking = false
local pushing = false -- all three went, and somebody is still fit

local function rate(unit)
	return if unit.damage > 0 then unit.damage / unit.attack_every else 0
end

-- Health and damage per turn of all units near `spot`. Soldiers are poor cover for puppets, so their health counts less.
local function strength(lists, spot, reach)
	local health, damage = 0, 0
	for _, list in lists do
		for _, unit in list do
			if math.abs(unit.x - spot) <= reach then
				health += if unit.kind == "tower" then 0 elseif unit.ability then unit.hp else unit.hp * 0.3
				damage += rate(unit)
				if unit.ability and unit.ability.ready_in < 20 then
					damage += unit.ability.power / 40
				end
			end
		end
	end
	return health, damage
end

-- Damage per turn of the team members, but for `except`, that are at `foe` or nearly there.
local function pressure(team, foe, except)
	local damage = 0
	for _, mate in team do
		damage += if mate ~= except and mate:in_range(foe, 250) then rate(mate) else 0
	end
	return damage
end

-- The target that dies soonest, walk included. It may run: only the difference in speed closes the gap.
local function best(puppet, list, team)
	local pick, least = nil, CHASE
	for _, foe in list do
		local walk = math.max(0, puppet:distance(foe) - puppet.range) / math.max(4, puppet.speed - foe.speed * 0.6)
		local turns = walk + foe.hp / (pressure(team, foe) + rate(puppet))
		if turns < least then
			pick, least = foe, turns
		end
	end
	return pick
end

-- Prefers a kill, then `prey`. The assassin leaps only where somebody of the team can join in.
local function use_ability(puppet, foes, prey, team)
	local pick
	for _, foe in foes do
		if puppet:can_use_ability(foe) then
			local kills = foe.hp <= puppet.ability.power
			local fine = puppet.kind ~= "assassin" or #team < 2 or pressure(team, foe, puppet) > 0
			if (kills or fine) and (not pick or kills or foe == prey) then
				pick = foe
			end
		end
	end
	puppet:use_ability(pick)
	return pick ~= nil
end

local function fight(puppet, game, team, siege)
	local near = {}
	for _, foe in game.enemy_puppets do
		if puppet:distance(foe) < 700 then
			table.insert(near, foe)
		end
	end
	local building = game.enemy_tower or game.enemy_base
	-- A push goes for the building whoever shoots, but answers two melee puppets at once.
	local brawlers = 0
	for _, foe in near do
		brawlers += if foe.range < 200 and puppet:distance(foe) < 350 then 1 else 0
	end
	if (siege or pushing and brawlers < 2) and puppet:in_range(building, 400) then
		return puppet:attack(building)
	end
	local prey = best(puppet, near, team)
	if use_ability(puppet, near, prey, team) then
		return
	end
	if puppet.attack_in == 0 then
		local in_reach = best(puppet, puppet:targets(near), team)
		local soldier = puppet:last_hits()[1]
		local target = in_reach or soldier or (puppet:in_range(building) and building)
		if target then
			return puppet:attack(target)
		end
	end
	-- The fast ones wait for the slow, so that everybody arrives at once.
	if not prey or puppet:distance(prey) > puppet.range + 150 then
		for _, mate in team do
			local lead = puppet.x - mate.x
			if lead > (if puppet.kind == "assassin" and mate.kind == "tank" then -200 else 250) and lead < 900 then
				return puppet:move_to(puppet.x - 10, puppet.y)
			end
		end
	end
	-- Do not run past the building after somebody who flees.
	if prey and (puppet:distance(prey) < puppet.range + 100 or not puppet:in_range(building, 150)) then
		return puppet:attack(prey)
	end
	-- Clear the soldiers on the way, unless the others are already at the building.
	local soldier = puppet:nearest(game.enemy_soldiers)
	local arrived = puppet:in_range(building, 100)
	for _, mate in team do
		arrived = arrived or mate:in_range(building, 100)
	end
	if not arrived and puppet.attack_in > 0 and puppet:threats(near)[1] then
		return puppet:retreat() -- shot at by somebody it cannot catch
	end
	puppet:attack(if soldier and not arrived and puppet:in_range(soldier, 60) then soldier else building)
end

local function farm(puppet, game, x, team)
	if use_ability(puppet, puppet:targets(game.enemy_puppets), nil, team) then
		return
	end
	local spare = puppet:weakest(puppet:targets(game.enemy_soldiers))
	local target = puppet:last_hits()[1] or puppet:weakest(puppet:targets(game.enemy_puppets)) or spare
	if puppet.attack_in == 0 and target then
		return puppet:attack(target)
	end
	local soldier = puppet:weakest(game.enemy_soldiers)
	if puppet.kind ~= "ranger" and soldier and soldier.x < x + 250 then
		return puppet:move_to(soldier.x - 100, soldier.y)
	end
	puppet:move_to(x - (if puppet.kind == "ranger" then 250 else 0), 450 + (if puppet.kind == "tank" then 120 else -120))
end

function tick(game)
	-- Never watch the own buildings being taken apart, not even while healing.
	local raided = false
	for _, foe in game.enemy_puppets do
		raided = raided or foe:in_range(game.tower or game.base, 100)
	end

	local team = {}
	for _, puppet in game.puppets do
		local part = puppet.hp / puppet.max_hp
		if part < REST_BELOW and not attacking then
			resting[puppet.id] = true
		elseif part > (if raided then 0.5 else REST_UNTIL) then
			resting[puppet.id] = nil
		end
		if not resting[puppet.id] then
			table.insert(team, puppet)
		end
	end

	local front = 0
	for _, puppet in team do
		front = math.max(front, puppet.x)
	end
	local ours_hp, ours_dmg = strength({ team, game.soldiers, { game.tower } }, front, 600)
	local their_hp, their_dmg = strength({ game.enemy_puppets, game.enemy_soldiers, { game.enemy_tower } }, front + 200, 900)
	attacking = ours_hp * ours_dmg > their_hp * their_dmg * (if attacking then SCARED else BRAVE)

	-- Will the buildings fall before the team does? Then nothing else matters.
	local work, walk = 0, 0
	for _, puppet in team do
		if front - puppet.x <= 600 then
			work += rate(puppet)
			walk = math.max(walk, puppet:distance(game.enemy_tower or game.enemy_base) / puppet.speed)
		end
	end
	local lasting = ours_hp / math.max(1, their_dmg) * LAST
	local tower_hp = if game.enemy_tower then game.enemy_tower.hp else 0
	local siege = work > 0 and walk + (tower_hp + game.enemy_base.hp) / work < lasting
	-- Above 0 when our buildings are the healthier ones: the base first, then the tower.
	local lead = (game.base.hp - game.enemy_base.hp) * 10000 + (if game.tower then game.tower.hp else 0) - tower_hp
	local breach = walk < 15 and tower_hp > 0 and walk + tower_hp / math.max(work, 1) < lasting
	pushing = if pushing then #team > 0 else #team == 3
	attacking = attacking or pushing or siege or breach or raided or lead < 0 and game.turns_left < 250

	-- Without an attack, stay with the soldiers but out of the enemy puppets' reach.
	local x = 2300
	for _, foe in game.enemy_puppets do
		x = math.min(x, foe.x - 600)
	end
	local ally = game.enemy_base:nearest(game.soldiers)
	x = math.max(math.min(x, if ally then ally.x - 50 else 0), if game.tower then 900 else 500)

	for _, puppet in game.puppets do
		if resting[puppet.id] then
			puppet:retreat()
			use_ability(puppet, game.enemy_puppets, nil, team)
		elseif attacking then
			fight(puppet, game, team, siege)
		else
			farm(puppet, game, x, team)
		end
	end
end
