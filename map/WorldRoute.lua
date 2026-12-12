-- map/WorldRoute.lua: made four Saga's route on the world map (read-only, no game actions): the plan's next steps.
-- Walking paths of the plan (travel gold, objective loops blue) as lines, every place to go (accept yellow,
-- turn-in green, objective blue, flight point / hearth white) as a numbered dot; dots at the same spot share one
-- label ("12-15"). The current step is bright and larger, later steps fade. Flights and hearthstones break the
-- line (the next leg starts where they land). "/m4-saga karte" switches it on and off (madefour_saga_db.noMapRoute).
--
-- Drawn like Questie's NPC paths: plain textures bent into quads with vertex offsets (this client has no Line
-- objects), on the map canvas at a fixed frame level just under Questie's icons. Redrawn only when the map, its
-- size, the zoom or the current step changed.

local ADDON, ns = ...
local L = ns.L
local R = ns.Route   -- (map/RouteCommon.lua)
local prog, AIR, AIR_THIN, PROG_NEAR, PROG_AHEAD, COLOR, LATER_WAY = R.prog, R.AIR, R.AIR_THIN, R.PROG_NEAR, R.PROG_AHEAD, R.COLOR, R.LATER_WAY
local AWAY_COLOR, ALSO_COLOR, stepColor, UL, LL, SOFT, GLOW = R.AWAY_COLOR, R.ALSO_COLOR, R.stepColor, R.UL, R.LL, R.SOFT, R.GLOW
local UR, LR, PATROL, showLoop, CIRCLE, ICON = R.UR, R.LR, R.PATROL, R.showLoop, R.CIRCLE, R.ICON

local AHEAD, MAX_QUADS = 40, 2500           -- steps drawn after the current one, line pieces at most
local FRAME_LEVEL = 2014                     -- Questie: paths 2015, icons from 2016 on

local overlay, W, H, scale, shownMap
local quads, dots, labels = {}, {}, {}
local nQuad, nDot = 0, 0
-- later turn-ins: a clock on the game's "?" (see laterTurnins); its own layer above Questie's icons
local CLOCK_LEVEL = 3000
local CLOCK_ICON = "Interface\\AddOns\\madefour-saga\\media\\icons\\clock"
local CLOCK_COLOR = { 0.62, 0.75, 0.88 }
local clockLayer
local clocks, nClock = {}, 0

-- map to map ---------------------------------------------------------------------------------------------------
-- Maps are axis aligned: a step's map position goes onto the shown map by x' = ax*x + bx, y' = ay*y + by, found
-- once per map pair from two points through world coordinates. false: not on the shown map's continent.
local transforms = {}
local function transform(from, to)
	if from == to then return 1, 0, 1, 0 end
	local key = from * 100000 + to
	local t = transforms[key]
	if t == nil then
		t = false
		if C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D then
			local function onShown(u)
				local ok, cont, wpos = pcall(C_Map.GetWorldPosFromMapPos, from, CreateVector2D(u, u))
				if not (ok and cont and wpos) then return end
				local ok2, _, mp = pcall(C_Map.GetMapPosFromWorldPos, cont, wpos, to)
				if ok2 and mp then return mp:GetXY() end
			end
			local x0, y0 = onShown(0.25)
			local x1, y1 = onShown(0.75)
			if x0 and x1 and x1 ~= x0 and y1 ~= y0 then
				local ax, ay = (x1 - x0) / 0.5, (y1 - y0) / 0.5
				t = { ax, x0 - ax * 0.25, ay, y0 - ay * 0.25 }
			end
		end
		transforms[key] = t
	end
	if t then return t[1], t[2], t[3], t[4] end
end

-- OpenMap: its art lies above FRAME_LEVEL, and its view shows far past the map underneath (the canvas's own map follows
-- the view). Its public API (OpenMapAPI, docs/api.md of openmap-world/openmap) tells whether the stitched map is up and
-- the frame level its art reaches. Without OpenMap nothing changes.
local wide = false   -- the stitched map is up: points past the shown map are drawn too (see canvasXY)
local function stitched()
	local api = OpenMapAPI
	if type(api) ~= "table" or type(api.IsStitched) ~= "function" then return false end
	local ok, on = pcall(api.IsStitched)
	return ok and on == true
