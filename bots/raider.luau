-- The three puppets act as a group. Every turn the bot weighs each possible fight (health x damage of everyone
-- near it, towers and soldiers included) and takes those it should win, or a foe it can kill within 3 seconds.
-- Otherwise it farms soldiers and shoots power_shot at whoever is in reach. With the enemy puppets dead or away,
-- and in the last seconds at any price, it brings down the tower and the base.
puppets = { "ranger", "healer", "assassin" }

local BURST = 30 -- turns in which a quick kill must be done
local courage -- our strength over theirs that is enough to start a fight
local resting = {} -- puppet id -> true while going home to heal
local fighting = false

local function rate(unit)
	return unit.damage / unit.attack_every
end

-- Health and damage of the units of `list` within `reach` of `spot`; puppets going home count only when `tired`.
local function sum(list, spot, reach, tired)
	local hp, dps = 0, 0
	for _, unit in list do
		if unit:distance(spot) <= reach and (tired or not resting[unit.id]) then
			hp += unit.hp
			dps += rate(unit)
		end
	end
	return hp, dps
end

-- Above 1: we should win a fight around `foe`, any enemy unit.
local function odds(game, foe)
	local hp, dps = sum(game.puppets, foe, 700)
	local foe_hp, foe_dps = sum(game.enemy_puppets, foe, 600)
	local _, help = sum(game.soldiers, foe, 350)
	local _, foe_help = sum(game.enemy_soldiers, foe, 350)
	if game.tower and game.tower:in_range(foe) then
		help += rate(game.tower)
		hp *= 1.4 -- they shoot the tower, not us
	end
	if game.enemy_tower and game.enemy_tower:in_range(foe) then
		foe_help += rate(game.enemy_tower)
	end
	return hp * (dps + help) / (foe_hp * (foe_dps + foe_help))
end

