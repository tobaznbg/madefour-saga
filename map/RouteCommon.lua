-- map/RouteCommon.lua: what the world map route (map/WorldRoute.lua) and the minimap route (map/MiniRoute.lua) share -
-- the colours of the step kinds, the soft line textures, how far the player is along the shown way (prog), walking
-- NPCs (PATROL), which objective loops are worth drawing, the step symbols.
local _, ns = ...
local L = ns.L

local R = {}
ns.Route = R

-- how far the player is along the shown way: the index into the way's path of the point the player last came near; it
-- only moves forward. Minimap and world map draw the way from the player to that point on.
local prog = { path = nil, j = 2, draw = 2 }
-- the straight line from the player to the way is no way, only a hint: drawn blue
local AIR = { 0.35, 0.75, 1 }
local AIR_THIN = 0.35   -- its width against the way's (much thinner)   -- draw: where the drawn way starts (j, or the nearest point when far)
local PROG_NEAR, PROG_AHEAD = 35, 80   -- yards to a path point that count as there; path points looked at ahead
local COLOR = {
	-- objectives white like the later walks
	travel = { 1, 0.78, 0.2 }, objective = { 0.86, 0.88, 0.94 },
	accept = { 1, 0.85, 0 }, turnin = { 0.25, 1, 0.4 }, learn = { 1, 1, 1 }, hearth = { 1, 1, 1 },
}
-- the walks of later steps: silver, the current one gold
local LATER_WAY = { 0.86, 0.88, 0.94 }
-- the quest area the player left (StepWindow.lua: "Zurück ins Questgebiet") is drawn red instead of blue
local AWAY_COLOR = { 1, 0.25, 0.2 }
-- the areas of the "Hier auch" quests (StepWindow.lua ns.alsoSteps): light orange
local ALSO_COLOR = { 1, 0.66, 0.35 }
local function stepColor(s, i)
	if ns.GuideAway and i and ns.GuideAway() == i then return AWAY_COLOR end
	return COLOR[s.k]
end
local UL, LL = UPPER_LEFT_VERTEX or 1, LOWER_LEFT_VERTEX or 2
-- soft lines: white across the line with soft edges, and a wide faint glow under it (media/*.tga, white with alpha
-- across the line)
local SOFT, GLOW = "Interface/AddOns/madefour-saga/media/line_soft", "Interface/AddOns/madefour-saga/media/line_glow"
local UR, LR = UPPER_RIGHT_VERTEX or 3, LOWER_RIGHT_VERTEX or 4

-- walking NPCs: the way of the current step's NPC (or of the one the current walk leads to) is drawn dashed pink on the
-- world map and the minimap, and the navi / minimap destination is its nearest point to the player (the foot of the
-- perpendicular on the nearest segment). The NPC's own position is not readable for an addon (no positions of non-group
-- units), so in sight he only gets a line in the step window. Without patrol nothing changes.
local PATROL = { color = { 1, 0.45, 0.85 } }
function PATROL.has(s)
	return s and (s.k == "accept" or s.k == "turnin") and type(s.patrol) == "table" and type(s.patrol[1]) == "table"
		and #s.patrol[1] >= 5 or false
end
-- the step whose NPC walks: this one, or the one the current walk leads straight to
function PATROL.step(s, nxt)
	if PATROL.has(s) then return s end
	if s and s.k == "travel" and PATROL.has(nxt) then return nxt end
end
function ns.PatrolLine(s, nxt)
	local p = PATROL.step(s, nxt)
	if not p then return end
	local who = p.npc or L["The NPC"]
	if p.nid and ns.FindNpcUnit and ns.FindNpcUnit(p.nid) then return "|cff34c759" .. who .. L[" is in sight|r"] end
	return "|cffff73d9" .. who .. L[" walks around – path on the map|r"]
end


-- places: the game's own symbols (yellow ! accept, yellow ? turn in, flight master, hearthstone), objectives a
-- blue dot. The mouse shows what happens there (step, quest, NPC); clicks go through to the map.
-- An objective step's planned loop is worth drawing for collecting (items, objects to use): the loop leads past
-- the places. For pure kill quests the game's own quest areas show it better. The plan does not say which kind it
-- is, so the quest log decides: a loop is drawn when the quest is in the log and one of its open objectives is
-- not "kill a monster". Not in the log yet: no loop.
local function showLoop(s)
	if s.k ~= "objective" then return true end
	-- the plan says what kind of work it is (t: kill / gather / mixed); the quest log only as a fallback
	if s.t then return s.t ~= "kill" end
	if not (s.q and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(s.q)) then return false end
	for _, o in ipairs(ns.Objectives(s.q) or {}) do
		if not o.finished and o.type and o.type ~= "monster" then return true end
	end
	return false
end

local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local ICON = {
	accept = "Interface\\GossipFrame\\AvailableQuestIcon", turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
	learn = "Interface\\GossipFrame\\TaxiGossipIcon", hearth = "Interface\\Icons\\INV_Misc_Rune_01",
}

R.prog = prog
R.AIR = AIR
R.AIR_THIN = AIR_THIN
R.PROG_NEAR = PROG_NEAR
R.PROG_AHEAD = PROG_AHEAD
R.COLOR = COLOR
R.LATER_WAY = LATER_WAY
R.AWAY_COLOR = AWAY_COLOR
R.ALSO_COLOR = ALSO_COLOR
R.stepColor = stepColor
R.UL = UL
R.LL = LL
R.SOFT = SOFT
R.GLOW = GLOW
R.UR = UR
R.LR = LR
R.PATROL = PATROL
R.showLoop = showLoop
R.CIRCLE = CIRCLE
R.ICON = ICON
