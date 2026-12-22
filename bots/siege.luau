-- Poke and siege. The three stay together: ranger and healer shoot from their full range and step back
-- between shots, the assassin guards them and jumps whoever comes close. They clear each wave, then hit the
-- tower while their soldiers take its shots. Outnumbered, they give ground toward their own tower.
puppets = { "ranger", "healer", "assassin" }

local NEAR = 750 -- what stands this close to the group takes part in a fight
local resting = {} -- puppet id -> true while it heals at the base
local bold = false -- is the group strong enough to go forward?
local edge = 1 -- our strength over theirs near the group

-- Fighting strength of the units near a spot: health times damage per turn, both added up.
local function strength(spot, lists)
	local hp, dps = 0, 0
	for _, list in lists do
		for _, unit in list do
			if unit.damage > 0 and spot:distance(unit) < NEAR then
				hp += unit.hp
				dps += unit.damage / unit.attack_every
			end
		end
	end
	return hp * dps
end

-- May this puppet stand in the enemy tower's reach?
local function tower_ok(game, puppet)
	local tower = game.enemy_tower
	if not tower or not puppet:under_tower(puppet.speed) then
		return true
	end
	local dps = 0
	for _, friend in game.puppets do
		if not resting[friend.id] and friend:distance(tower) < tower.range + 100 then
			dps += friend.damage / friend.attack_every
		end
	end
	local cost = (tower.hp / dps + 10) * tower.damage / tower.attack_every -- health it takes to finish the tower alone
	if (bold and puppet.hp - cost > 0.25 * puppet.max_hp) or (tower.hp < 3 * puppet.damage and puppet.hp > 2 * tower.damage) then
		return true
	end
	return #tower:targets(game.soldiers) > 0 and not (tower.target and tower.target.id == puppet.id)
end

-- The best thing to hit right now, out of `list`: puppets, then killing blows on soldiers, then the tower.
local function pick(game, puppet, list)
	local best, best_score
	for _, unit in list do
		local score
		if unit.kind == "base" then
			score = 5000
		elseif unit.level then
			score = 1000 - unit.hp / 2 + 40 * unit.damage / unit.attack_every
			if game.enemy_tower and game.enemy_tower:in_range(puppet) and unit.hp > 2 * puppet.damage then
				score = 100 -- hitting it would draw the tower's fire
			end
		elseif unit.kind == "tower" then
			score = 450
		elseif unit.hp <= puppet.damage then
			score = 800 + unit.worth
		else
			score = 400 - unit.hp / 2
		end
		if not best or score > best_score then
			best, best_score = unit, score
		end
	end
	return best
end

-- Uses the ability if it is worth it now; says whether it did.
local function use_ability(game, puppet)
	local power = puppet.ability.power
	if puppet.kind == "healer" then
		local worst
		for _, friend in game.puppets do
			local share = friend.hp / friend.max_hp
			local useful = puppet:can_use_ability(friend) and friend.max_hp - friend.hp >= power
			if useful and (not worst or share < worst.hp / worst.max_hp) then
				worst = friend
			end
		end
		puppet:use_ability(worst)
		return worst ~= nil
	end
	local reach = {}
	for _, foe in game.enemy_puppets do
		local wise = puppet.kind == "ranger" or foe.hp <= power or (bold and edge > 1.2 and tower_ok(game, puppet))
		if wise and puppet:can_use_ability(foe) then
			table.insert(reach, foe)
		end
	end
	local foe = puppet:weakest(reach)
	puppet:use_ability(foe)
	return foe ~= nil
end

-- The enemy puppet worth jumping: close and soft.
local function choose_prey(game, puppet, friend)
	local best, best_cost
	for _, foe in game.enemy_puppets do
		local cost = puppet:distance(foe) + foe.hp / 2
		local fair = edge > 1.5 or foe.hp < 3 * puppet.damage or (friend and friend:distance(foe) < 420)
		if bold and fair and puppet:distance(foe) < 500 and (not best or cost < best_cost) then
			best, best_cost = foe, cost
		end
	end
	return best
end

-- The foremost of our ranged puppets in the field.
local function shooter(game)
	local best
	for _, puppet in game.puppets do
		if puppet.range > 200 and not resting[puppet.id] and (not best or puppet.x > best.x) then
			best = puppet
		end
	end
	return best
end

-- Where to go while there is nothing to hit.
local function walk(game, puppet)
	local foe = puppet:nearest(game.enemy_puppets)
	local goal = puppet:nearest(game.enemies)
	if not tower_ok(game, puppet) then
		puppet:retreat()
	elseif not bold and foe and foe:distance(puppet) < foe.range + 250 then
		puppet:retreat()
	elseif puppet.kind == "assassin" then
		local friend = shooter(game)
		local prey = choose_prey(game, puppet, friend)
		local soldier = puppet:nearest(game.enemy_soldiers)
		if prey then
			puppet:attack(prey)
		elseif friend and puppet.x > friend.x + 300 then
			puppet:move_to(friend)
		elseif soldier and (not friend or friend:distance(soldier) < friend.range + 100) then
			puppet:attack(soldier)
		elseif friend and foe and friend:distance(foe) < 700 then
			puppet:move_to(friend.x + 80, friend.y)
		else
			puppet:attack(goal)
		end
	elseif foe and foe.range < puppet.range and foe:distance(puppet) < puppet.range - 60 then
		puppet:retreat()
	elseif goal and puppet:distance(goal) > puppet.range - 20 then
		puppet:move_to(goal)
	elseif goal and puppet:distance(goal) < puppet.range - 60 and goal.kind ~= "tower" and goal.kind ~= "base" then
		puppet:retreat()
	end
end

function tick(game)
	local lead
	for _, puppet in game.puppets do
		if not resting[puppet.id] and (not lead or puppet.x > lead.x) then
			lead = puppet
		end
	end
	if lead then
		local ours = strength(lead, { game.puppets, game.soldiers, { game.tower } })
		local theirs = strength(lead, { game.enemy_puppets, game.enemy_soldiers, { game.enemy_tower } })
		edge = ours / math.max(theirs, 1)
		bold = edge > (if bold then 0.9 else 1.2)
	end
	for _, puppet in game.puppets do
		if puppet.hp < 0.22 * puppet.max_hp then
			resting[puppet.id] = true
		elseif puppet.hp > 0.75 * puppet.max_hp then
			resting[puppet.id] = nil
		end
		if use_ability(game, puppet) then
			continue
		end
		local target = puppet.attack_in == 0 and pick(game, puppet, puppet:targets())
		if target and tower_ok(game, puppet) then
			puppet:attack(target)
		elseif resting[puppet.id] then
			puppet:retreat()
		else
			walk(game, puppet)
		end
	end
end