-- What our puppets near `foe` can do to it within the next moment, abilities included.
local function burst(game, foe)
	local total = 0
	for _, puppet in game.puppets do
		if resting[puppet.id] then
			continue
		end
		local far, ability = puppet:distance(foe), puppet.ability
		if ability.name ~= "mend" and ability.ready_in == 0 and far <= ability.range then
			total += ability.power
			far = if puppet.kind == "assassin" then 0 else far
		end
		local wait = math.max(puppet.attack_in, (far - puppet.range) / puppet.speed)
		if wait <= BURST then
			total += puppet.damage * (1 + (BURST - wait) // puppet.attack_every)
		end
	end
	return total
end

-- The enemy puppet to kill first: soon dead and close to us.
local function choose_prey(game)
	local best, best_score = nil, math.huge
	for _, foe in game.enemy_puppets do
		local chance = odds(game, foe)
		if chance >= (if fighting then courage * 0.8 else courage) or chance >= 0.4 and burst(game, foe) >= foe.hp then
			local walk = 0
			for _, puppet in game.puppets do
				walk += math.max(0, puppet:distance(foe) - puppet.range) / puppet.speed
			end
			local _, dps = sum(game.puppets, foe, 700)
			local score = foe.hp / dps + walk
			if walk < 60 and score < best_score then
				best, best_score = foe, score
			end
		end
	end
	return best
end

-- May we stand under the enemy tower and break it?
local function can_siege(game)
	local spot = game.enemy_tower or game.enemy_base
	local hp, dps = sum(game.puppets, spot, 900, true)
	local foe_hp, foe_dps = sum(game.enemy_puppets, spot, 900)
	local shots = if game.enemy_tower then rate(spot) else 0
	local turns = spot.hp / dps
	return hp > turns * (shots + foe_dps) and hp * dps > 0.7 * foe_hp * (foe_dps + shots)
end

local function use_ability(game, puppet, prey)
	if puppet.ability.name == "mend" then
		local best
		for _, friend in game.puppets do
			local missing = friend.max_hp - friend.hp
			if missing >= puppet.ability.power * (if fighting then 0.6 else 1) and puppet:can_use_ability(friend)
				and (not best or friend.hp / friend.max_hp < best.hp / best.max_hp) then
				best = friend
			end
		end
		puppet:use_ability(best)
		return best ~= nil
	end
	local near = {}
	for _, foe in game.enemy_puppets do
		if puppet:can_use_ability(foe) then
			if foe.hp <= puppet.ability.power and (puppet.kind == "ranger" or foe == prey) then
				puppet:use_ability(foe)
				return true
			end
			table.insert(near, foe)
		end
	end
	local mark = if table.find(near, prey) then prey else nil
	if puppet.kind == "ranger" then
		-- Free harm from far away, whether or not we fight.
		mark = mark or (puppet:safe_from_tower() and puppet:weakest(near) or nil)
	elseif mark and puppet:in_range(mark) then
		return false -- the leap is for closing in
	end
	puppet:use_ability(mark)
	return mark ~= nil
end

local function choose_target(game, puppet, prey, siege)
	if prey and puppet:in_range(prey) then
		return prey
	end
	local weak = puppet:weakest(puppet:targets(game.enemy_puppets))
	if weak and (prey or puppet:hits_to_kill(weak) <= 1) then
		return weak
	end
	local structure = game.enemy_tower or game.enemy_base
	if siege and puppet:in_range(structure) then
		return structure
	end
	return puppet:last_hits()[1] or weak or (puppet:in_range(structure) and structure)
		or puppet:weakest(puppet:targets(game.enemy_soldiers))
end

-- No fight: hit soldiers from outside the enemy puppets' reach, or wait at the front.
local function farm(game, puppet, front)
	local near = puppet:nearest(game.enemy_puppets)
	local mark = puppet:nearest(game.enemy_soldiers) or game.enemy_tower or game.enemy_base
	local bold = odds(game, mark) >= 0.7
	if near then
		local room = near.range + (if bold and puppet.kind == "assassin" then 60 else 200)
		if near.range > 200 then
			room = if bold then 0 else near.range + 60
		end
		if near:distance(puppet) < room then
			puppet:retreat()
			return
		end
	end
	if not bold or puppet:distance(mark) >= 900 or mark.kind == "tower" then
		puppet:move_to(front - 100, if puppet.kind == "ranger" then 300 elseif puppet.kind == "healer" then 600 else 450)
	elseif not puppet:in_range(mark) and not puppet:under_tower(40) then
		puppet:attack(mark)
	end
end

-- Positive when our buildings are the healthier ones.
local function lead(game)
	local towers = (if game.tower then game.tower.hp else 0) - (if game.enemy_tower then game.enemy_tower.hp else 0)
	return (game.base.hp - game.enemy_base.hp) * 10000 + towers
end

function tick(game)
	courage = if game.turns_left >= 700 then 1.3 elseif lead(game) > 0 then 1.6 else 0.7
	local prey = choose_prey(game)
	fighting = prey ~= nil
	local siege = can_siege(game)
	local structure = game.enemy_tower or game.enemy_base
	-- The front: our foremost soldier, else our tower.
	local front = if game.tower then game.tower.x else game.base.x + 200
	for _, soldier in game.soldiers do
		front = math.max(front, soldier.x)
	end
	local home = game.tower or game.base
	local guest = home:nearest(game.enemy_puppets)
	local invaded = guest and guest:distance(home) < 600
	for _, puppet in game.puppets do
		if puppet.hp < puppet.max_hp * 0.3 then
			resting[puppet.id] = true
		elseif puppet.hp > puppet.max_hp * (if invaded then 0.5 else 0.85) then
			resting[puppet.id] = nil
		end
		local target = choose_target(game, puppet, prey, siege)
		local walk = math.max(0, puppet:distance(structure) - puppet.range) / puppet.speed
		if lead(game) <= 900 and game.turns_left <= walk + 50 then
			puppet:attack(structure)
		elseif use_ability(game, puppet, prey) then
			continue
		elseif resting[puppet.id] and not (siege and puppet:distance(structure) < 900) then
			puppet:retreat()
			if target and puppet.attack_in == 0 and puppet:hits_to_kill(target) <= 1 then
				puppet:attack(target)
			end
		elseif not prey and not siege and not puppet:safe_from_tower() then
			puppet:retreat()
		elseif target and puppet.attack_in == 0 and (puppet.kind ~= "assassin" or prey or siege or #puppet:threats(game.enemy_puppets) < 2) then
			puppet:attack(target)
		elseif prey then
			local near = puppet:nearest(game.enemy_puppets)
			if puppet.range > 200 and puppet.attack_in > 1 and near:distance(puppet) < puppet.range - 60 then
				puppet:move_away(near)
			elseif not puppet:in_range(prey) then
				puppet:attack(prey)
			end
		elseif siege then
			puppet:attack(structure)
		else
			farm(game, puppet, front)
		end
	end
end
