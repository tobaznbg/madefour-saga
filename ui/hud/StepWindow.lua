-- ui/hud/StepWindow.lua: the step window (navigator) of made four Saga - the current step of the plan with its quest,
-- NPC, portrait, objectives, arrow and distance, the dungeon run inside an instance, the guide menu; and the game
-- events that drive the guide. The logic it shows lives in logic/: QuestState (quest and step state), Navigation (path
-- and waypoint), Progress (moving through the plan), Plan (the guides from made four Data), DungeonRun, XpRate,
-- StepText (the words of a step). Window position and the guide's saved state: madefour_saga_db.guide.

local ADDON, ns = ...
local L = ns.L

local ARRIVE_YD, WAYPOINT_YD, LEARN_YD, FAR_YD, LEVEL_OFF = 40, 15, 80, 1000, 2
local NV = ns.Navigation   -- (logic/Navigation.lua: path, waypoint ahead NV.wp, collecting places)
local P = ns.GuideProgress   -- (logic/Progress.lua: P.pulled, P.away, P.hold, P.dRun, ...)
local ctx = ns.QuestState.ctx
local SPAWN_YD, SPAWN_AGAIN, YD = NV.SPAWN_YD, NV.SPAWN_AGAIN, NV.YD
local SHOW_ARROW = false   -- the direction arrow in the window (the minimap route replaces it)
local KIND = { grind = L["Kill mobs"], accept = L["Accept"], objective = L["Do the objectives"], turnin = L["Turn in"], travel = L["Walk"],
	fly = L["Fly"], hearth = L["Hearthstone"], learn = L["Learn flight point"], abandon = L["Abandon quest"], run = L["Run the dungeon"] }
local MOVE = ns.QuestState.MOVE

local plan, steps, G
-- what belongs to the character logged in (G.chars[charKey]): quests seen in its log / dropped, the guide picked by
-- hand - G itself is shared by the account's characters
local CS
local guides = {}       -- the guides of this character from the data addon (plan, then plan.guides)
local doneQ = ns.QuestState.doneQ   -- quests turned in this session (IsQuestFlaggedCompleted can lag behind)
local win, refresh, relayout, goalText, selectGuide, toggleMenu, wayBack, levelHint, rateMenu, stepIcon, showPortrait

-- quest state (logic/QuestState.lua) ------------------------------------------------------------------------
local QS = ns.QuestState
local flagged, inLog, itemsInBags, objectivesDone = QS.flagged, QS.inLog, QS.itemsInBags, QS.objectivesDone
local knowsTaxi, stateDone, skippable = QS.knowsTaxi, QS.stateDone, QS.skippable

-- geometry (logic/Navigation.lua) ------------------------------------------------------------------------------
local worldSize, vec, caveMode, aim, nearestWaypoint = NV.worldSize, NV.vec, NV.caveMode, NV.aim, NV.nearestWaypoint
local pathLen, pathPoint, pathRest = NV.pathLen, NV.pathPoint, NV.pathRest
local playerOn = ns.PlayerOn

-- moving through the plan (logic/Progress.lua) -------------------------------------------------------------------
local setIndex, advance, findAhead, onAccepted, onTurnedIn, watchDropped, onLog, onLanded = P.setIndex, P.advance, P.findAhead, P.onAccepted, P.onTurnedIn, P.watchDropped, P.onLog, P.onLanded
local onHearth, alsoLines, alongLine, shownIdx, updatePull, onNpc, onUnitSeen, onProgress = P.onHearth, P.alsoLines, P.alongLine, P.shownIdx, P.updatePull, P.onNpc, P.onUnitSeen, P.onProgress
local onTaxiMap, plannedLevel, followAhead, fits = P.onTaxiMap, P.plannedLevel, P.followAhead, P.fits
ctx.refresh = function() if refresh then refresh() end end   -- (the window, for the progress module)

-- XP per hour (logic/XpRate.lua) ------------------------------------------------------------------------------
local xpRate, groupDigits = ns.XpRate.Rate, ns.XpRate.GroupDigits
local function onXPUpdate()
	local d = ns.XpRate.Update()
	if d and d > 0 and P.dRun then P.dRun.xp = P.dRun.xp + d end
end

-- window ---------------------------------------------------------------------------------------------------
-- a distance: in a German client meters (1 yd = 0.9144 m; from 1000 m "1,2 km"), else yards
local METRIC = GetLocale and GetLocale() == "deDE"
local function fmtDist(yd)
	if not METRIC then return ("%.0f yd"):format(yd) end
	local m = yd * 0.9144
	if m >= 1000 then return (("%.1f km"):format(m / 1000):gsub("%.", ",")) end
	return ("%.0f m"):format(m)
end

local function fmtTime(sec)
	sec = math.floor(sec + 0.5)
	local h, m = math.floor(sec / 3600), math.floor(sec % 3600 / 60)
	if h > 0 then return ("%d h %02d min"):format(h, m) end
	return ("%d min"):format(m)
end

-- "XP/h 41.200 · Stufe 55 in 38 min" (the last half hour of this login)
local function xpLine()
	local lvl = UnitLevel("player")
	if lvl >= 60 then return "" end
	local rate = xpRate()
	if not rate then return L["|cff8e8e93XP/h: still collecting …|r"] end
	if rate <= 0 then return "XP/h 0" end
	local left = (UnitXPMax("player") or 0) - (UnitXP("player") or 0)
	return (L["XP/h %s · level %d in %s"]):format(groupDigits(rate), lvl + 1, fmtTime(left / rate * 3600))
end

-- "4:12" / "1:02:05"
local function clockTime(sec)
	sec = math.max(0, math.floor(sec + 0.5))
	local h, m, s = math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60
	if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
	return ("%d:%02d"):format(m, s)
end

-- "Schritt 4:12 / geplant 10:12 · Plan: 3 min hinter" - green while within the plan, orange up to 1.5 times,
-- red beyond; the total in green when ahead, red when behind
local function timingLine(s)
	local spent, planned = G.stepSpent or 0, tonumber(s.s) or 0
	local col = "|cff34c759"
	if planned > 0 and spent > planned * 1.5 then col = "|cffff453a" elseif planned > 0 and spent > planned then col = "|cffff9f0a" end
	local stepText = planned > 0 and ("%s%s|r |cff8e8e93/ %s|r"):format(col, clockTime(spent), clockTime(planned))
		or clockTime(spent)
	local delta = (G.delta or 0) + math.max(0, spent - planned)
	local total
	if math.abs(delta) < 60 then
		total = L["on time"]
	elseif delta > 0 then
		total = (L["|cffff453a%s behind the plan|r"]):format(fmtTime(delta))
	else
		total = (L["|cff34c759%s ahead of the plan|r"]):format(fmtTime(-delta))
	end
	return stepText .. " · " .. total
end

