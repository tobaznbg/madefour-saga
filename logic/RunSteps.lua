-- logic/RunSteps.lua: a dungeon run in the plan (step k = "run", plan.run) - its quests, bosses, loot and what is left.
local ADDON, ns = ...
local L = ns.L
local D = ns.Dungeons   -- (logic/Dungeons.lua)
local add = D.Add
local function flagged(q) return C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q) or false end
local function charKey() return (madefour_saga_CharKey and madefour_saga_CharKey()) or (UnitName("player") or "?") end

-- the run in the instance: a plan step k = "run"
-- ("Dungeon laufen: …") and plan.run - quests with their objectives' sources (bosses with ENCOUNTER_END ids, mobs,
-- objects), loot (an item of a quest from a mob / object), use (quest items with a spell), sections (the bosses in
-- order, src "draft" = not checked) and runs / runsWhy (a second run needed). No places inside: all by events -
-- ENCOUNTER_END and the combat log's UNIT_DIED (bosses and mobs killed), LOOT_CLOSED, the quest log.
--   ns.RunData()       -> plan.run of the guide shown when its run step is current (or just ahead), else nil
--   ns.RunView()       -> { who, lines, hint } for the navi window's dungeon view (StepWindow.lua fillDungeon)
--   ns.RunStepDone(s)  -> the run step is done: been inside and out again, or every quest of the run done
--   ns.RunUseItem()    -> id, icon of a run quest's item to use (QuestItem.lua's button)
local R = { killedEnc = {}, killedNpc = {}, loot = nil, inside = false, left = {} }
local function planAndStep()
	local p = ns.CurrentPlan and ns.CurrentPlan()
	if not (p and p.run) then return end
	local steps, idx
	if ns.GuideState then steps, idx = ns.GuideState() end
	if not (steps and idx) then return p, nil end
	for j = math.max(1, idx - 1), math.min(#steps, idx + 3) do
		if steps[j].k == "run" then return p, steps[j], j end
	end
	return p, nil
end
function ns.RunData()
	local p, s = planAndStep()
	if p and (s or (IsInInstance() and p.kind == "dungeon")) then return p.run, p end
end
local function inLogQ(q) return C_QuestLog.GetLogIndexForQuestID(q) ~= nil end
local function complete(q) return C_QuestLog.IsComplete and C_QuestLog.IsComplete(q) end
local function objectivesOf(q) return ns.Objectives(q) or {} end
local function npcId(guid)
	if type(guid) ~= "string" then return end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind == "Creature" or kind == "Vehicle" or kind == "GameObject" then return tonumber(id), kind end
end
local function srcKilled(src)
	if not src then return false end
	for _, e in ipairs(src.encounters or {}) do if R.killedEnc[e] then return true end end
	return src.id and R.killedNpc[src.id] ~= nil or false
end
-- the plan's objective of quest q at log index i
local function planObj(rq, i)
	for _, o in ipairs(rq.objectives or {}) do if o.i == i then return o end end
end
-- the sources to name: bosses first; plain mobs only when few (the lists of drops are long and loose)
local function srcText(o)
	if not (o and o.sources) then return "" end
	local boss, mobs = {}, {}
	for _, src in ipairs(o.sources) do
		if src.boss then boss[#boss + 1] = src elseif src.kind == "npc" then mobs[#mobs + 1] = src end
	end
	local list = #boss > 0 and boss or (#mobs <= 3 and mobs or nil)
	if not list or #list == 0 then return "" end
	local names = {}
	for k = 1, math.min(2, #list) do
		local src = list[k]
		names[#names + 1] = (srcKilled(src) and "|cff8e8e93" or "|cffd8c9a3") .. (src.name or "?") .. "|r"
	end
	return "  |cff8e8e93<|r " .. table.concat(names, ", ") .. (#list > 2 and L[" |cff8e8e93and more|r"] or "")
end
-- quests in the order of the bosses (sections), the rest after
local function ordered(run)
	local pos, out = {}, {}
	for k, sec in ipairs(run.sections or {}) do
		for _, q in ipairs(sec.quests or {}) do if not pos[q] then pos[q] = k end end
	end
	for _, rq in ipairs(run.quests or {}) do out[#out + 1] = rq end
	table.sort(out, function(a, b)
		local pa, pb = pos[a.id] or 999, pos[b.id] or 999
		if pa ~= pb then return pa < pb end
		return (a.id or 0) < (b.id or 0)
	end)
	return out
end
-- an objective short: "Gardist der Zorneshämmer getötet: 0/15" -> "Gardist", "0/15"; the boss's own kill -> "töten"
local function shortObj(text, boss)
	local label, cnt = text:match("^(.-):%s*(%d+%s*/%s*%d+)%s*$")
	if not label then cnt, label = text:match("^(%d+%s*/%s*%d+)%s+(.+)$") end
	if not label then label, cnt = text, "" end
	cnt = cnt:gsub("%s", "")
	label = label:gsub(" getötet$", ""):gsub(" slain$", "")
	if boss and label == boss then label = L["kill"] end
	if #label > 20 then label = label:match("^(.-) d[eiu][rsm] ") or label:match("^(.-) von ") or label end
	return label, cnt
end
-- the bosses as the dungeon journal has them: order, name in the client's language, portrait and the floor of the
-- instance map they stand on - matched to the run's sources by the encounter id (ENCOUNTER_END's = the journal's
-- dungeonEncounterID). Cached per journal instance; nil without the journal API.
local EJ = { inst = nil, list = nil, byEnc = nil }
local function journal()
	if not (EJ_GetInstanceForMap and EJ_GetEncounterInfoByIndex and C_Map and C_Map.GetBestMapForUnit) then return end
	local m = C_Map.GetBestMapForUnit("player")
	local iname, _, _, _, _, _, _, instId = GetInstanceInfo()
	if EJ.instId == instId and EJ.list ~= nil then return EJ.list or nil, EJ.byEnc end
	local inst = m and EJ_GetInstanceForMap(m)
	-- the journal's instances of every tier, matched by the instance id / map / name
	if (not inst or inst == 0) and EJ_GetInstanceByIndex and EJ_SelectTier and EJ_GetNumTiers then
		local cur = EJ_GetCurrentTier and EJ_GetCurrentTier()
		for t = 1, EJ_GetNumTiers() do
			EJ_SelectTier(t)
			for _, raid in ipairs({ false, true }) do
				for i = 1, 80 do
					local jid, name, _, _, _, _, _, mapId, _, _, iid = EJ_GetInstanceByIndex(i, raid)
					if not jid then break end
					if iid == instId or (m and mapId == m) or name == iname then inst = jid break end
				end
				if inst then break end
			end
			if inst then break end
		end
		if cur then EJ_SelectTier(cur) end
	end
	EJ.instId = instId
	if not inst or inst == 0 then EJ.list = false; return end
	if EJ_SelectInstance then EJ_SelectInstance(inst) end
	local list, byEnc, floorOf = {}, {}, {}
	-- the floors: every map of the instance's group, the journal's encounters on each
	local group = C_Map.GetMapGroupID and C_Map.GetMapGroupID(m)
	local floors = group and C_Map.GetMapGroupMembersInfo and C_Map.GetMapGroupMembersInfo(group) or { { mapID = m } }
	for _, fl in ipairs(floors) do
		local info = C_Map.GetMapInfo(fl.mapID)
		local fname = fl.name or (info and info.name)
		local onMap = C_EncounterJournal and C_EncounterJournal.GetEncountersOnMap and C_EncounterJournal.GetEncountersOnMap(fl.mapID)
		for _, e in ipairs(onMap or {}) do floorOf[e.encounterID] = { map = fl.mapID, name = fname } end
	end
	for i = 1, 60 do
		local name, _, jid, _, _, _, dungeonEnc = EJ_GetEncounterInfoByIndex(i, inst)
		if not name then break end
		local icon
		if EJ_GetCreatureInfo then icon = select(5, EJ_GetCreatureInfo(1, jid)) end
		local fl = floorOf[jid]
		local b = { idx = i, name = name, jid = jid, enc = dungeonEnc, icon = icon, floor = fl and fl.name, map = fl and fl.map }
		list[#list + 1] = b
		if dungeonEnc then byEnc[dungeonEnc] = b end
		byEnc["n:" .. name:lower()] = b   -- (by name too: the encounter id may be missing on this client)
	end
	EJ.inst, EJ.list, EJ.byEnc = inst, list, byEnc
	return list, byEnc
end
-- the journal's boss of a source (by one of its encounter ids)
local function journalBoss(src, byEnc)
	if not (src and byEnc) then return end
	for _, e in ipairs(src.encounters or {}) do if byEnc[e] then return byEnc[e] end end
	return src.name and byEnc["n:" .. src.name:lower()]
end
-- room for the boss's little portrait (a dark disc; the model from the npc id lies over it - ns.RunFaces)
-- room left of a boss block for his portrait (FACE_PX square, placed by ns.RunFaces): the boss's name and the
-- objectives under it start right of it (a texture one pixel high and FACE_PX + 6 wide, hidden under the portrait)
local FACE_PX = 40
local FACE = "|TInterface\\CHARACTERFRAME\\TempPortraitAlphaMask:1:" .. (FACE_PX + 6) .. ":0:0:64:64:0:64:0:64:0:0:0|t"
-- the portraits: a model per boss line of the dungeon view, set from the npc id as the navi window's portrait, placed
-- by measuring the text above its line; a dead boss gets the red X of the boss tracker
function ns.RunFaces(win, faces, lines)
	local pool = win.m4Faces or {}
	win.m4Faces = pool
	for _, f in ipairs(pool) do f:Hide() end
	if not (faces and #faces > 0 and lines and win.objs and win.objs:IsVisible()) then return end
	local fs = win.m4Measure
	if not fs then fs = win:CreateFontString(nil, "OVERLAY"); fs:Hide(); win.m4Measure = fs end
	local font, size, flags = win.objs:GetFont()
	if font then fs:SetFont(font, size, flags) end
	local sp = (win.objs.GetSpacing and win.objs:GetSpacing()) or 0
	fs:SetSpacing(sp)
	fs:SetWidth(win.objs:GetWidth())
	for k, face in ipairs(faces) do
		local y = 0
		if face.line > 1 then
			fs:SetText(table.concat(lines, "\n", 1, face.line - 1))
			y = fs:GetStringHeight() + sp
		end
		local f = pool[k]
		if not f then
			f = CreateFrame("PlayerModel", nil, win)
			f:SetSize(FACE_PX, FACE_PX)
			f.x = f:CreateTexture(nil, "OVERLAY")
			f.x:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
			f.x:SetSize(FACE_PX * 0.7, FACE_PX * 0.7); f.x:SetPoint("CENTER")
			-- still, not moving: the stand pose frozen, again once loaded
			f.still = function(self)
				if self.FreezeAnimation then pcall(self.FreezeAnimation, self, 0, 0, 0) end
				if self.SetPaused then pcall(self.SetPaused, self, true) end
			end
			pcall(f.SetScript, f, "OnModelLoaded", f.still)
			pool[k] = f
		end
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", win.objs, "TOPLEFT", 1, -y - 1)
		if f.npc ~= face.npc then
			f.npc = face.npc
			if f.ClearModel then f:ClearModel() end
			pcall(f.SetCreature, f, face.npc)
			if f.SetPortraitZoom then f:SetPortraitZoom(1) end
			f:still()
		end
		f.x:SetShown(face.dead and true or false)
		f:SetAlpha(face.dead and 0.55 or 1)
		f:Show()
	end
end
-- per boss (journal order, portrait, floor) what he gives and for which quest; one block per quest whose objectives
-- come from mobs / no single boss; then the quests to take inside, those not in the log and the finished ones
function ns.RunView()
	local run = ns.RunData()
	if not run then return end
	local okJ, _, byEnc = pcall(journal)
	if not okJ then byEnc = nil end
	local bossPos = {}
	for k, sec in ipairs(run.sections or {}) do
		for _, b in ipairs(sec.bosses or {}) do if b.name and not bossPos[b.name] then bossPos[b.name] = k end end
	end
	local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local groups, order = {}, {}
	local function add(key, g0, item)
		local g = groups[key]
		if not g then
			g = g0; g.items = {}; g.n = #order
			groups[key] = g; order[#order + 1] = g
		end
		g.items[#g.items + 1] = item
	end
	local fin, take, notlog, later = {}, {}, {}, {}
	for _, rq in ipairs(ordered(run)) do
		local q = rq.id
		if rq.state == "afterRun" then
			if not (inLogQ(q) or flagged(q)) then later[#later + 1] = D.QuestName(q) end
		elseif rq.state == "run" or rq.state == "take" then
			if inLogQ(q) then
				if complete(q) then
					fin[#fin + 1] = D.QuestName(q)
				else
					for i, o in ipairs(objectivesOf(q)) do
						if o.text and o.text ~= "" and not o.finished then
							local po = planObj(rq, i)
							-- a boss only when he is the one source (a drop of many bosses is listed under its quest)
							local bosses = {}
							for _, src in ipairs(po and po.sources or {}) do if src.boss then bosses[#bosses + 1] = src end end
							local boss = #bosses == 1 and bosses[1] or nil
							local jb = boss and journalBoss(boss, byEnc)
							local label, cnt = shortObj(o.text, boss and boss.name)
							local dead = boss and srcKilled(boss)
							local miss = dead and L["  |cffff5a4a(dead – loot?)|r"] or ""
							if boss then
								add("b" .. (boss.name or "?"), { boss = boss, jb = jb, title = jb and jb.name or boss.name or "?" },
									"|cffcccccc" .. label .. " " .. cnt .. "|r" .. miss)   -- (under its boss: the objective, no quest title)
							else
								add("q" .. q, { title = D.QuestName(q) }, "|cffcccccc" .. label .. " " .. cnt .. "|r")
							end
						end
					end
				end
			elseif not flagged(q) then
				if rq.state == "take" then take[#take + 1] = D.QuestName(q) else notlog[#notlog + 1] = D.QuestName(q) end
			end
		end
	end
	-- the journal's order; bosses it does not know by the sections, the quest blocks last
	table.sort(order, function(a, b)
		local pa = a.boss and (a.jb and a.jb.idx or 100 + (bossPos[a.boss.name] or 50)) or 900
		local pb = b.boss and (b.jb and b.jb.idx or 100 + (bossPos[b.boss.name] or 50)) or 900
		if pa ~= pb then return pa < pb end
		return a.n < b.n
	end)
	local lines = {}
	if R.loot and GetTime() < R.loot.untilT then
		lines[#lines + 1] = L["|cffff9a3cLoot now!|r  "] .. R.loot.text
	end
	local who, quests, faces = nil, false, {}
	for _, g in ipairs(order) do
		if g.boss then
			local dead = srcKilled(g.boss)
			local jb = g.jb
			local where = jb and jb.floor and ((jb.map == here) and L["  |cff34c759here|r"] or ("  |cff8e8e93" .. jb.floor .. "|r")) or ""
			if g.boss.id then faces[#faces + 1] = { line = #lines + 1, npc = g.boss.id, dead = dead } end
			lines[#lines + 1] = (g.boss.id and FACE or "") .. (dead and "|cff8e8e93" or "|cffffd100")
				.. (jb and (jb.idx .. ". ") or "") .. g.title .. (dead and L["  (dead)"] or "") .. "|r" .. where
			-- the objectives under the name, right of the portrait; the block as tall as the portrait (three lines)
			local face = g.boss.id and FACE or "      "
			for _, it in ipairs(g.items) do lines[#lines + 1] = face .. it end
			if g.boss.id then for _ = #g.items + 1, 2 do lines[#lines + 1] = " " end end
		else
			if not quests then lines[#lines + 1] = " "; quests = true end
			lines[#lines + 1] = "|cffd8c9a3" .. g.title .. "|r  " .. table.concat(g.items, "  ·  ")
		end
	end
	if #take > 0 or #notlog > 0 or #fin > 0 then lines[#lines + 1] = " " end
	-- (a heading, then one quest per line)
	local function list(head, names)
		if #names == 0 then return end
		lines[#lines + 1] = head .. "|r"
		for _, n in ipairs(names) do lines[#lines + 1] = "      " .. n end
	end
	list(L["|cffffd100Take inside:|r |cffcccccc"], take)
	list(L["|cffff5a4aNot in the log:|r |cffcccccc"], notlog)
	-- (nothing left to do inside: said so, the finished quests under it)
	local allDone = #fin > 0 and #order == 0 and #take == 0 and #notlog == 0
	list(allDone and L["|cff34c759All quests done – off to turn them in:|r |cff8e8e93"] or L["|cff34c759Done:|r |cff8e8e93"], fin)
	local hint
	if #later > 0 or (run.runs or 1) > 1 then
		hint = ("|cffd8c9a3%s|r"):format(((run.runs or 1) > 1 and (L["%d runs needed"]):format(run.runs) or L["After the run"])
			.. (#later > 0 and (L[" – then: "] .. table.concat(later, ", ")) or ""))
	end
	return { who = who, lines = lines, hint = hint, faces = faces }
end
function ns.RunStepDone(s)
	local p = ns.CurrentPlan and ns.CurrentPlan()
	if not (p and p.run) then return false end
	if R.left[p.id] then return true end
	local any = false
	for _, rq in ipairs(p.run.quests or {}) do
		if rq.state == "run" then
			any = true
			if not (flagged(rq.id) or (inLogQ(rq.id) and complete(rq.id))) then return false end
		end
	end
	return any
end
-- a quest of the run left unfinished: its turn-in step after the run is passed over instead of sending the player to
-- the NPC
function ns.RunUnfinished(q)
	local p = ns.CurrentPlan and ns.CurrentPlan()
	if not (q and p and p.run and R.left[p.id]) then return false end
	for _, rq in ipairs(p.run.quests or {}) do
		if rq.id == q and rq.state == "run" then return inLogQ(q) and not complete(q) end
	end
	return false
end
function ns.RunUseItem()
	local run = ns.RunData()
	if not (run and IsInInstance()) then return end
	local count = (C_Item and C_Item.GetItemCount) or rawget(_G, "GetItemCount")
	for _, u in ipairs(run.use or {}) do
		if u.item and u.quest and inLogQ(u.quest) and not complete(u.quest) and count and count(u.item) > 0 then
			local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(u.item)
			if not icon and C_Item and C_Item.GetItemInfoInstant then icon = select(5, C_Item.GetItemInfoInstant(u.item)) end
			return u.item, icon
		end
	end
end
-- a source of a run's loot killed: "Jetzt looten!" while the quest still wants the item
local function lootFrom(id)
	local run = ns.RunData()
	if not run then return end
	local names = {}
	for _, l in ipairs(run.loot or {}) do
		if l.from and l.from.id == id then
			for _, it in ipairs(l.items or {}) do
				local q = it.quest
				local want = q and inLogQ(q) and not complete(q)
				if want and not it.starts then
					local rq
					for _, x in ipairs(run.quests or {}) do if x.id == q then rq = x end end
					for i, o in ipairs(objectivesOf(q)) do
						local po = rq and planObj(rq, i)
						if po and po.id == it.item and o.finished then want = false end
					end
				end
				if want or (it.starts and q and not flagged(q) and not inLogQ(q)) then
					names[#names + 1] = (it.name or "?") .. (it.starts and L[" (starts a quest)"] or "")
				end
			end
		end
	end
	if #names > 0 then
		R.loot = { text = table.concat(names, ", "), untilT = GetTime() + 30 }
		PlaySound((SOUNDKIT and SOUNDKIT.UI_EPICLOOT_TOAST) or 8959, "Master")
		if ns.Fire then ns.Fire("step") end
	end
end
do
	local rf = CreateFrame("Frame")
	for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ENCOUNTER_END", "LOOT_CLOSED" }) do rf:RegisterEvent(e) end
	rf:SetScript("OnEvent", function(self, e, a1, a2, a3, a4, a5)
		if e == "PLAYER_ENTERING_WORLD" then
			local inst, kind = IsInInstance()
			local dun = inst and (kind == "party" or kind == "raid")
			if dun and not R.inside then
				R.inside = true
				-- the kills kept in the SavedVariables; new in another instance, or coming in from outside more than 30 min after
				-- leaving (a corpse run keeps them)
				madefour_saga_db = madefour_saga_db or {}
				madefour_saga_db.runKills = madefour_saga_db.runKills or {}
				local key = (UnitName("player") or "?") .. "-" .. ((GetRealmName and GetRealmName()) or "")
				local st = madefour_saga_db.runKills[key]
				local instId = select(8, GetInstanceInfo())
				if not st or st.inst ~= instId or not (a1 or a2 or time() - (st.out or 0) < 1800) then
					st = { inst = instId, enc = {}, npc = {} }
					madefour_saga_db.runKills[key] = st
				end
				R.killedEnc, R.killedNpc, R.loot = st.enc, st.npc, nil
			elseif not dun and R.inside then
				R.inside = false
				local key = (UnitName("player") or "?") .. "-" .. ((GetRealmName and GetRealmName()) or "")
				local st = madefour_saga_db and madefour_saga_db.runKills and madefour_saga_db.runKills[key]
				if st then st.out = time() end
				local p, s = planAndStep()
				-- (out again with the run step current: the run is done - not as a ghost on the corpse run)
				if p and s and not UnitIsDeadOrGhost("player") then R.left[p.id] = true end
			end
		elseif e == "ENCOUNTER_END" then
			if a5 == 1 then
				R.killedEnc[a1] = true
				-- the boss's loot (the run's loot from a source with this encounter)
				local run = ns.RunData()
				for _, l in ipairs(run and run.loot or {}) do
					local src = l.from
					for _, enc in ipairs(src and src.encounters or {}) do
						if enc == a1 and src.id and not R.killedNpc[src.id] then
							R.killedNpc[src.id] = true; pcall(lootFrom, src.id)
						end
					end
				end
			end
		elseif e == "LOOT_CLOSED" then
			if R.loot then R.loot.untilT = math.min(R.loot.untilT, GetTime() + 3) end
		end
	end)
	-- mobs killed: from sense/Kills.lua ("kill"). Not the combat log: registering
	-- COMBAT_LOG_EVENT_UNFILTERED is forbidden to addons on this client
	ns.On("kill", function(id)
		if R.inside and id and not R.killedNpc[id] then R.killedNpc[id] = true; pcall(lootFrom, id) end
	end)
end

