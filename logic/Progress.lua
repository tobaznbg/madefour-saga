-- logic/Progress.lua: moving through the plan - the current step, what ticks it off (quest log, NPCs, arriving,
-- landing, hearthing), steps pulled forward when their NPC is near, the walk back when the quest area was left,
-- planned against actual time and level. The step window shows it (ui/hud/StepWindow.lua); the plan and the saved state
-- come through logic/QuestState.lua's context (ctx), the window's refresh as ctx.refresh.
local _, ns = ...
local L = ns.L

local P = {}
ns.GuideProgress = P
local QS, NV = ns.QuestState, ns.Navigation
local ctx, MOVE, doneQ = QS.ctx, QS.MOVE, QS.doneQ
local flagged, inLog, itemsInBags, objectivesDone = QS.flagged, QS.inLog, QS.itemsInBags, QS.objectivesDone
local knowsTaxi, stateDone, skippable = QS.knowsTaxi, QS.stateDone, QS.skippable
local vec, nearestWaypoint, pathLen, pathPoint = NV.vec, NV.nearestWaypoint, NV.pathLen, NV.pathPoint
local playerOn = ns.PlayerOn
local ARRIVE_YD, LEARN_YD, FAR_YD = NV.ARRIVE_YD, NV.LEARN_YD, NV.FAR_YD

