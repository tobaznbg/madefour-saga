-- map/Nameplates.lua: symbols on nameplates for the plan's quests (made four Saga, read-only).
local ADDON, ns = ...
local L = ns.L
local PATROL = ns.Route.PATROL   -- (map/RouteCommon.lua)

-- nameplate symbols ----------------------------------------------------------------------------------------------
-- A sword on the nameplate of a mob to be killed for a quest, a bag on one that drops a quest item - as long as
-- that objective is open in the quest log (to do without Questie). The plan carries the mobs of its quests
-- (plan.mobs = { npc, quest, kind, ... }, kind 1 kill / 2 drop / 3 use the quest item on him; planner from QuestieDB).
-- the addon's own step icons: sword = kill, bag = loot; use = the icon of the item to use (plan's item, else
-- QuestItem.lua), the flask when neither is known yet
local MICONS = "Interface\\AddOns\\madefour-saga\\media\\icons\\"
-- 4: the mob drops the item a quest of the plan starts with - the game's yellow !, until the quest is in the log or
-- done, or the item is in the bags
local PLATE_ICON = { [1] = MICONS .. "kill", [2] = MICONS .. "loot", [3] = MICONS .. "use",
	[4] = "Interface\\GossipFrame\\AvailableQuestIcon" }
local PLATE_COORD = { [1] = { 0, 1, 0, 1 }, [2] = { 0, 1, 0, 1 }, [3] = { 0, 1, 0, 1 }, [4] = { 0, 1, 0, 1 } }
local RANK = { [3] = 1, [1] = 2, [2] = 3, [4] = 4 }   -- one mob, several open quests: use before kill before loot
local PLATE_SIZE, PLATE_X, PLATE_Y = 16, -17, -7   -- as Questie (nameplateX / nameplateY defaults)
local plateMobs   -- npc id -> { { q, kind, item }, ... }
local function isSecret(v) return issecretvalue ~= nil and v ~= nil and issecretvalue(v) end

-- plan.mobs2 = { npc, quest, kind, item, ... } (item: kind 2 the item dropped, kind 3 the item to use on the mob,
-- 0 for a kill or when not known); older plans: plan.mobs = { npc, quest, kind }
local function mobsOfPlan()
	if plateMobs then return plateMobs end
	plateMobs = {}
	-- the guide shown (several guides: each has its own mobs)
	local plan = ns.CurrentPlan and ns.CurrentPlan()   -- the logged-in character's (the data addon holds all)
	local list, step = plan and plan.mobs2, 4
	if type(list) ~= "table" then list, step = plan and plan.mobs, 3 end
	-- every mob that can drop a quest item gets the bag, also an area drop of 44 mob kinds
	if type(list) == "table" then
		for i = 1, #list - step + 1, step do
			local npc = list[i]
			local t = plateMobs[npc]
			if not t then t = {}; plateMobs[npc] = t end
			local item = step == 4 and list[i + 3] or 0
			t[#t + 1] = { list[i + 1], list[i + 2], item ~= 0 and item or nil }
		end
	end
	-- the quests of the plan that start with an item (StepWindow.lua ns.StartItemOf): quest -> item
	local starts = {}
	local steps = ns.GuideState and ns.GuideState()
	if steps and ns.StartItemOf then
		for _, st in ipairs(steps) do
			local it = st.k == "accept" and ns.StartItemOf(st)
			if it then starts[st.q] = it end
		end
	end
	plateMobs.starts = starts
	return plateMobs
end

-- the item's name in the client's language (nil until the client has it cached; asking loads it)
local function itemName(id)
	if C_Item and C_Item.GetItemNameByID then return C_Item.GetItemNameByID(id) end
	return (GetItemInfo(id))
end

-- is this very objective of quest q open? item: the objective whose text holds the item's name; kill: the one
-- holding the mob's name. Name unknown (item not cached, secret name): any open objective of that type.
local function objectiveOpen(q, kind, item, mobName)
	if kind == 3 then return true end   -- use: which objective it fills is not known, the quest being open counts
	local objs = ns.Objectives(q) or {}
	if #objs == 0 then return true end
	local want = (kind == 1) and "monster" or "item"
	local name = (kind == 2 and item) and itemName(item) or (kind == 1 and mobName) or nil
	if name then
		local matched = false
		for _, o in ipairs(objs) do
			if o.text and o.text:find(name, 1, true) then
				matched = true
				if not o.finished then return true end
			end
		end
		if matched then return false end   -- that objective is done
	end
	for _, o in ipairs(objs) do
		if not o.finished and (o.type == want or o.type == nil) then return true end
	end
	return false
end

-- 1 / 2 / 3 when one of the mob's quests is in the log with its objective open (RANK decides); the quest and item
local function plateKind(npc, mobName)
	local all = mobsOfPlan()
	local list = all[npc]
	if not list then return end
	local best, bestQ, bestItem
	for _, e in ipairs(list) do
		local q, kind, item = e[1], e[2], e[3]
		if C_QuestLog.GetLogIndexForQuestID(q) and not C_QuestLog.IsComplete(q) and objectiveOpen(q, kind, item, mobName) then
			if not best or (RANK[kind] or 9) < (RANK[best] or 9) then best, bestQ, bestItem = kind, q, item end
		end
	end
	-- a quest of the plan that starts with an item this mob drops: not yet taken, the item not in the bags - alone
	-- the ! is the symbol, next to another one it is shown as well
	local starts, start = all.starts or {}, nil
	for _, e in ipairs(list) do
		local q, kind, item = e[1], e[2], e[3]
		if kind == 2 and item and starts[q] == item and not C_QuestLog.GetLogIndexForQuestID(q)
			and not (C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q)) then
			local count = (C_Item and C_Item.GetItemCount) and C_Item.GetItemCount(item) or 0
			if count == 0 then start = q break end
		end
	end
	if best then return best, bestQ, bestItem, start end
	-- the start item alone: the bag (loot it) with the ! above it
	if start then return 2, start, starts[start], start end
