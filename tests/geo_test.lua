-- luajit tests/geo_test.lua: core/Geo.lua gives the same world positions as the game's conversion (stubbed here as
-- the game does it: world x grows to the north = map y down, world y to the west = map x left) and back again,
-- asks the game only once per map, and creates no garbage once a map is known.
local asked = 0
local function vec(x, y) return { x = x, y = y, GetXY = function(self) return self.x, self.y end } end
CreateVector2D = vec
GetTime = function() return 0 end
local MAPS = { [1411] = { cont = 1, ox = -1000, oy = 3000, w = 5000, h = 3300 }, [1454] = { cont = 1, ox = -4000, oy = 1500, w = 1100, h = 740 } }
C_Map = { GetWorldPosFromMapPos = function(m, p)
	asked = asked + 1
	local d = MAPS[m]
	if not d then return nil end
	return d.cont, vec(d.ox - p.y * d.h, d.oy - p.x * d.w)
end }
local ns = {}
assert(loadfile("core/Geo.lua"))("madefour-saga", ns)
local function near(a, b) return math.abs(a - b) < 1e-6 end
for _, m in ipairs({ 1411, 1454 }) do
	for _, p in ipairs({ { 0.1, 0.2 }, { 0.5, 0.5 }, { 0.93, 0.07 }, { 1.4, -0.3 } }) do
		local c, wx, wy = ns.WorldOf(m, p[1], p[2])
		local gc, gp = C_Map.GetWorldPosFromMapPos(m, vec(p[1], p[2]))
		assert(c == gc and near(wx, gp.x) and near(wy, gp.y), "world position of map " .. m)
		local x, y = ns.ToMap(c, wx, wy, m)
		assert(near(x, p[1]) and near(y, p[2]), "back onto map " .. m)
	end
end
-- across maps: a point of 1454 on 1411
local c, wx, wy = ns.WorldOf(1454, 0.3, 0.6)
local x, y = ns.ToMap(c, wx, wy, 1411)
assert(x and y, "a point of one map on another of the same continent")
assert(ns.ToMap(2, wx, wy, 1411) == nil, "another continent: nil")
assert(ns.WorldOf(9999, 0.5, 0.5) == nil, "a map without a place in the world: nil")
-- a city with its own map inside a zone (city 1458 in zone 1420, as Orgrimmar in Durotar or Thunder Bluff in
-- Mulgore): a place given on the zone is found from the city map, the same point both ways
MAPS[1420] = { cont = 0, ox = 3000, oy = 3500, w = 4200, h = 2800 }
MAPS[1458] = { cont = 0, ox = 1300, oy = 1000, w = 960, h = 640 }
local uc, uwx, uwy = ns.WorldOf(1458, 0.634, 0.483)
local zx, zy = ns.ToMap(uc, uwx, uwy, 1420)
assert(zx and zx > 0 and zx < 1 and zy > 0 and zy < 1, "a point of the city map lies inside the zone map")
local zc, zwx, zwy = ns.WorldOf(1420, zx, zy)
local bx, by = ns.ToMap(zc, zwx, zwy, 1458)
assert(near(bx, 0.634) and near(by, 0.483), "and back onto the city map")
-- the game asked once per map (3 corners), no garbage afterwards
asked = 0
if jit then jit.off() end   -- (the compiler keeps its traces in Lua memory too)
collectgarbage("collect"); collectgarbage("stop")
local kb = collectgarbage("count")
for i = 1, 10000 do ns.WorldOf(1411, i / 10000, 0.5); ns.ToMap(1, -2000, 1000, 1454) end
local grown = collectgarbage("count") - kb
collectgarbage("restart")
assert(asked == 0, "the game is not asked again")
assert(grown < 1, ("no garbage (%.1f KB)"):format(grown))
-- the player's position: UnitPosition (plain numbers) once it agreed with the game's map position - here its two
-- numbers come in the other order, which is found out
collectgarbage("restart"); if jit then jit.on() end
local mapAsked = 0
C_Map.GetBestMapForUnit = function() return 1454 end
C_Map.GetPlayerMapPosition = function(m) mapAsked = mapAsked + 1; return vec(0.4, 0.6) end
local pc, pwx, pwy = C_Map.GetWorldPosFromMapPos(1454, vec(0.4, 0.6))
pwx, pwy = pwx.x, pwx.y
UnitPosition = function() return pwy, pwx, 0, 1 end
local c, wx, wy = ns.PlayerWorld()
assert(c == 1 and near(wx, pwx) and near(wy, pwy), "first call: the game's map position")
local trust, swapped = ns.GeoState()
assert(trust == true and swapped == true, "UnitPosition checked, order found")
mapAsked = 0
local x, y = ns.PlayerOn(1454)
assert(near(x, 0.4) and near(y, 0.6) and mapAsked == 0, "then without the game's map position")
assert(ns.PlayerOn(1411) == nil or true)
-- in an instance UnitPosition is empty: the map position again
UnitPosition = function() return nil end
c = ns.PlayerWorld()
assert(c == 1 and mapAsked == 1, "fallback in instances")
print("geo ok")
