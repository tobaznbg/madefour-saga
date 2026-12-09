-- logic/QuestState.lua: what the game says about the plan's quests and steps - in the log, done, objectives finished,
-- items gathered, flight point known, a step done or passable. The guide binds its plan, its saved state and the
-- character's state (QS.Bind) whenever they change.
local _, ns = ...

local QS = { doneQ = {}, MOVE = { travel = true, fly = true, hearth = true }, ctx = {} }
ns.QuestState = QS
local doneQ, MOVE = QS.doneQ, QS.MOVE   -- doneQ: quests turned in this session (IsQuestFlaggedCompleted can lag behind)
local steps, G, CS

-- the guide's plan steps, its saved state (madefour_saga_db.guide) and the character's part of it
function QS.Bind(s, g, cs, plan)
	steps, G, CS = s, g, cs
	QS.ctx.steps, QS.ctx.G, QS.ctx.CS, QS.ctx.plan = s, g, cs, plan   -- (read by the other modules, e.g. logic/Navigation.lua)
end

local function flagged(q)
	return doneQ[q] or (C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q)) or false
end
local function inLog(q)
	if C_QuestLog.GetLogIndexForQuestID then
		local i = C_QuestLog.GetLogIndexForQuestID(q)
		return i ~= nil and i > 0
	end
	return C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) or false
end
-- a collecting step (plan: ni = { itemID, count, ... }) is done once those items are in the bags: they are what the
-- step gathers, not the quest's own objectives (source items turned into the objective elsewhere, e.g. slime samples
-- tested in Undercity, or the items of a quest that is only turned in)
local function itemsInBags(ni)
	local count = (C_Item and C_Item.GetItemCount) or rawget(_G, "GetItemCount")
	if not ni or #ni < 2 or not count then return false end
	for i = 1, #ni - 1, 2 do
		if (count(ni[i]) or 0) < (ni[i + 1] or 1) then return false end
	end
	return true
end

local function objectivesDone(q)
	if not inLog(q) then return false end
	if C_QuestLog.IsComplete(q) then return true end
	local objs = ns.Objectives(q)
	if not objs or #objs == 0 then return false end
	for _, o in ipairs(objs) do if not o.finished then return false end end
	return true
end

-- flight points the character knows, by name as the flight map shows them ("valormok, azshara"), filled whenever
-- a flight map opens
local function knowsTaxi(s)
	local id = s.to_fp or s.fp
	if id and ns.KnowsTaxiNode then return ns.KnowsTaxiNode(id) end
	local names = CS and CS.taxiNames
	if not names then return false end
	local n = (s.to or (s.n or ""):match(":%s*(.+)$") or ""):lower()
	if n == "" then return false end
	if names[n] then return true end
	local short = n:match("^([^,]+)")
	for known in pairs(names) do
		if known:match("^([^,]+)") == short then return true end
	end
	return false
end

local function stateDone(s)
	if not s then return false end
	-- a quest the player rated not soloable (rateMenu): its steps are passed over
	if s.q and G and G.rated and (G.rated[s.q] == "gruppe" or G.rated[s.q] == "bug")
		and (s.k == "accept" or s.k == "objective" or s.k == "turnin") then return true end
	-- a quest the player dropped (abandoned, or its items destroyed) after having it in the log: its objective and
	-- turn-in steps can no longer be done - passed over until it is accepted again (watchDropped)
	if s.q and CS and CS.dropped and CS.dropped[s.q] and (s.k == "objective" or s.k == "turnin") then return true end
	-- a quest whose accept step lies behind the current step and that is neither in the log nor done: its objective and
	-- turn-in steps cannot be done. Only with a known, non-empty log (at login it can still be empty).
	if s.q and (s.k == "objective" or s.k == "turnin") and steps and G and not inLog(s.q) and not flagged(s.q)
		and (C_QuestLog.GetNumQuestLogEntries() or 0) > 0 then
		local c = ns.acceptIdx
		if not (c and c.steps == steps) then
			c = { steps = steps, at = {} }
			for j, t in ipairs(steps) do if t.k == "accept" and t.q and not c.at[t.q] then c.at[t.q] = j end end
			ns.acceptIdx = c
		end
		if c.at[s.q] and c.at[s.q] < G.idx then return true end
	end
	if s.k == "accept" then return s.q and (flagged(s.q) or inLog(s.q))
	elseif s.k == "objective" then return s.q and (flagged(s.q) or objectivesDone(s.q) or (s.ni ~= nil and itemsInBags(s.ni)))
	elseif s.k == "turnin" then return s.q and (flagged(s.q) or (ns.RunUnfinished and ns.RunUnfinished(s.q)) or false)
	elseif s.k == "learn" then return knowsTaxi(s)
	elseif s.k == "abandon" then return s.q and not inLog(s.q)
	elseif s.k == "run" then return ns.RunStepDone and ns.RunStepDone(s) or false end   -- (Dungeons.lua: the run)   -- the planner frees the quest log: done once it is gone
	return false
end

-- a step that can be passed over: done by quest state, or a way (walk / flight / hearth) to a quest step that is
-- already done
local function skippable(i)
	local s = steps[i]
	if stateDone(s) then return true end
	if s and MOVE[s.k] then
		for j = i + 1, #steps do
			local n = steps[j]
			if not MOVE[n.k] then return n.k ~= "learn" and stateDone(n) end
		end
	end
	return false
end

QS.flagged, QS.inLog, QS.itemsInBags, QS.objectivesDone = flagged, inLog, itemsInBags, objectivesDone
QS.knowsTaxi, QS.stateDone, QS.skippable = knowsTaxi, stateDone, skippable
