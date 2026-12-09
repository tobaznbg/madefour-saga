-- logic/StepText.lua: the words of a plan step, built here from its ids and codes in the
-- player's language - quest titles, flight points and zones as the game client names them. The planner's text (n,
-- npc, to) is only the fallback while the client does not know a name yet.
--   ns.StepText.Name(s)  the step's main line (quest, place, flight)      ns.StepText.Head(s)  what to do ("Turn in")
--   ns.StepText.Line(s)  "Head: Name" for lists                           ns.StepText.Quest / Npc / Fp / Area / Dungeon
local _, ns = ...
local L = ns.L

local T = {}
ns.StepText = T

local KIND = { grind = L["Kill mobs"], accept = L["Accept"], objective = L["Do the objectives"], turnin = L["Turn in"],
	travel = L["Walk"], fly = L["Fly"], hearth = L["Hearthstone"], learn = L["Learn flight point"],
	abandon = L["Abandon quest"], run = L["Run the dungeon"], bind = L["Bind hearthstone"] }
local VEHICLE = { flight = L["Fly"], zeppelin = L["Zeppelin"], boat = L["Boat"], airship = L["Airship"] }
local WALK = {
	accept = L["|TInterface\\GossipFrame\\AvailableQuestIcon:13:13:0:-1|t Walk to accept"],
	turnin = L["|TInterface\\GossipFrame\\ActiveQuestIcon:13:13:0:-1|t Walk to turn in"],
	objective = L["Walk to the quest area"], fm = L["Walk to the flight master"], zep = L["Walk to the zeppelin"],
	inn = L["Walk to the innkeeper"],
}
local PLACE = { grind = L["Walk to the grind spot"], dungeon = L["Walk to the dungeon"], ["end"] = L["Walk to the plan's end"] }
T.KIND = KIND

local function duration(sec)
	sec = tonumber(sec)
	if not sec then return nil end
	local h, m = math.floor(sec / 3600), math.floor(sec % 3600 / 60 + 0.5)
	if h > 0 then return ("%d h %02d min"):format(h, m) end
	return ("%d min"):format(math.max(1, m))
end

-- a quest's title as the client knows it (in its language), else the plan's
function T.Quest(q, fallback)
	local t = q and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q)
	if type(t) == "string" and t ~= "" then return t end
	if fallback and fallback ~= "" then return fallback end
	return q and (L["Quest %d"]):format(q) or "?"
end

function T.Npc(id, fallback)
	return (id and ns.NpcName and ns.NpcName(id)) or fallback
end

-- a flight point by its TaxiNodes id: the name the client showed on a flight map (logic/Session.lua keeps them per
-- language), else the plan's, else the built-in list's (German)
function T.Fp(id, fallback)
	id = tonumber(id)
	local seen = id and madefour_saga_db and madefour_saga_db.taxiNames and madefour_saga_db.taxiNames[ns.LOCALE]
	if seen and seen[id] then return seen[id] end
	if fallback and fallback ~= "" then return fallback end
	local node = id and ns.TaxiNodes and ns.TaxiNodes[id]
	return node and node[4] or nil
end

function T.Area(id, fallback)
	local info = tonumber(id) and C_Map.GetMapInfo and C_Map.GetMapInfo(tonumber(id))
	if info and info.name and info.name ~= "" then return info.name end
	return fallback
end

-- a dungeon by its journal key: the name Data brought along (the plan's dungeons), else the key
function T.Dungeon(key, fallback)
	if ns.Dungeons and ns.Dungeons.List then
		for _, d in ipairs(ns.Dungeons.List() or {}) do
			if d.key == key and d.name then return d.name end
		end
	end
	return fallback or key
end

-- what to do
function T.Head(s)
	if s.k == "travel" then
		if s.purpose == "place" then return PLACE[s.place] or KIND.travel end
		return WALK[s.purpose] or KIND.travel
	end
	if s.k == "fly" then return VEHICLE[s.vehicle] or KIND.fly end
	return KIND[s.k] or s.k or "?"
end

-- where / which quest
function T.Name(s)
	local k = s.k
	if k == "accept" or k == "turnin" or k == "objective" or k == "abandon" then return T.Quest(s.q, s.n) end
	if k == "travel" then
		local p = s.purpose
		if p == "accept" or p == "turnin" or p == "objective" then return T.Quest(s.q, s.n) end
		if p == "fm" then return T.Fp(s.fp, s.n) or "?" end
		if p == "inn" then return T.Npc(s.nid, s.n) or "?" end
		if p == "place" and s.place == "dungeon" then return T.Dungeon(s.dungeon, s.n) end
		return s.n or "?"
	end
	if k == "fly" then
		local from = s.from_fp and T.Fp(s.from_fp) or s.from
		local to = s.to_fp and T.Fp(s.to_fp, s.to) or s.to or s.n
		if from then return from .. " > " .. (to or "?") end
		return L["to "] .. (to or "?")
	end
	if k == "learn" then return T.Fp(s.fp, s.n) or "?" end
	if k == "hearth" then return T.Area(s.area, s.n) or "?" end
	if k == "bind" then
		local inn, area = T.Npc(s.nid), T.Area(s.area)
		if inn and area then return inn .. " (" .. area .. ")" end
		return inn or area or s.n or "?"
	end
	if k == "grind" and s.to_lvl then
		local d = duration(s.sec)
		return d and (L["up to level %d (about %s)"]):format(s.to_lvl, d) or (L["up to level %d"]):format(s.to_lvl)
	end
	if k == "run" then return T.Dungeon(s.dungeon, s.n) end
	return s.n or "?"
end

-- a flight for the step window, on two lines: an arrow and where to, then where from (grey); the zone after a
-- flight point's comma in grey. nil without a start (then Name's "to X").
local FLY_ARROW = "|TInterface\\ChatFrame\\ChatFrameExpandArrow:14:14:0:0|t "
local function place(name)
	local spot, zone = name:match("^([^,]+),%s*(.+)$")
	if not spot then return name end
	return spot .. " |cff8e8e93· " .. zone .. "|r"
end
function T.FlyName(s)
	if s.k ~= "fly" then return nil end
	local from = s.from_fp and T.Fp(s.from_fp) or s.from
	local to = s.to_fp and T.Fp(s.to_fp, s.to) or s.to or s.n
	if not (from and to) then return nil end
	-- (the destination first: with a long start it must not be the line that gets cut; the start without its zone)
	return FLY_ARROW .. place(to) .. "\n|cff8e8e93" .. (L["from %s"]):format((from:match("^([^,]+)") or from)) .. "|r"
end

function T.Line(s)
	return T.Head(s) .. ": " .. T.Name(s)
end

-- a hint of the plan (hints = { { code = ... }, ... }) for a line under the step; nil when there is none to show
function T.Hint(s)
	for _, h in ipairs(type(s.hints) == "table" and s.hints or {}) do
		if h.code == "rareSkip" then return L["A rare mob drops the start item: not there and no wish to wait – skip it."] end
		if h.code == "dungeonKeep" then return (L["Keep it in the log for %s."]):format(T.Dungeon(h.dungeon, h.dungeon) or "?") end
		if h.code == "dungeonAbandon" then return (L["%s was not run: abandon the quest."]):format(T.Dungeon(h.dungeon, h.dungeon) or "?") end
	end
end
