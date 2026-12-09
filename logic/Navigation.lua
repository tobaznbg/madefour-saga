-- logic/Navigation.lua: where the player is against the plan - map sizes, yards and bearing, the step's path and
-- the waypoint ahead on it (NV.wp), the places visited while collecting, quest caves. Read by the guide's tick and
-- the maps; the plan comes through logic/QuestState.lua's bound context.
local _, ns = ...

local NV = {
	ARRIVE_YD = 40, WAYPOINT_YD = 15, LEARN_YD = 80, FAR_YD = 1000,   -- arrived at a step / a waypoint, a flight master learned, far away
	wp = 1,                       -- index of the next path waypoint (1-based pair index) of the current step
	visitedPts = {}, visitedFor = nil, spotDoneN = nil,   -- collecting: places visited (time), for which step; objectives done when last looked
	SPAWN_YD = 10, SPAWN_AGAIN = 300,   -- collecting: a place counts as visited within (yd), for (s)
	-- distances (yd): join - farther off the route than this, the arrow leads straight onto it; killSpot - a kill while
	-- collecting marks the nearest place within this as visited (ranged kills); used - an objective finished within
	-- this of a collecting place: that place is used up for the step
	YD = { join = 25, killSpot = 45, used = 40 },
}
ns.Navigation = NV
local ctx, MOVE = ns.QuestState.ctx, ns.QuestState.MOVE
local SPAWN_AGAIN, YD = NV.SPAWN_AGAIN, NV.YD

local sizes = {}
local function worldSize(m)
	local s = sizes[m]
	if s == nil then
		local w, h
		if C_Map.GetMapWorldSize then w, h = C_Map.GetMapWorldSize(m) end
		if (not w or w == 0) and C_Map.GetWorldPosFromMapPos and CreateVector2D then
			local _, a = C_Map.GetWorldPosFromMapPos(m, CreateVector2D(0, 0))
			local _, b = C_Map.GetWorldPosFromMapPos(m, CreateVector2D(1, 1))
			if a and b then w, h = math.abs(a.y - b.y), math.abs(a.x - b.x) end
		end
		s = (w and w > 0) and { w, h } or false
		sizes[m] = s
	end
	return s
end

