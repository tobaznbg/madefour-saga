-- map/MiniRoute.lua: made four Saga's route on the minimap (read-only, no game actions).
local ADDON, ns = ...
local L = ns.L
local R = ns.Route   -- (map/RouteCommon.lua)
local prog, AIR, AIR_THIN, PROG_NEAR, PROG_AHEAD, COLOR, LATER_WAY = R.prog, R.AIR, R.AIR_THIN, R.PROG_NEAR, R.PROG_AHEAD, R.COLOR, R.LATER_WAY
local AWAY_COLOR, ALSO_COLOR, stepColor, UL, LL, SOFT, GLOW = R.AWAY_COLOR, R.ALSO_COLOR, R.stepColor, R.UL, R.LL, R.SOFT, R.GLOW
local UR, LR, PATROL, showLoop, CIRCLE, ICON = R.UR, R.LR, R.PATROL, R.showLoop, R.CIRCLE, R.ICON

-- minimap ------------------------------------------------------------------------------------------------------
-- Like a navigation device: the current step's way as one line (walk gold, objective loop blue), cut to the round
-- minimap, and the destination as the quest symbol (yellow ! / ?, objective a blue dot) that stays on the
-- minimap's edge when it is out of range, so it shows the direction. Later steps are left out (the world map
-- shows them). Own code, no library (Questie's HereBeDragons is not loaded on this client): the points are turned
-- into world coordinates once per step, then placed against the player's world position, the minimap's zoom and,
-- with a rotating minimap, the player's facing. Redrawn only when the player moved, turned or zoomed.
local MINI_EVERY, MINI_TRAIL, MINI_GAP, MINI_HALF, MINI_ICON = 0.05, 0.002, 4, 1.5, 15
-- the minimap's diameter in yards by zoom level (0 = farthest), as Blizzard's minimap shows it
local MINI_YARDS = {
	indoor = { [0] = 300, 240, 180, 120, 80, 50 },
	outdoor = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 },
}
local miniFrame, miniMask, miniIcon
local miniLines, miniUsed = {}, 0
local miniPath, miniDest = {}, nil   -- world points { cont, wx, wy } of the way; destination { cont, wx, wy, kind }
local miniColor = COLOR.travel
local miniArea = nil   -- the quest area the current walk leads to (QuestArea.lua): drawn instead of a destination dot
local miniPreview = false   -- the way shown is the next step's (this one has none): no blue line to it
local lastMiniKey, lastPlace
-- collecting: the places of the objects / mobs (step's pts) as dots - the next one (ns.spots.target, from
-- StepWindow.lua) big and bright, lately visited ones grey; world points { cont, wx, wy, k }
local miniSpots, miniSpotFor, spotTex = {}, nil, {}
local SPOT, SPOT_NEXT = 6, 11

-- the minimap's diameter in yards: the client's own view radius where it has one (C_Minimap.GetViewRadius - the
-- table above does not fit every client / minimap:the way slid along with the minimap when walking), else the table by
-- zoom
local function miniYards(zoom, indoor)
	local f = C_Minimap and C_Minimap.GetViewRadius
	if f then
		local ok, rad = pcall(f)
		if ok and type(rad) == "number" and rad > 0 then return rad * 2 end
	end
	return (indoor and MINI_YARDS.indoor or MINI_YARDS.outdoor)[zoom] or 300
end

local worldOf = ns.WorldOf   -- (core/Geo.lua: no garbage)

