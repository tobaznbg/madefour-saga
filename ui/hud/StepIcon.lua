-- ui/hud/StepIcon.lua: the symbol of a step (accept, turn in, the quest item, kill, gather, use) and the mobs of its quest.
local _, ns = ...
local L = ns.L
local ctx = ns.QuestState.ctx
local inLog = ns.QuestState.inLog
local vec = ns.Navigation.vec
local playerOn = ns.PlayerOn
local function plannedLevel(...) return ns.GuideProgress.plannedLevel(...) end
local function stepLine(s) return ns.StepText.Line(s) end
local SI = {}
ns.StepIcon = SI

-- step icon ------------------------------------------------------------------------------------------------------
-- In front of the step's name what to do there: accept / turn in the game's own gold ! / ?, the rest our own icons in
-- the same gold style (media/icons, 64x64 TGA, drawn as SVG and rendered with Edge): kill a sword, loot / collect a
-- bag, use an item its own icon (else a flask), click an object a cog, fly wings, hearth the hearthstone, learn a
-- flight point wings with a green plus, walk footprints, abandon a red X, grind crossed swords.
local ICONS = "Interface\\AddOns\\madefour-saga\\media\\icons\\"
local STEP_ICON = {
	accept = "Interface\\GossipFrame\\AvailableQuestIcon", turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
	fly = ICONS .. "fly", hearth = ICONS .. "hearth", learn = ICONS .. "learn", abandon = ICONS .. "abandon",
	grind = ICONS .. "grind", travel = ICONS .. "walk",
}
local KILL_ICON, LOOT_ICON, OBJECT_ICON, USE_ICON = ICONS .. "kill", ICONS .. "loot", ICONS .. "object", ICONS .. "use"
-- (map/*Route.lua puts kill / loot / use on the mobs' nameplates too)
-- what the objective of quest q asks for: "use" (item icon), "loot", "kill", "object" - from the quest log, else from
-- the plan's mobs2 (kind 1 kill, 2 loot, 3 use) and the step's own counts
local function objectiveKind(s)
	if ns.QuestItem and inLog(s.q) then
		local id, _, icon = ns.QuestItem(s.q)
		if id and not C_QuestLog.IsComplete(s.q) then return "use", icon end
	end
	local kill, loot, obj = false, false, false
	if inLog(s.q) then
		for _, o in ipairs(ns.Objectives(s.q) or {}) do
			if not o.finished then
				if o.type == "monster" then kill = true elseif o.type == "item" then loot = true elseif o.type == "object" then obj = true end
			end
		end
	end
	if not (kill or loot or obj) then
		local m2 = ctx.plan and ctx.plan.mobs2
		if type(m2) == "table" then
			for i = 1, #m2 - 3, 4 do
				if m2[i + 1] == s.q then
					if m2[i + 2] == 3 then return "use" elseif m2[i + 2] == 2 then loot = true elseif m2[i + 2] == 1 then kill = true end
				end
			end
		end
	end
	if loot then return "loot" end
	if kill or (tonumber(s.kills) or 0) > 0 then return "kill" end
	if obj then return "object" end
	if (tonumber(s.gathers) or 0) > 0 then return "loot" end
	return nil
end
-- the mob a quest item drops from: on a loot objective, from the plan's mobs2 (kind 2) for the quest. Several drop mobs
-- still get a face: the targeted one when it is one of them, else the one with the best drop chance in plan.drops (npc,
-- quest, percent, corpses,... - as map/*Route.lua dropChance), else the first. More than DROP_FACE_MAX mobs is an area
-- drop (e.g. 44 kinds): no face. Returns id, several (true: "Beute von X u. a."). dropMany: the current step's drop has
-- several mobs - a target change refreshes the window then (onEvent).
local DROP_FACE_MAX = 3
local function npcIdOf(unit)
	local g = UnitGUID(unit)
	if not g or (issecretvalue and issecretvalue(g)) then return nil end
	return tonumber(g:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end
local function dropNpc(s)
	-- also an accept that starts with an item: the mobs that drop it (mobs2 kind 2 of the quest)
	local starts = ns.StartItemOf(s)
	if not starts and (not (s and s.k == "objective" and s.q) or objectiveKind(s) ~= "loot") then return nil end
	local m2 = ctx.plan and ctx.plan.mobs2
	if type(m2) ~= "table" then return nil end
	local ids, isDrop = {}, {}
	for i = 1, #m2 - 3, 4 do
		if m2[i + 1] == s.q and m2[i + 2] == 2 and not isDrop[m2[i]] then
			isDrop[m2[i]] = true
			ids[#ids + 1] = m2[i]
		end
	end
	if #ids == 0 or #ids > DROP_FACE_MAX then return nil end
	if #ids == 1 then return ids[1], false end
	local t = npcIdOf("target")
	if t and isDrop[t] then return t, true end
	local best, bestPct
	local d = ctx.plan.drops
	if type(d) == "table" then
		for i = 1, #d - 3, 4 do
			if d[i + 1] == s.q and isDrop[d[i]] and (tonumber(d[i + 2]) or 0) > (bestPct or 0) then
				best, bestPct = d[i], tonumber(d[i + 2])
			end
		end
	end
	return best or ids[1], true
end
-- the mob of the first open kill objective: the plan's mobs2 kill mobs (kind 1) of the quest, matched by name against
-- the open objectives' texts; one kill mob alone counts while the quest is open. Returns id, name (the name nil until
-- the client knows it).
local function killNpc(s)
	if not (s and s.k == "objective" and s.q) or not inLog(s.q) then return nil end
	local m2 = ctx.plan and ctx.plan.mobs2
	if type(m2) ~= "table" then return nil end
	local ids = {}
	for i = 1, #m2 - 3, 4 do
		if m2[i + 1] == s.q and m2[i + 2] == 1 then ids[#ids + 1] = m2[i] end
	end
	if #ids == 0 then return nil end
	local open = false
	for _, o in ipairs(ns.Objectives(s.q) or {}) do
		if not o.finished and o.type == "monster" then
			open = true
			local text = type(o.text) == "string" and o.text:lower() or ""
			for _, id in ipairs(ids) do
				local nm = ns.NpcName and ns.NpcName(id)
				if nm and text:find(nm:lower(), 1, true) then return id, nm end
			end
		end
	end
	if open and #ids == 1 then return ids[1], ns.NpcName and ns.NpcName(ids[1]) end
end
local function stepIcon_(s)
	if not s then return nil end
	if s.k ~= "objective" then return STEP_ICON[s.k] end
	if s.startItem or s.farm then return LOOT_ICON end
	local kind, icon = objectiveKind(s)
	if kind == "use" then return USE_ICON end
	if kind == "loot" then return LOOT_ICON end
	if kind == "kill" then return KILL_ICON end
	if kind == "object" then return OBJECT_ICON end
	return nil
end

SI.objectiveKind = objectiveKind
SI.npcIdOf = npcIdOf
SI.dropNpc = dropNpc
SI.killNpc = killNpc
SI.stepIcon = stepIcon_