end

-- canvas units, y down; nil when off the shown map (on OpenMap's stitched map: off the view's reach around it)
local function canvasXY(m, x, y)
	local ax, bx, ay, by = transform(m, shownMap)
	if not ax then return end
	local u, v = ax * x + bx, ay * y + by
	local lo, hi = wide and -1 or -0.05, wide and 2 or 1.05
	if u < lo or u > hi or v < lo or v > hi then return end
	return u * W, v * H
end

-- drawing ------------------------------------------------------------------------------------------------------
local function quad(x1, y1, x2, y2, half, c, a, tex)
	local dx, dy = x2 - x1, y2 - y1
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 0.01 or nQuad >= MAX_QUADS then return end
	nQuad = nQuad + 1
	local t = quads[nQuad]
	if not t then
		t = overlay:CreateTexture(nil, "ARTWORK")
		t:SetTexture("Interface\\BUTTONS\\WHITE8X8")
		quads[nQuad] = t
	end
	local nx, ny = -dy / len * half, dx / len * half
	local slx, sly, srx, sry = x1 + nx, y1 + ny, x1 - nx, y1 - ny
	local elx, ely, erx, ery = x2 + nx, y2 + ny, x2 - nx, y2 - ny
	local minX, maxX = math.min(slx, srx, elx, erx), math.max(slx, srx, elx, erx)
	local minY, maxY = math.min(sly, sry, ely, ery), math.max(sly, sry, ely, ery)
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", overlay, "TOPLEFT", minX, -minY)
	t:SetPoint("BOTTOMRIGHT", overlay, "TOPLEFT", maxX, -maxY)
	t:SetVertexOffset(UL, slx - minX, minY - sly)
	t:SetVertexOffset(UR, elx - maxX, minY - ely)
	t:SetVertexOffset(LL, srx - minX, maxY - sry)
	t:SetVertexOffset(LR, erx - maxX, maxY - ery)
	t:SetTexture(tex or "Interface/BUTTONS/WHITE8X8")
	t:SetVertexColor(c[1], c[2], c[3], a)
	t:Show()
end

-- a filled triangle (a quad with two corners on one point), from the same pool as the lines
local function tri(ax, ay, bx, by, cx, cy, c, a)
	if nQuad >= MAX_QUADS then return end
	nQuad = nQuad + 1
	local t = quads[nQuad]
	if not t then
		t = overlay:CreateTexture(nil, "ARTWORK")
		t:SetTexture("Interface/BUTTONS/WHITE8X8")
		quads[nQuad] = t
	end
	local minX, maxX = math.min(ax, bx, cx), math.max(ax, bx, cx)
	local minY, maxY = math.min(ay, by, cy), math.max(ay, by, cy)
	if maxX - minX < 0.01 or maxY - minY < 0.01 then nQuad = nQuad - 1 return end
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", overlay, "TOPLEFT", minX, -minY)
	t:SetPoint("BOTTOMRIGHT", overlay, "TOPLEFT", maxX, -maxY)
	t:SetVertexOffset(UL, ax - minX, minY - ay)
	t:SetVertexOffset(UR, bx - maxX, minY - by)
	t:SetVertexOffset(LL, cx - minX, maxY - cy)
	t:SetVertexOffset(LR, cx - maxX, maxY - cy)
	t:SetTexture("Interface/BUTTONS/WHITE8X8")
	t:SetVertexColor(c[1], c[2], c[3], a)
	t:Show()
end