-- a walking NPC's ways in world coordinates (once per step table): per way { { cont, wx, wy, m, x, y }, … }
function PATROL.world(s)
	if s._patrolW then return s._patrolW end
	local out = {}
	for _, way in ipairs(s.patrol) do
		if type(way) == "table" and #way >= 5 then
			local m, pts = way[1], {}
			for i = 2, #way - 1, 2 do
				local cont, wx, wy = worldOf(m, way[i], way[i + 1])
				if cont then pts[#pts + 1] = { cont, wx, wy, m, way[i], way[i + 1] } end
			end
			out[#out + 1] = pts
		end
	end
	s._patrolW = out
	return out
end
-- the point of the ways nearest to the world point (pc, px, py): the foot of the perpendicular on the nearest segment;
-- cont, wx, wy, m, x, y (map coordinates of the way) or nil
function PATROL.nearest(s, pc, px, py)
	local best, r
	for _, pts in ipairs(PATROL.world(s)) do
		for k = 1, #pts do
			local a, b = pts[k], pts[k + 1] or pts[k]
			if a[1] == pc and b[1] == pc then
				local dx, dy = b[2] - a[2], b[3] - a[3]
				local l2 = dx * dx + dy * dy
				local t = l2 > 0 and math.max(0, math.min(1, ((px - a[2]) * dx + (py - a[3]) * dy) / l2)) or 0
				local wx, wy = a[2] + t * dx, a[3] + t * dy
				local d = (wx - px) ^ 2 + (wy - py) ^ 2
				if not best or d < best then
					best = d
					r = { pc, wx, wy, a[4], a[5] + t * (b[5] - a[5]), a[6] + t * (b[6] - a[6]) }
				end
			end
		end
	end
	if r then return r[1], r[2], r[3], r[4], r[5], r[6] end
end
-- for StepWindow.lua's navi (aim): the nearest point of the step's walking NPC's way to the player, in map coordinates;
-- nil without patrol, player position or a way on the player's continent
function ns.PatrolNearest(s)
	if not PATROL.has(s) then return end
	local pc, px, py = ns.PlayerWorld()
	if not pc then return end
	local _, _, _, sm, sx, sy = PATROL.nearest(s, pc, px, py)
	return sm, sx, sy
end

local function miniSetup()
	if miniFrame then return end
	miniFrame = CreateFrame("Frame", nil, Minimap)
	miniFrame:SetAllPoints(Minimap)
	miniFrame:SetFrameStrata("HIGH")
	-- the round minimap: lines are cut to its circle
	miniMask = miniFrame:CreateMaskTexture()
	miniMask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	miniMask:SetAllPoints(Minimap)
	miniIcon = miniFrame:CreateTexture(nil, "OVERLAY")
	miniIcon:SetSize(MINI_ICON, MINI_ICON)
end

local function miniLine(i)
	local t = miniLines[i]
	if not t then
		t = miniFrame:CreateTexture(nil, "ARTWORK")
		t:SetTexture("Interface\\BUTTONS\\WHITE8X8")
		t:AddMaskTexture(miniMask)
		miniLines[i] = t
	end
	return t
end

-- a line piece between two points in minimap pixels from the center (y up)
-- an area outline piece that cannot touch the round minimap (all of it farther from the middle than r) is not drawn
local function offMini(ax, ay, bx, by, r)
	local dx, dy = bx - ax, by - ay
	local l2 = dx * dx + dy * dy
	local t = l2 > 0 and math.max(0, math.min(1, -(ax * dx + ay * dy) / l2)) or 0
	local x, y = ax + dx * t, ay + dy * t
	return x * x + y * y > r * r
end

-- an area wholly out of the minimap's range (yards from the player)
local function farPart(part, px, py, yards)
	local dx, dy = (part.cx or 0) - px, (part.cy or 0) - py
	local reach = yards * 0.75 + (part.rad or math.huge)
	return dx * dx + dy * dy > reach * reach
end

local function miniSegment(x1, y1, x2, y2, r, c, alpha, thin, tex)
	local dx, dy = x2 - x1, y2 - y1
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 0.5 then return end
	miniUsed = miniUsed + 1
	local t = miniLine(miniUsed)
	-- to y-down coordinates from the top left corner, as the quad code wants them
	local ax, ay, bx, by = r + x1, r - y1, r + x2, r - y2
	local hw = MINI_HALF * (c == AIR and AIR_THIN or 1) * (thin or 1)
	local nx, ny = -(by - ay) / len * hw, (bx - ax) / len * hw
	local slx, sly, srx, sry = ax + nx, ay + ny, ax - nx, ay - ny
	local elx, ely, erx, ery = bx + nx, by + ny, bx - nx, by - ny
	local minX, maxX = math.min(slx, srx, elx, erx), math.max(slx, srx, elx, erx)
	local minY, maxY = math.min(sly, sry, ely, ery), math.max(sly, sry, ely, ery)
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", miniFrame, "TOPLEFT", minX, -minY)
	t:SetPoint("BOTTOMRIGHT", miniFrame, "TOPLEFT", maxX, -maxY)
	t:SetVertexOffset(UL, slx - minX, minY - sly)
	t:SetVertexOffset(UR, elx - maxX, minY - ely)
	t:SetVertexOffset(LL, srx - minX, maxY - sry)
	t:SetVertexOffset(LR, erx - maxX, maxY - ery)
	c = c or miniColor
	-- white / silver much fainter on the minimap
	local white = c == LATER_WAY or c == COLOR.learn or c == COLOR.hearth
	t:SetTexture(tex or "Interface/BUTTONS/WHITE8X8")
	t:SetVertexColor(c[1], c[2], c[3], alpha or (white and 0.15 or 0.95))
	t:Show()
end

-- a filled triangle in minimap pixels from the center (y up), cut to the round minimap
local function miniTri(ax, ay, bx, by, cx, cy, r, c, a)
	ax, ay, bx, by, cx, cy = r + ax, r - ay, r + bx, r - by, r + cx, r - cy
	local minX, maxX = math.min(ax, bx, cx), math.max(ax, bx, cx)
	local minY, maxY = math.min(ay, by, cy), math.max(ay, by, cy)
	if maxX - minX < 0.2 or maxY - minY < 0.2 then return end
	miniUsed = miniUsed + 1
	local t = miniLine(miniUsed)
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", miniFrame, "TOPLEFT", minX, -minY)
	t:SetPoint("BOTTOMRIGHT", miniFrame, "TOPLEFT", maxX, -maxY)
	t:SetVertexOffset(UL, ax - minX, minY - ay)
	t:SetVertexOffset(UR, bx - maxX, minY - by)
	t:SetVertexOffset(LL, cx - minX, maxY - cy)
	t:SetVertexOffset(LR, cx - maxX, maxY - cy)
	t:SetTexture("Interface/BUTTONS/WHITE8X8")
	t:SetVertexColor(c[1], c[2], c[3], a)
	t:Show()
end

-- the current step's way and destination in world coordinates (only when the step changes)
local function buildMinimap()
	local steps, idx, pid
	if ns.GuideState then steps, idx, pid = ns.GuideState() end
	local on = not (madefour_saga_db and madefour_saga_db.noMapRoute)
	local key = tostring(on) .. ":" .. tostring(pid) .. ":" .. tostring(idx) .. ":" .. tostring(steps and #steps)
	if key == lastMiniKey then return end
	lastMiniKey, lastPlace = key, nil
	wipe(miniPath)
	wipe(miniSpots)
	miniDest, miniSpotFor, miniArea = nil, nil, nil
	PATROL.mini, PATROL.dest = nil, false
	if not (on and steps and idx and steps[idx]) then return end
	local s = steps[idx]
	PATROL.mini = PATROL.step(s, steps[idx + 1])
	if s.k == "objective" and s.t ~= "kill" and s.pts and s.pts[1] then
		local pm = s.pts[1]
		for i = 2, #s.pts - 1, 2 do
			local cont, wx, wy = worldOf(pm, s.pts[i], s.pts[i + 1])
			if cont then miniSpots[#miniSpots + 1] = { cont, wx, wy, i / 2 } end
		end
		miniSpotFor = idx
	end
	-- collecting: the places are the way - the next one big and on the edge when out of range. No line, no other
	-- destination
	if #miniSpots > 0 then miniColor = COLOR.objective return end
	-- the way: this step's; a step without one (accept / turn in right at the NPC) shows the next way already -
	-- otherwise there is nothing to see but the symbol under the player's own arrow. Not an objective: its area is
	-- where the player is to be, the next walk only starts when it is done
	local w = s
	if not (s.path and s.path[1]) and s.k ~= "objective" then
		for j = idx + 1, math.min(#steps, idx + 8) do
			local n = steps[j]
			if n.k == "fly" or n.k == "hearth" then break end
			if n.path and n.path[1] then w = n break end
		end
	end
	miniColor = COLOR[w.k] or COLOR.travel
	-- the next way while this step (an accept / turn-in at an NPC) is still to do: silver, a preview only - gold
	-- made it look like the way to go now
	miniPreview = w ~= s
	if miniPreview then miniColor = LATER_WAY end
	-- an objective loop is not drawn (the game's quest areas show kill / collect places better): no line, and
	-- no symbol in the middle of the area either
	if not showLoop(w) then return end
	if prog.path ~= w.path then prog.path, prog.j, prog.draw = w.path, 2, 2 end
	if w.path and w.path[1] then
		local m, lx, ly = w.path[1], nil, nil
		for j = 2, #w.path - 1, 2 do
			local x, y = w.path[j], w.path[j + 1]
			if not lx or (x - lx) ^ 2 + (y - ly) ^ 2 >= MINI_TRAIL * MINI_TRAIL or j >= #w.path - 2 then
				local cont, wx, wy = worldOf(m, x, y)
				if cont then miniPath[#miniPath + 1] = { cont, wx, wy, j } end
				lx, ly = x, y
			end
		end
		-- [5]: the yards still to walk from each point to the way's end (for the shortcut below)
		local rest = 0
		for k = #miniPath, 1, -1 do
			local a, b = miniPath[k], miniPath[k + 1]
			if b and a[1] == b[1] then rest = rest + math.sqrt((b[2] - a[2]) ^ 2 + (b[3] - a[3]) ^ 2) end
			a[5] = rest
		end
	end
	-- the destination: where the shown way leads - a walk ends where the next step with a place happens; with no
	-- way at all, this step's own place
	-- (a step with a place of its own keeps it as the destination: the next way is only a preview)
	local d = (w ~= s and not (s.m and s.x)) and w or s
	if d.k == "travel" then
		local from = 0
		for j = idx, #steps do if steps[j] == d then from = j break end end
		for j = from + 1, math.min(#steps, from + 3) do
			if steps[j].m and steps[j].x and steps[j].k ~= "travel" then d = steps[j] break end
		end
	end
	local darea = d.k == "objective" and ns.QuestArea and ns.QuestArea.Of(d)
	if darea then
		miniArea = darea
	elseif d.m and d.x then
		local cont, wx, wy = worldOf(d.m, d.x, d.y)
		local di
		for j = idx, math.min(#steps, idx + 8) do if steps[j] == d then di = j break end end
		-- [6]: the current step's own place (accept / turn-in at an NPC): the last metres get a gold line straight to it
		if cont then miniDest = { cont, wx, wy, d.k, stepColor(d, di) == AWAY_COLOR, d == s and d.k ~= "objective" and d.k ~= "travel" } end
		PATROL.dest = cont ~= nil and d == PATROL.mini   -- (the destination follows his way, see placeMinimap)
	end
end

-- place way and symbol against the player (only when he moved, turned or zoomed)
-- Quest givers on the minimap by the plan. Blizzard's ! can not be changed on Forever: the engine draws them (no frame,
-- no tracking switch, C_QuestLine gives nothing, Minimap:SetBlipTexture does not exist there). So the plan's accepts of
-- this part (up to the next flight / hearthstone) get a gold ring around their ! - the others stay plain. Setting
-- "miniGivers" (Settings.lua).
local givers = { list = {}, tex = {}, ver = 0, at = -10 }
local GIVER_RING = "Interface/AddOns/madefour-saga/media/ring"
function givers.on()
	return not (madefour_saga_db and madefour_saga_db.noMapRoute) and not (ns.Setting and ns.Setting("miniGivers") == false)
		and ns.GuideState and ns.GuideState() ~= nil
end
local function flaggedQ(q)
	return C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q) or false
end
-- the plan's accepts still to take, once a second
function givers.refresh()
	local now = GetTime()
	if now - givers.at < 1 then return end
	givers.at = now
	local on = givers.on()
	local list = {}
	local steps, idx = ns.GuideState()
	if on and steps and idx then
		local part, byPlace = true, {}
		for j = idx, #steps do
			local t = steps[j]
			if j > idx and (t.k == "fly" or t.k == "hearth") then break end
			if t.k == "accept" and t.q and t.m and t.x and not t.useItem and not C_QuestLog.GetLogIndexForQuestID(t.q)
				and not flaggedQ(t.q) then
				local ready = true
				for _, pq in ipairs(type(t.pre) == "table" and t.pre or {}) do
					if not flaggedQ(pq) then ready = false break end
				end
				-- the plan takes it at a level the player has not nearly reached: not offered yet
				if t.lvl and (UnitLevel("player") or 0) <= math.floor(tonumber(t.lvl) or 0) - 2 then ready = false end
				if type(t.preAny) == "table" and #t.preAny > 0 then
					local any = false
					for _, pq in ipairs(t.preAny) do if flaggedQ(pq) then any = true break end end
					ready = ready and any
				end
				-- no pre in the plan: an accept or turn-in of another quest at an NPC within 40 yd before it in the plan,
				-- not done yet, is most likely its chain - the NPC offers it only after that
				if ready and not (t.pre or t.preAny) then
					for u = idx, j - 1 do
						local v = steps[u]
						if (v.k == "turnin" or v.k == "accept") and v.q and v.q ~= t.q and not flaggedQ(v.q)
							and v.m == t.m and v.x then
							local c1, x1, y1 = worldOf(v.m, v.x, v.y)
							local c2, x2, y2 = worldOf(t.m, t.x, t.y)
							if c1 and c2 and (x1 - x2) ^ 2 + (y1 - y2) ^ 2 <= 40 * 40 then ready = false break end
						end
					end
				end
				local cont, wx, wy
				if ready then cont, wx, wy = worldOf(t.m, t.x, t.y) end   -- (not "ready and worldOf()": that keeps only cont)
				if cont then
					-- one ! per NPC: gold when any of his is in this part
					local key = math.floor(wx / 3) .. ":" .. math.floor(wy / 3)
					if part and not byPlace[key] then
						byPlace[key] = true
						list[#list + 1] = { cont, wx, wy, "now" }
					end
				end
			end
		end
	end
	local sig = {}
	for _, g in ipairs(list) do sig[#sig + 1] = ("%d:%d:%s"):format(g[2], g[3], g[4]) end
	sig = table.concat(sig, ",")
	if sig ~= givers.sig then givers.sig, givers.list, givers.ver = sig, list, givers.ver + 1 end
end

local polyScratch = {}   -- (corner points of an area on the minimap, x1, y1, x2, y2, ...: one table, reused)
local function placeMinimap()
	miniSetup()
	givers.refresh()
	local pc, px, py = ns.PlayerWorld()   -- (core/Geo.lua: no garbage)
	local rotate = GetCVar("rotateMinimap") == "1"
	local facing = rotate and (GetPlayerFacing() or 0) or 0
	local zoom, indoor = Minimap:GetZoom() or 0, IsIndoors()
	-- a walk in a quest's cave: no line and no symbol (StepWindow.lua caveMode, Immersion setting)
	local cave = miniColor == COLOR.travel and ns.CaveMode and ns.CaveMode() ~= nil or false
	local sp = ns.spots
	local spOn = sp and sp.idx == miniSpotFor and #miniSpots > 0
	local nVisited = 0
	if spOn then for _ in pairs(sp.visited) do nVisited = nVisited + 1 end end
	local placeKey = pc and ("%d:%.1f:%.1f:%.2f:%d:%s:%s:%d"):format(pc, px, py, facing, zoom, tostring(indoor),
		tostring(spOn and sp.target), nVisited) .. (cave and ":cave" or "") .. (ns.QuestArea and ns.QuestArea.Key() or "")
		.. ":g" .. givers.ver .. ":a" .. (ns.alsoSteps and #ns.alsoSteps .. tostring(ns.alsoSteps[1].q) or "") or "none"
	if placeKey == lastPlace then return end
	lastPlace = placeKey
	miniUsed = 0
	miniIcon:Hide()
	local spotsUsed = 0
	if false and pc and Minimap:IsVisible() and #miniSpots > 0 then
		local yards = miniYards(zoom, indoor)
		local r = Minimap:GetWidth() / 2
		local perYard = r / (yards / 2)
		local cs, sn = math.cos(facing), math.sin(facing)
		local now = GetTime()
		for _, pt in ipairs(miniSpots) do
			if pt[1] == pc then
				local ex, ny = -(pt[3] - py), pt[2] - px
				if rotate then ex, ny = ex * cs + ny * sn, -ex * sn + ny * cs end
				local x, y = ex * perYard, ny * perYard
				local qn = ns.QuestArea and ns.QuestArea.cur
				local isNext
				if qn then isNext = qn.away and qn.target and qn.target.k == pt[4] or false
				else isNext = spOn and pt[4] == sp.target end
				local d = math.sqrt(x * x + y * y)
				local limit = r - SPOT_NEXT / 2 - 2
				-- the next place stays on the edge when out of range; the others only inside
				if isNext and d > limit and d > 0 then x, y, d = x / d * limit, y / d * limit, limit end
				if d <= limit then
					spotsUsed = spotsUsed + 1
					local t = spotTex[spotsUsed]
					if not t then
						t = miniFrame:CreateTexture(nil, "OVERLAY")
						t:SetTexture(CIRCLE)
						spotTex[spotsUsed] = t
					end
					local seen = spOn and sp.visited[pt[4]]
					local c = COLOR.objective
					if isNext then
						t:SetSize(SPOT_NEXT, SPOT_NEXT); t:SetVertexColor(1, 0.85, 0.1, 1)
					elseif seen and now - seen <= (sp.again or 300) then
						t:SetSize(SPOT, SPOT); t:SetVertexColor(0.5, 0.5, 0.5, 0.6)
					else
						t:SetSize(SPOT, SPOT); t:SetVertexColor(c[1], c[2], c[3], 0.6)
					end
					t:ClearAllPoints()
					t:SetPoint("CENTER", Minimap, "CENTER", x, y)
					t:Show()
				end
			end
		end
	end
	for k = spotsUsed + 1, #spotTex do spotTex[k]:Hide() end
	-- the quest givers (see givers): only inside the round minimap, as Blizzard's ! are
	local gUsed = 0
	if pc and Minimap:IsVisible() and #givers.list > 0 then
		local yards = miniYards(zoom, indoor)
		local r = Minimap:GetWidth() / 2
		local perYard = r / (yards / 2)
		local cs, sn = math.cos(facing), math.sin(facing)
		for _, g in ipairs(givers.list) do
			if g[1] == pc then
				local ex, ny = -(g[3] - py), g[2] - px
				if rotate then ex, ny = ex * cs + ny * sn, -ex * sn + ny * cs end
				local x, y = ex * perYard, ny * perYard
				if x * x + y * y <= (r - 6) ^ 2 then
					gUsed = gUsed + 1
					local t = givers.tex[gUsed]
					if not t then
						t = miniFrame:CreateTexture(nil, "OVERLAY", nil, 2)
						t:SetTexture(GIVER_RING)
						t:SetSize(26, 26)
						givers.tex[gUsed] = t
					end
					t:SetVertexColor(1, 0.82, 0.2, 0.95)
					t:ClearAllPoints()
					t:SetPoint("CENTER", Minimap, "CENTER", x, y)
					t:Show()
				end
			end
		end
	end
	for k = gUsed + 1, #givers.tex do givers.tex[k]:Hide() end
	if pc and Minimap:IsVisible() and (#miniPath > 0 or miniDest) and not cave then
		local yards = miniYards(zoom, indoor)
		local r = Minimap:GetWidth() / 2
		local perYard = r / (yards / 2)
		local cs, sn = math.cos(facing), math.sin(facing)
		local function screen(pt)
			-- world x grows to the north, y to the west: east = -dy, north = dx
			local ex, ny = -(pt[3] - py), pt[2] - px
			if rotate then ex, ny = ex * cs + ny * sn, -ex * sn + ny * cs end
			return ex * perYard, ny * perYard
		end
		-- the player's progress along the way: the nearest way point ahead within PROG_NEAR yards
		local best, bestD, seen = nil, PROG_NEAR * PROG_NEAR, 0
		local any, anyD = nil, math.huge   -- the nearest point ahead anywhere (the player far from the way)
		for _, pt in ipairs(miniPath) do
			if pt[1] == pc and pt[4] >= prog.j then
				local d = (pt[2] - px) ^ 2 + (pt[3] - py) ^ 2
				if seen < PROG_AHEAD and d < bestD then best, bestD = pt[4], d end
				if d < anyD then any, anyD = pt[4], d end
				seen = seen + 1
			end
		end
		if best then prog.j = best end
		-- a shortcut onto the way: the point where straight line + rest of the way is shortest, when the straight line is at
		-- most SHORT_YD and it saves at least half. No line of sight in the game's API: never indoors (buildings, caves - too
		-- winding)
		local from = best or any
		if from and not indoor then
			local SHORT_YD = 60
			local follow, pick, pickCost
			for _, pt in ipairs(miniPath) do
				if pt[1] == pc and pt[4] >= prog.j and pt[5] then
					local air = math.sqrt((pt[2] - px) ^ 2 + (pt[3] - py) ^ 2)
					local cost = air + pt[5]
					if pt[4] == from then follow = cost end
					if air <= SHORT_YD and (not pickCost or cost < pickCost) then pick, pickCost = pt[4], cost end
				end
			end
			if pick and follow and pick > from and pickCost < follow * 0.5 then prog.j, best = pick, pick end
		end
		local rj = ns.RouteJump or {}   -- (StepWindow.lua: the navi's distance from there on; one table, filled anew)
		rj.path, rj.j = prog.path, prog.j
		ns.RouteJump = rj
		-- far from the way: the line goes to the way's nearest point, the progress stays
		prog.draw = best or any or prog.j
		-- the way from the player on: pieces at least MINI_GAP pixels long, only near the visible circle (the mask
		-- cuts the rest)
		-- gold: the rest of the way from the player's progress on it; blue: straight from the player to its nearest point
		local lx, ly, lin, bx, by
		local near = (r * 1.3) ^ 2
		for _, pt in ipairs(miniPath) do
			if pt[1] == pc and pt[4] >= prog.j then
				local x, y = screen(pt)
				if not bx and pt[4] >= prog.draw then bx, by = x, y end
				local inside = x * x + y * y <= near
				if not lx then
					lx, ly, lin = x, y, inside
				elseif (x - lx) ^ 2 + (y - ly) ^ 2 >= MINI_GAP * MINI_GAP then
					if inside or lin then miniSegment(lx, ly, x, y, r) end
					lx, ly, lin = x, y, inside
				end
			end
		end
		if bx and not miniPreview and bx * bx + by * by >= MINI_GAP * MINI_GAP then miniSegment(0, 0, bx, by, r, AIR) end
		-- a walking NPC (PATROL): his way dashed pink (5 px on, 4 off), and the destination is its nearest point
		if PATROL.mini then
			for _, pts in ipairs(PATROL.world(PATROL.mini)) do
				local lx, ly, drawing, left = nil, nil, true, 5
				for _, pt in ipairs(pts) do
					if pt[1] == pc then
						local x, y = screen(pt)
						if lx then
							local dx, dy = x - lx, y - ly
							local len = math.sqrt(dx * dx + dy * dy)
							local vis = x * x + y * y <= near or lx * lx + ly * ly <= near
							local t = 0
							while len > 0.01 and t < len do
								local st = math.min(left, len - t)
								if drawing and vis then
									miniSegment(lx + dx * t / len, ly + dy * t / len, lx + dx * (t + st) / len, ly + dy * (t + st) / len,
										r, PATROL.color, 0.95, 0.8)
								end
								t, left = t + st, left - st
								if left <= 0.001 then drawing = not drawing; left = drawing and 5 or 4 end
							end
						end
						lx, ly = x, y
					end
				end
			end
			if PATROL.dest and miniDest then
				local c, wx, wy = PATROL.nearest(PATROL.mini, pc, px, py)
				if c then miniDest[1], miniDest[2], miniDest[3] = c, wx, wy end
			end
		end
		-- the destination's symbol, on the edge when out of range
		if miniDest and miniDest[1] == pc then
			local x, y = screen(miniDest)
			local d = math.sqrt(x * x + y * y)
			if miniDest[6] and d > MINI_ICON * 0.6 then miniSegment(0, 0, x, y, r, COLOR.travel) end
			local limit = r - MINI_ICON / 2 - 2
			if d > limit and d > 0 then x, y = x / d * limit, y / d * limit end
			local icon = ICON[miniDest[4]]
			miniIcon:SetTexture(icon or CIRCLE)
			if miniDest[5] then icon = nil end   -- the quest area left: a red dot
			miniIcon:SetTexture(icon or CIRCLE)
			if icon then miniIcon:SetVertexColor(1, 1, 1, 1) else
				local c = miniDest[5] and AWAY_COLOR or COLOR[miniDest[4]] or COLOR.objective
				miniIcon:SetVertexColor(c[1], c[2], c[3], 1)
			end
			miniIcon:ClearAllPoints()
			miniIcon:SetPoint("CENTER", Minimap, "CENTER", x, y)
			-- an NPC on the minimap already has Blizzard's ! / ?: ours only on the edge, while he is out of range
			local npcHere = (miniDest[4] == "accept" or miniDest[4] == "turnin") and d <= limit and not miniDest[5]
			miniIcon:SetShown(not npcHere)
		end
	end
	-- the "Hier auch" quests' areas, light orange and fainter
	if pc and ns.alsoSteps and ns.QuestArea and Minimap:IsVisible() then
		local yards = miniYards(zoom, indoor)
		local r = Minimap:GetWidth() / 2
		local perYard = r / (yards / 2)
		local cs, sn = math.cos(facing), math.sin(facing)
		for _, t in ipairs(ns.alsoSteps) do
			local oa = ns.QuestArea.Of(t)
			if oa and oa.cont == pc then
				-- one outline per quest: the camp the player is in, else the nearest
				local part = ns.QuestArea.NearestPart(t, oa, px, py)
				do
					if part and not farPart(part, px, py, yards) then
						local f = 1
						local O, n = polyScratch, 0
						for _, v in ipairs(part.poly) do
							local ex, ny = -(v[2] - py), v[1] - px
							if rotate then ex, ny = ex * cs + ny * sn, -ex * sn + ny * cs end
							n = n + 1
							O[2 * n - 1], O[2 * n] = ex * perYard, ny * perYard
						end
						for k = 1, n do
							local k2 = k % n + 1
							local ax, ay, bx, by = O[2 * k - 1], O[2 * k], O[2 * k2 - 1], O[2 * k2]
							if not offMini(ax, ay, bx, by, r + 4) then
								miniSegment(ax, ay, bx, by, r, ALSO_COLOR, 0.18 * f, 2.6, GLOW)
								miniSegment(ax, ay, bx, by, r, ALSO_COLOR, 0.7 * f, 0.8, SOFT)
							end
						end
					end
				end
			end
		end
	end
	-- the quest area (QuestArea.lua): faint white; red when left, with the way to where something is still missing
	local qst = ns.QuestArea and ns.QuestArea.cur
	local qarea = qst and qst.area or miniArea
	local qaway = qst and qst.away
	if pc and qarea and qarea.cont == pc and Minimap:IsVisible() then
		local yards = miniYards(zoom, indoor)
		local r = Minimap:GetWidth() / 2
		local perYard = r / (yards / 2)
		local cs, sn = math.cos(facing), math.sin(facing)
		local function scr(wx, wy)
			local ex, ny = -(wy - py), wx - px
			if rotate then ex, ny = ex * cs + ny * sn, -ex * sn + ny * cs end
			return ex * perYard, ny * perYard
		end
		local col = qaway and AWAY_COLOR or (qst and COLOR.travel) or COLOR.objective   -- gold: the current step's area
		-- one outline per camp: the route's clear, other camps fainter, camps of a finished objective not at all
		local qs = qst and qst.s
		-- one outline: the camp the player is in, else the nearest still to do
		local part = qs and ns.QuestArea.NearestPart(qs, qarea, px, py) or qarea.parts[1]
		do
			if part and not farPart(part, px, py, yards) then
				local f = 1
				local P, n = polyScratch, 0
				for _, v in ipairs(part.poly) do
					n = n + 1
					P[2 * n - 1], P[2 * n] = scr(v[1], v[2])
				end
				for k = 1, n do
					local k2 = k % n + 1
					local ax, ay, bx, by = P[2 * k - 1], P[2 * k], P[2 * k2 - 1], P[2 * k2]
					-- only the outline, soft with a glow
					if not offMini(ax, ay, bx, by, r + 4) then
						miniSegment(ax, ay, bx, by, r, col, (qaway and 0.35 or 0.25) * f, 2.6, GLOW)
						miniSegment(ax, ay, bx, by, r, col, (qaway and 1 or 0.85) * f, 0.9, SOFT)
					end
				end
			end
		end
		if qaway and qst.target then
			local x, y = scr(qst.target[1], qst.target[2])
			miniSegment(0, 0, x, y, r, AWAY_COLOR, 0.35, 2.6, GLOW)
			miniSegment(0, 0, x, y, r, AWAY_COLOR, 1, 1.1, SOFT)
		end
	end
	for k = miniUsed + 1, #miniLines do miniLines[k]:Hide() end
end

-- WoW's own quest areas (the blue blobs) hidden while the guide shows its plan: on the minimap their alphas 0 (once -
-- the game has no getter to put them back, /reload does), on the world map the blob pins see-through Only for the quest
-- whose area is active right now: the minimap shows the blob of the focused (super-tracked) quest - hidden while that
-- is the active quest; the world map's blob pin while it draws that quest.
local blobsOff, blobsAt = false, 0
local function blobs()
	local st = ns.QuestArea and ns.QuestArea.cur
	local q = st and st.s and st.s.q
	if madefour_saga_db and madefour_saga_db.noMapRoute then q = nil end
	local off = q ~= nil
	-- while off: set again every second
	local now = GetTime()
	if off ~= blobsOff or (off and now - blobsAt > 1) then
		blobsOff, blobsAt = off, now
		for _, f in ipairs({ "SetQuestBlobInsideAlpha", "SetQuestBlobOutsideAlpha", "SetQuestBlobRingAlpha" }) do
			if Minimap[f] then pcall(Minimap[f], Minimap, off and 0 or 1) end
		end
	end
	if WorldMapFrame and WorldMapFrame.EnumeratePinsByTemplate and WorldMapFrame:IsShown() then
		pcall(function()
			for pin in WorldMapFrame:EnumeratePinsByTemplate("QuestBlobPinTemplate") do
				local pq = rawget(pin, "questID") or rawget(pin, "highlightQuestID")
				pin:SetAlpha((q and pq == q) and 0 or 1)
			end
		end)
	end
end

local function minimapTick()
	blobs()
	buildMinimap()
	placeMinimap()
	-- for reading from the SavedVariables file: points of the way, pieces drawn, the last error
	madefour_saga_db = madefour_saga_db or {}
	local d = madefour_saga_db.miniDiag
	if not d then d = {}; madefour_saga_db.miniDiag = d end
	d.points, d.pieces, d.dest, d.zoom = #miniPath, miniUsed, miniDest and miniDest[4] or nil, Minimap:GetZoom()
	d.yards, d.width, d.scale = miniYards(Minimap:GetZoom() or 0, IsIndoors()), Minimap:GetWidth(), Minimap:GetEffectiveScale()
	d.err = ns.mapRouteError and tostring(ns.mapRouteError) or nil
end

-- the minimap pins follow the player every MINI_EVERY seconds (only while the minimap shows any)
local function safeMini()
	local ok, err = pcall(minimapTick)
	if not ok then ns.mapRouteError = err end
end
local miniFrame, miniAcc = CreateFrame("Frame"), 0
miniFrame:SetScript("OnUpdate", function(_, el)
	miniAcc = miniAcc + el
	if miniAcc < MINI_EVERY then return end
	miniAcc = 0
	ns.Time("map:minimap", safeMini)
end)
R.MiniReset = function() lastMiniKey = nil end
R.MiniUsed = function() return miniUsed end
