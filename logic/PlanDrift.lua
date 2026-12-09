-- logic/PlanDrift.lua: levels gained outside the plan (dungeon runs, quests not in it) - when a new plan is worth it.
local ADDON, ns = ...
local L = ns.L
local D = ns.Dungeons   -- (logic/Dungeons.lua)
local add = D.Add
local function flagged(q) return C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q) or false end
local function charKey() return (madefour_saga_CharKey and madefour_saga_CharKey()) or (UnitName("player") or "?") end

-- watching the plan: per character and level plan the levels gained outside it - dungeon runs (level + XP share at the
-- entrance against the way out; where the character stood before is kept) and quests turned in that are not in the plan
-- (their XP). From half a level after a run, or a level in all, the navi window says to plan again (ns.PlanDriftHint),
-- the chat once. A new plan starts from zero.
local DRIFT_RUN, DRIFT_ALL = 0.5, 1.0
local function levelNow() local mx = UnitXPMax("player") or 0; return (UnitLevel("player") or 0) + (mx > 0 and (UnitXP("player") or 0) / mx or 0) end
local function levelPlan()
	local p = ns.CurrentPlan and ns.CurrentPlan()
	if p and (p.kind or "level") == "level" then return p end
	for _, g in ipairs(ns.Guides and ns.Guides() or {}) do if (g.kind or "level") == "level" then return g end end
end
local function drift()
	local p = levelPlan()
	if not p then return end
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.planDrift = madefour_saga_db.planDrift or {}
	local t = madefour_saga_db.planDrift[charKey()]
	if not (t and t.plan == p.id) then
		t = { plan = p.id, dun = 0, quests = 0, nq = 0 }
		madefour_saga_db.planDrift[charKey()] = t
		-- runs since the plan was made, already recorded by the navi (StepWindow.lua dungeonRuns: XP of the run)
		local mx = UnitXPMax("player") or 0
		for _, r in ipairs(madefour_saga_db.dungeonRuns or {}) do
			if r.at and p.createdAt and tostring(r.at) > tostring(p.createdAt) and (not r.char or r.char == charKey())
				and mx > 0 and (r.xp or 0) > 0 and math.abs((r.lvl or 0) - (UnitLevel("player") or 0)) <= 3 then
				local gain = r.xp / mx
				t.dun = t.dun + gain
				t.lastRun = { name = r.name, gain = gain }
			end
		end
	end
	return t, p
end
local function fmt1(x) return (("%.1f"):format(x):gsub("%.", ",")) end
local function inPlan(p, q)
	for _, s in ipairs(p.steps or {}) do if s.q == q then return true end end
end
local lastOut   -- where the character stood outside, every few seconds
local function where()
	local m = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local pos = m and C_Map.GetPlayerMapPosition(m, "player")
	local x, y
	if pos then x, y = pos:GetXY() end
	local info = m and C_Map.GetMapInfo(m)
	return m and { m = m, x = x, y = y, zone = info and info.name } or nil
end
local function tellOnce(t, key, msg)
	if t[key] then return end
	t[key] = true
	print("|cff34c759made four Saga|r: " .. msg)
end
local function driftEvent(e, q, xp)
	local t, p = drift()
	if not t then return end
	local inst, kind = IsInInstance()
	local dun = inst and (kind == "party" or kind == "raid")
	if e == "PLAYER_ENTERING_WORLD" then
		if dun and not t.inRun then
			local name = GetInstanceInfo()
			t.inRun = { name = name, lv = levelNow(), at = time(), before = lastOut }
		elseif not dun and t.inRun then
			local r = t.inRun
			t.inRun = nil
			local gain = levelNow() - (r.lv or levelNow())
			if gain > 0 then
				t.dun = t.dun + gain
				t.lastRun = { name = r.name, gain = (t.lastRun and t.lastRun.name == r.name and t.lastRun.gain or 0) + gain, before = r.before }
				if t.lastRun.gain >= DRIFT_RUN then
					tellOnce(t, "toldRun" .. tostring(r.name), (L["After %s: +%s levels – the plan is out of date. A new one comes with the next sync."])
						:format(r.name or L["the dungeon"], fmt1(t.lastRun.gain)))
				end
			end
		end
	elseif e == "QUEST_TURNED_IN" and q and not dun and not inPlan(p, q) then
		local mx = UnitXPMax("player") or 0
		if (xp or 0) > 0 and mx > 0 then
			t.quests = t.quests + xp / mx
			t.nq = t.nq + 1
		end
	end
	if (t.dun + t.quests) >= DRIFT_ALL then
		tellOnce(t, "toldAll", (L["Already %s levels outside the plan – a new plan is worth it (next sync)."]):format(fmt1(t.dun + t.quests)))
	end
end
-- the navi window's line (StepWindow.lua hint), nil while the plan fits
function ns.PlanDriftHint()
	local t = drift()
	if not t or t.inRun then return end
	local all = t.dun + t.quests
	if t.lastRun and t.lastRun.gain >= DRIFT_RUN then
		local b = t.lastRun.before and t.lastRun.before.zone
		return (L["After %s +%s levels%s – plan again"]):format(t.lastRun.name or L["the dungeon"], fmt1(t.lastRun.gain),
			b and (L[" (before: "] .. b .. ")") or "")
	end
	if all >= DRIFT_ALL then
		local parts = {}
		if t.dun >= 0.05 then parts[#parts + 1] = L["dungeons "] .. fmt1(t.dun) end
		if t.quests >= 0.05 then parts[#parts + 1] = (L["%d other quests %s"]):format(t.nq, fmt1(t.quests)) end
		return (L["%s levels outside the plan (%s) – planning again is worth it"]):format(fmt1(all), table.concat(parts, " · "))
	end
end
do
	local df = CreateFrame("Frame")
	df:RegisterEvent("PLAYER_ENTERING_WORLD")
	df:RegisterEvent("QUEST_TURNED_IN")
	df:SetScript("OnEvent", function(_, e, q, xp)
		if e == "PLAYER_ENTERING_WORLD" then C_Timer.After(1, function() pcall(driftEvent, e) end)   -- (the plan loaded first)
		else pcall(driftEvent, e, q, xp) end
	end)
	C_Timer.NewTicker(5, function()
		local inst = IsInInstance()
		if not inst then lastOut = where() or lastOut end
	end)
end

