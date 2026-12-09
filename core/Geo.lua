-- core/Geo.lua: map position <-> world position without garbage. The game's conversion (C_Map.GetWorldPosFromMapPos /
-- GetMapPosFromWorldPos) takes and returns Vector2D tables, several new tables per call - called for every quest giver
-- and way point several times a second, that was most of Saga's garbage. A map is an axis-parallel rectangle in the
-- world, so the conversion is linear: it is asked once per map (three corners), kept, and from then on is arithmetic.
--   ns.WorldOf(m, x, y) -> cont, wx, wy        (nil when the map has no place in the world)
--   ns.ToMap(cont, wx, wy, m) -> x, y          (nil when m lies on another continent; may be outside 0..1)
local _, ns = ...

local frames = {}     -- map -> { cont, ox, oy, ax, ay, bx, by, det } or false (no place in the world)
local failedAt = {}   -- map -> GetTime() of a failed attempt (asked again after RETRY seconds)
local RETRY = 10

local function corner(m, x, y)
	local ok, cont, p = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(x, y))
	if ok and cont and p then return cont, p:GetXY() end
end

local function frameOf(m)
	local f = frames[m]
	if f ~= nil then return f end
	if not (m and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return false end
	local t = failedAt[m]
	if t and GetTime() - t < RETRY then return false end
	local c0, ox, oy = corner(m, 0, 0)
	local c1, x1, y1 = corner(m, 1, 0)
	local c2, x2, y2 = corner(m, 0, 1)
	if c0 and c0 == c1 and c0 == c2 then
		local ax, ay, bx, by = x1 - ox, y1 - oy, x2 - ox, y2 - oy
		local det = ax * by - bx * ay
		if det ~= 0 then
			f = { c0, ox, oy, ax, ay, bx, by, det }
			frames[m] = f
			return f
		end
	end
	failedAt[m] = GetTime()
	return false
end

function ns.WorldOf(m, x, y)
	if not (x and y) then return end
	local f = frameOf(m)
	if not f then return end
	return f[1], f[2] + x * f[4] + y * f[6], f[3] + x * f[5] + y * f[7]
end

function ns.ToMap(cont, wx, wy, m)
	if not (wx and wy) then return end
	local f = frameOf(m)
	if not f or f[1] ~= cont then return end
	local dx, dy = wx - f[2], wy - f[3]
	return (dx * f[7] - dy * f[6]) / f[8], (f[4] * dy - f[5] * dx) / f[8]
end

-- The player's position without garbage. C_Map.GetPlayerMapPosition returns a new Vector2D table on every call (the
-- minimap and the guide ask many times a second); UnitPosition returns plain numbers in world coordinates. Its order
-- and numbering are checked once against the game's own map position (both orders are tried); only when they agree it
-- is used from then on, else the game's map position stays the way (as before). In instances UnitPosition is empty:
-- the map position then too.
--   ns.PlayerWorld() -> cont, wx, wy            ns.PlayerOn(m) -> x, y on map m (nil when not on / near it)
local trust, swap = nil, false   -- nil: not checked yet
local function unitWorld()
	if not UnitPosition then return end
	local a, b, _, inst = UnitPosition("player")
	if a == nil or b == nil or inst == nil then return end
	if issecretvalue and (issecretvalue(a) or issecretvalue(b) or issecretvalue(inst)) then return end
	if swap then return inst, b, a end
	return inst, a, b
end

function ns.PlayerWorld()
	if trust then
		local c, x, y = unitWorld()
		if c then return c, x, y end
	end
	local m = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local p = m and C_Map.GetPlayerMapPosition(m, "player")
	if not p then return end
	local mx, my = p:GetXY()
	if not mx or (mx == 0 and my == 0) then return end
	local c, wx, wy = ns.WorldOf(m, mx, my)
	if trust == nil and c then
		local uc, ua, ub = unitWorld()
		if uc then
			local near = function(x, y) return math.abs(x - wx) < 2 and math.abs(y - wy) < 2 end
			if uc == c and near(ua, ub) then trust = true
			elseif uc == c and near(ub, ua) then trust, swap = true, true
			else trust = false end
		end
	end
	return c, wx, wy
end

function ns.PlayerOn(m)
	local c, wx, wy = ns.PlayerWorld()
	local x, y = ns.ToMap(c, wx, wy, m)
	if x and x > -1 and x < 2 and y > -1 and y < 2 then return x, y end
end

-- for the dev overlay: whether the garbage-free way is in use
function ns.GeoState() return trust, swap end
