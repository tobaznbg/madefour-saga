-- Dungeons: which dungeon the
-- character is ready for. The data comes from the made four app, one entry per dungeon:
--   { key = "Ragefire Chasm", name = "Der Flammenschlund", minLevel = 13, maxLevel = 18, readyLevel = 13,
--     prepare = { quest ids to have in the log before the run }, inside = { quest ids taken inside },
--     done = { every quest of the dungeon: all completed = the dungeon is done }, hours = 1.61,
--     entrance = { m = uiMapID, x = 0.526, y = 0.49 } }
-- read from made four Data (ns.Get("dungeons"): a list, or a table keyed by key) and the shown plan's dungeons.
--   ns.Dungeons.List() -> the entries, sorted by level
--   ns.Dungeons.State(d) -> { done, guide, run, missing = { q }, have = { q } }
-- the made four app's rules:
--   done:  a quest of done turned in
--   guide: "Vorquest-Guide kann starten" - level >= readyLevel and no quest of done turned in
--   run:   "Bereit für den Lauf" - level >= minLevel and every quest of prepare in the log
--   ns.Dungeons.Waypoint(d) -> the entrance as the map's waypoint (super tracked)
-- Once a dungeon becomes ready the player is told once (chat, raid warning, sound), kept per character in
-- madefour_saga_db.dungeonReady[char][key]. The plan window has a tab "Dungeons" (PlanView.lua).
local ADDON, ns = ...
local L = ns.L

local D = {}
ns.Dungeons = D

local function flagged(q) return C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q) or false end
local function inLog(q) return C_QuestLog.GetLogIndexForQuestID(q) ~= nil end

