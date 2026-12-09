-- sense/QuestClock.lua: how long a quest has been worked on - online seconds while it is in the log and not done (not
-- away), from accept to objectives done. Per character in madefour_saga_db.questTimes[char][quest] = { a = accepted
-- (server time), c = done, on = seconds, con = seconds at "done", gone = abandoned }. For the step window's plan-vs-
-- real line and for "held" (a quest the character had).
local _, ns = ...

local TICK = 5

local function times()
	madefour_saga_db.questTimes = madefour_saga_db.questTimes or {}
	local key = ns.CharKey()
	local t = madefour_saga_db.questTimes[key]
	if not t then t = {}; madefour_saga_db.questTimes[key] = t end
	return t
end
local function entry(q, create)
	local t = times()
	local e = t[q]
	if not e and create then e = { on = 0 }; t[q] = e end
	return e
end
local function away()
	local v = UnitIsAFK("player")
	if issecretvalue and issecretvalue(v) then return false end
	return v and true or false
end

local function tick()
	if away() then return end
	for q, e in pairs(times()) do
		if not e.c and not e.t then
			if C_QuestLog.GetLogIndexForQuestID(q) then
				e.on = (e.on or 0) + TICK
				if C_QuestLog.IsComplete and C_QuestLog.IsComplete(q) then e.c, e.con = GetServerTime(), e.on end
			elseif not e.gone then e.gone = GetServerTime() end
		end
	end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("QUEST_ACCEPTED")
f:RegisterEvent("QUEST_TURNED_IN")
f:SetScript("OnEvent", function(_, event, a, b)
	if event == "PLAYER_LOGIN" then
		C_Timer.NewTicker(TICK, function() pcall(tick) end)
	elseif event == "QUEST_ACCEPTED" then
		local q = (b and b > 0) and b or a
		if q and q > 0 then
			local e = entry(q, true)
			e.a, e.on, e.c, e.con, e.t, e.gone = GetServerTime(), 0, nil, nil, nil, nil
		end
	elseif event == "QUEST_TURNED_IN" and a then
		local e = entry(a, true)
		if not e.c then e.c, e.con = GetServerTime(), e.on end
		e.t = GetServerTime()
	end
end)

-- seconds online so far (or until done), done?, accept time known?
function ns.QuestTime(q)
	local e = q and entry(q)
	if not e then return end
	return e.c and e.con or e.on, e.c ~= nil, e.a ~= nil
end