-- a step's path as a line; points closer than `gap` canvas units are merged (the plan's paths are dense)
-- The current walk (gold) and later walks (silver) must not lie on top of each other. The gold pieces are kept as
-- sample points in a grid (cell = the distance that counts as on top); a silver piece whose ends and middle all lie
-- near gold is left out.
local Overlap = {}
Overlap.__index = Overlap
local function newOverlap(tol) return setmetatable({ tol = tol, cells = {} }, Overlap) end
function Overlap:add(x1, y1, x2, y2)
	local tol = self.tol
	local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
	local n = math.max(1, math.ceil(len / (tol * 0.5)))
	for k = 0, n do
		local x, y = x1 + (x2 - x1) * k / n, y1 + (y2 - y1) * k / n
		local key = math.floor(x / tol) .. ":" .. math.floor(y / tol)
		local c = self.cells[key]
		if not c then c = {}; self.cells[key] = c end
		c[#c + 1] = x; c[#c + 1] = y
	end
end
function Overlap:near(x, y)
	local tol = self.tol
	local cx, cy = math.floor(x / tol), math.floor(y / tol)
	for i = cx - 1, cx + 1 do
		for j = cy - 1, cy + 1 do
			local c = self.cells[i .. ":" .. j]
			if c then
				for k = 1, #c - 1, 2 do
					if (c[k] - x) ^ 2 + (c[k + 1] - y) ^ 2 <= tol * tol then return true end
				end
			end
		end
	end
	return false
end
function Overlap:covers(x1, y1, x2, y2)
	return self:near(x1, y1) and self:near(x2, y2) and self:near((x1 + x2) / 2, (y1 + y2) / 2)
end

-- record: an Overlap to put the drawn pieces into; avoid: one whose pieces are not drawn over
local function polyline(path, half, c, a, gap, record, avoid)
	local m = path[1]
	local px, py
	for i = 2, #path - 1, 2 do
		local x, y = canvasXY(m, path[i], path[i + 1])
		if x then
			if not px then
				px, py = x, y
			else
				local dx, dy = x - px, y - py
				if dx * dx + dy * dy >= gap * gap or i >= #path - 2 then
					if not (avoid and avoid:covers(px, py, x, y)) then quad(px, py, x, y, half, c, a) end
					if record then record:add(px, py, x, y) end
					px, py = x, y
				end
			end
		else
			px, py = nil, nil
		end
	end
end

-- a way dashed on the world map: `on` canvas units drawn, `off` left out, the rhythm running on over the corners
function PATROL.dashed(way, half, c, a, on, off)
	local m = way[1]
	local px, py
	local drawing, left = true, on
	for i = 2, #way - 1, 2 do
		local x, y = canvasXY(m, way[i], way[i + 1])
		if x and px then
			local dx, dy = x - px, y - py
			local len = math.sqrt(dx * dx + dy * dy)
			local t = 0
			while len > 0.01 and t < len do
				local st = math.min(left, len - t)
				if drawing then
					quad(px + dx * t / len, py + dy * t / len, px + dx * (t + st) / len, py + dy * (t + st) / len, half, c, a)
				end
				t, left = t + st, left - st
				if left <= 0.001 then drawing = not drawing; left = drawing and on or off end
			end
		end
		px, py = x, y
	end
end
local KIND_TEXT = { accept = L["Accept"], turnin = L["Turn in"], objective = L["Quest goal"], learn = L["Learn flight point"],
	hearth = L["Hearthstone"], travel = L["Walk"] }

-- "[12] " before a quest's name: the quest's own level (quest log, else the game's quest data), else the level the plan
-- expects the player at
local function questLevel(q, planned)
	local l
	if q and C_QuestLog then
		local idx = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(q)
		local info = idx and ns.QuestInfo(idx)
		l = info and info.level
		if (not l or l <= 0) and C_QuestLog.GetQuestDifficultyLevel then l = C_QuestLog.GetQuestDifficultyLevel(q) end
	end
	if not l or l <= 0 then l = planned end
	return l and l > 0 and ("[" .. l .. "] ") or ""
end

local function markerTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	for k, s in ipairs(self.entries or {}) do
		local c = COLOR[s.k] or { 1, 1, 1 }
		GameTooltip:AddLine((L["Step %d: %s"]):format(s.i, KIND_TEXT[s.k] or s.k), c[1], c[2], c[3])
		GameTooltip:AddLine((s.q and questLevel(s.q, s.lvl) or "") .. ns.StepText.Name(s) .. (s.npc and (" – " .. ns.StepText.Npc(s.nid, s.npc)) or ""), 1, 1, 1, true)
		if s.cls and ns.ClassTag then GameTooltip:AddLine(ns.ClassTag()) end
		if k >= 8 then break end
	end
	GameTooltip:Show()
end

local function dot(i)
	local d = dots[i]
	if not d then
		d = CreateFrame("Frame", nil, overlay)
		d.glow = d:CreateTexture(nil, "BACKGROUND")
		d.glow:SetTexture(CIRCLE)
		d.glow:SetPoint("CENTER")
		d.icon = d:CreateTexture(nil, "ARTWORK")
		d.icon:SetAllPoints()
		if d.SetMouseMotionEnabled then
			d:SetMouseMotionEnabled(true)
			if d.SetMouseClickEnabled then d:SetMouseClickEnabled(false) end
		else
			d:EnableMouse(true)
		end
		d:SetScript("OnEnter", markerTooltip)
		d:SetScript("OnLeave", function() GameTooltip:Hide() end)
		dots[i] = d
	end
	return d
end

local function hideFrom(list, n)
	for i = n, #list do list[i]:Hide() end
end

-- later turn-ins ---------------------------------------------------------------------------------------------
-- A finished quest whose turn-in the plan does later: the game shows its yellow "?" at the NPC all the same, and every
-- player reads that as "hand it in now". A clock on that spot says "the plan does this later"; the mouse tells at which
-- step and in about how long. Handing it in anyway is fine: the guide pulls a finished turn-in forward near the NPC and
-- passes it over later. Left out is only the next stop: the current step, or the first place after the walk, with the
-- NPC's other accepts / turn-ins right there. Everything later gets the clock, also within the drawn route.
local function questReady(q)
	if not (C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(q)) then return false end
	if C_QuestLog.IsComplete(q) then return true end
	local objs = ns.Objectives(q)
	if not objs or #objs == 0 then return false end
	for _, o in ipairs(objs) do if not o.finished then return false end end
	return true
end

local function clockTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(L["Turn in later"], CLOCK_COLOR[1], CLOCK_COLOR[2], CLOCK_COLOR[3])
	for k, e in ipairs(self.entries or {}) do
		GameTooltip:AddLine((L["%s – step %d%s"]):format(e.title, e.i, e.inText and (L[", in about "] .. e.inText) or ""),
			1, 1, 1, true)
		if k >= 6 then break end
	end
	local npc = self.entries and self.entries[1] and self.entries[1].npc
	GameTooltip:AddLine((L["The plan turns it in later, when you are %s anyway. Turning in now works too – "]
		.. L["the guide then ticks the step off."]):format(npc and (L["at "] .. npc) or L["here"]), 0.7, 0.7, 0.7, true)
	GameTooltip:Show()
end

local function clock(i)
	local c = clocks[i]
	if not c then
		c = CreateFrame("Frame", nil, clockLayer)
		c.icon = c:CreateTexture(nil, "ARTWORK")
		c.icon:SetAllPoints()
		c.icon:SetTexture(CLOCK_ICON)
		if c.SetMouseMotionEnabled then
			c:SetMouseMotionEnabled(true)
			if c.SetMouseClickEnabled then c:SetMouseClickEnabled(false) end
		else
			c:EnableMouse(true)
		end
		c:SetScript("OnEnter", clockTooltip)
		c:SetScript("OnLeave", function() GameTooltip:Hide() end)
		clocks[i] = c
	end
	return c
end

-- every finished quest in the log whose turn-in comes after the drawn route: one clock per NPC spot
local function laterTurnins(steps, idx)
	local fmt = ns.GuideAPI and ns.GuideAPI.fmtTime
	local size, off = 15 / scale, 9 / scale
	-- the next stop: walks up to the first place, then that NPC's accepts / turn-ins in a row
	local nextStop, k = {}, idx
	while steps[k] and steps[k].k == "travel" do k = k + 1 end
	local first = steps[k]
	if first then
		nextStop[k] = true
		local j = k + 1
		while first.npc and steps[j] and (steps[j].k == "accept" or steps[j].k == "turnin") and steps[j].npc == first.npc do
			nextStop[j] = true
			j = j + 1
		end
	end
	local groups, seen, secs = {}, {}, 0
	for j = idx, #steps do
		local s = steps[j]
		if not nextStop[j] and s.k == "turnin" and s.q and not seen[s.q] and s.m and s.x then
			seen[s.q] = true
			if questReady(s.q) then
				local x, y = canvasXY(s.m, s.x, s.y)
				if x then
					local g
					for _, o in ipairs(groups) do
						if (o.x - x) ^ 2 + (o.y - y) ^ 2 < (size * 1.2) ^ 2 then g = o break end
					end
					if not g then g = { x = x, y = y, entries = {} }; groups[#groups + 1] = g end
					local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(s.q) or s.n or "?"
					g.entries[#g.entries + 1] = { i = j, title = questLevel(s.q, s.lvl) .. title, npc = s.npc,
						inText = (fmt and secs > 0) and fmt(secs) or nil }
				end
			end
		elseif s.k == "turnin" and s.q then
			seen[s.q] = true   -- turned in at the next stop (or by an earlier step)
		end
		secs = secs + (tonumber(s.s) or 0)
	end
	for _, g in ipairs(groups) do
		nClock = nClock + 1
		local c = clock(nClock)
		c:SetSize(size, size)
		c:ClearAllPoints()
		-- on the upper right of the game's "?" (it sits on the NPC), so both stay visible
		c:SetPoint("CENTER", clockLayer, "TOPLEFT", g.x + off, -(g.y - off))
		c.entries = g.entries
		c:Show()
	end
end

local function draw()
	nQuad, nDot, nClock = 0, 0, 0
	local steps, idx
	if ns.GuideState then steps, idx = ns.GuideState() end
	local on = not (madefour_saga_db and madefour_saga_db.noMapRoute)
	if on and steps and idx and steps[idx] then
		local half = 1 / scale   -- 2 px wide
		local gap = 5 / scale
		local dotSize = 16 / scale
		local groups = {}
		local gold = newOverlap(6 / scale)
		-- the walking NPC's way (PATROL) first, so the line piece limit never cuts it
		local ps = PATROL.step(steps[idx], steps[idx + 1])
		if ps then
			for _, way in ipairs(ps.patrol) do
				if type(way) == "table" and #way >= 5 then PATROL.dashed(way, half * 1.4, PATROL.color, 1, 7 / scale, 5 / scale) end
			end
		end
		local last = math.min(#steps, idx + AHEAD)
		for i = idx, last do
			local s = steps[i]
			local cur = i == idx
			local a = cur and 1 or math.max(0.35, 0.85 - (i - idx) * 0.02)
			local c = stepColor(s, i)
			if s.k == "travel" and not cur and c == COLOR.travel then c = LATER_WAY end
			-- objective loops are not drawn: for kill and collect quests the game's own quest areas show better
			-- where to go than one planned loop through them
			if s.path and c and showLoop(s) then
				local path = s.path
				-- the current way from the player on (the progress the minimap keeps), when he is on its map
				if cur and prog.path == s.path then
					local pp = C_Map.GetPlayerMapPosition(s.path[1], "player")
					-- gold: the rest of the way from where the player last was on it; blue: straight to its nearest point
					local j0, jb = prog.j, prog.draw or prog.j
					if s.path[j0 + 1] then
						path = { s.path[1] }
						for j = j0, #s.path - 1, 2 do path[#path + 1] = s.path[j]; path[#path + 1] = s.path[j + 1] end
					end
					if pp and s.path[jb + 1] then
						local x1, y1 = canvasXY(s.path[1], pp:GetXY())
						local x2, y2 = canvasXY(s.path[1], s.path[jb], s.path[jb + 1])
						if x1 and x2 then quad(x1, y1, x2, y2, half * 1.6 * AIR_THIN, AIR, 1) end
					end
				end
				polyline(path, cur and half * 1.6 or half, c, a, gap, cur and gold or nil, (not cur) and gold or nil)
			end
			-- the quest area: the hull around all spawn points, faint white; red when it was left, with the way from the player
			-- to where something is still missing
			local qa = (cur or (i == idx + 1 and steps[idx].k == "travel")) and s.k == "objective" and ns.QuestArea
				and ns.QuestArea.Of(s) or nil
			local qst = qa and cur and ns.QuestArea.cur or nil
			if qst and qst.s ~= s then qst = nil end
			if qa then
				local away = qst and qst.away
				-- gold: the area of the current step, white: the area the walk leads to, red: left
				local col = away and AWAY_COLOR or (cur and COLOR.travel) or COLOR.objective
				-- one outline per camp (QuestArea.lua parts): the route's camps clear, other camps of the same mobs fainter,
				-- camps of an objective already done not at all
				for _, part in ipairs(qa.parts) do
					if not ns.QuestArea.PartDone(s, part) then
						local f = part.main and 1 or 0.4
						local P = {}
						for _, v in ipairs(part.poly) do
							local mx, my = ns.QuestArea.ToMap(qa.cont, v[1], v[2], shownMap)
							if mx then P[#P + 1] = { mx * W, my * H } end
						end
						if #P == #part.poly and #P >= 3 then
							for k = 1, #P do
								local a1, b1 = P[k], P[k % #P + 1]
								-- only the outline, soft with a glow (the glow only around the route's camps)
								if part.main then quad(a1[1], a1[2], b1[1], b1[2], half * 4, col, (away and 0.35 or 0.25) * f, GLOW) end
								quad(a1[1], a1[2], b1[1], b1[2], half * (part.main and 1.3 or 1), col, (away and 1 or 0.85) * f, SOFT)
							end
						end
					end
				end
				-- the "Hier auch" quests' areas, light orange and fainter
				if cur and ns.alsoSteps then
					for _, t in ipairs(ns.alsoSteps) do
						local oa = ns.QuestArea.Of(t)
						for _, part in ipairs(oa and oa.parts or {}) do
							-- only the route's camps, without glow
							if part.main and not ns.QuestArea.PartDone(t, part) then
								local f = 1
								local O = {}
								for _, v in ipairs(part.poly) do
									local mx, my = ns.QuestArea.ToMap(oa.cont, v[1], v[2], shownMap)
									if mx then O[#O + 1] = { mx * W, my * H } end
								end
								if #O == #part.poly and #O >= 3 then
									for k = 1, #O do
										local a1, b1 = O[k], O[k % #O + 1]
										quad(a1[1], a1[2], b1[1], b1[2], half * 1.1, ALSO_COLOR, 0.7 * f, SOFT)
									end
								end
							end
						end
					end
				end
				if away and qst.target and qst.px then
					local x1, y1 = ns.QuestArea.ToMap(qa.cont, qst.px, qst.py, shownMap)
					local x2, y2 = ns.QuestArea.ToMap(qa.cont, qst.target[1], qst.target[2], shownMap)
					if x1 and x2 then
						quad(x1 * W, y1 * H, x2 * W, y2 * H, half * 4, AWAY_COLOR, 0.35, GLOW)
						quad(x1 * W, y1 * H, x2 * W, y2 * H, half * 1.6, AWAY_COLOR, 1, SOFT)
					end
				end
			end
			-- the current collecting step: each of its places, as on the minimap - the next one large and gold, lately visited /
			-- used up ones grey
			local spotsHere = false
			if spotsHere then
				local sp = ns.spots and ns.spots.idx == i and ns.spots or nil
				local now = GetTime()
				for j = 2, #s.pts - 1, 2 do
					local x, y = canvasXY(s.pts[1], s.pts[j], s.pts[j + 1])
					if x then
						local k = j / 2
						local seen = sp and sp.visited[k]
						local col = COLOR.objective
						local big = qa and (qst and qst.away and qst.target and qst.target.k == k) or (not qa and sp and sp.target == k)
						if big then col = { 1, 0.85, 0.1 } elseif seen and now - seen <= (sp.again or 300) then col = { 0.5, 0.5, 0.5 } end
						nDot = nDot + 1
						local d = dot(nDot)
						local size = big and dotSize * 1.2 or dotSize * 0.75
						d:SetSize(size, size)
						d:ClearAllPoints()
						d:SetPoint("CENTER", overlay, "TOPLEFT", x, -y)
						d.icon:SetTexture(CIRCLE); d.icon:SetDesaturated(false)
						d.icon:SetVertexColor(col[1], col[2], col[3], 1)
						d.glow:SetSize(size * 1.7, size * 1.7)
						d.glow:SetVertexColor(1, 1, 1, 0.45)
						d.glow:SetShown(big)
						d.entries = { { i = i, k = "objective", n = ns.StepText.Name(s) .. (big and L[" – next spot"] or "") } }
						d:Show()
					end
				end
			end
			if s.m and s.x and s.k ~= "travel" and c and not spotsHere and not qa then
				local x, y = canvasXY(s.m, s.x, s.y)
				if x then
					local g
					for _, o in ipairs(groups) do
						local dx, dy = o.x - x, o.y - y
						if dx * dx + dy * dy < (dotSize * 1.2) ^ 2 then g = o break end
					end
					if not g then
						g = { x = x, y = y, entries = {}, kind = s.k, c = c, a = a, cur = false }
						groups[#groups + 1] = g
					end
					g.entries[#g.entries + 1] = { i = i, k = s.k, n = ns.StepText.Name(s), npc = s.npc, q = s.q, lvl = s.lvl, cls = s.cls }
					-- the place the current walk leads to counts as current too: gold, not grey
					if cur or (i == idx + 1 and steps[idx].k == "travel") then g.cur = true end
				end
			end
		end
		for _, g in ipairs(groups) do
			nDot = nDot + 1
			local d = dot(nDot)
			-- the symbol of the next thing to do there; only the current destination is large and glows
			local size = g.cur and dotSize * 1.5 or dotSize
			-- a plain dot (objective) much smaller than the game symbols
			if not ICON[g.kind] then size = size * 0.45 end
			d:SetSize(size, size)
			d:ClearAllPoints()
			d:SetPoint("CENTER", overlay, "TOPLEFT", g.x, -g.y)
			local icon = ICON[g.kind]
			if icon then
				d.icon:SetTexture(icon)
				-- planned (not the current destination): ! and ? white, like the later walks
				d.icon:SetDesaturated(not g.cur)
				d.icon:SetVertexColor(1, 1, 1, g.cur and 1 or math.min(1, g.a + 0.15))
			else
				d.icon:SetDesaturated(false)
				d.icon:SetTexture(CIRCLE)
				d.icon:SetVertexColor(g.c[1], g.c[2], g.c[3], g.cur and 1 or math.min(1, g.a + 0.1))
			end
			d.glow:SetSize(size * 1.7, size * 1.7)
			d.glow:SetVertexColor(1, 1, 1, 0.45)
			d.glow:SetShown(g.cur)
			d.entries = g.entries
			d:Show()
		end
		laterTurnins(steps, idx)
	end
	hideFrom(quads, nQuad + 1)
	hideFrom(dots, nDot + 1)
	hideFrom(clocks, nClock + 1)
	local first = steps and idx and steps[idx]
	ns.mapRouteInfo = ("map %s, step %s/%s (step map %s), %d line pieces, %d points, %d clocks")
		:format(tostring(shownMap), tostring(idx), tostring(steps and #steps),
		tostring(first and (first.m or (first.path and first.path[1]))), nQuad, nDot, nClock)
end

-- driver -------------------------------------------------------------------------------------------------------
-- The layers' frame levels: above OpenMap's art while its stitched map is up (its top level + 1, the clocks still
-- above Questie's icons, which OpenMap lifts over its art), else as always. Not in combat (a frame level change on
-- the map is restricted then; OpenMap waits too): the next update after it sets them.
local function placeLayers()
	local level, clock = FRAME_LEVEL, CLOCK_LEVEL
	if wide then
		local ok, top = pcall(OpenMapAPI.ArtTopLevel)
		if ok and type(top) == "number" and top + 1 > level then level = top + 1 end
		clock = math.max(clock, level + 100)
	end
	if overlay:GetFrameLevel() == level and clockLayer:GetFrameLevel() == clock then return end
	if InCombatLockdown() then return end
	overlay:SetFrameLevel(level)
	clockLayer:SetFrameLevel(clock)
end

local lastKey
local function update()
	local canvas = WorldMapFrame:GetCanvas()
	W, H = canvas:GetWidth(), canvas:GetHeight()
	scale = WorldMapFrame.ScrollContainer.GetCanvasScale and WorldMapFrame.ScrollContainer:GetCanvasScale() or 1
	if not scale or scale <= 0 then scale = 1 end
	shownMap = WorldMapFrame:GetMapID()
	wide = stitched()
	placeLayers()
	local _, idx, pid
	if ns.GuideState then _, idx, pid = ns.GuideState() end
	local sp, spKey = ns.spots, ""
	if sp and sp.idx == idx then
		local n, now = 0, GetTime()
		for _, seen in pairs(sp.visited) do if now - seen <= (sp.again or 300) then n = n + 1 end end
		spKey = tostring(sp.target) .. "/" .. n
	end
	local key = table.concat({ tostring(shownMap), tostring(pid), tostring(idx), math.floor(W), math.floor(H),
		math.floor(scale * 10), tostring(madefour_saga_db and madefour_saga_db.noMapRoute), spKey,
		ns.QuestArea and ns.QuestArea.Key() or "", ns.alsoSteps and #ns.alsoSteps or 0,
		ns.alsoSteps and tostring(ns.alsoSteps[1].q) or "", tostring(wide) }, ":")
	if key == lastKey then return end
	lastKey = key
	local ok, err = pcall(draw)
	if not ok then ns.mapRouteError = err end
end

local function setup()
	if overlay or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return overlay ~= nil end
	local canvas = WorldMapFrame:GetCanvas()
	if not canvas then return false end
	overlay = CreateFrame("Frame", nil, canvas)
	overlay:SetAllPoints(canvas)
	overlay:SetFrameLevel(FRAME_LEVEL)
	clockLayer = CreateFrame("Frame", nil, canvas)
	clockLayer:SetAllPoints(canvas)
	clockLayer:SetFrameLevel(CLOCK_LEVEL)
	local acc = 0
	overlay:SetScript("OnUpdate", function(_, el)
		acc = acc + el
		if acc < 0.25 then return end
		acc = 0
		ns.Time("map:world", update)
	end)
	overlay:SetScript("OnShow", function() lastKey = nil end)
	return true
end

-- the clocks follow the quest log: a quest finished or handed in draws the map anew (only while it is shown)
local questFrame = CreateFrame("Frame")
questFrame:RegisterEvent("QUEST_LOG_UPDATE")
questFrame:SetScript("OnEvent", function() lastKey = nil end)

-- the world map can be loaded only when it is opened the first time: try until it is there
local tries = 0
local ticker
ticker = C_Timer.NewTicker(2, function()
	tries = tries + 1
	if setup() or tries > 60 then ticker:Cancel() end
end)

madefour_saga_MapRouteCmd = function()
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.noMapRoute = not madefour_saga_db.noMapRoute or nil
	lastKey = nil
	if R.MiniReset then R.MiniReset() end
	print(L["|cff34c759made four Saga|r: route on the map "] .. (madefour_saga_db.noMapRoute and L["off"] or L["on"])
		.. (ns.mapRouteError and (L[" (last error: "] .. tostring(ns.mapRouteError) .. ")") or ""))
	print((L["|cff34c759made four Saga|r: world map %s, minimap %s (%d points), last: %s"]):format(overlay and L["ready"] or L["not ready"],
		L["own drawing"], R.MiniUsed and R.MiniUsed() or 0, tostring(ns.mapRouteInfo or L["not drawn yet"])))
end

