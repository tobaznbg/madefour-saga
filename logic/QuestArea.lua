-- The quest area of an objective step: the area itself and the way to it, both drawn, no arrow. While the player is
-- inside (it spans every spawn point) nothing is led; once outside, the way leads to where kills or loot are still
-- missing.
--   the area: the convex hull around all spawn points of the step (pts), PAD yards wider; one or two points: a circle
--   inside: nothing to lead - no line, no distance (the maps only draw the area)
-- left by more than LEAVE yards: "away" until the player is inside again; the way leads to the nearest spawn point
--   of an objective still open (the plan's obj[i].pts per objective when it has them, else all points; places
--   visited lately while collecting are left out)
-- All in world coordinates (yards). StepWindow.lua asks Update(step) every half second; map/*Route.lua draws ns.QuestArea.cur.
--   ns.QuestArea.Of(step) -> area { cont, poly = { {x, y}… }, pts = { {x, y, k}… }, parts = { part… } } or nil
--     parts: one hull per camp - the plan's areas (each camp of the objective's mobs / objects: main = the route works
--     it, else another place with the same mobs; obj = the objective's place in the quest log); without areas (older
--     plans) one part around all pts. part = { poly, cx, cy, main = true|nil, obj = n|nil }; area.poly = the first part's
--   ns.QuestArea.PartDone(step, part) -> the part's objective is finished in the quest log (the part is not drawn)
--   ns.QuestArea.cur -> { s, area, away, inside, target = {x, y, k}, td = yards to it } for the current step, or nil

local _, ns = ...
local PAD, LEAVE, CIRCLE_MIN = 25, 40, 45   -- yards: hull margin, leaving margin, smallest circle radius
local A = { cur = nil }
ns.QuestArea = A
local cache = setmetatable({}, { __mode = "k" })

local worldOf = ns.WorldOf   -- (core/Geo.lua)
A.WorldOf = worldOf

-- world point -> map position on map m (nil when not on it)
A.ToMap = ns.ToMap

-- the convex hull (monotone chain), counter-clockwise
local function cross(o, a, b) return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1]) end
local function hull(P)
	local p = {}
	for i, v in ipairs(P) do p[i] = v end
	table.sort(p, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
	if #p < 3 then return p end
	local lower, upper = {}, {}
	for _, v in ipairs(p) do
		while #lower >= 2 and cross(lower[#lower - 1], lower[#lower], v) <= 0 do lower[#lower] = nil end
		lower[#lower + 1] = v
	end
	for i = #p, 1, -1 do
		local v = p[i]
		while #upper >= 2 and cross(upper[#upper - 1], upper[#upper], v) <= 0 do upper[#upper] = nil end
		upper[#upper + 1] = v
	end
	lower[#lower] = nil; upper[#upper] = nil
	for _, v in ipairs(upper) do lower[#lower + 1] = v end
	return lower
end

local function circle(cx, cy, r)
	local out = {}
	for i = 0, 15 do
		local a = i / 16 * 2 * math.pi
		out[#out + 1] = { cx + math.cos(a) * r, cy + math.sin(a) * r }
	end
	return out
end

-- the world points of a flat list { m, x, y, x, y, … } (only those on continent cont, when given)
local function worldPts(flat, cont)
	local m, P = flat[1], {}
	for i = 2, #flat - 1, 2 do
		local c, wx, wy = worldOf(m, flat[i], flat[i + 1])
		if c then
			cont = cont or c
			if c == cont then P[#P + 1] = { wx, wy, k = i / 2 } end
		end
	end
	return P, cont
end
-- rounded like the game's own areas: a ring of points PAD yards around every spawn point, the hull around all of
-- them - straight sides, round corners (one or two points: a circle CIRCLE_MIN wide)
local function hullOf(P)
	local h0 = hull(P)
	local rad = #h0 < 3 and CIRCLE_MIN or PAD
	local ring = {}
	for _, v in ipairs(h0) do
		for i = 0, 11 do
			local an = i / 12 * 2 * math.pi
			ring[#ring + 1] = { v[1] + math.cos(an) * rad, v[2] + math.sin(an) * rad }
		end
	end
	local poly = hull(ring)
	if #poly < 3 then poly = circle(h0[1][1], h0[1][2], rad) end
	local cx, cy = 0, 0
	for _, v in ipairs(poly) do cx, cy = cx + v[1], cy + v[2] end
	cx, cy = cx / #poly, cy / #poly
	-- rad: the farthest corner from the middle (the minimap leaves out areas farther away than its own range)
	local rad = 0
	for _, v in ipairs(poly) do rad = math.max(rad, math.sqrt((v[1] - cx) ^ 2 + (v[2] - cy) ^ 2)) end
	return { poly = poly, cx = cx, cy = cy, rad = rad }
end

function A.Of(s)
	if not (s and s.k == "objective" and type(s.pts) == "table" and s.pts[1] and #s.pts >= 3) then return nil end
	local a = cache[s]
	if a ~= nil then return a or nil end
	local P, cont = worldPts(s.pts)
	if #P == 0 then cache[s] = false return nil end
	local parts = {}
	if type(s.areas) == "table" then
		for _, ar in ipairs(s.areas) do
			if type(ar) == "table" and type(ar.pts) == "table" and #ar.pts >= 3 then
				local AP = worldPts(ar.pts, cont)
				if #AP > 0 then
					local part = hullOf(AP)
					part.main, part.obj = (ar.main == 1 or ar.main == true) or nil, tonumber(ar.obj)
					parts[#parts + 1] = part
				end
			end
		end
	end
	if #parts == 0 then
		local part = hullOf(P)
		part.main = true
		parts[1] = part
	end
	local first = parts[1]
	a = { cont = cont, poly = first.poly, pts = P, cx = first.cx, cy = first.cy, parts = parts }
	cache[s] = a
	return a
end

-- the part's objective finished in the quest log: not drawn, not counted as inside (read at most once a second per step)
local doneOf = setmetatable({}, { __mode = "k" })
function A.PartDone(s, part)
	if not (part and part.obj and s and s.q) then return false end
	local d = doneOf[s]
	local now = GetTime()
	if not d or now - d.t > 1 then
		d = d or { map = {} }
		d.t = now
		wipe(d.map)
		for i, o in ipairs(ns.Objectives(s.q) or {}) do if o.finished then d.map[i] = true end end
		doneOf[s] = d
	end
	return d.map[part.obj] or false
end

A.Player = ns.PlayerWorld   -- (core/Geo.lua)

local function inside(poly, x, y)
	local pos, neg = false, false
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		local c = (b[1] - a[1]) * (y - a[2]) - (b[2] - a[2]) * (x - a[1])
		if c > 0 then pos = true elseif c < 0 then neg = true end
		if pos and neg then return false end
	end
	return true
end

local function edgeDist(poly, x, y)
	local best = math.huge
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		local dx, dy = b[1] - a[1], b[2] - a[2]
		local l2 = dx * dx + dy * dy
		local t = l2 > 0 and math.max(0, math.min(1, ((x - a[1]) * dx + (y - a[2]) * dy) / l2)) or 0
		local d = (a[1] + t * dx - x) ^ 2 + (a[2] + t * dy - y) ^ 2
		if d < best then best = d end
	end
	return math.sqrt(best)
end

-- the points where something is still missing: per objective (plan obj[i].pts = { m, x, y, … }) the open ones,
-- else all of the step's points; places visited lately while collecting left out (when any are left)
local function targets(s, a)
	local objs = s.q and ns.Objectives(s.q)
	local list
	if type(s.obj) == "table" and objs and #objs > 0 then
		for i, o in ipairs(s.obj) do
			local qo = objs[i]
			if type(o) == "table" and type(o.pts) == "table" and o.pts[1] and not (qo and qo.finished) then
				o.wpts = o.wpts or {}
				if #o.wpts == 0 then
					for j = 2, #o.pts - 1, 2 do
						local c, wx, wy = worldOf(o.pts[1], o.pts[j], o.pts[j + 1])
						if c == a.cont then o.wpts[#o.wpts + 1] = { wx, wy } end
					end
				end
				list = list or {}
				for _, v in ipairs(o.wpts) do list[#list + 1] = v end
			end
		end
	end
	if not list then
		list = a.pts
		local sp = ns.spots
		if sp and sp.visited and s.t ~= "kill" then
			local now, fresh = GetTime(), {}
			for _, v in ipairs(a.pts) do
				local seen = sp.visited[v.k]
				if not seen or now - seen > (sp.again or 300) then fresh[#fresh + 1] = v end
			end
			if #fresh > 0 then list = fresh end
		end
	end
	return list
end

-- in any of the step's parts still to do / the nearest distance to their edges
local function insideAny(s, a, x, y)
	for _, part in ipairs(a.parts) do
		if not A.PartDone(s, part) and inside(part.poly, x, y) then return true end
	end
	return false
end
local function edgeAny(s, a, x, y)
	local best = math.huge
	for _, part in ipairs(a.parts) do
		if not A.PartDone(s, part) then
			local d = edgeDist(part.poly, x, y)
			if d < best then best = d end
		end
	end
	return best
end

-- the one part to show where little room is (the minimap): the part still to do the point is in, else the nearest
function A.NearestPart(s, a, x, y)
	local best, bd
	for _, part in ipairs(a.parts) do
		if not A.PartDone(s, part) then
			if inside(part.poly, x, y) then return part end
			local d = edgeDist(part.poly, x, y)
			if not bd or d < bd then best, bd = part, d end
		end
	end
	return best
end

-- the player stands in the step's area (in any of its parts)
function A.Inside(s)
	local a = A.Of(s)
	if not a then return false end
	local pc, px, py = A.Player()
	return pc == a.cont and insideAny(s, a, px, py)
end

-- within yd of the step's area (inside counts)
function A.Near(s, yd)
	local a = A.Of(s)
	if not a then return false end
	local pc, px, py = A.Player()
	if pc ~= a.cont then return false end
	return insideAny(s, a, px, py) or edgeAny(s, a, px, py) <= yd
end

-- a living mob of quest q on a nameplate (map/*Route.lua ns.plateQ) - also outside the plan's spawn points
-- MobSeen: seconds since one was last seen
A.seen = {}
function A.MobNear(q)
	for unit, uq in pairs(ns.plateQ or {}) do
		if uq == q and UnitExists(unit) and not UnitIsDead(unit) then A.seen[q] = GetTime() return true end
	end
	return false
end
function A.MobSeen(q)
	if A.MobNear(q) then return 0 end
	return A.seen[q] and GetTime() - A.seen[q] or math.huge
end

-- the state for the current step (StepWindow.lua, every half second); nil when the step has no area
function A.Update(s)
	local a = A.Of(s)
	if not a then A.cur = nil return nil end
	local st = A.cur
	if not st or st.s ~= s then st = { s = s, area = a, away = false, inside = true }; A.cur = st end
	local pc, px, py = A.Player()
	if not pc or pc ~= a.cont then
		-- another continent / an instance: away, nothing to draw a way to
		st.away, st.inside, st.target, st.td = true, false, nil, nil
		return st
	end
	st.px, st.py = px, py
	st.inside = insideAny(s, a, px, py)
	if st.away then
		if st.inside then st.away = false end
	elseif not st.inside and edgeAny(s, a, px, py) > LEAVE then
		st.away = true
	end
	st.target, st.td = nil, nil
	if st.away then
		local best, bd = nil, math.huge
		for _, v in ipairs(targets(s, a)) do
			local d = (v[1] - px) ^ 2 + (v[2] - py) ^ 2
			if d < bd then best, bd = v, d end
		end
		if best then st.target, st.td = best, math.sqrt(bd) end
	end
	return st
end

-- for the maps: a short key of what is drawn (redraw when it changes)
function A.Key()
	local st = A.cur
	if not st then return "-" end
	-- (camps of an objective done in the meantime are no longer drawn: their number is part of the key)
	local done = 0
	for _, part in ipairs(st.area and st.area.parts or {}) do if A.PartDone(st.s, part) then done = done + 1 end end
	if not st.away then return done == 0 and "in" or ("in" .. done) end
	local t = st.target
	return ("away:%s:%d:%d:%d"):format(t and tostring(t.k or t[1]) or "-", math.floor((st.px or 0) / 10), math.floor((st.py or 0) / 10), done)
end