end

-- drop chance of a quest item from a mob: from the plan (all players' loot records, plan.drops = { npc, quest,
-- percent, corpses, ... }), else from this player's own (madefour_saga_db.lootLog: corpses of the mob, those with
-- that item - or with any quest item "*" when the item is not known). Percent and corpses, nil below DROP_MIN.
local DROP_MIN = 3
local planDrops, ownDrops, ownSeen
local function dropChance(npc, q, item)
	if not planDrops then
		planDrops = {}
		local plan = ns.CurrentPlan and ns.CurrentPlan()   -- the logged-in character's (the data addon holds all)
		local list = plan and plan.drops
		if type(list) == "table" then
			for i = 1, #list - 3, 4 do planDrops[list[i] .. ":" .. list[i + 1]] = { list[i + 2], list[i + 3] } end
		end
	end
	local d = q and planDrops[npc .. ":" .. q]
	if d then return d[1], d[2], true end
	local log = madefour_saga_db and madefour_saga_db.lootLog
	if not log then return end
	if ownSeen ~= #log then   -- recounted only when new corpses were looted
		ownSeen, ownDrops = #log, {}
		for _, e in ipairs(log) do
			if e.src == "npc" and e.id then
				local c = ownDrops[e.id]
				if not c then c = { n = 0, quest = 0, items = {} }; ownDrops[e.id] = c end
				c.n = c.n + 1
				local s = e.items or ""
				if s:find("*", 1, true) then c.quest = c.quest + 1 end
				for id in s:gmatch("(%d+):") do c.items[tonumber(id)] = (c.items[tonumber(id)] or 0) + 1 end
			end
		end
	end
	local c = ownDrops[npc]
	if not c or c.n < DROP_MIN then return end
	local got = item and (c.items[item] or 0) or c.quest
	return math.floor(100 * got / c.n + 0.5), c.n, false
end

-- for reading from the SavedVariables file: what the last plates gave (secret GUID, npc, symbol, error)
local function plateDiag(key, v)
	madefour_saga_db = madefour_saga_db or {}
	local d = madefour_saga_db.plateDiag
	if not d then d = { n = 0 }; madefour_saga_db.plateDiag = d end
	d[key] = v
end