-- planned vs actual --------------------------------------------------------------------------------------------
-- G.stepSpent: seconds spent on the current step, counted only while in game and not AFK (survives /reload,
-- offline time does not count). G.delta: for the steps left so far, time spent minus time planned (s) - above
-- zero is behind the plan. Steps passed over in one go (already done, skipped by hand) do not count; going back
-- by hand resets the step's clock without counting it.
-- Every step left is logged with its planned and its real time, for the planner to learn from:
--   recorder event { e = "step", i, k, q, plan, spent, how }  (how: done / skip / back) - goes up with the
--     other events once the app and m4d know the kind (their allow-list drops unknown kinds until then)
--   madefour_saga_db.stepLog: the same rows kept locally (the recorder drops events the server acknowledged),
--     newest STEPLOG_KEEP, each with the plan id and the time
local STEPLOG_KEEP = 5000
local function logStep(s, spent, how)
	local row = { i = ctx.G.idx, k = s.k, q = s.q, plan = tonumber(s.s) or 0, spent = math.floor(spent + 0.5), how = how }
	madefour_saga_db.stepLog = madefour_saga_db.stepLog or {}
	local log = madefour_saga_db.stepLog
	row.pid, row.at, row.lvl, row.n = ctx.G.planId, date("%Y-%m-%d %H:%M:%S"), UnitLevel("player"), s.n
	log[#log + 1] = row
	if #log > STEPLOG_KEEP then table.remove(log, 1) end
end

local function closeStep(byHand)
	local s = ctx.steps and ctx.steps[ctx.G.idx]
	if s and ctx.G.stepSpent then
		if byHand ~= "back" and byHand ~= "skip" then
			ctx.G.delta = (ctx.G.delta or 0) + ctx.G.stepSpent - (tonumber(s.s) or 0)
		end
		-- a step only glanced at (back and forth by hand) is not worth a row
		if ctx.G.stepSpent >= 1 or byHand == nil then logStep(s, ctx.G.stepSpent, byHand or "done") end
	end
	ctx.G.stepSpent = 0
end

-- AFK, safe: in fights and instances the client hands out a secret value - testing it errors and taints the
-- execution; a secret value counts as not AFK
local function isAFK()
	local v = UnitIsAFK("player")
	if issecretvalue and issecretvalue(v) then return false end
	return v and true or false
end

local clock = CreateFrame("Frame")
clock:SetScript("OnUpdate", function(_, el)
	if not (ctx.steps and ctx.G and ctx.steps[ctx.G.idx]) or isAFK() then return end
	ctx.G.stepSpent = (ctx.G.stepSpent or 0) + el
end)

-- moving through the plan ------------------------------------------------------------------------------------
-- a step done by itself (not ">" / "<" by hand) gets a sound, so it is noticed without looking at the window;
-- once per STEP_SOUND_GAP (several steps ticked off at once ring once), not in the first seconds after login
-- (steps already done are passed over then)
-- Two sounds: the important moments - arrived in the quest area (a walk ends at an objective) and a quest's objectives
-- done - get the ready-check bell (short, clear, not used by anything else while questing); every other step (a walk
-- leg, accept, turn-in, a flight) only the alarm clock beep. Several steps at once: the important one.
local SOUND_CLEAR = (SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960
local SOUND_SOFT = (SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_2) or 12867
local STEP_SOUND_GAP, lastSound, lastClear = 1, 0, 0
P.quietUntil = GetTime() + 10
local function stepSound(from, to)
	local t = GetTime()
	if t < P.quietUntil then return end
	local clear = false
	for j = from, to - 1 do
		if ctx.steps[j] and ctx.steps[j].k == "objective" then clear = true end   -- objectives done
	end
	local prev, now = ctx.steps[to - 1], ctx.steps[to]
	if now and now.k == "objective" and prev and MOVE[prev.k] then clear = true end   -- arrived in the quest area
	if clear then
		if t - lastClear < STEP_SOUND_GAP then return end
		lastClear, lastSound = t, t
		PlaySound(SOUND_CLEAR, "Master")
	else
		if t - lastSound < STEP_SOUND_GAP then return end
		lastSound = t
		PlaySound(SOUND_SOFT, "Master")
	end
end

local function setIndex(i, byHand)
	local to = math.max(1, math.min(i, #ctx.steps + 1))
	if ctx.G.idx ~= to then closeStep(byHand) end
	if byHand == nil and to > (ctx.G.idx or 1) then stepSound(ctx.G.idx or 1, to) end
	ctx.G.idx = to
	P.hold = byHand == "back"
	P.offSince = nil
	if ctx.steps[ctx.G.idx] then nearestWaypoint(ctx.steps[ctx.G.idx]) end
	if ctx.refresh then ctx.refresh() end
	if ns.Fire then ns.Fire("step", ctx.G.idx) end
end

local function advance()
	if not ctx.steps then return end
	local i = ctx.G.idx
	if P.hold then return end
	while i <= #ctx.steps and skippable(i) do i = i + 1 end
	if i ~= ctx.G.idx then setIndex(i) end
end

-- a step j was just done by an event: go past it when it is the current step or only ways lie between
local function completed(j)
	if not j or j < ctx.G.idx then return end
	for k = ctx.G.idx, j - 1 do if not MOVE[ctx.steps[k].k] then return end end
	setIndex(j + 1)
	advance()
end
local function findAhead(match, span)
	if not ctx.steps then return end
	for j = ctx.G.idx, math.min(#ctx.steps, ctx.G.idx + (span or 6)) do
		if match(ctx.steps[j]) then return j end
	end
end

local function onAccepted(q)
	completed(findAhead(function(s) return s.k == "accept" and s.q == q end))
	advance()
end
local function onTurnedIn(q)
	doneQ[q] = true
	completed(findAhead(function(s) return s.k == "turnin" and s.q == q end))
	advance()
end
-- progress of a quest's objectives (sum of what is fulfilled), to see when it moves
local progress = {}
local function progressOf(q)
	local sum = 0
	for _, o in ipairs(ns.Objectives(q) or {}) do sum = sum + (o.numFulfilled or (o.finished and 1 or 0)) end
	return sum
end

-- quests of the plan seen in the log (CS.held) that left it without being turned in are dropped (CS.dropped): the
-- turn-in clears the log too, so a quest only counts as dropped when it is still not flagged done a few seconds later
-- (QUEST_TURNED_IN and the completed flag can come after the log update)
local pendingDrop = {}
-- held before this was kept: the recorder's quest times have an entry for every quest it saw in the log (not
-- an accept step behind the current one: a quest only turned in is never in the log)
local function held(q) return ctx.CS.held[q] or (ns.QuestTime and ns.QuestTime(q) ~= nil) end
-- the plan's quests, each once with its first step (built once per plan: no new table every check)
local planQuests = { steps = nil, list = {} }
local function questsOfPlan()
	if planQuests.steps ~= ctx.steps then
		local list, seen = {}, {}
		for _, t in ipairs(ctx.steps) do
			if t.q and not seen[t.q] then seen[t.q] = true; list[#list + 1] = t end
		end
		planQuests.steps, planQuests.list = ctx.steps, list
	end
	return planQuests.list
end
local function watchDropped()
	if not ctx.steps or not ctx.CS then return end
	ctx.CS.held, ctx.CS.dropped = ctx.CS.held or {}, ctx.CS.dropped or {}
	for _, t in ipairs(questsOfPlan()) do
		local q = t.q
		do
			if inLog(q) then
				ctx.CS.held[q], ctx.CS.dropped[q] = true, nil
			elseif held(q) and not ctx.CS.dropped[q] and not flagged(q) and not pendingDrop[q] then
				pendingDrop[q] = true
				C_Timer.After(3, function()
					pendingDrop[q] = nil
					if held(q) and not inLog(q) and not flagged(q) and not ctx.CS.dropped[q] then
						ctx.CS.dropped[q] = true
						print((L["|cffff8800made four Saga:|r Quest %s is no longer in the log (abandoned) - its steps are skipped. Take it again and they come back."]):format(ns.StepText.Quest(q, t.n)))
						advance()
						if ctx.refresh then ctx.refresh() end
					end
				end)
			elseif flagged(q) then
				ctx.CS.held[q] = nil
			end
		end
	end
end

local function onLog()
	watchDropped()
	local s = ctx.steps and ctx.steps[ctx.G.idx]
	if s and s.k == "objective" and s.q and objectivesDone(s.q) then setIndex(ctx.G.idx + 1) end
	-- still walking to an objective area, but the quest already moved (first item looted, first mob killed): the
	-- player is in the area - the walk there is done, the objective step is current
	s = ctx.steps and ctx.steps[ctx.G.idx]
	if s and s.k == "travel" then
		local j = findAhead(function(t) return not MOVE[t.k] end, 4)
		local t = j and ctx.steps[j]
		if t and t.k == "objective" and t.q and inLog(t.q) then
			local p = progressOf(t.q)
			if progress[t.q] and p > progress[t.q] then setIndex(j) end
			progress[t.q] = p
		end
	end
	advance()
	if ctx.refresh then ctx.refresh() end
end

local function sameName(a, b)
	if not a or not b then return false end
	a, b = a:lower(), b:lower()
	return a == b or a:find(b, 1, true) == 1 or b:find(a, 1, true) == 1
end
-- landed: past the run of flight steps (one flight in game can be several hops in the plan); the hop whose
-- destination matches the one clicked on the flight map ends the run
local function onLanded(_, to)
	-- the next flight with only ways before it
	local j
	for k = ctx.G.idx, math.min(#ctx.steps, ctx.G.idx + 3) do
		if ctx.steps[k].k == "fly" then j = k break end
		if not MOVE[ctx.steps[k].k] then break end
	end
	if not j then return end
	local last = j
	while ctx.steps[last + 1] and ctx.steps[last + 1].k == "fly" do last = last + 1 end
	-- only a run one of whose hops goes where the player landed; a name that matches nothing leaves the guide where it is
	-- (followAhead still moves on when the player is elsewhere)
	local hit
	for k = j, last do
		if sameName(ctx.steps[k].to, to) then hit = k; break end
	end
	if to and not hit then return end
	setIndex((hit or last) + 1)
	advance()
end
local function onHearth()
	completed(findAhead(function(s) return s.k == "hearth" end, 3))
end

-- talking to the NPC of the current "accept" step: a quest he does not offer (level too low, pre-quest
-- missing, already done elsewhere) cannot be accepted - the guide would wait forever. The NPC's list of
-- offered quests (gossip or quest greeting) decides; the run of accept steps at this NPC that are not
-- offered is passed over and recorded ("na" event: the planner learns it), the first offered one stops it.
local function offeredHere(ev)
	local ids, titles = {}, {}
	if ev == "GOSSIP_SHOW" and C_GossipInfo and C_GossipInfo.GetAvailableQuests then
		for _, q in ipairs(C_GossipInfo.GetAvailableQuests() or {}) do
			if q.questID then ids[q.questID] = true end
			if q.title then titles[q.title:lower()] = true end
		end
	elseif ev == "QUEST_GREETING" and GetNumAvailableQuests and GetAvailableTitle then
		for i = 1, GetNumAvailableQuests() do
			local t = GetAvailableTitle(i)
			if t then titles[t:lower()] = true end
		end
	else
		return nil
	end
	return ids, titles
end
-- naHint, naStep: "NPC does not offer ..." for the step naStep (shown in the window, not skipped)
-- The plan names NPCs in English, the game in its own language ("Belgrom Rockmaul" / "Belgrom Felsmaul"): the
-- NPC talked to counts as the step's when the name matches or he stands at the step's place (NPC_YD).
local NPC_YD = 30
local function atStep(t)
	if not (t.m and t.x) then return false end
	local px, py = playerOn(t.m)
	local d = px and vec(t.m, px, py, t.x, t.y)
	return d ~= nil and d < NPC_YD
end
local function samePlace(a, b)
	return a.m and a.m == b.m and a.x and b.x and math.abs(a.x - b.x) < 0.003 and math.abs(a.y - b.y) < 0.003
end
-- the NPC talked to by id (from his GUID); nil where the client hides it
local function talkId()
	local g = UnitGUID("npc")
	if not g or (issecretvalue and issecretvalue(g)) then return nil end
	return tonumber(g:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end
-- is the NPC talked to the step's? By id where the plan has one, else by name or place
local function isStepNpc(s)
	local id, nid = talkId(), tonumber(s.nid)
	if id and nid then return id == nid end
	return sameName(UnitName("npc"), s.npc) or atStep(s)
end
-- Pulled forward: a later accept / turn-in whose NPC stands within PULL_YD is shown as the current step while the
-- player is there - also when the plan has it later. Done by the game's own events; reached in the plan later it is
-- passed over (stateDone). Accepts only from the next PULL_AHEAD steps (the quest log), turn-ins from the whole plan
-- once their objectives are done. a turn-in pulls from as far as a walk counts as arrived (ARRIVE_YD): a finished quest
-- is always handed in once there; an accept only from close by (not every NPC passed)
local PULL_YD, PULL_TURNIN_YD, PULL_AHEAD = 22, ARRIVE_YD, 30
P.noPull = {}   -- (pulled: the step pulled forward, nil when none)
-- An accept is pulled only once its pre-quests are done. The planner puts them on accept steps: pre = every one must be
-- completed, preAny = at least one must be. Steps without them (no pre-quest, older plans) pull as before.
local function preDone(t)
	if type(t.pre) == "table" then
		for _, q in ipairs(t.pre) do
			if not flagged(q) then return false end
		end
	end
	if type(t.preAny) == "table" and #t.preAny > 0 then
		for _, q in ipairs(t.preAny) do
			if flagged(q) then return true end
		end
		return false
	end
	return true
end
-- Without pre / preAny: an accept is not pulled past an accept or turn-in the plan has before it, of another quest not
-- yet turned in, at an NPC within CHAIN_YD of the accept's - that order is most likely the quest chain.
local function chainFree(j, t)
	local CHAIN_YD = 40
	if type(t.pre) == "table" or type(t.preAny) == "table" then return true end
	for u = ctx.G.idx, j - 1 do
		local v = ctx.steps[u]
		if (v.k == "turnin" or v.k == "accept") and v.q and v.q ~= t.q and not flagged(v.q)
			and v.m == t.m and v.x and t.x then
			local d = vec(t.m, v.x, v.y, t.x, t.y)
			if d and d <= CHAIN_YD then return false end
		end
	end
	return true
end
local function findPull()
	-- gone back by hand (< or "Zu diesem Schritt"): that step is shown, nothing pulled over it
	if not (ctx.steps and ctx.G and ctx.steps[ctx.G.idx]) or P.dRun or P.hold then return nil end
	local pos = {}
	local function near(t, r)
		if not (t.m and t.x) then return false end
		local p = pos[t.m]
		if p == nil then
			local px, py = playerOn(t.m)
			p = px and { px, py } or false
			pos[t.m] = p
		end
		if not p then return false end
		local d = vec(t.m, p[1], p[2], t.x, t.y)
		return d ~= nil and d <= (r or PULL_YD)
	end
	-- a later objective whose area the player stands in, while the plan only walks: shown now; kept until the area is left
	-- (QuestArea away)
	local walking = MOVE[ctx.steps[ctx.G.idx].k] and ns.QuestArea
	for j = ctx.G.idx + 1, #ctx.steps do
		local t = ctx.steps[j]
		if walking and j <= ctx.G.idx + PULL_AHEAD and t.k == "objective" and t.q and not P.noPull[j] and inLog(t.q)
			and not objectivesDone(t.q) and not stateDone(t) and ns.QuestArea.Of(t) then
			local QA = ns.QuestArea
			if (j == P.pulled and (QA.Near(t, 40) or QA.MobSeen(t.q) < 20)) or QA.Inside(t) or QA.MobNear(t.q) then return j end
		end
		if t.q and t.npc and not P.noPull[j] and not stateDone(t) then
			if t.k == "accept" and j <= ctx.G.idx + PULL_AHEAD and not t.useItem and not inLog(t.q) and not flagged(t.q)
				and preDone(t) and chainFree(j, t) then
				if near(t) then return j end
			elseif t.k == "turnin" and inLog(t.q) and objectivesDone(t.q) then
				if near(t, PULL_TURNIN_YD) then return j end
			end
		end
	end
	return nil
end
-- Away from the quest area: an objective step whose area the player left by more than AWAY_YD shows the walk there
-- again (the travel step before it: its line, arrow and distance, "Zurück ins Questgebiet") until he is within BACK_YD
-- of it again. The objective stays the current step (its time, the stats); the walk is only shown.
local AWAY_YD, BACK_YD = 250, 120
-- (away: the walk shown again while away from the quest area, nil when not away)
-- the area is every place of the step: its mobs' / objects' spawns (pts) and its farm walk (path) - the walk can
-- lead on into the next zone where pts had no points
local function nearestOf(list, best)
	if not (list and list[1]) then return best, true end
	local pm = list[1]
	local px, py = playerOn(pm)
	if not px then return best, false end
	for i = 2, #list - 1, 2 do
		local d = vec(pm, px, py, list[i], list[i + 1])
		if d and (not best or d < best) then best = d end
	end
	return best, true
end
local function areaDist(t)
	local best, ok1 = nearestOf(t.pts, nil)
	local ok2
	best, ok2 = nearestOf(t.path, best)
	if not best and not (ok1 and ok2) then return nil end
	if not best and t.m and t.x then
		local px, py = playerOn(t.m)
		if not px then return nil end
		best = vec(t.m, px, py, t.x, t.y)
	end
	return best
end
-- "Hier auch": other open quests whose objectives can be done here, one dim line each under the step's objectives, at
-- most ALSO_MAX. From the plan's also = { q,... } on the objective step (the planner knows the areas), else live: an
-- open quest whose objective step in the plan has its spawn points / walk within ALSO_YD of the player. The step stays
-- the same - only said.
local ALSO_YD, ALSO_MAX = 165, 2
local objSteps, objStepsFor   -- q -> the plan's objective steps of quest q (rebuilt with a new plan)
local function alsoLines(s)
	local out = {}
	ns.alsoSteps = nil
	if not (s and ctx.steps and s.k == "objective") or P.dRun then return out end
	if objStepsFor ~= ctx.steps then
		objStepsFor, objSteps = ctx.steps, {}
		for _, t in ipairs(ctx.steps) do
			if t.k == "objective" and t.q then
				objSteps[t.q] = objSteps[t.q] or {}
				table.insert(objSteps[t.q], t)
			end
		end
	end
	local seen = { [s.q or 0] = true }
	local picked = {}
	local function add(q)
		if #out >= ALSO_MAX or seen[q] or not inLog(q) or C_QuestLog.IsComplete(q) then return end
		seen[q] = true
		for _, o in ipairs(ns.Objectives(q) or {}) do
			if not o.finished and o.text then
				out[#out + 1] = ("|cff9a9a9a- %s|r"):format(o.text)
				picked[#picked + 1] = q
				return
			end
		end
	end
	if type(s.also) == "table" then for _, q in ipairs(s.also) do add(q) end end
	if #out < ALSO_MAX then
		for i = 1, C_QuestLog.GetNumQuestLogEntries() do
			local info = ns.QuestInfo(i)
			local q = info and not info.isHeader and info.questID
			if q and not seen[q] and objSteps[q] then
				for _, t in ipairs(objSteps[q]) do
					local d = areaDist(t)
					if d and d <= ALSO_YD then add(q); break end
				end
			end
			if #out >= ALSO_MAX then break end
		end
	end
	if #out > 0 then table.insert(out, 1, L["|cff9a9a9aHere too:|r"]) end
	-- their areas for the maps: per quest its objective step nearest to the player
	local also = {}
	for _, q in ipairs(picked) do
		local best, bd
		for _, t in ipairs(objSteps[q] or {}) do
			local d = areaDist(t)
			if d and (not bd or d < bd) then best, bd = t, d end
		end
		if best then also[#also + 1] = best end
	end
	ns.alsoSteps = #also > 0 and also or nil
	return out
end
local function findAway()
	if not (ctx.steps and ctx.G) or P.dRun then return nil end
	local s, w = ctx.steps[ctx.G.idx], ctx.steps[ctx.G.idx - 1]
	-- a pulled objective (findPull): its area state, never "away" here (leaving it ends the pull)
	local o = P.pulled and ctx.steps[P.pulled]
	if o and o.k == "objective" and ns.QuestArea and ns.QuestArea.Of(o) then
		local st = ns.QuestArea.Update(o)
		-- pulled by its mobs here: no way back to the plan's area
		if st and st.away then st.away, st.target, st.td = false, nil, nil end
		return nil
	end
	-- the area around all spawn points: away while outside it - the step stays shown
	if s and s.k == "objective" and not stateDone(s) and ns.QuestArea and ns.QuestArea.Of(s) then
		local st = ns.QuestArea.Update(s)
		return st and st.away and ctx.G.idx or nil
	end
	if ns.QuestArea then ns.QuestArea.cur = nil end
	if not (s and s.k == "objective" and w and w.k == "travel" and w.path and w.path[1]) or stateDone(s) then return nil end
	local d = areaDist(s)
	if not d then return P.away end
	if P.away then return d > BACK_YD and ctx.G.idx - 1 or nil end
	return d > AWAY_YD and ctx.G.idx - 1 or nil
end
-- The plan's own accept / turn-in comes first: while the current step is an accept or turn-in not done yet it stays
-- shown; a nearby one is only said below it ("Dazu auch:..."). Once the planned one is done the guide moves on and the
-- nearby one is pulled as before.
-- (along: the step said as "Dazu auch" under the current accept / turn-in, nil when none)
local function holdsCurrent()
	local c = ctx.steps and ctx.G and ctx.steps[ctx.G.idx]
	return c ~= nil and (c.k == "accept" or c.k == "turnin") and not stateDone(c)
end
local function alongLine()
	local t = P.along and ctx.steps and ctx.steps[P.along]
	if not t or P.along <= ctx.G.idx or not holdsCurrent() or stateDone(t) then return nil end
	return (L["|cff9a9a9aAlso: %s %s%s|r"]):format(ns.StepText.Quest(t.q, t.n), t.k == "accept" and L["accept"] or L["turn in"],
		t.npc and ("  (" .. t.npc .. ")") or "")
end
local function shownIdx() return P.pulled or P.away or (ctx.G and ctx.G.idx) end
-- for the maps (map/*Route.lua): the objective step whose area the player left (drawn red), nil when not away
ns.GuideAway = function() return P.away and not P.pulled and ctx.G and ctx.G.idx or nil end
local function updatePull()
	if UnitIsDeadOrGhost("player") then return end   -- dead: pulled / away stay as they were
	local j, a_ = findPull(), findAway()
	local al = nil
	if j and holdsCurrent() then j, al = nil, j end
	if al ~= P.along then
		P.along = al
		if ctx.refresh then ctx.refresh() end
	end
	if j ~= P.pulled or a_ ~= P.away then
		P.pulled, P.away = j, a_
		local sh = ctx.steps and ctx.steps[shownIdx()]
		if sh then nearestWaypoint(sh) end
		if ctx.refresh then ctx.refresh() end
		if ns.Fire then ns.Fire("step", ctx.G.idx) end
	end
end

-- Level: the planner puts the quest's minimum level on accept steps (ml, left out at level 1). Below it the NPC does not
-- offer the quest yet - no data error, so neither "does not offer" nor an "na" event (the planner keeps the quest).
local function myLevel()
	local lv = UnitLevel("player")
	if lv == nil or (issecretvalue and issecretvalue(lv)) then return nil end
	return lv
end
local function tooLow(t)
	local lv = t and t.k == "accept" and tonumber(t.ml) and myLevel()
	return lv and lv < tonumber(t.ml) or false
end
P.TooLow = tooLow
-- the window's hint line: the current accept step, or the accept right after a walk, is above the character's level
-- -> "Only from level 32 – 2,100 XP still missing" (more than one level missing: the levels)
function P.LevelHint(idx)
	local steps = ctx.steps
	local s = steps and steps[idx]
	if s and s.k == "travel" then s = steps[idx + 1] end
	if not tooLow(s) then return nil end
	local ml, lv = tonumber(s.ml), myLevel()
	if ml - lv > 1 then return (L["Only from level %d – %d levels still missing"]):format(ml, ml - lv) end
	local cur, max = UnitXP("player"), UnitXPMax("player")
	if cur == nil or max == nil or (issecretvalue and (issecretvalue(cur) or issecretvalue(max))) then
		return (L["Only from level %d"]):format(ml)
	end
	local xp = math.max(0, max - cur)
	return (L["Only from level %d – %s XP still missing"]):format(ml, BreakUpLargeNumbers and BreakUpLargeNumbers(xp) or tostring(xp))
end

local function onNpc(ev)
	-- a pulled accept the NPC does not offer (a pre-quest still open): not pulled again here
	local ps = P.pulled and ctx.steps and ctx.steps[P.pulled]
	if ps and ps.k == "accept" and isStepNpc(ps) then
		local ids, titles = offeredHere(ev)
		if ids and not (ids[ps.q] or (ps.n and titles[ps.n:lower()])) and not tooLow(ps) then
			P.noPull[P.pulled] = true
			P.pulled = nil
			if ctx.refresh then ctx.refresh() end
		end
	end
	local s = ctx.steps and ctx.steps[ctx.G.idx]
	if not (s and s.k == "accept" and isStepNpc(s)) then return end
	local ids, titles = offeredHere(ev)
	if not ids then return end
	local j, passed = ctx.G.idx, {}
	while ctx.steps[j] and ctx.steps[j].k == "accept" and (sameName(ctx.steps[j].npc, s.npc) or samePlace(ctx.steps[j], s)) do
		local t = ctx.steps[j]
		if stateDone(t) or (t.q and ids[t.q]) or (t.n and titles[t.n:lower()]) then break end
		if not tooLow(t) then passed[#passed + 1] = t end   -- (level too low: not offered yet, no data error)
		j = j + 1
	end
	if #passed == 0 then return end
	-- nothing is skipped: the player decides (">"); the guide says what is not offered and records it
	local names = {}
	for _, t in ipairs(passed) do
		ns.Send("na", { q = t.q, npc = s.npc })
		names[#names + 1] = '"' .. ns.StepText.Quest(t.q, t.n) .. '"'
	end
	P.naHint = (L["%s does not offer %s – go on with >"]):format(s.npc, table.concat(names, ", "))
	P.naStep = ctx.G.idx
	if ctx.refresh then ctx.refresh() end
end
-- A quest that is only turned in: the NPC shows "items needed" with the button greyed instead of offering it. Not
-- skipped: the window says so, the planner learns it ("na" event with npc "Abgabe-Quest: <NPC>",
-- madefour_saga_db.turninOnly). A quest giver that is hostile to the character: targeted or under the mouse, the NPC of
-- the next accept / turn-in step is checked; hostile (reaction 1..3) -> the window says so and an "na" event
-- "Feindlich:<npc id>:<name>" goes to the server: the planner leaves that NPC's quests out while the character's
-- reputation (session line r) is below Neutral with the factions they reward.
local HOSTILE_REPORTED = {}
local function onUnitSeen(unit)
	if IsInInstance and IsInInstance() then return end   -- no quest givers there; unit values can be secret
	if not (ctx.steps and ctx.G) then return end
	local ex, pl = UnitExists(unit), UnitIsPlayer(unit)
	if issecretvalue and (issecretvalue(ex) or issecretvalue(pl)) then return end
	if not ex or pl then return end
	local j, s = nil, nil
	for k = ctx.G.idx, math.min(#ctx.steps, ctx.G.idx + 4) do
		local n_ = ctx.steps[k]
		if n_.k == "accept" or n_.k == "turnin" then j, s = k, n_ break end
		if n_.k ~= "travel" and n_.k ~= "fly" and n_.k ~= "hearth" and n_.k ~= "learn" then break end
	end
	if not (s and s.q) then return end
	local guid, name, reaction = UnitGUID(unit), UnitName(unit), UnitReaction(unit, "player")
	if issecretvalue and (issecretvalue(guid) or issecretvalue(name) or issecretvalue(reaction)) then return end
	local id = guid and tonumber(select(6, strsplit("-", guid)))
	if not ((s.nid and id == s.nid) or sameName(name, s.npc)) then return end
	if not reaction or reaction > 3 then return end
	P.naHint = (L["%s is hostile – your reputation with the faction is too low (go on with >)"]):format(name or s.npc or L["The NPC"])
	P.naStep = ctx.G.idx
	if not HOSTILE_REPORTED[s.q] then
		HOSTILE_REPORTED[s.q] = true
		ns.Send("na", { q = s.q, npc = ("Feindlich:%s:%s"):format(tostring(id or 0), name or s.npc or "?") })
	end
	if ctx.refresh then ctx.refresh() end
end

local function onProgress()
	local s = ctx.steps and ctx.steps[ctx.G.idx]
	if not (s and s.k == "accept") then return end
	local want = ns.StepText.Quest(s.q, s.n)
	local title = GetTitleText and GetTitleText()
	if not title or title:lower() ~= want:lower() then return end
	if IsQuestCompletable and IsQuestCompletable() then return end   -- items there: it is turned in right now
	ns.Send("na", { q = s.q, npc = "Abgabe-Quest: " .. (s.npc or "?") })
	madefour_saga_db.turninOnly = madefour_saga_db.turninOnly or {}
	if s.q then madefour_saga_db.turninOnly[s.q] = true end
	P.naHint = (L["“%s” is not taken, only turned in: get the items first, then turn it in at %s – go on with >"])
		:format(want, ns.StepText.Npc(s.nid, s.npc) or L["the NPC"])
	P.naStep = ctx.G.idx
	if ctx.refresh then ctx.refresh() end
end

-- the flight map opened (talking to a flight master learns his point): the learn step there is done - also when
-- it is a few steps ahead with only ways before it (the walk to the master not yet ticked off: the master was
-- reached a bit off the path's end)
local markTaxiDest   -- below: the flight's destination marked on the flight map
local function onTaxiMap()
	if not ctx.steps then return end
	-- every flight point the map shows as reachable is known to the character
	if not ctx.CS then return end
	ctx.G.taxiNames = nil   -- (the old account-wide list)
	ctx.CS.taxiNames = ctx.CS.taxiNames or {}
	local n, here = 0, nil
	-- (no flight map open - a flight point learned by talking to its master: no map id, nothing to read)
	local taxiMap = GetTaxiMapID and GetTaxiMapID()
	if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and taxiMap then
		local FS = Enum and Enum.FlightPathState
		for _, node in ipairs(C_TaxiMap.GetAllTaxiNodes(taxiMap) or {}) do
			local unreachable = FS and node.state == FS.Unreachable
			if node.name and not unreachable then ctx.CS.taxiNames[node.name:lower()] = true; n = n + 1 end
			-- the node the map was opened at (the player stands at its flight master)
			if FS and FS.Current ~= nil and node.state == FS.Current then here = node.nodeID
			elseif not here and TaxiNodeGetType and node.slotIndex and TaxiNodeGetType(node.slotIndex) == "CURRENT" then here = node.nodeID end
		end
	end
	-- the walk to this flight master is done, whatever the coordinates say: the current step or one of the next ways
	-- names this node as its flight point (fp)
	if here then
		completed(findAhead(function(s) return s.k == "travel" and s.fp ~= nil and tonumber(s.fp) == here end, 6))
	end
	local j = findAhead(function(s)
		if s.k ~= "learn" then return false end
		if knowsTaxi(s) then return true end
		local px, py
		if s.m then px, py = playerOn(s.m) end   -- (not "s.m and playerOn()": that keeps only px)
		local d = px and vec(s.m, px, py, s.x, s.y)
		return not d or d < LEARN_YD
	end, 6)
	-- for reading from the SavedVariables when it does not work: what the flight map showed and what matched
	local cur = ctx.steps[ctx.G.idx]
	ctx.G.lastTaxiMap = { at = date("%H:%M:%S"), nodes = n, here = here, step = ctx.G.idx, kind = cur and cur.k, name = cur and cur.n, matched = j }
	if j then completed(j) end
	advance()
	C_Timer.After(0.2, function() pcall(markTaxiDest) end)
end

-- the flight's destination on the flight map: the plan's fly step (the current one or the next fly step after only
-- walking) names it ("Valormok, Azshara"); its node gets a pulsing gold frame - on the new flight map (FlightMapFrame
-- pins) or the old taxi window (TaxiButton<slot>). What matched: G.lastTaxiMap.dest /.ui.
local taxiMark
markTaxiDest = function()
	if taxiMark then taxiMark:Hide() end
	local taxiMap = GetTaxiMapID and GetTaxiMapID()
	if not (ctx.steps and ctx.G and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and taxiMap) then return end
	local fly
	for j = ctx.G.idx, math.min(#ctx.steps, ctx.G.idx + 3) do
		local s = ctx.steps[j]
		if s.k == "fly" then fly = s break end
		if s.k ~= "travel" and s.k ~= "learn" then break end
	end
	if not (fly and fly.to) then return end
	local want = fly.to:lower()
	local short = want:match("^([^,]+)") or want
	local node
	for _, n in ipairs(C_TaxiMap.GetAllTaxiNodes(taxiMap) or {}) do
		local nm = (n.name or ""):lower()
		if fly.to_fp and n.nodeID == fly.to_fp then node = n break end
		if nm == want then node = n break end
		if not node and (nm:match("^([^,]+)") or nm) == short then node = n end
	end
	if ctx.G.lastTaxiMap then ctx.G.lastTaxiMap.dest = fly.to; ctx.G.lastTaxiMap.destFound = node and node.name or false end
	if not node then return end
	local host
	local fm = rawget(_G, "FlightMapFrame")
	if fm and fm:IsShown() and fm.EnumerateAllPins then
		for pin in fm:EnumerateAllPins() do
			local d = pin.taxiNodeData
			if d and (d.nodeID == node.nodeID or d.slotIndex == node.slotIndex) then host = pin break end
		end
		if ctx.G.lastTaxiMap then ctx.G.lastTaxiMap.ui = "FlightMapFrame" end
	end
	if not host and node.slotIndex then
		host = rawget(_G, "TaxiButton" .. node.slotIndex)
		if ctx.G.lastTaxiMap then ctx.G.lastTaxiMap.ui = host and "TaxiFrame" or "none" end
	end
	if not host then return end
	if not taxiMark then
		taxiMark = CreateFrame("Frame", nil, UIParent)
		taxiMark:SetFrameStrata("DIALOG")
		local t = taxiMark:CreateTexture(nil, "OVERLAY")
		t:SetAllPoints()
		t:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		t:SetBlendMode("ADD")
		t:SetVertexColor(1, 0.82, 0.1)
		local ag = taxiMark:CreateAnimationGroup()
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(1); a:SetToAlpha(0.3); a:SetDuration(0.6); a:SetSmoothing("IN_OUT")
		ag:SetLooping("BOUNCE")
		taxiMark.anim = ag
		local closer = CreateFrame("Frame")
		closer:RegisterEvent("TAXIMAP_CLOSED")
		closer:SetScript("OnEvent", function() taxiMark:Hide(); taxiMark.anim:Stop() end)
	end
	local size = math.max(host:GetWidth() or 16, 16) * 2.6
	taxiMark:SetParent(host)
	taxiMark:SetFrameStrata("DIALOG")
	taxiMark:ClearAllPoints()
	taxiMark:SetPoint("CENTER", host, "CENTER", 0, 0)
	taxiMark:SetSize(size, size)
	taxiMark:Show(); taxiMark.anim:Play()
end

-- does the plan still fit? level 2+ off the plan's level here, or far away from the step
local function plannedLevel(i)
	for j = math.min(i, #ctx.steps), 1, -1 do if ctx.steps[j].lvl then return ctx.steps[j].lvl end end
	for j = i, #ctx.steps do if ctx.steps[j].lvl then return ctx.steps[j].lvl end end
end
-- yards to the step's own place: px, py are on map m (the path's); the place is on s.m, which can be another map (a
-- city's walk on the city map, its place on the zone around it) - then the player's position on s.m
local function placeDist(s, m, px, py)
	if not s.x then return nil end
	if s.m and s.m ~= m then px, py = playerOn(s.m); m = s.m end
	return px and vec(m, px, py, s.x, s.y)
end
-- is the player at / on the way of step i (nil: the step has no place)
local function nearStep(i, far)   -- (far: yards that count as near, default FAR_YD)
	local s = ctx.steps[i]
	local m = s and ((s.path and s.path[1]) or s.m)
	if not m then return nil end
	local px, py = playerOn(m)
	if not px then return false end   -- another continent
	local best = placeDist(s, m, px, py) or math.huge
	for k = 1, pathLen(s) do
		local x, y = pathPoint(s, k)
		local d = vec(m, px, py, x, y)
		if d and d < best then best = d end
	end
	return best < (far or FAR_YD)
end

-- the player is already further on the route: a later travel step (within the next few travel / fly steps) is where
-- they are.a plan made from the last upload began at Brackenwall with the flight to Orgrimmar, the player stood on the
-- Undercity zeppelin (step 3) and saw. Steps are not skipped by themselves: the window says how many > to press. far:
-- the nearness to use (a flight / hearth not taken: much closer, see followAhead)
local function aheadAt(far)
	for j = ctx.G.idx + 1, math.min(#ctx.steps, ctx.G.idx + 6) do
		local k = ctx.steps[j].k
		if k ~= "travel" and k ~= "fly" and k ~= "hearth" then
			if nearStep(j, far) then return j end
			return nil
		end
		if k == "travel" and nearStep(j, far) then return j end
	end
end

-- adaptive: on a way step (travel / fly / hearth) that the player has left behind - not near its way, or a flight /
-- hearth not taken while they moved on - the guide follows to the later step they are at (checked every 2 s and on
-- each zone change; never after a step back by hand, never on a taxi)
local function followAhead()
	-- dead / a ghost: the graveyard is no progress
	if P.hold or UnitOnTaxi("player") or UnitIsDeadOrGhost("player") then return end
	local s = ctx.steps[ctx.G.idx]
	if not (s and (s.k == "travel" or s.k == "fly" or s.k == "hearth")) then return end
	if s.k == "travel" and nearStep(ctx.G.idx) ~= false then return end
	-- a flight / hearth: only when the player really stands on the later way
	local j = aheadAt(s.k ~= "travel" and 150 or nil)
	if j then setIndex(j, "ahead"); advance() end
end

local function fits()
	-- the place only: the level is no reason any more - levelHint says it calmly
	local s = ctx.steps[ctx.G.idx]
	if not s then return true end
	if UnitOnTaxi("player") or s.k == "fly" or s.k == "hearth" then return true end
	local m = (s.path and s.path[1]) or s.m
	if not m then return true end
	local px, py = playerOn(m)
	if not px then return false end   -- another continent
	local best = placeDist(s, m, px, py) or math.huge
	for i = 1, pathLen(s) do
		local x, y = pathPoint(s, i)
		local d = vec(m, px, py, x, y)
		if d and d < best then best = d end
	end
	return best < FAR_YD
end


P.logStep = logStep
P.closeStep = closeStep
P.isAFK = isAFK
P.stepSound = stepSound
P.setIndex = setIndex
P.advance = advance
P.completed = completed
P.findAhead = findAhead
P.onAccepted = onAccepted
P.onTurnedIn = onTurnedIn
P.progressOf = progressOf
P.watchDropped = watchDropped
P.onLog = onLog
P.sameName = sameName
P.onLanded = onLanded
P.onHearth = onHearth
P.offeredHere = offeredHere
P.atStep = atStep
P.samePlace = samePlace
P.talkId = talkId
P.isStepNpc = isStepNpc
P.preDone = preDone
P.chainFree = chainFree
P.findPull = findPull
P.nearestOf = nearestOf
P.areaDist = areaDist
P.alsoLines = alsoLines
P.findAway = findAway
P.holdsCurrent = holdsCurrent
P.alongLine = alongLine
P.shownIdx = shownIdx
P.updatePull = updatePull
P.onNpc = onNpc
P.onUnitSeen = onUnitSeen
P.onProgress = onProgress
P.onTaxiMap = onTaxiMap
P.plannedLevel = plannedLevel
P.nearStep = nearStep
P.aheadAt = aheadAt
P.followAhead = followAhead
P.fits = fits