-- the time the step's quest still takes: this step's rest (an objective: the plan's time x the share of the log's
-- objectives still open; else planned minus spent) plus the quest's later steps up to its turn-in and the ways to
-- them (steps of other quests done in between are not counted). Ways / flights belong to the quest they lead to.
local WAYS = { travel = true, fly = true, hearth = true, learn = true }
local function questLeft()
	local s = steps and steps[G.idx]
	if not s then return end
	local q = s.q
	if not q and WAYS[s.k] then
		for j = G.idx + 1, math.min(#steps, G.idx + 6) do
			if steps[j].q then q = steps[j].q break end
			if not WAYS[steps[j].k] then break end
		end
	end
	if not q then return end
	local planned, spent = tonumber(s.s) or 0, G.stepSpent or 0
	local left = math.max(0, planned - spent)
	if s.k == "objective" and inLog(q) then
		local need, have = 0, 0
		for _, o in ipairs(ns.Objectives(q) or {}) do
			local n = o.numRequired or 1
			need = need + n; have = have + math.min(o.numFulfilled or (o.finished and n or 0), n)
		end
		if need > 0 then left = planned * (1 - have / need) end
	end
	local way = 0   -- ways waiting to be counted: only when the step after them is this quest's
	for j = G.idx + 1, #steps do
		local n_ = steps[j]
		if WAYS[n_.k] then
			way = way + (tonumber(n_.s) or 0)
		else
			if n_.q == q then left = left + way + (tonumber(n_.s) or 0) end
			way = 0
			if n_.q == q and n_.k == "turnin" then break end
		end
	end
	return left
end

-- debug: the quest's online time since accept (Recorder ns.QuestTime) against the plan's time for the same progress -
-- its accept, the ways to its objective steps and those steps x the share of objectives done. Text and seconds (+ =
-- slower than planned).
ns.QuestDelta = function()
	local s = steps and G and steps[G.idx]
	if not (s and ns.QuestTime) then return end
	local q = s.q
	if not q and WAYS[s.k] then
		for j = G.idx + 1, math.min(#steps, G.idx + 6) do
			if steps[j].q then q = steps[j].q break end
			if not WAYS[steps[j].k] then break end
		end
	end
	local spent, done = ns.QuestTime(q)
	if not (q and spent) then return end
	local fixed, obj, way = 0, 0, 0
	for _, t in ipairs(steps) do
		if WAYS[t.k] then
			way = way + (tonumber(t.s) or 0)
		else
			if t.q == q and t.k == "accept" then fixed = fixed + (tonumber(t.s) or 0) end
			if t.q == q and t.k == "objective" then fixed, obj = fixed + way, obj + (tonumber(t.s) or 0) end
			way = 0
			if t.q == q and t.k == "turnin" then break end
		end
	end
	local frac = done and 1 or 0
	if not done and inLog(q) then
		local need, have = 0, 0
		for _, o in ipairs(ns.Objectives(q) or {}) do
			local n = o.numRequired or 1
			need = need + n; have = have + math.min(o.numFulfilled or (o.finished and n or 0), n)
		end
		frac = need > 0 and have / need or 0
	end
	local planned = fixed + obj * frac
	local d = spent - planned
	local col = d > 60 and "|cffff5a4a" or (d < -60 and "|cff34c759" or "|cffffd100")
	return (L["%sQuest %s%s|r  |cffb0b0b0(took %s, plan %s at %d%%)|r"]):format(col, d >= 0 and "+" or "-",
		fmtTime(math.abs(d)), fmtTime(spent), fmtTime(planned), math.floor(frac * 100 + 0.5)), d
end

local function stepLine(s)
	return ns.StepText.Line(s)
end

-- the debug window: everything the plan brings for this step, and the plan's mobs / drops of its quest
do
local RAW_ORDER = { "k", "q", "n", "npc", "nid", "m", "x", "y", "s", "lvl", "xp", "kills", "gathers", "t", "ni",
	"pre", "preAny", "also", "to", "from", "useItem", "hint", "farm" }
local MOB_KIND = { [1] = L["kill"], [2] = L["loot"], [3] = L["use"] }
local function rawValue(v)
	if type(v) == "number" then return (v % 1 == 0) and tostring(v) or ("%.4f"):format(v) end
	if type(v) == "table" then
		local out = {}
		for i = 1, math.min(#v, 8) do out[#out + 1] = rawValue(v[i]) end
		return "{ " .. table.concat(out, ", ") .. (#v > 8 and (", … (" .. #v .. ")") or "") .. " }"
	end
	return tostring(v)
end
local function rawLines(s)
	local out, seen = {}, {}
	local function add(k)
		local v = s[k]
		seen[k] = true
		if v == nil then return end
		if (k == "path" or k == "pts") and type(v) == "table" then
			out[#out + 1] = (L["%s: %d points (map %s)"]):format(k, math.floor((#v - 1) / 2), tostring(v[1]))
		else
			out[#out + 1] = k .. " = " .. rawValue(v)
		end
	end
	for _, k in ipairs(RAW_ORDER) do add(k) end
	add("path"); add("pts")
	local rest = {}
	for k in pairs(s) do if type(k) == "string" and not seen[k] then rest[#rest + 1] = k end end
	table.sort(rest)
	for _, k in ipairs(rest) do add(k) end
	local q = s.q
	local m2, d = plan and plan.mobs2, plan and plan.drops
	if q and type(m2) == "table" then
		for i = 1, #m2 - 3, 4 do
			if m2[i + 1] == q then
				local nm = ns.NpcName and ns.NpcName(m2[i])
				out[#out + 1] = ("mobs2: %d %s · %s%s"):format(m2[i], nm or "?", MOB_KIND[m2[i + 2]] or tostring(m2[i + 2]),
					(m2[i + 3] and m2[i + 3] ~= 0) and (" · item " .. m2[i + 3]) or "")
			end
		end
	end
	if q and type(d) == "table" then
		for i = 1, #d - 3, 4 do
			if d[i + 1] == q then out[#out + 1] = ("drops: %d · %s %% · %s Leichen"):format(d[i], tostring(d[i + 2]), tostring(d[i + 3])) end
		end
	end
	return out
end
	ns.GuideRawLines = rawLines
end

do
	-- the item an accept step starts with: the plan's startItem, else - an accept without an NPC - the item of the
	-- quest's mobs2 drop entries
	ns.StartItemOf = function(s)
		if not (s and s.k == "accept" and s.q) then return nil end
		if s.startItem then return tonumber(s.startItem) end
		if s.npc or s.nid then return nil end
		local m2 = plan and plan.mobs2
		if type(m2) ~= "table" then return nil end
		for i = 1, #m2 - 3, 4 do
			if m2[i + 1] == s.q and m2[i + 2] == 2 and (m2[i + 3] or 0) > 0 then return m2[i + 3] end
		end
	end
end

local function objectiveLines(s)
	local out = {}
	-- a turn-in: the objectives are done; a quest with nothing to do but go back gives its log text as the only
	-- objective
	if not s.q or s.k == "turnin" then return out end
	-- an accept that starts with an item: which one, looted (the who line says from whom)
	local startId = ns.StartItemOf(s)
	if startId and not inLog(s.q) then
		local id = startId
		local nm = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
		if not nm and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end   -- next refresh has it
		nm = nm or s.startItemName or (L["Item "] .. id)
		local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
		out[#out + 1] = (L["%s|cffffd100%s|r loot – starts the quest"]):format(icon and ("|T" .. icon .. ":16|t ") or "", nm)
		return out
	end
	-- an item to be used on the mobs (QuestItem.lua): said first, the button sits right of the window
	-- (not "a and b and f()": that keeps only f's first value, name and icon were lost)
	local itemId, itemName, itemIcon
	if ns.QuestItem and inLog(s.q) then itemId, itemName, itemIcon = ns.QuestItem(s.q) end
	if false and itemId and (s.k == "objective" or s.k == "grind") and not C_QuestLog.IsComplete(s.q) then
		out[#out + 1] = (L["|T%s:16|t |cffffd100use %s|r |cff8e8e93(button %s)|r"])
			:format(tostring(itemIcon or 134400), itemName or L["Quest item"], (ns.questItemSide == "left" and L["left"] or L["right"]))
	end
	if inLog(s.q) then
		for _, o in ipairs(ns.Objectives(s.q) or {}) do
			-- the count first like the tracker ("0/1 Knochen von ..."): one line, a long name is cut at its end
			local t = o.text or "?"
			local what, cnt = t:match("^(.-):%s*(%d+%s*/%s*%d+)$")
			if what then t = cnt .. " " .. what end
			out[#out + 1] = (o.finished and "|cff8e8e93- " or "|cffffffff- ") .. t .. "|r"
		end
	elseif s.obj then
		-- (the planner's obj entries carry only places since the camps came: no name - left out)
		for _, o in ipairs(s.obj) do
			if type(o) == "table" and o.n then out[#out + 1] = "- " .. (o.need and ("0/" .. o.need .. " ") or "") .. o.n end
		end
	end
	return out
end

-- The window looks like Blizzard's objective tracker: no frame, a soft dark ground (stronger under the mouse); small
-- gold step kind and the distance big on top, the quest big and white, its objectives like the tracker's (done ones
-- grey), the rest small and dim; the height follows the content (empty lines take no room). The field names (win.head,
-- name, objs, npc, next, timing, rest, xp, hint, dist, guideBtn) stay what the rest of the file writes to.
local WIN_W = 258   -- with the portrait (PORTRAIT) as wide as the quest list it docks on (QuestList.lua W 330)
local PORTRAIT = 72   -- the NPC portrait left of the window (px)
local function fontOr(name, fallback) return (rawget(_G, name) and name) or fallback end
-- the next step right under the NPC (an arrow in front, no rule any more)
local LAYOUT = { { "name", 4 }, { "who", 3 }, { "next", 4 }, { "objs", 6 }, { "npc", 4 }, { "hint", 6 } }
-- the debug window under it (/m4-saga debug): planned vs real time, the rest, XP/h, plan and guide
local DLAYOUT = { { "qdelta", 0 }, { "timing", 4 }, { "rest", 2 }, { "xp", 2 }, { "stamp", 2 }, { "raw", 6 } }
relayout = function()
	if not win then return end
	if G and G.navCollapsed then   -- folded: only the bar (what to do, how far), as wide as the list under it
		for _, e in ipairs(LAYOUT) do win[e[1]]:Hide() end
		if win.portrait then win.portrait:Hide() end
		if win.foot then win.foot:Hide() end
		win:SetWidth(win.docked and WIN_W + PORTRAIT or WIN_W)
		win:SetHeight(win.topH + 4)
		if win.close and win.close.sign then win.close.sign() end
		return
	end
	local h, prev = win.topH + 6, win.top
	if win.foot then win.foot:Show() end
	for _, e in ipairs(LAYOUT) do
		local key, gap = e[1], e[2]
		local el = win[key]
		local shown
		if key == "rule" then
			shown = (win.next:GetText() or "") ~= ""
		else
			shown = (el:GetText() or "") ~= ""
		end
		el:SetShown(shown)
		if shown then
			el:ClearAllPoints()
			el:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -gap)
			h = h + gap + (key == "rule" and 1 or (el:GetStringHeight() or 0))
			prev = el
		end
	end
	-- (the footer row only when it says something: the arrows and "Bewerten" are gone)
	local foot = (win.foot and (win.foot:GetText() or "") ~= "" and win.foot:IsShown()) or (win.guideBtn and win.guideBtn:IsShown() and (win.guideBtn:GetText() or "") ~= "")
	local wh = math.floor(h + 8 + (foot and 24 or 6) + 0.5)
	-- with the NPC's portrait the window is at least tall enough for a portrait as tall as it is wide
	if win.portrait and win.portrait:IsShown() then wh = math.max(wh, (win.topH or 32) + 2 + PORTRAIT + 18) end
	win:SetHeight(wh)
	-- the debug window
	local dbg = win.dbg
	if not dbg then return end
	dbg:SetShown((G.debug and G.shown) and true or false)
	if not G.debug then return end
	local dh, dprev = 8, nil
	for _, e in ipairs(DLAYOUT) do
		local el = win[e[1]]
		local shown = (el:GetText() or "") ~= ""
		el:SetShown(shown)
		if shown then
			el:ClearAllPoints()
			if dprev then el:SetPoint("TOPLEFT", dprev, "BOTTOMLEFT", 0, -e[2]) else el:SetPoint("TOPLEFT", dbg, "TOPLEFT", 12, -8) end
			dh = dh + (dprev and e[2] or 0) + (el:GetStringHeight() or 0)
			dprev = el
		end
	end
	dbg:SetHeight(math.floor(dh + 8 + 0.5))
end

local function build()
	-- no ground: the tracker's header bar on top with what to do and the way to go, the quest like a tracker entry under
	-- it
	win = CreateFrame("Frame", "madefour_saga_guideframe", UIParent)
	win:SetSize(WIN_W, 140)
	win:SetFrameStrata("MEDIUM")
	win.topH = 32   -- (the tracker's header bar, QuestList.lua TOP_H)
	-- a click on the window opens the quest log at the step's quest; its buttons keep their own clicks
	win:SetScript("OnMouseUp", function(self, button)
		if button ~= "LeftButton" or self.isMoving then return end
		local s = steps and G and steps[G.idx or 0]
		if s and s.q and ns.OpenQuest then ns.OpenQuest(s.q) end
	end)
	win:SetClampedToScreen(true)
	win:EnableMouse(true); win:SetMovable(true); win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	-- the window hangs at its top left corner; an old position (another anchor) is turned into the top left one once
	local function pinTopLeft(self)
		local l, t = self:GetLeft(), self:GetTop()
		if not (l and t) then return end
		self:ClearAllPoints()
		self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
		G.point = { "TOPLEFT", "BOTTOMLEFT", l, t }
	end
	win:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		pinTopLeft(self)
	end)
	local pt = G.point
	if pt then win:SetPoint(pt[1], UIParent, pt[2], pt[3], pt[4]) else win:SetPoint("RIGHT", UIParent, "RIGHT", -80, -200) end
	if not (pt and pt[1] == "TOPLEFT" and pt[2] == "BOTTOMLEFT") then C_Timer.After(0, function() pinTopLeft(win) end) end

	local function fs(font, wrap)
		local t = win:CreateFontString(nil, "OVERLAY", font)
		t:SetJustifyH("LEFT"); t:SetWidth(WIN_W - 24); t:SetWordWrap(wrap ~= false)
		return t
	end
	-- top: the tracker's header bar (ui-questtracker-primary-objective-header; over the portrait's column too) with
	-- what to do left and the way still to go right, both in the tracker's header font
	local bar = win:CreateTexture(nil, "BACKGROUND")
	bar:SetPoint("TOPRIGHT", win, "TOPRIGHT", 0, 0)
	bar:SetPoint("TOPLEFT", win, "TOPLEFT", 0, 0)
	bar:SetHeight(win.topH)
	do
		-- (no atlas: an empty bar with a thin gold line under it)
		bar:SetColorTexture(0, 0, 0, 0)
		local line = win:CreateTexture(nil, "BACKGROUND")
		line:SetColorTexture(1, 0.82, 0, 0.4); line:SetHeight(1)
		line:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 3); line:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 3)
	end
	win.bar = bar
	-- (the texts on the bar's middle line: LEFT / RIGHT points only)
	win.head = fs(fontOr("ObjectiveTrackerHeaderFont", "GameFontNormal"), false)
	win.head:SetTextColor(1, 0.82, 0)
	win.head:SetPoint("LEFT", bar, "LEFT", 14, 0)
	win.head:SetPoint("RIGHT", bar, "RIGHT", -110, 0)
	win.dist = win:CreateFontString(nil, "OVERLAY", fontOr("ObjectiveTrackerHeaderFont", "GameFontHighlight"))
	win.dist:SetPoint("RIGHT", bar, "RIGHT", -24, 0); win.dist:SetJustifyH("RIGHT")
	win.dist:SetTextColor(1, 1, 1)
	-- (the first line under the bar hangs here)
	win.top = win:CreateTexture(nil, "ARTWORK")
	win.top:SetSize(1, 1); win.top:SetPoint("TOPLEFT", 12, -win.topH - 5)
	-- the quest like a tracker entry (gold title, up to two lines), its objectives as the tracker's lines (0.8 grey),
	-- then small and dim what else helps
	win.name = fs(fontOr("ObjectiveTrackerLineFont", "GameFontNormal"))
	do local c = rawget(_G, "OBJECTIVE_TRACKER_BLOCK_HEADER_COLOR"); if c then win.name:SetTextColor(c.r, c.g, c.b) else win.name:SetTextColor(1, 0.82, 0) end end
	if win.name.SetMaxLines then win.name:SetMaxLines(2) end
	-- a bit bigger than the tracker's lines
	do local f, sz, fl = win.name:GetFont(); if f and sz then win.name:SetFont(f, sz + 2, fl or "") end end
	-- the NPC the step is about: a tracker line right under the quest
	win.who = fs(fontOr("ObjectiveTrackerLineFont", "GameFontHighlight"), false)
	win.who:SetTextColor(0.8, 0.8, 0.8)
	win.objs = fs(fontOr("ObjectiveTrackerLineFont", "GameFontHighlight"))
	win.objs:SetTextColor(0.8, 0.8, 0.8)
	if win.objs.SetSpacing then win.objs:SetSpacing(4) end
	win.npc = fs("GameFontDisableSmall")
	win.rule = win:CreateTexture(nil, "ARTWORK")
	win.rule:SetColorTexture(1, 0.82, 0, 0.2); win.rule:SetSize(WIN_W - 24, 1); win.rule:Hide()   -- (not laid out any more)
	win.next = fs("GameFontDisable")   -- the next step: normal size, grey (small was too small)
	if win.next.SetSpacing then win.next:SetSpacing(1) end
	win.hint = fs("GameFontRedSmall")
	win:HookScript("OnHide", function() if relayout then relayout() end end)
	win:HookScript("OnShow", function() if relayout then relayout() end end)
	-- the debug window with the step's times, rest and the plan's raw step (dev/StepDebug.lua, left out of releases);
	-- without it these lines go nowhere
	if ns.BuildStepDebug then
		ns.BuildStepDebug(win, G, WIN_W)
	else
		local nop = { SetText = function() end, GetText = function() return "" end }
		win.qdelta, win.timing, win.rest, win.xp, win.stamp, win.raw = nop, nop, nop, nop, nop, nop
	end

	win.arrow = win:CreateTexture(nil, "OVERLAY")
	win.arrow:SetSize(42, 42)
	win.arrow:SetPoint("TOPRIGHT", -14, -14)
	win.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
	-- the arrow is not shown; its logic still runs - waypoints, arrival and the distance to go. SHOW_ARROW = true brings
	-- it back.
	if not SHOW_ARROW then win.arrow.Show = win.arrow.Hide end

	-- close: the tracker's red minus at the bar's right end, as on the quest list
	local close = CreateFrame("Button", nil, win)
	close:SetSize(16, 16); close:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
	close:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
	close:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
	-- minus: fold the window to its bar; plus: open again. Kept over a /reload (G.navCollapsed).
	close.sign = function()
		local key = (G and G.navCollapsed) and "expand" or "collapse"
		local n, pt = close:GetNormalTexture(), close:GetPushedTexture()
		if not (ns.TrackerAtlas and n and ns.TrackerAtlas(n, "ui-questtrackerbutton-" .. key .. "-all", true)) then
			close:SetNormalTexture((G and G.navCollapsed) and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
		elseif pt then ns.TrackerAtlas(pt, "ui-questtrackerbutton-" .. key .. "-all-pressed", true) end
	end
	close.sign()
	if ns.TrackerAtlas then
		local hl = close:CreateTexture(nil, "HIGHLIGHT")
		if ns.TrackerAtlas(hl, "ui-questtrackerbutton-red-highlight", true) then hl:SetBlendMode("ADD"); hl:SetPoint("CENTER") else hl:Hide() end
	end
	close:SetAlpha(0.7)
	close:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine((G and G.navCollapsed) and L["Expand navigator"] or L["Collapse navigator"], 1, 1, 1)
		GameTooltip:Show()
	end)
	close:SetScript("OnLeave", function(self) self:SetAlpha(0.7); GameTooltip:Hide() end)
	close:SetScript("OnClick", function()
		G.navCollapsed = not G.navCollapsed
		close.sign()
		refresh()
		if relayout then relayout() end
	end)
	win.close = close
	-- back / on: the spellbook's page arrows, small, bottom right
	local function arrowBtn(dir, x, fn)
		local b = CreateFrame("Button", nil, win)
		b:SetSize(22, 22); b:SetPoint("BOTTOMRIGHT", x, 5)
		b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Up")
		b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Down")
		b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		b:SetScript("OnClick", fn)
		return b
	end
	arrowBtn("Next", -6, function() if steps then setIndex(G.idx + 1, "skip") end end):Hide()
	arrowBtn("Prev", -28, function() if steps then setIndex(G.idx - 1, "back") end end):Hide()
	-- the guide shown, as plain small text; a click lists the character's guides to pick another one
	local gb = CreateFrame("Button", nil, win)
	gb:SetSize(WIN_W - 70, 18); gb:SetPoint("BOTTOMLEFT", 10, 7)
	local gt = gb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	gt:SetPoint("LEFT"); gt:SetPoint("RIGHT"); gt:SetJustifyH("LEFT"); gt:SetWordWrap(false)
	gb:SetFontString(gt)
	gb:SetScript("OnEnter", function() gt:SetTextColor(1, 1, 1) end)
	gb:SetScript("OnLeave", function() gt:SetTextColor(1, 0.82, 0) end)
	gb:SetScript("OnClick", function() toggleMenu() end)
	win.guideBtn = gb
	-- the footer: the step's time against the plan ("5:19 / 8:02 · 1 min vor dem Plan"), small, left of the arrows
	win.foot = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	win.foot:SetPoint("BOTTOMLEFT", 12, 10); win.foot:SetPoint("RIGHT", win, "RIGHT", -110, 0)
	win.foot:SetJustifyH("LEFT"); win.foot:SetWordWrap(false)
	-- "Bewerten": rate the quest of this step (rateMenu), small text left of the arrows
	local rb = CreateFrame("Button", nil, win)
	rb:SetSize(54, 16); rb:SetPoint("BOTTOMRIGHT", -54, 8)
	local rt = rb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	rt:SetPoint("RIGHT"); rt:SetText(L["Rate"])
	rb:SetFontString(rt)
	rb:SetScript("OnEnter", function() rt:SetTextColor(1, 0.82, 0) end)
	rb:SetScript("OnLeave", function() rt:SetTextColor(0.5, 0.5, 0.5) end)
	rb:SetScript("OnClick", function() rateMenu(rb) end)
	win.rateBtn = rb
	-- the NPC of the step as an animated portrait left of the window: head and shoulders; joined to the window without a
	-- gap or border, as tall as the window, on the window's own ground; shown only with an NPC id (accept / turn-in, or on
	-- the way to one)
	local pf = CreateFrame("Frame", nil, win)
	pf:SetWidth(PORTRAIT)
	pf:SetPoint("TOPRIGHT", win, "TOPLEFT", 0, -win.topH - 2)
	pf:SetPoint("BOTTOMRIGHT", win, "BOTTOMLEFT", 0, 0)
	local pm = CreateFrame("PlayerModel", nil, pf)
	pm:SetAllPoints()
	pf.model = pm
	pf:Hide()
	win.portrait = pf

	local acc, accText, accPull = 0, 0, 0
	local function tick(_, el)
		acc, accText, accPull = acc + el, accText + el, accPull + el
		if acc < 0.1 then return end
		acc = 0
		if accPull >= 0.5 then accPull = 0; ns.Time("guide:pull", updatePull) end
		if accText >= 2 then
			accText = 0
			if steps and steps[G.idx] then
				-- also here, not only on QUEST_LOG_UPDATE: the one at login comes before the plan is loaded, and a
				-- quest dropped while the addon was older never fires one again
				ns.Time("guide:dropped", watchDropped)
				ns.Time("guide:ahead", followAhead)
				if fits() then P.offSince = nil else P.offSince = P.offSince or GetTime() end
				-- a collecting step: done when its items are in the bags (itemsInBags), whether the quest is in the
				-- log or not - looting fires no quest event when the item is not the quest's own objective
				local s = steps[G.idx]
				if s.k == "objective" and s.ni and s.q and itemsInBags(s.ni) then
					setIndex(G.idx + 1); advance(); return
				end
			end
			ns.Time("guide:refresh", refresh)
		end
		local s = steps and steps[shownIdx()]
		-- a hearth step is done once the player stands at its inn, however he got there (hearthstone, Astral
		-- Recall, a mage portal, on foot)
		if s and s.k == "hearth" and s.m and s.x then
			local hx, hy = playerOn(s.m)
			local dh = hx and vec(s.m, hx, hy, s.x, s.y)
			-- fallback: the player is in the inn's zone (the map he stands on is the inn's map or lies inside it,
			-- e.g. a building of the city) - only for the step being the current one, as here
			local inZone = false
			local mm, guard = C_Map.GetBestMapForUnit("player"), 0
			while mm and mm > 0 and guard < 6 do
				if mm == s.m then inZone = true break end
				local info = C_Map.GetMapInfo(mm)
				mm, guard = info and info.parentMapID, guard + 1
				if info and info.mapType and info.mapType <= 2 then break end   -- continent reached
			end
			if ((dh and dh < 150) or inZone) and not UnitIsDeadOrGhost("player") then setIndex(G.idx + 1); advance(); return end
		end
		if s and UnitOnTaxi("player") then
			-- in the air: time since take-off, and the time left when this route was flown before (else the plan's)
			win.arrow:Hide()
			local flown, known, to = nil, nil, nil
			if ns.Flight then flown, known, to = ns.Flight() end
			local total = known or (s.k == "fly" and tonumber(s.s)) or nil
			-- no take-off time from the recorder yet: the step's own clock
			flown = flown or (s.k == "fly" and G.stepSpent) or nil
			-- top right "5:19 / 8:02": flown / the whole flight (measured on this route before, else the plan's)
			if flown then
				win.dist:SetText(total and (clockTime(flown) .. " / " .. clockTime(total)) or clockTime(flown))
				win.npc:SetText("")
			else
				win.dist:SetText("")
			end
			if relayout then C_Timer.After(0, relayout) end
			return
		end
		if not s then win.arrow:Hide(); win.dist:SetText(""); return end
		-- in the quest area nothing, away from it the distance to where something is still missing (QuestArea.lua)
		local qa = ns.QuestArea and ns.QuestArea.cur
		if qa and qa.s == s then
			win.arrow:Hide()
			win.dist:SetText(qa.away and qa.td and fmtDist(qa.td) or "")
		else
			qa = nil
		end
		-- collecting (the plan sends t and the places pts): the arrow leads to the nearest place not visited in
		-- the last SPAWN_AGAIN seconds (a place passed within SPAWN_YD counts as visited - looted or empty)
		if s.k == "objective" and s.t ~= "kill" and s.pts and s.pts[1] then
			if NV.visitedFor ~= G.idx then NV.visitedFor, NV.visitedPts, NV.spotDoneN = G.idx, {}, nil end
			local pm = s.pts[1]
			local qx, qy = playerOn(pm)
			if qx then
				local best, bd, bk
				local now = GetTime()
				-- a place where an objective of the quest just got finished is used up for this step - it is not
				-- offered again after SPAWN_AGAIN. Respawning things finish their objective only with the last one, so for them
				-- nothing changes.
				local nd = 0
				for _, o in ipairs(s.q and ns.Objectives(s.q) or {}) do if o.finished then nd = nd + 1 end end
				if NV.spotDoneN and nd > NV.spotDoneN then
					local ud, uk
					for i = 2, #s.pts - 1, 2 do
						local dd = vec(pm, qx, qy, s.pts[i], s.pts[i + 1])
						if dd and dd <= YD.used and (not ud or dd < ud) then ud, uk = dd, i / 2 end
					end
					if uk then NV.visitedPts[uk] = math.huge end
				end
				NV.spotDoneN = nd
				for i = 2, #s.pts - 1, 2 do
					local k = i / 2
					local seen = NV.visitedPts[k]
					if not seen or now - seen > SPAWN_AGAIN then
						local dd = vec(pm, qx, qy, s.pts[i], s.pts[i + 1])
						if dd and (not bd or dd < bd) then best, bd, bk = i, dd, k end
					end
				end
				-- for the minimap (map/*Route.lua): the place to go next and the ones visited lately
				local sp = ns.spots or {}   -- (one table, filled anew: no garbage every tick)
				sp.idx, sp.target, sp.visited, sp.again = G.idx, bk, NV.visitedPts, SPAWN_AGAIN
				ns.spots = sp
				if best then
					if bd < SPAWN_YD then NV.visitedPts[bk] = now end
					local _, bb = vec(pm, qx, qy, s.pts[best], s.pts[best + 1])
					local facing = GetPlayerFacing and GetPlayerFacing()
					if qa then return end
					if facing and bb then win.arrow:SetRotation(bb - facing); win.arrow:Show() else win.arrow:Hide() end
					win.dist:SetText(fmtDist(bd))
					return
				end
			end
		end
		if qa then return end
		local m, x, y = aim(s)
		local px, py
		if m and x then px, py = playerOn(m) end
		if not px then win.arrow:Hide(); win.dist:SetText(""); return end
		if caveMode() then win.arrow:Hide(); win.dist:SetText(""); return end
		-- a later waypoint already reached (a corner cut, a point passed wider than WAYPOINT_YD): the ones before it
		-- count as done - the farthest one ahead within WAYPOINT_YD wins, the arrow never points back
		local n = pathLen(s)
		-- the minimap took a shortcut onto the way (map/*Route.lua): the waypoints before it count as passed
		local rj = ns.RouteJump
		if rj and rj.path == s.path and rj.j and math.floor(rj.j / 2) > NV.wp and math.floor(rj.j / 2) <= n then
			NV.wp = math.floor(rj.j / 2)
			m, x, y = aim(s)
		end
		-- walking beside the route (parallel, more than WAYPOINT_YD off it) never reaches its points: the arrow kept
		-- pointing back at a point passed long ago. The route's segment nearest to the player (from the current one
		-- on, a window ahead) decides: its end point is aimed at - only ever forward. Farther than YD.join off the
		-- route the arrow leads the shortest way onto it (the nearest point of that segment) instead.
		local joinX, joinY, joinRest
		if n > 1 and s.path[1] == m and s.k ~= "objective" then
			local size = worldSize(m)
			if size then
				local qx, qy = px * size[1], py * size[2]
				local best, bestK, bestT, bestL = math.huge, nil, 0, 0
				for k = math.max(1, NV.wp - 1), math.min(n - 1, NV.wp + 60) do
					local ax, ay = pathPoint(s, k)
					local bx, by = pathPoint(s, k + 1)
					ax, ay, bx, by = ax * size[1], ay * size[2], bx * size[1], by * size[2]
					local dx, dy = bx - ax, by - ay
					local l2 = dx * dx + dy * dy
					local t = l2 > 0 and math.max(0, math.min(1, ((qx - ax) * dx + (qy - ay) * dy) / l2)) or 0
					local ex, ey = ax + t * dx - qx, ay + t * dy - qy
					local dd = ex * ex + ey * ey
					if dd < best then best, bestK, bestT, bestL = dd, k, t, math.sqrt(l2) end
				end
				if bestK and bestK + 1 > NV.wp then
					NV.wp = bestK + 1
					m, x, y = aim(s)
				end
				if bestK and best > YD.join * YD.join then
					local ax, ay = pathPoint(s, bestK)
					local bx, by = pathPoint(s, bestK + 1)
					joinX, joinY = ax + bestT * (bx - ax), ay + bestT * (by - ay)
					joinRest = (1 - bestT) * bestL + pathRest(s, bestK + 1)
				end
			end
		end
		if n > 0 and s.path[1] == m then
			for j = n, NV.wp + 1, -1 do
				local jx, jy = pathPoint(s, j)
				local dj = vec(m, px, py, jx, jy)
				if dj and dj < WAYPOINT_YD then
					NV.wp = j
					m, x, y = aim(s)
					break
				end
			end
		end
		local d, b = vec(m, px, py, x, y)
		-- waypoint reached: aim at the next one (skip ahead while the following ones are near too)
		-- (past the path's end the aim is the step's own place, on its own map: the player's position there anew)
		local guard = pathLen(s)
		while d and d < WAYPOINT_YD and guard > 0 and NV.wp <= pathLen(s) do
			guard = guard - 1
			NV.wp = NV.wp + 1
			local m0 = m
			m, x, y = aim(s)
			if m ~= m0 then px, py = playerOn(m) end
			if not px then break end
			d, b = vec(m, px, py, x, y)
		end
		if not px then win.arrow:Hide(); win.dist:SetText(""); return end
		if joinX then d, b = vec(m, px, py, joinX, joinY) end   -- off the route: straight onto it first
		if s.k == "travel" and s.x then
			-- (px, py are on the path's map; a city's walk can run on the city map while the step's place is given on
			-- the zone around it: the distance then from the player's position on the step's own map)
			local sx, sy = px, py
			if s.m ~= m then sx, sy = playerOn(s.m) end
			local dt = sx and vec(s.m, sx, sy, s.x, s.y)
			if dt and dt < ARRIVE_YD and not P.away and not UnitIsDeadOrGhost("player") then setIndex(G.idx + 1); advance(); return end
		end
		-- a walk to a quest area: done once the player stands in it
		if s.k == "travel" and not P.away and ns.QuestArea and not UnitIsDeadOrGhost("player") then
			local j = findAhead(function(t) return not MOVE[t.k] end, 4)
			if j and steps[j].k == "objective" and ns.QuestArea.Inside(steps[j]) then setIndex(j); advance(); return end
		end
		local facing = GetPlayerFacing and GetPlayerFacing()
		if d and facing then
			win.arrow:SetRotation(b - facing); win.arrow:Show()
		else
			win.arrow:Hide()
		end
		-- the distance shown is the way still to go to the step's goal (to the waypoint ahead, then along the
		-- path), not to the next waypoint the arrow aims at
		local togo = d
		if joinX and d then togo = d + joinRest
		elseif d and pathLen(s) > 0 and NV.wp <= pathLen(s) and s.k ~= "objective" then togo = d + pathRest(s, NV.wp) end
		win.dist:SetText(togo and fmtDist(togo) or "")
	end
	-- the step logic runs on a frame of its own
	win.driver = CreateFrame("Frame")
	win.driver:SetScript("OnUpdate", function(self, el) ns.Time("guide:update", tick, self, el) end)
	win.driver:Hide()
end

-- "27.11. 17:52" from plan.createdAt ("YYYY-MM-DD HH:MM:SS", local time of the planner)
local function planStamp()
	local y, mo, d, h, mi = tostring(plan and plan.createdAt or ""):match("^(%d+)-(%d+)-(%d+)[ T](%d+):(%d+)")
	return y and ("%s.%s. %s:%s"):format(d, mo, h, mi) or L["no date"]
end

-- "Ziel: Stufe 60 · " / "Ziel: Vorquests Zul'Farrak · "
goalText = function()
	if plan.targetLevel then return L["Goal: level "] .. plan.targetLevel .. " · " end
	if plan.dungeon then return L["Goal: pre-quests "] .. plan.dungeon .. " · " end
	return ""
end

-- detours (logic/Detours.lua) ------------------------------------------------------------------------------------
wayBack = ns.Detours.wayBack
levelHint = ns.Detours.levelHint

-- portrait -------------------------------------------------------------------------------------------------------
-- the NPC by id (plan step field nid); the client knows a creature's model only once it has its data (seen it this
-- session or cached): until then the model stays empty and is asked again on each refresh (every 2 s at most)
showPortrait = function(id)
	local pf = win and win.portrait
	if not pf then return end
	id = tonumber(id)
	if not id or P.dRun or (G and G.navCollapsed) then
		pf.id = nil
		-- docked without an NPC: the window takes the portrait's column - its text starts at the list's left edge
		pf:Hide()
		win:SetWidth(win.docked and WIN_W + PORTRAIT or WIN_W)
		if win.bar then win.bar:SetPoint("TOPLEFT", win, "TOPLEFT", 0, 0) end
		return
	end
	win:SetWidth(WIN_W)
	-- (the header bar over the portrait's column too)
	if win.bar then win.bar:SetPoint("TOPLEFT", win, "TOPLEFT", -PORTRAIT, 0) end
	local m = pf.model
	local empty = not (m.GetModelFileID and m:GetModelFileID())
	if pf.id ~= id or (empty and GetTime() - (pf.at or 0) > 2) then
		pf.id, pf.at = id, GetTime()
		if m.ClearModel then m:ClearModel() end
		pcall(m.SetCreature, m, id)
		if m.SetPortraitZoom then m:SetPortraitZoom(0.65) end   -- a bit further out: head and chest
		if m.SetCamDistanceScale then m:SetCamDistanceScale(1) end
	end
	pf:Show()
end

-- step icon (ui/hud/StepIcon.lua) --------------------------------------------------------------------------------
local dropNpc = ns.StepIcon.dropNpc
local killNpc = ns.StepIcon.killNpc
stepIcon = ns.StepIcon.stepIcon
local dropMany = false   -- the current step's drop has several mobs (the portrait then shows none)

-- rating ---------------------------------------------------------------------------------------------------------
-- The player rates the quest of the current step (or of the next quest step on the way): a recorder event "na"
-- npc "Bewertung:<v>:<level>" goes to the planner (planner2.load_rec -> planner2_core hard_state: gruppe / bug are
-- not planned solo any more, schwer only without mobs above the player). gruppe / bug: the quest's steps are passed
-- over at once (stateDone); kept in G.rated.
local RATINGS = {
	{ "solo", L["Fine solo"] },
	{ "schwer", L["Hard, but doable solo"] },
	{ "gruppe", L["Not doable solo – needs a group"] },
	{ "bug", L["Bugged / does not work"] },
}
local function rateQuest()
	if not steps then return nil end
	for j = G.idx, math.min(#steps, G.idx + 4) do
		local s = steps[j]
		if s and s.q and (s.k == "accept" or s.k == "objective" or s.k == "turnin") then return s.q, ns.StepText.Quest(s.q, s.n) end
		if s and not MOVE[s.k] then break end
	end
end
rateMenu = function(anchor)
	local q, qn = rateQuest()
	if q and ns.RatingMenu then ns.RatingMenu(anchor, q, qn, RATINGS) end
end
-- rate quest q (v: a RATINGS key) - from the rating menu and the report dialog; "gruppe" / "bug" pass the quest over,
-- the guide moves on when it is the step's quest
ns.RateQuest = function(q, v, qn)
	if not (q and G) then return end
	G.rated = G.rated or {}
	G.rated[q] = v
	ns.Send("rating", { q = q, v = v, l = UnitLevel("player") })
	qn = qn or C_QuestLog.GetTitleForQuestID(q) or ("Quest " .. q)
	print((L["|cff34c759made four Saga|r: %s rated – goes to the planner with the next upload."]):format(qn))
	if v == "gruppe" or v == "bug" then
		if C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(q) then
			print(L["|cff34c759made four Saga|r: The guide skips it. Abandon it in the quest log to free the slot."])
		end
		if rateQuest() == q then advance() end
	end
	if refresh then refresh() end
end

-- dungeons ------------------------------------------------------------------------------------------------------
-- In a dungeon / raid the window shows the run instead of the step: XP since entering (and the share of the level),
-- gold (looted and sold, repairs off), time, XP/h. Each run is kept in madefour_saga_db.dungeonRuns (newest 100: name,
-- instance id, level, start, seconds, xp, money) for the planner later. Leaving for a moment (dead, out to the vendor)
-- and coming back within 15 min goes on with the same run. The step window stays when the current step itself lies in
-- the instance.
local dungeonCheck = ns.DungeonRun.Check   -- (logic/DungeonRun.lua: P.dRun)

local function coins(c)
	if not GetCoinTextureString then return tostring(c) end
	return (c < 0 and "-" or "") .. GetCoinTextureString(math.abs(c))
end

-- loot rolls (Loot.lua): for LOOT_SHOW seconds after the last roll event the dungeon view shows the newest item
-- with every player's choice and number (highest first, the winner green, passed grey) and the older items' winners
local LOOT_SHOW = 45
local ROLLKIND = { need = L["Need"], greed = L["Greed"], de = L["Disenchant"], pass = L["Pass"] }
local function fillLoot()
	if not ns.LootRolls then return false end
	local items, at = ns.LootRolls()
	if not (items and items[1]) then return false end
	local e = items[1]
	-- once given out 10 s, else 45 s
	if GetTime() - (at or 0) > (e.done and 10 or LOOT_SHOW) then return false end
	local rows = {}
	for name, p in pairs(e.players) do rows[#rows + 1] = { key = name, name = p.display or name, kind = p.kind, roll = p.roll } end
	local order = { need = 1, greed = 2, de = 3, pass = 4 }
	table.sort(rows, function(a, b)
		if (a.roll ~= nil) ~= (b.roll ~= nil) then return a.roll ~= nil end
		if a.roll and b.roll and a.roll ~= b.roll then return a.roll > b.roll end
		if (order[a.kind] or 9) ~= (order[b.kind] or 9) then return (order[a.kind] or 9) < (order[b.kind] or 9) end
		return a.name < b.name
	end)
	-- the item with its icon, the winner big under it, then the rolls - the number first, highest on top, the kind in its
	-- colour; the older items small at the bottom
	local KCOL = { need = "|cffff9a3c", greed = "|cff7fd36b", de = "|cffb48cff", pass = "|cff8e8e93" }
	local me = UnitName("player")
	local lines = {}
	for _, r in ipairs(rows) do
		local won = e.winner and r.key == e.winner
		local mine = me and (r.key == me or r.name == me)
		local nameCol = won and "|cff34c759" or (r.kind == "pass" and "|cff8e8e93" or "|cffffffff")
		lines[#lines + 1] = ("%s  %s%s%s|r  %s%s|r"):format(
			r.roll and ((won and "|cff34c759" or "|cffffd100") .. r.roll .. "|r") or "|cff5a5a5a––|r",
			nameCol, r.name, mine and " (du)" or "",
			KCOL[r.kind] or "|cffaaaaaa", ROLLKIND[r.kind] or r.kind or "")
	end
	if #lines == 0 then lines[1] = L["|cff8e8e93rolling …|r"] end
	local older = {}
	for k = 2, #items do
		local o = items[k]
		local who_ = o.winner and (o.winner == me and L["you"] or o.winner) or (o.done and L["all pass"] or L["rolling"])
		older[#older + 1] = ("%s  >  %s"):format(o.item or "?", who_)
	end
	local icon = ""
	if e.item and C_Item and C_Item.GetItemInfoInstant then
		local ok, _, _, _, _, tex = pcall(C_Item.GetItemInfoInstant, e.item)
		if ok and tex then icon = "|T" .. tex .. ":18:18:0:-2|t " end
	end
	win.head:SetText("Loot")
	win.name:SetText(icon .. (e.item or "?"))
	local wr
	for _, r in ipairs(rows) do if e.winner and r.key == e.winner then wr = r end end
	if e.done then
		win.who:SetText(e.winner and ((L["|cff34c759%s wins|r"]):format(e.winner == me and "Du" or (e.winnerShown or e.winner))
			.. (wr and wr.roll and ("  ·  %s %s"):format(ROLLKIND[wr.kind] or "", tostring(wr.roll)) or "")) or L["|cff8e8e93All pass|r"])
	else
		win.who:SetText(L["|cffffd100Rolling …|r"])
	end
	win.objs:SetText(table.concat(lines, "\n"))
	win.next:SetText("")
	win.npc:SetText(#older > 0 and ("Vorher:\n" .. table.concat(older, "\n")) or "")
	win.hint:SetText(""); win.timing:SetText(""); win.rest:SetText(""); win.stamp:SetText(""); win.raw:SetText(""); win.qdelta:SetText("")
	win.xp:SetText(xpLine())
	win.foot:SetText(P.dRun and ("%s · %s XP"):format(P.dRun.name or "Dungeon", groupDigits(P.dRun.xp)) or "")
	win.arrow:Hide(); win.dist:SetText("")
	return true
end

-- true when the window shows the dungeon run (and filled it)
local function fillDungeon()
	if not P.dRun then return false end
	local s = steps and steps[G.idx]
	local m = s and ((s.path and s.path[1]) or s.m)
	if m and C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") == m then return false end
	P.dRun.sec = GetTime() - P.dRun.t0
	if fillLoot() then return true end
	local mx = UnitXPMax("player") or 0
	-- the dungeon's picture behind the window and its open quests
	local DG_ = ns.Dungeons
	local dd = DG_ and DG_.Match and DG_.Match(P.dRun.name)
	-- the banner's strip, as wide as the window on its top, fading into the dark under it
	if not win.dunBg then
		win.dunBg = win:CreateTexture(nil, "BACKGROUND", nil, -7)
		win.dunBg:SetPoint("TOPLEFT"); win.dunBg:SetPoint("TOPRIGHT")
		win.dunShade = win:CreateTexture(nil, "BACKGROUND", nil, -6)
		win.dunShade:SetAllPoints()
		win.dunShade:SetColorTexture(0, 0, 0, 0.45)
		-- (the picture's lower part: the same picture, its alpha running out to nothing at the bottom - no hard edge)
		win.dunFade = win:CreateTexture(nil, "BACKGROUND", nil, -7)
		win.dunFade:SetPoint("TOPLEFT", win.dunBg, "BOTTOMLEFT"); win.dunFade:SetPoint("TOPRIGHT", win.dunBg, "BOTTOMRIGHT")
		if win.dunFade.SetGradient and CreateColor then
			pcall(win.dunFade.SetGradient, win.dunFade, "VERTICAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 1))
		elseif win.dunFade.SetGradientAlpha then
			win.dunFade:SetGradientAlpha("VERTICAL", 1, 1, 1, 0, 1, 1, 1, 1)
		end
	end
	if DG_ and DG_.Image then
		local img = DG_.Image(dd or { name = P.dRun.name })
		win.dunBg:SetTexture(img); win.dunFade:SetTexture(img)
		local w = win:GetWidth() or 330
		local f = (96 / 330) * (4 / 3)   -- (Dungeons.lua banner: 330 x 96)
		local top, bottom, cut = 0.5 - f / 2, 0.5 + f / 2, 0.15   -- (the upper 15 % solid, the rest fading out)
		local mid = top + (bottom - top) * cut
		win.dunBg:SetTexCoord(0, 1, top, mid)
		win.dunBg:SetHeight(w * 96 / 330 * cut)
		win.dunFade:SetTexCoord(0, 1, mid, bottom)
		win.dunFade:SetHeight(w * 96 / 330 * (1 - cut))
		win.dunBg:Show(); win.dunShade:Show(); win.dunFade:Show()
	end
	win.head:SetText("Dungeon")
	win.name:SetText(P.dRun.name or "Dungeon")
	win.who:SetText((L["Level %d · since %s"]):format(P.dRun.lvl or UnitLevel("player"), fmtTime(P.dRun.sec)))
	local lines = {
		("|cffffffffXP|r  %s%s"):format(groupDigits(P.dRun.xp), mx > 0 and (L[" (%d%% of a level)"]):format(math.floor(P.dRun.xp / mx * 100 + 0.5)) or ""),
		("|cffffffffGold|r  %s"):format(coins(P.dRun.money)),
	}
	if P.dRun.sec >= 120 then
		lines[#lines + 1] = (L["|cffffffffper hour|r  %s XP · %s"]):format(groupDigits(P.dRun.xp / P.dRun.sec * 3600),
			coins(math.floor(P.dRun.money / P.dRun.sec * 3600 / 100) * 100))
	end
	-- the quests first, the run's figures under them; with the made four app's run (plan.run, Dungeons.lua RunView) its
	-- tracker: objectives with their bosses, "Jetzt looten!", quests to take inside, the next quest boss
	local rv = ns.RunView and ns.RunView()
	if rv then win.who:SetText(rv.who or (L["Level %d · since %s"]):format(P.dRun.lvl or UnitLevel("player"), fmtTime(P.dRun.sec))) end
	local ql_ = (rv and rv.lines) or (dd and DG_.QuestLines(dd)) or {}
	-- (in a run of the made four app's guide only one short line of figures, and only once there are some)
	if rv then
		lines = (P.dRun.xp or 0) > 0 and { ("|cff8e8e93XP %s · %s|r"):format(groupDigits(P.dRun.xp), coins(P.dRun.money)) } or {}
	end
	if #ql_ > 0 then
		if #lines > 0 then ql_[#ql_ + 1] = " " end
		for _, l in ipairs(lines) do ql_[#ql_ + 1] = l end
		lines = ql_
	end
	win.objs:SetText(table.concat(lines, "\n"))
	win.m4FaceArgs = { rv and rv.faces, lines }   -- (the bosses' portraits: placed after relayout, refresh)
	win.next:SetText("")
	win.npc:SetText(""); win.hint:SetText(rv and rv.hint or ""); win.timing:SetText(""); win.rest:SetText(""); win.stamp:SetText(""); win.raw:SetText(""); win.qdelta:SetText("")
	win.xp:SetText(xpLine())
	win.foot:SetText("")
	win.arrow:Hide(); win.dist:SetText("")
	return true
end

local fill
refresh = function()
	if not win then return end
	fill()
	relayout()
	if win.m4FaceArgs and ns.RunFaces then pcall(ns.RunFaces, win, win.m4FaceArgs[1], win.m4FaceArgs[2]) end
end
fill = function()
	if win.guideBtn then
		win.guideBtn:SetText(plan and ("Guide: " .. tostring(plan.name or (plan.targetLevel and (L["Level "] .. plan.targetLevel)) or "Plan")) or "Guide: –")
		win.guideBtn:Hide()   -- the guide picker is not shown (/m4-saga guides lists and picks them)
	end
	if ns.GuideKindSwitch then ns.GuideKindSwitch() end   -- (the switch on the bar)
	if win.rateBtn then win.rateBtn:Hide() end
	if P.dRun or not (steps and steps[G.idx]) then showPortrait(nil) end   -- (else set with the NPC line below)
	if win.dunBg then win.dunBg:Hide(); win.dunShade:Hide(); win.dunFade:Hide() end   -- (shown again by fillDungeon)
	if win.m4Faces then for _, f in ipairs(win.m4Faces) do f:Hide() end end
	win.m4FaceArgs = nil
	if fillDungeon() then return end
	if not steps then
		win.head:SetText("made four Saga")
		win.name:SetText(L["No plan loaded"])
		win.npc:SetText(L["Plans come through made four Data: the app, or /m4-data import."])
		win.objs:SetText(""); win.next:SetText(""); win.rest:SetText(""); win.hint:SetText(""); win.timing:SetText("")
		win.who:SetText(""); win.stamp:SetText(""); win.raw:SetText(""); win.qdelta:SetText(""); win.foot:SetText("")
		win.xp:SetText(xpLine())
		win.arrow:Hide(); win.dist:SetText("")
		return
	end
	local s = steps[shownIdx()]
	if not s then
		win.head:SetText(L["Plan finished"])
		win.name:SetText(plan.kind == "dungeon" and (L["Guide done – "] .. tostring(plan.dungeon or "Dungeon") .. L[" can come"]) or L["Time for a new plan"])
		win.npc:SetText(goalText() .. L["Plan of "] .. planStamp())
		win.objs:SetText(""); win.next:SetText(""); win.rest:SetText(""); win.hint:SetText("")
		win.who:SetText(""); win.stamp:SetText(""); win.raw:SetText(""); win.qdelta:SetText("")
		win.xp:SetText(xpLine())
		local d = G.delta or 0
		win.foot:SetText(math.abs(d) < 60 and L["Plan: done on time"]
			or (d > 0 and (L["Plan: took %s longer"]):format(fmtTime(d)) or (L["Plan: %s faster"]):format(fmtTime(-d))))
		win.arrow:Hide(); win.dist:SetText("")
		return
	end
	-- no arrow character: the game font has none (it showed as a box)
	local qicon = stepIcon(s)
	qicon = qicon and ("|T" .. qicon .. ":16:16:0:-1|t ") or ""
	local head, name = ns.StepText.Head(s), ns.StepText.Name(s)   -- (the step number is in the debug window)
	if s.k == "travel" and s.purpose ~= "fm" and s.purpose ~= "zep" and s.purpose ~= "inn" then
		-- walking straight to an accept / turn-in: the gold ! / ? in the small line; a walk to a flight master / zeppelin
		-- keeps saying so (the NPC after the flight was named "Laufen zur Annahme")
		local n_ = steps[G.idx + 1]
		if n_ and n_.k == "accept" then head = L["|TInterface\\GossipFrame\\AvailableQuestIcon:13:13:0:-1|t Walk to accept"]
		elseif n_ and n_.k == "turnin" then head = L["|TInterface\\GossipFrame\\ActiveQuestIcon:13:13:0:-1|t Walk to turn in"] end
	end
	-- leaving a quest's cave (caveMode "out"): only "Höhle verlassen" with its own symbol - no quest, NPC or
	-- portrait (that mixed the next NPC into it); no arrow and distance either (tick)
	local cave = not P.pulled and not P.away and caveMode() == "out"
	if P.away and s == steps[P.away] and not P.pulled then
		head = L["Back to the quest area"]
		name = steps[G.idx] and ns.StepText.Name(steps[G.idx]) or name
	end
	if P.pulled and s == steps[P.pulled] and s.k ~= "objective" then
		head = s.k == "accept" and L["|TInterface\\GossipFrame\\AvailableQuestIcon:13:13:0:-1|t Accept right here"]
			or L["|TInterface\\GossipFrame\\ActiveQuestIcon:13:13:0:-1|t Turn in right here"]
	end
	if (s.cls or ns.IsClassQuest(s.q)) and ns.ClassTag then head = head .. "  ·  " .. ns.ClassTag() end
	win.head:SetText(head)
	-- a flight on two lines (StepText.FlyName): from, then an arrow and the destination
	if s.k == "fly" and ns.StepText.FlyName(s) then name = ns.StepText.FlyName(s) end
	-- (a long destination may wrap: one line more for a flight)
	if win.name.SetMaxLines then win.name:SetMaxLines(s.k == "fly" and 3 or 2) end
	win.name:SetText(qicon .. ((s.k ~= "fly" and s.q and ns.TrackerQuestTitle and ns.TrackerQuestTitle(s.q, name)) or name))
	-- the quest's own time (Recorder.lua: online while open, accept -> objectives done) where no NPC is shown
	local qline = ""
	if false and s.q and ns.QuestTime then
		local sec, done, sinceAccept = ns.QuestTime(s.q)
		if sec then
			qline = done and (L["Quest done in %s"]):format(fmtTime(sec))
				or (L["Quest open for %s%s"]):format(fmtTime(sec), sinceAccept and "" or L[" (taken before the measurement)"])
		end
	end
	-- the NPC: this step's, or - on a walk that leads straight to an accept / turn-in - that one. Not on the way to a
	-- flight master or a flight: the NPC after the flight (with portrait) looked like the one walked to
	local who, whoId = s.npc, s.nid
	if not who and s.k == "travel" then
		local n_ = steps[G.idx + 1]
		if n_ and (n_.k == "accept" or n_.k == "turnin") then who, whoId = n_.npc, n_.nid end
	end
	-- a drop: that mob, with portrait ("Beute von X"; "X u. a." when more mobs drop it; the name once the client knows it)
	dropMany = false
	if not who then
		local d, many = dropNpc(s)
		if d then
			local nm = ns.NpcName and ns.NpcName(d)
			who, whoId = "Drop: " .. (nm or "…") .. (many and " u. a." or ""), d
			dropMany = many and true or false
		end
	end
	-- a kill objective of named mobs: the one of the first open objective ("Töten: X")
	if not who then
		local k, nm = killNpc(s)
		if k then who, whoId = nm and (L["Kill: "] .. nm) or L["Kill: …"], k end
	end
	-- an escort (Escort.lua): "Begleiten: X" and how far X is, instead of the walk to the target area
	if not cave and ns.Escort and ns.Escort(s) then head = ns.Escort(s).head; who, whoId = s.npc or who, whoId end
	if cave then
		head, who, whoId, qline = "", nil, nil, ""
		win.name:SetText(L["|TInterface\\AddOns\\madefour-saga\\media\\icons\\cave:16:16:0:-1|t Leave the building / cave"])
	end
	win.head:SetText(head)
	win.who:SetText(who or "")
	showPortrait(who and whoId)
	win.npc:SetText(qline)
	win.stamp:SetText((L["Step %d / %d · plan of %s%s"]):format(G.idx, #steps, planStamp(), plan.name and (" · " .. tostring(plan.name)) or ""))
	win.raw:SetText(G.debug and (L["|cffffd100From the plan (step %d):|r"] .. string.char(10)):format(shownIdx()) .. table.concat(ns.GuideRawLines(s), string.char(10)) or "")
	local objLines = objectiveLines(s)
	for _, l in ipairs(alsoLines(s)) do objLines[#objLines + 1] = l end
	-- a walk to an objective: that step's objectives already, dim grey
	if s.k == "travel" and #objLines == 0 and steps[G.idx + 1] and steps[G.idx + 1].k == "objective" then
		for _, l in ipairs(objectiveLines(steps[G.idx + 1])) do
			objLines[#objLines + 1] = "|cff6e6e73" .. l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r"
		end
	end
	local al = not P.pulled and s == steps[G.idx] and alongLine()
	if al then objLines[#objLines + 1] = al end
	if not cave and ns.Escort and ns.Escort(s) then objLines[#objLines + 1] = ns.Escort(s).line end
	-- an NPC walking around (map/*Route.lua, patrol): / "ist in Sicht"
	if not cave and ns.PatrolLine and ns.PatrolLine(s, steps[G.idx + 1]) then objLines[#objLines + 1] = ns.PatrolLine(s, steps[G.idx + 1]) end
	-- hearthstone on cooldown: "Ruhestein noch 9 min – zum Flugmeister Thunder Bluff laufen und fliegen"
	if s.k == "hearth" and ns.HearthDetour then
		local left, fp = ns.HearthDetour()
		if left then
			objLines[#objLines + 1] = (L["|cffff9f0aHearthstone %d min left – walk to flight master %s and fly|r"])
				:format(math.ceil(left / 60), (fp or ""):match("^([^,]+)") or fp or "")
		end
	end
	win.objs:SetText(table.concat(objLines, "\n"))
	-- no next step any more - only the current one is shown
	win.next:SetText("")
	-- the quest's time left in the debug window
	local ql = not cave and questLeft()
	win.foot:SetText("")
	win.timing:SetText(ql and (L["Quest about %s left"]):format(ql < 60 and "1 min" or fmtTime(ql)) or "")
	win.qdelta:SetText(G.debug and not cave and ns.QuestDelta() or "")
	local rest = 0
	for j = G.idx, #steps do rest = rest + (tonumber(steps[j].s) or 0) end
	local pl = plannedLevel(G.idx)
	if plan.targetLevel then
		win.rest:SetText((L["%s left to level %s%s"]):format(fmtTime(rest), tostring(plan.targetLevel),
			pl and (L[" · by the plan now level "] .. pl) or ""))
	else
		win.rest:SetText((L["About %s left · %s"]):format(fmtTime(rest), plan.dungeon and (L["Goal: entrance "] .. plan.dungeon) or (plan.name or L["Goal"])))
	end
	win.xp:SetText(xpLine())
	-- a detour: no warning, just the way back into the plan - only when it needs a flight or another continent; in walking
	-- range the window's distance says enough
	local back, backHead = wayBack(s)
	if not backHead and not (P.offSince and GetTime() - P.offSince > 20) then back = nil end
	if backHead and not cave then win.head:SetText(backHead) end
	if P.naHint and P.naStep == G.idx then
		win.hint:SetText(P.naHint)
	elseif P.LevelHint and P.LevelHint(G.idx) then
		win.hint:SetText("|cffff9a3c" .. P.LevelHint(G.idx) .. "|r")   -- (Progress.lua: the accept's minimum level)
	elseif back then
		win.hint:SetText("|cffd8c9a3" .. back .. "|r")
	elseif ns.PlanDriftHint and plan and (plan.kind or "level") == "level" and ns.PlanDriftHint() then
		win.hint:SetText("|cffff9a3c" .. ns.PlanDriftHint() .. "|r")   -- (Dungeons.lua: levels outside the plan)
	elseif levelHint() then
		win.hint:SetText("|cff8e8e93" .. levelHint() .. "|r")
	elseif P.hold then
		win.hint:SetText(L["|cffaaaaaa(stepped back by hand – > goes on)|r"])
	elseif ns.StepText.Hint(s) then
		win.hint:SetText("|cffd8c9a3" .. ns.StepText.Hint(s) .. "|r")   -- (the plan's hints: rare mob, dungeon quests)
	else
		win.hint:SetText("")
	end
end

-- Where the step is shown: in the quest list under the minimap (QuestList.lua, as its "Jetzt" entry, from
-- ns.GuideView); the floating window only with the setting navWindow (default on, docked over the list), or when the
-- quest list is off. G.shown is the guide being on; the window's texts are filled either way (the quest list reads
-- them).: the window again by default (setting navWindow), docked on top of the quest list - its bottom right on the
-- list's top right, not movable then; free (its saved place) when the quest list is off
local function floating()
	if not ns.Setting then return true end
	return ns.Setting("navWindow") ~= false or ns.Setting("questList") == false
end
ns.GuideNavShown = function() return win and win:IsShown() and true or false end   -- (the list then leaves out its "Jetzt")
ns.GuideDock = function()
	if not win then return end
	local ql = _G.madefour_saga_questlist
	local docked = ql and ql:IsShown() and ns.Setting and ns.Setting("questList") ~= false
	win:ClearAllPoints()
	win.docked = docked and true or false
	if docked then
		-- (the quest list places the stack: the window at its top, the list under it - QuestList.lua stack)
		-- (dragging it moves the whole stack: QuestList.lua StackDragStart / Stop)
		win.ownDrag = win.ownDrag or { win:GetScript("OnDragStart"), win:GetScript("OnDragStop") }
		win:SetMovable(true); win:RegisterForDrag("LeftButton")
		if ns.StackDragStart then
			win:SetScript("OnDragStart", function() ns.StackDragStart() end)
			win:SetScript("OnDragStop", function() ns.StackDragStop() end)
		end
		if ns.QuestListStack then ns.QuestListStack() else win:SetPoint("BOTTOMRIGHT", ql, "TOPRIGHT", 0, 4) end
	else
		local pt = G.point
		if pt then win:SetPoint(pt[1], UIParent, pt[2], pt[3], pt[4]) else win:SetPoint("RIGHT", UIParent, "RIGHT", -80, -200) end
		win:SetMovable(true); win:RegisterForDrag("LeftButton")
		if win.ownDrag then win:SetScript("OnDragStart", win.ownDrag[1]); win:SetScript("OnDragStop", win.ownDrag[2]) end
		if ns.QuestListStack then ns.QuestListStack() end
	end
end
local function show(on)
	G.shown = on
	if on then
		if not win then build() end
		win.driver:Show()
		win:SetShown(floating())
		if floating() then ns.GuideDock(); C_Timer.After(0.5, ns.GuideDock) end   -- (the quest list may be built a moment later)
		refresh()
	elseif win then
		win.driver:Hide()
		win:Hide()
	end
	if ns.Fire then ns.Fire("guideview") end
end
if ns.On then
	ns.On("settings", function(key)
		if (key == "navWindow" or key == "questList") and G and G.shown then show(true) end
	end)
end

-- guides -------------------------------------------------------------------------------------------------------
local kindText, guideStep, collect = ns.Plan.KindText, ns.Plan.GuideStep, ns.Plan.Collect   -- (logic/Plan.lua)

-- show guide g: the progress of the one shown so far is put away, g's own comes back (a guide never shown starts
-- at step 1; steps already done are passed over by advance())
selectGuide = function(g, byHand)
	if not g then return end
	ns.Plan.SwitchProgress(G, g)
	if byHand then
		CS.sel, CS.selNewest = g.id, nil
		for _, o in ipairs(guides or {}) do
			if not CS.selNewest or tostring(o.createdAt or o.id) > tostring(CS.selNewestAt or "") then
				CS.selNewest, CS.selNewestAt = o.id, tostring(o.createdAt or o.id)
			end
		end
		CS.selNewestAt = nil
	end
	plan, steps = g, g.steps
	QS.Bind(steps, G, CS, plan)
	G.idx = math.max(1, math.min(tonumber(G.idx) or 1, #steps + 1))
	P.hold, P.offSince, P.naHint, P.naStep, NV.visitedFor, NV.spotDoneN = false, nil, nil, nil, nil, nil
	advance()
	if steps[G.idx] then nearestWaypoint(steps[G.idx]) end
	if ns.Fire then ns.Fire("guide", g.id) end
	if refresh then refresh() end
end

-- the switch on the bar: one icon left of the minus, always there with a plan - the blue ! for the level guide, the
-- group finder's eye for the dungeon guide; a click shows the character's next guide (its progress is kept) the guides
-- to switch between: no dungeon guide of a dungeon run or done (Dungeons.lua State), none marked done by the made four
-- app; the one shown always
ns.SelectGuide = function(g) selectGuide(g, true) end   -- (the plan window's dungeon book)
ns.SwitchGuides = function()
	local out, D = {}, ns.Dungeons
	for _, g in ipairs(guides or {}) do
		local keep = true
		if g.done == true or g.finished == true or g.checked == true then keep = false end
		if keep and g.kind == "dungeon" and g.dungeon and D and D.Match then
			local d = D.Match(g.dungeon)
			if d then
				local st = D.State(d)
				if st.done or st.ran then keep = false end
			end
		end
		if keep or (plan and plan.id == g.id) then out[#out + 1] = g end
	end
	return out
end
ns.GuideKindSwitch = function()
	if not (win and win.bar) then return end
	local b = win.kindSw
	if not b then
		b = CreateFrame("Button", nil, win)
		b:SetSize(20, 20)
		b:SetPoint("RIGHT", win.bar, "RIGHT", -24, 0)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints()
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(); hl:SetTexture("Interface/Buttons/UI-Common-MouseHilight"); hl:SetBlendMode("ADD")
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
			GameTooltip:AddLine(L["Switch guide"], 1, 0.82, 0)
			for _, g in ipairs(ns.SwitchGuides()) do
				local cur = plan and plan.id == g.id
				GameTooltip:AddDoubleLine((cur and "> " or "   ") .. kindText(g),
					(L["Step %d/%d"]):format(math.min(guideStep(g), #g.steps), #g.steps),
					cur and 0.2 or 0.8, cur and 0.85 or 0.8, cur and 0.35 or 0.8, 0.6, 0.6, 0.6)
			end
			if #ns.SwitchGuides() < 2 then
				GameTooltip:AddLine(L["No second guide – plans come through made four Data."], 0.6, 0.6, 0.6, true)
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		b:SetScript("OnClick", function(self)
			local list = ns.SwitchGuides()
			if #list < 2 then return end
			local at = 1
			for i, g in ipairs(list) do if plan and plan.id == g.id then at = i end end
			selectGuide(list[at % #list + 1], true)
			if self:IsMouseOver() then self:GetScript("OnEnter")(self) end
		end)
		win.kindSw = b
	end
	b:SetShown(plan ~= nil)
	if not plan then return end
	if plan.kind == "dungeon" then
		b.icon:SetTexture("Interface/LFGFrame/LFG-Eye")
		b.icon:SetTexCoord(0, 0.125, 0, 0.25)   -- (the eye's first frame of its sheet: 8 x 4 frames)
	else
		b.icon:SetTexture("Interface/GossipFrame/DailyQuestIcon")   -- (the blue !)
		b.icon:SetTexCoord(0, 1, 0, 1)
	end
	-- the distance and the step text make room
	win.dist:ClearAllPoints()
	win.dist:SetPoint("RIGHT", win.bar, "RIGHT", -48, 0)
	win.head:SetPoint("RIGHT", win.bar, "RIGHT", -134, 0)
end

-- the list of guides above the window's guide button
local menu
toggleMenu = function()
	if menu and menu:IsShown() then menu:Hide(); return end
	if not win or #guides == 0 then return end
	if not menu then
		menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
		menu:SetBackdrop({ bgFile = "Interface/Tooltips/UI-Tooltip-Background", edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
			edgeSize = 14, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		menu:SetBackdropColor(0, 0, 0, 0.95)
		menu:SetFrameStrata("DIALOG")
		menu:EnableMouse(true)
		menu.rows = {}
	end
	menu:ClearAllPoints()
	local ql = _G.madefour_saga_questlist
	if not win:IsShown() and ql and ql:IsShown() then
		menu:SetPoint("TOPRIGHT", ql, "TOPLEFT", -4, 0)
	else
		menu:SetPoint("BOTTOMLEFT", win.guideBtn, "TOPLEFT", -4, 2)
	end
	for i, g in ipairs(guides) do
		local r = menu.rows[i]
		if not r then
			r = CreateFrame("Button", nil, menu)
			r:SetSize(292, 30)
			r:SetPoint("TOPLEFT", 8, -8 - (i - 1) * 32)
			r:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight", "ADD")
			r.t = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			r.t:SetPoint("TOPLEFT", 4, -2); r.t:SetWidth(284); r.t:SetJustifyH("LEFT"); r.t:SetWordWrap(false)
			r.s = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
			r.s:SetPoint("TOPLEFT", 4, -17); r.s:SetWidth(284); r.s:SetJustifyH("LEFT"); r.s:SetWordWrap(false)
			menu.rows[i] = r
		end
		local cur = plan and plan.id == g.id
		r.t:SetText((cur and "|cff34c759" or "") .. tostring(g.name or g.id) .. (cur and "|r" or ""))
		r.s:SetText((L["%s · step %d/%d"]):format(kindText(g), math.min(guideStep(g), #g.steps), #g.steps))
		r:SetScript("OnClick", function() menu:Hide(); selectGuide(g, true) end)
		r:Show()
	end
	for i = #guides + 1, #menu.rows do menu.rows[i]:Hide() end
	menu:SetSize(308, 16 + #guides * 32)
	menu:Show()
end

-- the game's fonts (Friz Quadrata) have no glyphs for arrows and some symbols and draw a box instead
-- the texts from the made four app are cleaned once when loading
local cleanText = ns.Plan.CleanText   -- (logic/Plan.lua)

-- start --------------------------------------------------------------------------------------------------------
local dungeonTicker
local function load()
	P.quietUntil = GetTime() + 5   -- steps already done are passed over now: no sound for them
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.guide = madefour_saga_db.guide or {}
	G = madefour_saga_db.guide
	QS.Bind(steps, G, CS, plan)
	local key = (madefour_saga_CharKey and madefour_saga_CharKey()) or UnitName("player") or "?"
	G.chars = G.chars or {}
	if not G.chars[key] then
		G.chars[key] = {}
		-- kept for the whole account before: they belong to the character of the plan shown then
		if G.planId and tostring(G.planId):sub(-#key - 1) == "-" .. key then
			G.chars[key].held, G.chars[key].dropped = G.held, G.dropped
			G.chars[key].sel, G.chars[key].selNewest, G.chars[key].selNewestAt = G.sel, G.selNewest, G.selNewestAt
			G.held, G.dropped, G.sel, G.selNewest, G.selNewestAt = nil, nil, nil, nil, nil
		end
	end
	CS = G.chars[key]
	QS.Bind(steps, G, CS, plan)
	guides = ns.Plan.Guides(ns.InboxData(), CS)
	-- the planner's "(unterwegs: ca. 1 Mobs um Stufe 55 mitnehmen (+250 XP, ca. 0 min))" on way steps is cut off and
	-- confuses: left out of the step names
	for _, g in ipairs(guides) do
		for _, s in ipairs(g.steps) do
			if type(s.n) == "string" then s.n = s.n:gsub("%s*%(unterwegs:.*$", "") end
		end
	end
	plan, steps = nil, nil
	QS.Bind(steps, G, CS, plan)
	local pick = ns.Plan.Pick(guides, CS)
	if pick then
		if G.shown == nil then G.shown = true end
		selectGuide(pick)
	end
	-- the dungeon run: checked every 2 s (and the window with it while one goes on)
	if not dungeonTicker then
		dungeonTicker = C_Timer.NewTicker(2, function()
			pcall(dungeonCheck)
			if P.dRun and win and G.shown and refresh then pcall(refresh) end
		end)
		pcall(dungeonCheck)
	end
	-- shown also without a plan: "no plan loaded" with what to do
	if G.shown ~= false then show(true) end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
f:RegisterEvent("QUEST_ACCEPTED")
f:RegisterEvent("QUEST_TURNED_IN")
f:RegisterEvent("QUEST_LOG_UPDATE")
f:RegisterEvent("GOSSIP_SHOW")
f:RegisterEvent("QUEST_GREETING")
f:RegisterEvent("QUEST_PROGRESS")
f:RegisterEvent("PLAYER_TARGET_CHANGED")
f:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
f:RegisterEvent("PLAYER_XP_UPDATE")
local loaded, logPending = false, false
local function logLater() logPending = false; ns.Time("guide:questlog", onLog) end
local function onEvent(_, ev, a, b)
	if ev == "PLAYER_ENTERING_WORLD" then
		onXPUpdate()   -- the starting point
		if not loaded then loaded = true; C_Timer.After(3, load) end
		return
	end
	if ev == "PLAYER_XP_UPDATE" then onXPUpdate(); return end
	if not steps then return end
	if ev == "QUEST_ACCEPTED" then
		local q = (b and b > 0) and b or a
		C_Timer.After(0.5, function() onAccepted(q) end)
	elseif ev == "QUEST_TURNED_IN" then
		onTurnedIn(a)
	elseif ev == "QUEST_LOG_UPDATE" and not logPending then
		logPending = true
		C_Timer.After(0.5, logLater)
	elseif ev == "GOSSIP_SHOW" or ev == "QUEST_GREETING" then
		onNpc(ev)
	elseif ev == "PLAYER_TARGET_CHANGED" then
		pcall(onUnitSeen, "target")
		-- a drop of several mobs: the targeted one becomes the face (dropNpc)
		if dropMany and refresh and win and G.shown then refresh() end
	elseif ev == "ZONE_CHANGED_NEW_AREA" then
		if steps and G then C_Timer.After(1, function() pcall(followAhead) end) end
	elseif ev == "UPDATE_MOUSEOVER_UNIT" then
		pcall(onUnitSeen, "mouseover")
	elseif ev == "QUEST_PROGRESS" then
		onProgress()
	end
end
f:SetScript("OnEvent", function(...) ns.Time("guide:event", onEvent, ...) end)
if ns.On then
	ns.On("landed", function(from, to) if steps then onLanded(from, to) end end)
	ns.On("hearth", function() if steps then onHearth() end end)
	ns.On("taximap", function() if steps then onTaxiMap() end end)
	ns.On("lootroll", function() if P.dRun and win and G and G.shown and refresh then refresh() end end)
end

-- for the quest list (QuestList.lua): the step as the window shows it - its texts (with the game's colour codes and
-- icons), the quest, whether it can be rated; nil while the guide is off or shows its floating window. ns.GuideNav: the window's buttons.
ns.GuideView = function()
	-- (the floating window shown: the step is there, the list keeps its quest row)
	if not (win and G and G.shown) or win:IsShown() then return nil end
	local s = steps and steps[shownIdx()]
	return {
		head = win.head:GetText() or "", name = win.name:GetText() or "", who = win.who:GetText() or "",
		objs = win.objs:GetText() or "", npc = win.npc:GetText() or "", hint = win.hint:GetText() or "",
		dist = win.dist:GetText() or "", rate = (win.rateBtn and win.rateBtn:IsShown()) and true or false,
		q = s and s.q, stepping = steps ~= nil and not P.dRun,
		-- the NPC whose portrait the window would show (giver / turn-in NPC / the mob of the objective), nil for none
		pid = (win.portrait and win.portrait:IsShown() and win.portrait.id) or nil,
	}
end
-- just the distance (read every few frames by the quest list)
ns.GuideDist = function() return win and win.dist:GetText() or "" end
ns.GuideNav = {
	next = function() if steps then setIndex(G.idx + 1, "skip") end end,
	prev = function() if steps then setIndex(G.idx - 1, "back") end end,
	rate = function(anchor) rateMenu(anchor) end,
}

-- for the map route (map/*Route.lua): the plan's steps and the current step
ns.GuideState = function() return steps, G and shownIdx(), plan and plan.id end
ns.GuideRefresh = function() if refresh and win then refresh() end end
-- class quests: the planner plans them as a must (totems, poisons, abilities), so they are marked - the class symbol
-- and "Klassenquest" in the class colour
do
	ns.classSet = { set = {} }
	ns.IsClassQuest = function(q)
		if not (q and steps) then return false end
		local cs = ns.classSet
		if cs.of ~= steps then
			cs.of, cs.set = steps, {}
			for _, s in ipairs(steps) do if s.cls and s.q then cs.set[s.q] = true end end
		end
		return cs.set[q] or false
	end
	-- the class symbol as a text icon (size in px)
	ns.ClassIcon = function(size)
		local _, cls = UnitClass("player")
		local tc = cls and rawget(_G, "CLASS_ICON_TCOORDS") and CLASS_ICON_TCOORDS[cls]
		if not tc then return "" end
		size = size or 14
		return ("|TInterface/WorldStateFrame/Icons-Classes:%d:%d:0:0:256:256:%d:%d:%d:%d|t"):format(size, size,
			tc[1] * 256, tc[2] * 256, tc[3] * 256, tc[4] * 256)
	end
	ns.ClassTag = function()
		local _, cls = UnitClass("player")
		local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
		local hex = c and ("%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) or "ffd100"
		return ns.ClassIcon(13) .. " |cff" .. hex .. L["Class quest|r"]
	end
end
-- the guide shown (map/*Route.lua: its mobs and drop chances for the nameplates)
ns.CurrentPlan = function() return plan end
ns.Guides = function() return guides end   -- (the character's guides: Dungeons.lua reads every plan's dungeons)
-- for the plan window (PlanView.lua) and the minimap button (Minimap.lua)
ns.GuideAPI = {
	stepLine = function(s) return stepLine(s) end,
	fmtTime = function(sec) return fmtTime(sec) end,
	objectiveLines = function(s) return objectiveLines(s) end,
	plannedLevel = function(i) return plannedLevel(i) end,
	-- go to step i by hand (from the plan window): like > / <, a step back holds the guide there
	jump = function(i)
		if not (steps and G) then return end
		setIndex(i, i < G.idx and "back" or "skip")
		show(true)
	end,
	toggle = function() if G then show(not G.shown) end end,
	-- delete the plan shown (for this character): the window says "Kein Plan geladen" until a new one comes
	removePlan = function()
		if not (plan and CS) then return end
		CS.removed = CS.removed or {}
		CS.removed[plan.id] = true
		if ns.QuestArea then ns.QuestArea.cur = nil end
		load()
		if refresh then refresh() end
		if ns.Fire then ns.Fire("guide") end
	end,
}

-- /m4-saga guide | skip | back | guides [n] (dispatcher in Names.lua)
madefour_saga_GuideCmd = function(cmd, arg)
	if not G then load() end
	if cmd == "guides" then
		if #guides == 0 then
			print(L["|cff34c759made four Saga|r: no guides loaded – plans come through made four Data (the app, or /m4-data import)."])
			return
		end
		local n = tonumber(arg)
		if n and guides[n] then
			selectGuide(guides[n], true)
			show(true)
			print(("|cff34c759made four Saga|r: Guide %d: %s"):format(n, tostring(guides[n].name or guides[n].id)))
			return
		end
		print(L["|cff34c759made four Saga|r: Guides (pick with /m4-saga guides <number> or in the step window):"])
		for i, g in ipairs(guides) do
			print((L["  %s%d. %s|r – %s, step %d/%d"]):format(plan and plan.id == g.id and "|cff34c759" or "|cffffffff", i,
				tostring(g.name or g.id), kindText(g), math.min(guideStep(g), #g.steps), #g.steps))
		end
		show(true)
		toggleMenu()
		return
	end
	if cmd == "guide" then
		show(not G.shown)
		if not steps then print(L["|cff34c759made four Saga|r: no plan loaded (made four Data is missing or has no plan yet)."]) end
	elseif cmd == "skip" then
		if steps then setIndex(G.idx + 1, "skip") end
	elseif cmd == "back" then
		if steps then setIndex(G.idx - 1, "back") end
	elseif cmd == "debug" then
		G.debug = not G.debug or nil
		show(true)
		print(L["|cff34c759made four Saga|r: debug panel (times, rest, XP/h) "] .. (G.debug and L["on"] or L["off"]))
	end
end
