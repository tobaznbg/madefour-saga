-- logic/DungeonRun.lua: a dungeon / raid run going on (P.dRun): XP and gold since entering, time; each run kept in
-- madefour_saga_db.dungeonRuns (newest RUN_KEEP) for the planner later. Leaving for a moment (dead, out to the vendor)
-- and coming back within RUN_GAP seconds goes on with the same run. ns.DungeonRun.Check() every few seconds.
local _, ns = ...
local P = ns.GuideProgress
local D = {}
ns.DungeonRun = D

local RUN_KEEP, RUN_GAP = 100, 900
local lastRun
local function dungeonCheck()
	local inside, kind = IsInInstance()
	if inside and (kind == "party" or kind == "raid") then
		if P.dRun then
			local g = GetMoney()
			if g and g > 0 then
				if (P.dRun.money0 or 0) == 0 then P.dRun.money0 = g end   -- read during the loading screen: 0
				P.dRun.money = g - P.dRun.money0
			end
			return
		end
		local name, _, _, _, _, _, _, instanceID = GetInstanceInfo()
		if lastRun and lastRun.id == instanceID and time() - (lastRun.exitAt or 0) < RUN_GAP then
			P.dRun, lastRun = lastRun, nil
			P.dRun.t0 = GetTime() - (P.dRun.sec or 0)
			P.dRun.exitAt = nil
		else
			P.dRun = { name = name, id = instanceID, kind = kind, lvl = UnitLevel("player"), at = date("%Y-%m-%d %H:%M:%S"), char = madefour_saga_CharKey and madefour_saga_CharKey(),
				xp = 0, money = 0, money0 = GetMoney(), sec = 0, t0 = GetTime() }
		end
	elseif P.dRun then
		-- the gold is not read here: on the way out (loading screen) GetMoney() gave 0 and the run showed -49 g
		-- the last value read inside counts
		P.dRun.sec = GetTime() - P.dRun.t0
		P.dRun.exitAt = time()
		madefour_saga_db.dungeonRuns = madefour_saga_db.dungeonRuns or {}
		local runs = madefour_saga_db.dungeonRuns
		if not P.dRun.saved then
			P.dRun.saved = true
			runs[#runs + 1] = P.dRun
			while #runs > RUN_KEEP do table.remove(runs, 1) end
		end
		lastRun, P.dRun = P.dRun, nil
	end
end

D.Check = dungeonCheck
