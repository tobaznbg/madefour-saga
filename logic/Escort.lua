-- Escort quests: while
-- the current step is an escort (the quest in the log, not done, its objectives only events or none, and the plan's
-- accept NPC of it), the guide watches that NPC instead of sending the player ahead to the target area:
--   bei dir          within follow range (CheckInteractDistance 4, ~28 yd)
--   zu weit weg      seen but farther - wait / go back (a warning sound once)
--   nicht in Sicht   seen before in this escort and now not any more - go back
--   (nothing)        not seen yet - an exploration quest has only events too; once the NPC was a target, mouseover or
--                    name plate, the escort is watched
-- The NPC is found among target, mouseover, soft target, focus and the name plates by its npc id (a secret GUID is
-- skipped). The world position of a non-group unit is not readable, so the state is a range class, not yards.
-- ns.Escort(s) -> { head, line } or nil; StepWindow.lua puts them into the step window.
local ADDON, ns = ...
local L = ns.L

local E = { q = nil, nid = nil, name = nil, seen = nil, state = nil }
local UNITS = { "target", "mouseover", "softinteract", "softfriend", "focus" }

local function npcIdOf(unit)
	local ok, g = pcall(UnitGUID, unit)
	if not ok or not g or (issecretvalue and issecretvalue(g)) then return nil end
	return tonumber(g:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end

local function findUnit(nid)
	for _, u in ipairs(UNITS) do
		if UnitExists(u) and npcIdOf(u) == nid then return u end
	end
	for i = 1, 40 do
		local u = "nameplate" .. i
		if UnitExists(u) and npcIdOf(u) == nid then return u end
	end
end
ns.FindNpcUnit = findUnit   -- (map/*Route.lua: a walking NPC in sight)

-- the escort of step s (the objective, or the walk right before it): quest id, the NPC's id and name
local function escortOf(s)
	local steps, idx = nil, nil
	if ns.GuideState then steps, idx = ns.GuideState() end
	if not (s and steps) then return end
	local q = s.k == "objective" and s.q or nil
	if not q and s.k == "travel" and idx then
		local n_ = steps[idx + 1]
		if n_ and n_.k == "objective" then q = n_.q end
	end
	if not q or not C_QuestLog.GetLogIndexForQuestID(q) or C_QuestLog.IsComplete(q) then return end
	for _, o in ipairs(ns.Objectives(q) or {}) do
		if o.type ~= "event" then return end
	end
	for _, t in ipairs(steps) do
		if t.k == "accept" and t.q == q and t.nid then return q, t.nid, t.npc end
	end
end

local function nearState(unit)
	if not unit then return nil end
	local ok, near = pcall(CheckInteractDistance, unit, 4)
	if ok and near ~= nil and not (issecretvalue and issecretvalue(near)) then return near and "near" or "far" end
	local okV, vis = pcall(UnitIsVisible, unit)
	if okV and vis and not (issecretvalue and issecretvalue(vis)) then return "far" end
	return "far"
end

function ns.Escort(s)
	local q, nid, name = escortOf(s)
	if not q then E.q = nil return nil end
	if E.q ~= q then E.q, E.nid, E.name, E.seen, E.state = q, nid, name, nil, nil end
	local who = name or "NPC"
	local st = E.state
	if st == "near" then
		return { head = L["Escort: "] .. who, line = "|cff34c759" .. who .. L[" is with you|r"] }
	elseif st == "far" then
		return { head = L["Escort: "] .. who, line = "|cffff9a3c" .. who .. L[" is too far away – wait or go back|r"] }
	elseif st == "lost" then
		return { head = L["Escort: "] .. who, line = "|cffff5a4a" .. who .. L[" not in sight – back to "] .. who .. "!|r" }
	end
	return nil   -- (not seen yet: maybe no escort at all - an exploration quest is "event" too)
end

-- the watch: every 0.3 s while an escort is current; a changed state refreshes the step window
local acc = 0
local f = CreateFrame("Frame")
local function watch()
	if not (E.q and E.nid) then return end
	local unit = findUnit(E.nid)
	local st
	if unit then
		E.seen = GetTime()
		st = nearState(unit)
	elseif E.seen then
		-- (out of the unit lists a moment, e.g. the target changed: "lost" only after 3 s)
		st = (GetTime() - E.seen > 3) and "lost" or E.state
	end
	if st ~= E.state then
		local was = E.state
		E.state = st
		if (st == "far" or st == "lost") and was == "near" and PlaySound and SOUNDKIT then
			pcall(PlaySound, SOUNDKIT.RAID_WARNING or 8959)
		end
		if ns.GuideRefresh then pcall(ns.GuideRefresh) end
	end
end
f:SetScript("OnUpdate", function(_, dt)
	acc = acc + (dt or 0)
	if acc < 0.3 then return end
	acc = 0
	ns.Time("escort:watch", watch)
end)
