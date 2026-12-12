-- luajit tests/questarea_test.lua: logic/QuestArea.lua builds one hull per camp of the plan's areas (one around all pts
-- without them), counts the player inside when he stands in any camp still to do, and leaves out camps of an
-- objective the quest log has finished.
local function vec(x, y) return { x = x, y = y, GetXY = function(self) return self.x, self.y end } end
CreateVector2D = vec
local now = 0
GetTime = function() return now end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
-- map 1434: 10000 x 10000 yards, world x = -map y, world y = -map x (as the game)
C_Map = { GetWorldPosFromMapPos = function(m, p)
	if m ~= 1434 then return nil end
	return 0, vec(-p.y * 10000, -p.x * 10000)
end }
local ns = {}
assert(loadfile("core/Geo.lua"))("madefour-saga", ns)
local finished = {}
ns.Objectives = function() return { { finished = finished[1] }, { finished = finished[2] } } end
assert(loadfile("logic/QuestArea.lua"))("madefour-saga", ns)
local A = ns.QuestArea
local at = { 0.20, 0.10 }
A.Player = function() local _, wx, wy = ns.WorldOf(1434, at[1], at[2]); return 0, wx, wy end

-- an older plan: no areas - one part around all pts, the route's
local old = { k = "objective", q = 1, pts = { 1434, 0.20, 0.10, 0.21, 0.10, 0.20, 0.11, 0.50, 0.50 } }
local a = A.Of(old)
assert(a and #a.parts == 1 and a.parts[1].main, "without areas: one part around all points")
assert(a.poly == a.parts[1].poly, "area.poly is the first part's")

-- two camps of the route (objective 1 and 2) and one more camp of the same mobs (no main), far apart
local s = { k = "objective", q = 2, pts = { 1434, 0.20, 0.10, 0.21, 0.10, 0.20, 0.11, 0.40, 0.40 },
	areas = {
		{ pts = { 1434, 0.20, 0.10, 0.21, 0.10, 0.20, 0.11 }, main = 1, obj = 1 },
		{ pts = { 1434, 0.40, 0.40 }, main = 1, obj = 2 },
		{ pts = { 1434, 0.70, 0.70, 0.71, 0.70 }, obj = 1 },
	} }
a = A.Of(s)
assert(a and #a.parts == 3, "one part per camp")
assert(a.parts[1].main and a.parts[2].main and not a.parts[3].main, "main kept per camp")
assert(a.parts[2].obj == 2, "the objective's place kept")
assert(A.Inside(s), "in the first camp: inside")
at = { 0.40, 0.40 }
assert(A.Inside(s), "in the second camp (a circle around one point): inside too")
at = { 0.705, 0.70 }
assert(A.Inside(s), "in a camp the route does not work: still inside")
at = { 0.55, 0.55 }
assert(not A.Inside(s), "between the camps: outside")
local st = A.Update(s)
assert(st and st.away, "far from every camp: away")
-- objective 1 done in the quest log: its camps are left out, the player in one of them no longer counts as inside
finished[1] = true; now = now + 2
assert(A.PartDone(s, a.parts[1]) and A.PartDone(s, a.parts[3]) and not A.PartDone(s, a.parts[2]), "camps of a finished objective")
at = { 0.20, 0.10 }
assert(not A.Inside(s), "in a camp of a finished objective: not inside")
at = { 0.40, 0.40 }
assert(A.Inside(s), "the camp still to do counts")
-- the minimap shows one camp: the one the player is in, else the nearest still to do
local _, wx, wy = A.Player()
assert(A.NearestPart(s, a, wx, wy) == a.parts[2], "standing in the camp still to do: that one")
at = { 0.20, 0.10 }
_, wx, wy = A.Player()
assert(A.NearestPart(s, a, wx, wy) == a.parts[2], "in a finished camp: the nearest open one")
print("questarea ok")