-- the player's position on map m (nil when on another continent / unknown)
-- the player's position in m's coordinates; when the player stands on another map (a neighbouring zone, overlapping
-- map rects) it is converted through world coordinates, so a step just across a zone border still has a distance
-- (core/Geo.lua: without the game's Vector2D tables)
local playerOn = ns.PlayerOn

-- yards and bearing (radians, counter-clockwise from north, like GetPlayerFacing) from (px,py) to (x,y) on m
local function vec(m, px, py, x, y)
	local s = worldSize(m)
	if not s then return end
	local dx, dy = (x - px) * s[1], (y - py) * s[2]
	return math.sqrt(dx * dx + dy * dy), math.atan2(-dx, -dy)
end

-- a walk in a cave of a quest (Immersion, Settings.lua "caveNoRoute", default on): finding the way in a quest's
-- cave is part of it, so no line, arrow or distance there. "in": the walk leads to a quest place in this cave;
-- "out": the player comes from one (the last quest step was here) - the window says "Höhle verlassen".
-- nil: not in a cave, the setting off, or only passing through a cave - guided as anywhere else.
local CAVE_QUEST_YD = 300   -- a quest place this near the player counts as in the same cave
local function caveMode()
	if not (ctx.steps and ctx.G and ns.InCave and ns.InCave()) then return end
	if ns.Setting and not ns.Setting("caveNoRoute") then return end
	local s = ctx.steps[ctx.G.idx]
	if not s or s.k ~= "travel" then return end
	local function near(t)
		if not (t and t.m and t.x) then return false end
		local px, py = playerOn(t.m)
		local d = px and vec(t.m, px, py, t.x, t.y)
		return d ~= nil and d <= CAVE_QUEST_YD
	end
	for j = ctx.G.idx + 1, math.min(#ctx.steps, ctx.G.idx + 4) do
		local t = ctx.steps[j]
		if not MOVE[t.k] then
			if near(t) then return "in" end
			break
		end
	end
	for j = ctx.G.idx - 1, math.max(1, ctx.G.idx - 6), -1 do
		local t = ctx.steps[j]
		if not MOVE[t.k] then
			if near(t) then return "out" end
			break
		end
	end
end
ns.CaveMode = caveMode

local function pathLen(s) return s.path and math.floor((#s.path - 1) / 2) or 0 end
local function pathPoint(s, i) return s.path[2 * i], s.path[2 * i + 1] end

-- yards from path point i to the path's end, for every i (once per step)
local function pathRest(s, i)
	local suf = s._rest
	if not suf then
		suf = {}
		local n = pathLen(s)
		local m = s.path and s.path[1]
		local size = m and worldSize(m)
		suf[n] = 0
		for k = n - 1, 1, -1 do
			local x1, y1 = pathPoint(s, k)
			local x2, y2 = pathPoint(s, k + 1)
			local d = size and math.sqrt(((x2 - x1) * size[1]) ^ 2 + ((y2 - y1) * size[2]) ^ 2) or 0
			suf[k] = suf[k + 1] + d
		end
		s._rest = suf
	end
	return suf[i] or 0
end

-- the point the arrow aims at: the waypoint ahead on the step's path, else the step's own place
-- an NPC walking around (plan field patrol, map/*Route.lua): not his spawn point but the nearest point of his way to the
-- player; without patrol (or no player position) the step's place as before
local function aim(s)
	-- a hearth step with the hearthstone on cooldown: the nearest known flight point instead (Session.lua)
	if s.k == "hearth" and ns.HearthDetour then
		local left, _, dm, dx, dy = ns.HearthDetour()
		if left then return dm, dx, dy end
	end
	if s.k == "hearth" or s.k == "fly" then return end
	local n = pathLen(s)
	if n > 0 and s.path[1] then
		if NV.wp > n then
			if s.k == "objective" then NV.wp = 1
			elseif s.patrol and ns.PatrolNearest and ns.PatrolNearest(s) then return ns.PatrolNearest(s)
			else return s.m or s.path[1], s.x, s.y end
		end
		local x, y = pathPoint(s, NV.wp)
		return s.path[1], x, y
	end
	if s.patrol and ns.PatrolNearest and ns.PatrolNearest(s) then return ns.PatrolNearest(s) end
	return s.m, s.x, s.y
end

-- a mob killed while collecting (sense/Kills.lua): the place nearest to the player within YD.killSpot counts as
-- visited at once - shot from range, the player never came within SPAWN_YD of it, only when looting
ns.On("kill", function()
	local s = ctx.steps and ctx.G and ctx.steps[ctx.G.idx]
	if not (s and s.k == "objective" and s.t ~= "kill" and s.pts and s.pts[1]) then return end
	if NV.visitedFor ~= ctx.G.idx then NV.visitedFor, NV.visitedPts = ctx.G.idx, {} end
	local pm = s.pts[1]
	local qx, qy = playerOn(pm)
	if not qx then return end
	local now, bd, bk = GetTime(), nil, nil
	for i = 2, #s.pts - 1, 2 do
		local k = i / 2
		local seen = NV.visitedPts[k]
		if not seen or now - seen > SPAWN_AGAIN then
			local dd = vec(pm, qx, qy, s.pts[i], s.pts[i + 1])
			if dd and dd <= YD.killSpot and (not bd or dd < bd) then bd, bk = dd, k end
		end
	end
	if bk then NV.visitedPts[bk] = now end
end)

-- start at the waypoint nearest to the player (from where he is now, not from the path's start)
local function nearestWaypoint(s)
	NV.wp = 1
	local n = pathLen(s)
	if n == 0 then return end
	local m = s.path[1]
	local px, py = playerOn(m)
	if not px then return end
	local best = math.huge
	for i = 1, n do
		local x, y = pathPoint(s, i)
		local d = vec(m, px, py, x, y)
		if d and d < best then best, NV.wp = d, i end
	end
end

NV.worldSize, NV.vec, NV.caveMode, NV.aim, NV.nearestWaypoint = worldSize, vec, caveMode, aim, nearestWaypoint
NV.pathLen, NV.pathPoint, NV.pathRest = pathLen, pathPoint, pathRest
