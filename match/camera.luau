-- The director: which part of the lane is worth watching, and a slow camera that goes there.
-- Pure logic, no drawing.
local DWELL = 20 -- turns a shot stays at least, at normal speed
local PULL = 2.4 -- how briskly the camera follows at normal speed, 1/s
local SLACK = 150 -- lane units the action may drift from the middle before the camera follows

local add = table.insert
local camera = {}

-- Kinds 0-3, 8 and 9 are puppets, 4-5 soldiers, 6 a tower, 7 a base.
local function is_puppet(kind)
	return kind <= 3 or kind >= 8
end

local function near(match, x, reach, all)
	local ids = {}
	for _, u in match.units do
		if (is_puppet(u[3]) or all and u[3] <= 5) and math.abs(u[4] - x) < reach then
			add(ids, u[1])
		end
	end
	return ids
end

-- Puppets of both sides in reach of each other, joined into groups.
local function fights(match)
	local groups, group_of = {}, {}
	for _, a in match.units do
		if a[2] ~= 1 or not is_puppet(a[3]) then
			continue
		end
		for _, b in match.units do
			local dx, dy = a[4] - b[4], a[5] - b[5]
			if b[2] == 2 and is_puppet(b[3]) and dx * dx + dy * dy < 460 * 460 then
				local ga, gb = group_of[a[1]], group_of[b[1]]
				local g = ga or gb
				if not g then
					g = {}
					add(groups, g)
				end
				for _, id in { a[1], b[1] } do
					if not group_of[id] then
						group_of[id] = g
						add(g, id)
					end
				end
				if ga and gb and ga ~= gb then
					for _, id in gb do
						group_of[id] = ga
						add(ga, id)
					end
					table.clear(gb)
				end
			end
		end
	end
	return groups
end

-- The most important action: { key, rank, ids }. `now` is on screen, `ahead` is up to play.AHEAD turns later.
local function direct(cam, now, ahead)
	local best = { key = "front", rank = 0, ids = {} }
	local function offer(key, rank, ids)
		if rank > best.rank then
			best = { key = key, rank = rank, ids = ids }
		end
	end
	for _, hit in ahead.hits do
		local u = ahead.by[hit[2]]
		if u and (u[3] == 6 or u[3] == 7) then
			cam.struck[u[1]] = ahead.tick
		end
	end
	for _, u in now.units do
		local id, kind = u[1], u[3]
		local ending = not ahead.by[id]
		if kind == 6 or kind == 7 then
			local tick = cam.struck[id]
			if ending then
				local ids = near(ahead, u[4], 520)
				add(ids, id)
				offer("s" .. id, 10, ids)
			elseif tick and ahead.tick - tick < 20 then
				local ids = near(ahead, u[4], 520)
				local rank = if #ids > 0 then (if kind == 7 then 6 else 4) else (if kind == 7 then 2 else 1.5)
				if ahead.by[id][6] / u[7] < 0.3 then
					rank += if #ids > 0 then 2 else 1
				end
				add(ids, id)
				offer("s" .. id, rank, ids)
			end
		elseif is_puppet(kind) and ending then
			offer("fight", 5, near(now, u[4], 420))
		end
	end
	for _, group in fights(ahead) do
		local rank = 2 + #group * 0.25
		for _, id in group do
			local u = ahead.by[id]
			if u[6] / u[7] < 0.3 then
				rank += 0.5
			end
		end
		offer("fight", rank, group)
	end
	if best.rank == 0 then
		local gap, a1, b1 = math.huge, nil, nil
		for _, a in ahead.units do
			for _, b in ahead.units do
				if a[2] == 1 and b[2] == 2 and math.abs(a[4] - b[4]) < gap then
					gap, a1, b1 = math.abs(a[4] - b[4]), a, b
				end
			end
		end
		if a1 then
			best.ids = near(ahead, (a1[4] + b1[4]) / 2, 500, true)
			add(best.ids, a1[1])
			add(best.ids, b1[1])
		end
	end
	return best
end

-- `half` is half the view's width in lane units, `w` the lane's length.
function camera.new(half, w)
	return { half = half, w = w, struck = {}, x = nil, v = 0, goal = nil, shot = nil, turn = 0, pace = 1 }
end

-- The view's width changed; the camera stays where it is, within the lane.
function camera.resize(cam, half)
	cam.half = half
	cam.x = math.clamp(cam.x, half, cam.w - half)
end

-- A new turn is on screen. At `speed` times the normal speed the camera is only the square root of that quicker, so
-- that it does not whip about; it makes up for that by aiming ahead of the action.
function camera.turn(cam, now, ahead, speed)
	cam.turn += 1
	cam.pace = math.sqrt(speed or 1)
	-- Following at a steady speed it is 2 / PULL seconds behind, which at a higher speed are more turns.
	local lead = math.clamp((cam.pace - 1) * 2 / PULL * 10 / 15, 0, 1)
	local nxt, shot = direct(cam, now, ahead), cam.shot
	if not shot then
		cam.shot, nxt.since = nxt, cam.turn
	else
		local same = nxt.key == shot.key and nxt.key ~= "fight"
		if nxt.key == "fight" and shot.key == "fight" then
			for _, id in nxt.ids do
				same = same or table.find(shot.ids, id) ~= nil
			end
		end
		if same then
			shot.ids, shot.rank, shot.lost = nxt.ids, nxt.rank, 0
		elseif cam.turn - shot.since >= DWELL * cam.pace and (nxt.rank > shot.rank or (shot.lost or 0) > 8) then
			cam.shot, nxt.since = nxt, cam.turn
		else
			shot.lost = (shot.lost or 0) + 1
		end
	end
	local x0, x1 = math.huge, -math.huge
	for _, id in cam.shot.ids do
		local u, later = now.by[id] or ahead.by[id], ahead.by[id]
		if u then
			local x = if later then u[4] + (later[4] - u[4]) * lead else u[4]
			x0, x1 = math.min(x0, x), math.max(x1, x)
		end
	end
	if x0 < math.huge then
		local x = (x0 + x1) / 2
		cam.goal = math.clamp(math.clamp(cam.goal or x, x - SLACK, x + SLACK), cam.half, cam.w - cam.half)
	end
	-- A new camera on a finished match may find one side with no units left.
	cam.goal = cam.goal or cam.w / 2
	cam.x = cam.x or cam.goal
end

-- Critically damped: no overshoot, no jerk when the shot changes. `seconds` are the viewer's, not the match's.
function camera.step(cam, seconds)
	if cam.goal then
		local pull = PULL * cam.pace
		cam.v += (pull * pull * (cam.goal - cam.x) - 2 * pull * cam.v) * seconds
		cam.x += cam.v * seconds
	end
end

return camera