local function updatePlate(unit)
	if not (unit and C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return end
	-- not in instances, never a forbidden plate
	if IsInInstance and IsInInstance() then return end
	local plate = C_NamePlate.GetNamePlateForUnit(unit)
	if plate and plate.IsForbidden and plate:IsForbidden() then return end
	plateDiag("n", ((madefour_saga_db and madefour_saga_db.plateDiag and madefour_saga_db.plateDiag.n) or 0) + 1)
	plateDiag("mobs", (function() local c = 0 for _ in pairs(mobsOfPlan()) do c = c + 1 end return c end)())
	if not plate then plateDiag("last", "no plate for " .. tostring(unit)) return end
	plateDiag("forbidden", plate.IsForbidden and plate:IsForbidden() or false)
	local g = UnitGUID(unit)
	if isSecret(g) then plateDiag("last", "secret guid"); return end   -- in combat on this client: keep what is shown
	local kind, kindQ, kindItem, npc, start
	if g then
		local typ, _, _, _, _, id = strsplit("-", g)
		npc = tonumber(id)
		local nm = UnitName(unit)
		if isSecret(nm) then nm = nil end
		if typ == "Creature" and npc then kind, kindQ, kindItem, start = plateKind(npc, nm) end
		plateDiag("last", ("%s npc %s kind %s"):format(tostring(typ), tostring(id), tostring(kind)))
		if kind then plateDiag("lastHit", ("npc %s kind %s"):format(tostring(id), tostring(kind))) end
	else
		plateDiag("last", "no guid")
	end
	-- the quest this mob counts for
	ns.plateQ = ns.plateQ or {}
	ns.plateQ[unit] = kind and kindQ ~= start and kindQ or nil
	local holder = plate.madefour_saga_quest
	if not kind then if holder then holder:Hide() end return end
	if not holder then
		-- exactly as Questie draws its symbol: a frame created without parent, strata HIGH, then hung on the plate
		-- and placed at its left edge (a texture on the plate, or a frame created on it, stayed invisible)
		holder = CreateFrame("Frame")
		holder:SetFrameStrata("HIGH")
		holder:SetFrameLevel(10)
		holder:SetWidth(PLATE_SIZE)
		holder:SetHeight(PLATE_SIZE)
		holder:EnableMouse(false)
		holder:SetParent(plate)
		holder:SetPoint("LEFT", PLATE_X, PLATE_Y)
		holder.tex = holder:CreateTexture(nil, "ARTWORK")
		holder.tex:ClearAllPoints()
		holder.tex:SetAllPoints(holder)
		-- the yellow ! of a quest starting item over the symbol, overlapping its upper half
		holder.tex2 = holder:CreateTexture(nil, "OVERLAY")
		holder.tex2:SetSize(PLATE_SIZE, PLATE_SIZE)
		holder.tex2:SetPoint("CENTER", holder, "CENTER", 0, PLATE_SIZE * 0.45)
		holder.tex2:SetTexture(PLATE_ICON[4])
		-- the drop chance left of the bag
		holder.txt = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		holder.txt:SetPoint("RIGHT", holder, "LEFT", -1, 0)
		plate.madefour_saga_quest = holder
	end
	-- use: the icon of the item to use - the plan's, else the one QuestItem.lua found for the quest
	local useIcon
	if kind == 3 then
		useIcon = kindItem and ((C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(kindItem))
			or select(10, GetItemInfo(kindItem)))
		if not useIcon and ns.QuestItem then useIcon = select(3, ns.QuestItem(kindQ)) end
	end
	if useIcon then
		holder.tex:SetTexture(useIcon)
		holder.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	else
		holder.tex:SetTexture(PLATE_ICON[kind])
		holder.tex:SetTexCoord(unpack(PLATE_COORD[kind] or PLATE_COORD[1]))
	end
	-- the drop chance next to the bag only when the player wants it (Settings.lua, Immersion, default off)
	local pct, corpses, fromAll
	if kind == 2 and ns.Setting and ns.Setting("plateChance") then pct, corpses, fromAll = dropChance(npc, kindQ, kindItem) end
	-- white: from all players, grey: only from own loot so far
	holder.tex2:SetShown(start and kind ~= 4 and true or false)
	holder.txt:SetText(pct and ((fromAll and "|cffffffff" or "|cffb0b0b0") .. pct .. "%|r") or "")
	holder:Show()
	plateDiag("shown", ("visible %s tex %s"):format(tostring(holder:IsVisible()), tostring(holder.tex:GetTexture())))
end

local function updateAllPlates()
	if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
	for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
		local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
		if unit then updatePlate(unit) end
	end
end

-- another guide chosen: its mobs and drop chances, the route drawn anew
if ns.On then
	ns.On("guide", function()
		plateMobs, planDrops = nil, nil
		pcall(updateAllPlates)
	end)end

-- the drop chance switched on / off in the settings: all plates anew
if ns.On then
	ns.On("settings", function(key) if key == "plateChance" then pcall(updateAllPlates) end end)
end

local plateFrame = CreateFrame("Frame")
plateFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
plateFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
plateFrame:RegisterEvent("QUEST_LOG_UPDATE")
plateFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
plateFrame:RegisterEvent("LOOT_CLOSED")   -- a corpse looted: the own drop chance changed
plateFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")   -- an item name arrived: the exact objective can be checked
local platePending = false
plateFrame:SetScript("OnEvent", function(_, ev, unit)
	if ev == "NAME_PLATE_UNIT_ADDED" then
		local ok, err = pcall(ns.Time, "plates:one", updatePlate, unit)
		if not ok then plateDiag("err", tostring(err)) end
	elseif ev == "NAME_PLATE_UNIT_REMOVED" then
		local plate = C_NamePlate.GetNamePlateForUnit(unit)
		if plate and plate.IsForbidden and plate:IsForbidden() then plate = nil end
		if plate and plate.madefour_saga_quest then plate.madefour_saga_quest:Hide() end
		if ns.plateQ then ns.plateQ[unit] = nil end
	elseif not platePending then
		-- the log changed (an objective done) or the fight ended (GUIDs readable again): all plates, once
		platePending = true
		C_Timer.After(0.5, function() platePending = false; pcall(ns.Time, "plates:all", updateAllPlates) end)
	end
end)

-- a walking NPC coming into sight / out of it (PATROL): the step window's line again ("ist in Sicht" / "läuft herum")
C_Timer.NewTicker(1, function()
	if not (ns.GuideState and ns.FindNpcUnit) then return end
	local steps, idx = ns.GuideState()
	local p = steps and idx and PATROL.step(steps[idx], steps[idx + 1])
	local seen = (p and p.nid and ns.FindNpcUnit(p.nid)) and true or false
	if seen ~= PATROL.seen then
		PATROL.seen = seen
		if ns.GuideRefresh then pcall(ns.GuideRefresh) end
	end
end)