local function add(out, seen, list)
	if type(list) ~= "table" then return end
	local items = {}
	if list[1] then items = list else for _, d in pairs(list) do items[#items + 1] = d end end
	for _, d in ipairs(items) do
		if type(d) == "table" and d.key and not seen[d.key] then
			seen[d.key] = true
			out[#out + 1] = d
		end
	end
end

function D.List()
	local out, seen = {}, {}
	local plan = ns.CurrentPlan and ns.CurrentPlan()
	add(out, seen, plan and plan.dungeons)
	for _, g in ipairs(ns.Guides and ns.Guides() or {}) do add(out, seen, g.dungeons) end
	add(out, seen, ns.Get("dungeons"))
	table.sort(out, function(a, b)
		local la, lb = a.readyLevel or a.minLevel or 0, b.readyLevel or b.minLevel or 0
		if la ~= lb then return la < lb end
		return tostring(a.name or a.key) < tostring(b.name or b.key)
	end)
	return out
end

function D.State(d)
	local lvl = UnitLevel("player") or 0
	local st = { missing = {}, have = {}, done = false }
	for _, q in ipairs(type(d.done) == "table" and d.done or {}) do
		if flagged(q) then st.done = true break end
	end
	for _, q in ipairs(type(d.prepare) == "table" and d.prepare or {}) do
		if inLog(q) then st.have[#st.have + 1] = q else st.missing[#st.missing + 1] = q end
	end
	-- a quest of the dungeon done in the log (ready to turn in) means the run is behind: also once done, as long as quests
	-- of it wait to be turned in
	if C_QuestLog.IsComplete then
		st.turnin = {}
		local seen = {}
		for _, list in ipairs({ d.prepare, d.inside, d.done }) do
			for _, q in ipairs(type(list) == "table" and list or {}) do
				if not seen[q] and inLog(q) and C_QuestLog.IsComplete(q) then seen[q] = true; st.turnin[#st.turnin + 1] = q end
			end
		end
		if #st.turnin > 0 then st.done, st.ran = true, true end
	end
	st.guide = not st.done and lvl >= (d.readyLevel or d.minLevel or 0)
	st.run = not st.done and lvl >= (d.minLevel or 0) and #st.missing == 0
	return st
end

-- the guide that already plans the dungeon's pre-quests: its own dungeon guide, else a guide with an accept of a
-- prepare quest
function D.PlannedBy(d)
	local want = {}
	for _, q in ipairs(type(d.prepare) == "table" and d.prepare or {}) do want[q] = true end
	local guides = ns.Guides and ns.Guides() or {}
	for _, g in ipairs(guides) do
		if g.kind == "dungeon" and g.dungeon and (g.dungeon == d.name or g.dungeon == d.key) then return g end
	end
	for _, g in ipairs(guides) do
		for _, t in ipairs(g.steps or {}) do
			if t.k == "accept" and t.q and want[t.q] then return g end
		end
	end
end

-- a short status for lists
function D.Status(d, st)
	st = st or D.State(d)
	if st.ran then return L["run – turn in the quests"], { 0.55, 0.55, 0.57 } end
	if st.done then return L["done"], { 0.55, 0.55, 0.57 } end
	if st.run then return L["ready for the run"], { 0.20, 0.80, 0.35 } end
	if st.guide then
		return (L["pre-quests: %d missing"]):format(#st.missing), { 1, 0.82, 0 }
	end
	return (L["from level %d"]):format(d.readyLevel or d.minLevel or 0), nil
end

function D.QuestName(q)
	local t = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q)
	if (not t or t == "") and C_QuestLog.RequestLoadQuestByID then C_QuestLog.RequestLoadQuestByID(q) end
	return (t and t ~= "") and t or ("Quest " .. q)
end

function D.Waypoint(d)
	local e = d and d.entrance
	if not (e and e.m and e.x and e.y and C_Map.SetUserWaypoint and UiMapPoint) then return false end
	local ok = pcall(function()
		C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(e.m, e.x, e.y))
		if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
	end)
	return ok
end

-- told once per character when a dungeon becomes ready
local function charKey() return (madefour_saga_CharKey and madefour_saga_CharKey()) or (UnitName("player") or "?") end
local function check()
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.dungeonReady = madefour_saga_db.dungeonReady or {}
	local told = madefour_saga_db.dungeonReady[charKey()] or {}
	madefour_saga_db.dungeonReady[charKey()] = told
	local function tell(msg, chat)
		print("|cff34c759made four Saga|r: " .. msg .. chat)
		if RaidNotice_AddMessage and RaidWarningFrame then
			pcall(RaidNotice_AddMessage, RaidWarningFrame, msg, { r = 0.2, g = 0.9, b = 0.35 })
		end
		PlaySound((SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960, "Master")
	end
	for _, d in ipairs(D.List()) do
		local st = D.State(d)
		local name = d.name or d.key
		-- told[key]: "guide" once the pre-quest guide could start, "run" once ready for the run
		if st.run and told[d.key] ~= "run" then
			told[d.key] = "run"
			tell((L["Ready for the run: %s"]):format(name), L[" – every pre-quest in the log. Details: plan window, tab Dungeons."])
		elseif st.guide and not st.run and not told[d.key] then
			told[d.key] = "guide"
			local by = D.PlannedBy(d)
			tell((L["Dungeon pre-quests can start: %s"]):format(name),
				by and (L[" – level %s reached. The pre-quests are planned in the guide “%s”."]):format(tostring(d.readyLevel or d.minLevel), tostring(by.name or "Plan"))
				or (L[" – level %s reached. The pre-quest guide comes through made four Data."]):format(tostring(d.readyLevel or d.minLevel)))
		elseif told[d.key] == "run" and not st.run and not st.done then
			told[d.key] = "guide"   -- (a quest dropped again: told again once ready)
		end
	end
	if D.onChange then pcall(D.onChange) end
	if D.Banner then pcall(D.Banner) end
end

local pending = false
local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP" }) do f:RegisterEvent(e) end
f:SetScript("OnEvent", function()
	if pending then return end
	pending = true
	C_Timer.After(2, function() pending = false; pcall(check) end)
end)
if ns.On then ns.On("guide", function() C_Timer.After(1, function() pcall(check) end) end) end

-- inside the dungeon: the entry of the instance the player is in, and its quests in the log
local function norm(s)
	s = tostring(s or ""):lower():gsub("^die ", ""):gsub("^der ", ""):gsub("^the ", "")
	return s
end
function D.Match(instName)
	local n = norm(instName)
	if n == "" then return nil end
	for _, d in ipairs(D.List()) do
		local a, b = norm(d.name), norm(d.key)
		if a == n or b == n or (a ~= "" and (a:find(n, 1, true) or n:find(a, 1, true))) then return d end
	end
end
-- lines like the tracker's: the quest gold, its objectives under it (done ones grey)
function D.QuestLines(d)
	local open, fin, seen = {}, {}, {}
	local function add(list)
		for _, q in ipairs(type(list) == "table" and list or {}) do
			if not seen[q] and C_QuestLog.GetLogIndexForQuestID(q) then
				seen[q] = true
				local done = C_QuestLog.IsComplete and C_QuestLog.IsComplete(q)
				local out = done and fin or open
				out[#out + 1] = (done and "|cff34c759" or "|cffffd100") .. D.QuestName(q) .. (done and L["  (done)"] or "") .. "|r"
				for _, o in ipairs(ns.Objectives(q) or {}) do
					if o.text and o.text ~= "" then
						out[#out + 1] = (o.finished and "|cff8e8e93- " or "|cffcccccc- ") .. o.text .. "|r"
					end
				end
			end
		end
	end
	add(d.inside); add(d.prepare); add(d.done)
	for _, l in ipairs(fin) do open[#open + 1] = l end
	return open
end

D.Add = add
