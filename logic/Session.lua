-- /m4-saga session: the character's state as one text string for the planner (made four Data hands it over; the
-- text can also be copied with Ctrl+C). Read-only, no game actions. The plan comes back through made four Data.

local _, ns = ...
local L = ns.L
--
-- Format "SAGA1:" .. base64(lines), every line "key=value":
--   v  format version (1)
--   c  name|realm|race|class|faction|level|xp|xpMax
--   p  uiMapID|x|y            the player's map position (0..1 on that map)
--   h  hearthstone bind       GetBindLocation() (the inn's area name)
--   hc hearthstone ready at   (0.34.0) server time (GetServerTime(), s) from which the hearthstone (item 6948) is
--                             ready again, 0 = ready now. From the item cooldown (start + duration - GetTime(),
--                             moved onto the server clock): absolute, because the string is read later.
--                             The global cooldown alone counts as ready. Missing: no hearthstone in the bags, or the
--                             client gave no readable value (secret / no API) - never guessed
--   rc Astral Recall ready at (0.34.0) the same for the shaman's Astral Recall (spell 556, own cooldown), only when
--                             the spell is known
--                             (strings from before 0.34.0 have neither line: the planner treats them as unknown)
--   d  completed quests       ascending ids as differences, base 36, comma separated
--   l  quest log              id:complete(0/1):have/need,have/need..;id:...
--   t  known flight points    TaxiNodes ids, base 36 (empty: never seen a flight master since this version)
--   tc continents whose flight map was seen   uiMap ids 1414 / 1415, comma separated (0.9.2+)
--   r  reputation             factionID:value,...  (value = the reputation number, e.g. -3500 Unfriendly,
--                             0 Neutral; every faction the client knows - the planner leaves out quests whose
--                             giver is hostile at the character's standing)
--   m  money (copper), s  date

-- every faction the client knows: id:reputation value (the bar value, -42000..42999), ascending ids
local function reputations()
	local out = {}
	for id = 1, 2600 do
		local name, value
		if C_Reputation and C_Reputation.GetFactionDataByID then
			local d = C_Reputation.GetFactionDataByID(id)
			if d and d.name and d.currentStanding then name, value = d.name, d.currentStanding end
		end
		if not name and GetFactionInfoByID then
			local n, _, _, _, _, barValue = GetFactionInfoByID(id)
			if n and barValue then name, value = n, barValue end
		end
		if name and value then out[#out + 1] = id .. ":" .. math.floor(value) end
	end
	return table.concat(out, ",")
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
-- no table and no substrings per 3 bytes (the game state is tens of KB): the output bytes go into one reused buffer,
-- turned into a string every 1024 characters
local B64S = { buf = {} }
for i = 1, 64 do B64S[i - 1] = B64:byte(i) end
local function base64(s)
	local out, buf, n, k = {}, B64S.buf, #s, 0
	for i = 1, n, 3 do
		local a, b, c = s:byte(i, i + 2)
		local v = a * 65536 + (b or 0) * 256 + (c or 0)
		buf[k + 1] = B64S[math.floor(v / 262144) % 64]
		buf[k + 2] = B64S[math.floor(v / 4096) % 64]
		buf[k + 3] = b and B64S[math.floor(v / 64) % 64] or 61   -- "="
		buf[k + 4] = c and B64S[v % 64] or 61
		k = k + 4
		if k >= 1024 then out[#out + 1] = string.char(unpack(buf, 1, k)); k = 0 end
	end
	if k > 0 then out[#out + 1] = string.char(unpack(buf, 1, k)) end
	return table.concat(out)
end

local function b36(n)
	local d, s = "0123456789abcdefghijklmnopqrstuvwxyz", ""
	if n == 0 then return "0" end
	while n > 0 do local r = n % 36; s = d:sub(r + 1, r + 1) .. s; n = math.floor(n / 36) end
	return s
end

-- the completed quests (thousands of ids): built again only after a turn-in or a login (dirty), else at most every
-- 10 minutes (quests flagged done without a turn-in); an empty list (not loaded yet) is never kept
local doneCache = { d = nil, n = 0, at = 0, dirty = true }
local function completed()
	local c = doneCache
	if c.d and not c.dirty and GetTime() - c.at < 600 then return c.d, c.n end
	local ids = {}
	if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
		for _, id in ipairs(C_QuestLog.GetAllCompletedQuestIDs() or {}) do ids[#ids + 1] = id end
	end
	table.sort(ids)
	local out, prev = {}, 0
	for _, id in ipairs(ids) do out[#out + 1] = b36(id - prev); prev = id end
	local d = table.concat(out, ",")
	if #ids > 0 then c.d, c.n, c.at, c.dirty = d, #ids, GetTime(), false end
	return d, #ids
end

local function questLog()
	local out = {}
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = ns.QuestInfo(i)
		if info and not info.isHeader and info.questID and info.questID > 0 then
			local objs = {}
			for _, o in ipairs(ns.Objectives(info.questID) or {}) do
				objs[#objs + 1] = (o.numFulfilled or (o.finished and 1 or 0)) .. "/" .. (o.numRequired or 1)
			end
			out[#out + 1] = info.questID .. ":" .. ((C_QuestLog.IsComplete(info.questID) and 1) or 0) .. ":" .. table.concat(objs, ",")
		end
	end
	return table.concat(out, ";"), #out
end

-- flight points, kept per character in madefour_saga_db.taxi[charKey] = { [nodeID] = true }:
--   * every flight map that opens: all known nodes of it (the game shows only the continent the player is on)
--   * every "new flight path discovered" message (UI_INFO_MESSAGE / CHAT_MSG_SYSTEM with ERR_NEWTAXIPATH): the flight
--     point nearest to the player (TaxiNodes.lua: generated table node -> continent map x / y), at once - before
--     0.9.2 a point learned without opening the map afterwards (Everlook, Hyjal, the Eastern Kingdoms) was missing
-- madefour_saga_db.taxiMaps[charKey] = { [1414] = true, [1415] = true }: continents whose flight map was seen (a
-- reminder at login for the others; the session line tc)
local function charKey()
	local name, realm = UnitFullName("player")
	return ((realm and realm ~= "") and realm or (GetRealmName() or "?")) .. "-" .. (name or "?")
end
local CONTINENTS = { 1414, 1415 }
local CONT_NAME = { [1414] = "Kalimdor", [1415] = L["the Eastern Kingdoms"] }
local function taxiDB(field)
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db[field] = madefour_saga_db[field] or {}
	local k = charKey()
	madefour_saga_db[field][k] = madefour_saga_db[field][k] or {}
	return madefour_saga_db[field][k]
end
-- whether this character knows a flight point (TaxiNodes id), as its flight maps showed
function ns.KnowsTaxiNode(id)
	id = tonumber(id)
	return id ~= nil and taxiDB("taxi")[id] == true
end
-- the continent the player is on and the position on its map (nil off both: instance, unknown map)
local function continentPos()
	if not (C_Map and C_Map.GetPlayerMapPosition) then return nil end
	for _, c in ipairs(CONTINENTS) do
		local ok, p = pcall(C_Map.GetPlayerMapPosition, c, "player")
		if ok and p then
			local x, y = p:GetXY()
			if x and y and (x > 0 or y > 0) then return c, x, y end
		end
	end
	return nil
end
local NEAR_UNITS = 6.0 -- world map units (~270 yd): a flight master stands at its node
local function nearestNode(c, x, y)
	local nodes, size = ns.TaxiNodes, ns.TaxiContinentSize and ns.TaxiContinentSize[c]
	if not (nodes and size) then return nil end
	local best, bd
	for id, n in pairs(nodes) do
		if n[1] == c then
			local du, dv = (n[2] - x) * size[1], (n[3] - y) * size[2]
			local d = math.sqrt(du * du + dv * dv)
			if not bd or d < bd then best, bd = id, d end
		end
	end
	if best and bd <= NEAR_UNITS then return best, nodes[best][4] end
	return nil
end
local lastLearn = 0
local function learnHere()
	if GetTime() - lastLearn < 2 then return end -- the message comes on two channels
	lastLearn = GetTime()
	local c, x, y = continentPos()
	if not c then return end
	local id, name = nearestNode(c, x, y)
	if not id then
		print(L["|cffff9f0amade four Saga|r: New flight point found but not matched – please open the flight map once."])
		return
	end
	local t = taxiDB("taxi")
	if not t[id] then
		t[id] = true
		print((L["|cff34c759made four Saga|r: New flight point noted: %s."]):format(name or tostring(id)))
		-- the guide passes its learn step now, not only at the next flight map
		ns.Fire("taximap")
	end
end
ns.TaxiLearnHere, ns.TaxiNearest = learnHere, nearestNode -- (tests)

local tf = CreateFrame("Frame")
tf:RegisterEvent("TAXIMAP_OPENED")
tf:RegisterEvent("UI_INFO_MESSAGE")
tf:RegisterEvent("CHAT_MSG_SYSTEM")
tf:SetScript("OnEvent", function(_, event, a1, a2)
	if event == "UI_INFO_MESSAGE" or event == "CHAT_MSG_SYSTEM" then
		local msg = (event == "UI_INFO_MESSAGE") and (type(a2) == "string" and a2 or a1) or a1
		if issecretvalue and msg ~= nil and issecretvalue(msg) then return end
		if type(msg) == "string" and ERR_NEWTAXIPATH and msg == ERR_NEWTAXIPATH then pcall(learnHere) end
		return
	end
	local taxiMap = GetTaxiMapID and GetTaxiMapID()
	if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and taxiMap) then return end
	local t = taxiDB("taxi")
	local n = 0
	for _, node in ipairs(C_TaxiMap.GetAllTaxiNodes(taxiMap) or {}) do
		local unreachable = Enum and Enum.FlightPathState and node.state == Enum.FlightPathState.Unreachable
		if node.nodeID and not unreachable then t[node.nodeID] = true; n = n + 1 end
		-- the client's name of every node it shows, per language (logic/StepText.lua: the plan sends only ids)
		if node.nodeID and node.name then
			madefour_saga_db.taxiNames = madefour_saga_db.taxiNames or {}
			local names = madefour_saga_db.taxiNames[ns.LOCALE] or {}
			madefour_saga_db.taxiNames[ns.LOCALE] = names
			names[node.nodeID] = node.name
		end
	end
	local c = continentPos()
	if c then taxiDB("taxiMaps")[c] = true end
	print((L["|cff34c759made four Saga|r: %d known flight points noted%s."]):format(n, c and (" (" .. (c == 1414 and "Kalimdor" or L["Eastern Kingdoms"]) .. ")") or ""))
	-- the guide's learn and fly steps (logic/Progress.lua onTaxiMap), after the known nodes are stored
	ns.Fire("taximap")
end)

-- reminders at login: no flight points known at all (the planner then assumes all of them, which is wrong), or a
-- continent whose flight map the addon has never seen (new points there are only known from the discovery message)
local function knownTaxiCount()
	local n = 0
	for _ in pairs((madefour_saga_db and madefour_saga_db.taxi and madefour_saga_db.taxi[charKey()]) or {}) do n = n + 1 end
	return n
end
local function mapsSeen()
	madefour_saga_db = madefour_saga_db or {}
	local first = not (madefour_saga_db.taxiMaps and madefour_saga_db.taxiMaps[charKey()])
	local seen = taxiDB("taxiMaps")
	if first then
		-- (before 0.9.2 every known point came from a flight map: its continent counts as seen)
		for id in pairs((madefour_saga_db.taxi and madefour_saga_db.taxi[charKey()]) or {}) do
			local n = ns.TaxiNodes and ns.TaxiNodes[id]
			if n then seen[n[1]] = true end
		end
	end
	return seen
end
local rf = CreateFrame("Frame")
rf:RegisterEvent("PLAYER_ENTERING_WORLD")
rf:SetScript("OnEvent", function(_, _, isLogin, isReload)
	if isLogin == false and isReload == false then return end -- (zoning: no reminder)
	C_Timer.After(6, function()
		local seen = mapsSeen()
		if knownTaxiCount() == 0 then
			print(L["|cffff9f0amade four Saga|r: I do not know your flight points yet. Please talk to a |cffffd100flight master|r once and open the flight map – then the planner uses only the flight points you really have."])
			if RaidNotice_AddMessage and RaidWarningFrame then
				RaidNotice_AddMessage(RaidWarningFrame, L["made four Saga: please visit a flight master once (open the flight map)"], ChatTypeInfo["RAID_WARNING"])
			end
			return
		end
		local miss = {}
		for _, c in ipairs(CONTINENTS) do
			if not seen[c] then miss[#miss + 1] = CONT_NAME[c] end
		end
		if #miss > 0 then
			print((L["|cffff9f0amade four Saga|r: Open the flight map in %s once so I know all your flight points there (new ones I note anyway)."]):format(table.concat(miss, L[" and "])))
		end
	end)
end)

-- hearth cooldowns (lines hc / rc, and the recorder's hearth event): start and duration of the hearthstone item
-- (which = "item") or of Astral Recall (which = "spell"); nil when the client gives no readable value (no API, an
-- error, a secret number - never guessed)
local function readable(v) return type(v) == "number" and not (issecretvalue and issecretvalue(v)) end
function ns.HearthCooldown(which)
	local ok, s, d
	if which == "item" then
		local f = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
		if f then ok, s, d = pcall(f, 6948) end
	elseif C_Spell and C_Spell.GetSpellCooldown then
		local info
		ok, info = pcall(C_Spell.GetSpellCooldown, 556)
		if ok and type(info) == "table" then s, d = info.startTime, info.duration end
	elseif GetSpellCooldown then
		ok, s, d = pcall(GetSpellCooldown, 556)
	end
	if not ok or not readable(s) or not readable(d) then return nil end
	return s, d
end
-- server time from which it is ready, 0 = ready (no cooldown, or only the global cooldown), nil = unknown
local function readyAt(which)
	local s, d = ns.HearthCooldown(which)
	if not s then return nil end
	if s <= 0 or d <= 1.5 then return 0 end
	local left = s + d - GetTime()
	if left <= 0 then return 0 end
	return GetServerTime() + math.ceil(left)
end
local function hasHearthstone()
	local f = (C_Item and C_Item.GetItemCount) or GetItemCount
	if not f then return false end
	local ok, n = pcall(f, 6948)
	return ok and readable(n) and n > 0
end
local function knowsRecall()
	local ok, k = pcall(function()
		return (IsSpellKnown and IsSpellKnown(556)) or (IsPlayerSpell and IsPlayerSpell(556)) or false
	end)
	return ok and k == true
end

-- Hearthstone on cooldown on a hearth step: the nearest flight point the character knows on the continent he is on (as
-- the crow flies). StepWindow.lua aims there and says why; landing elsewhere the guide follows on as after any flight.
-- ns.HearthDetour -> seconds left, flight point name, continent uiMapID, x, y; nil when the hearthstone is ready within
-- a minute (or unreadable), Astral Recall is ready, or no known point lies on this continent
function ns.HearthDetour()
	local at = readyAt("item")
	if not at or at == 0 or not hasHearthstone() then return nil end
	local left = at - GetServerTime()
	if left <= 60 then return nil end
	if knowsRecall() and readyAt("spell") == 0 then return nil end
	local known = madefour_saga_db and madefour_saga_db.taxi and madefour_saga_db.taxi[charKey()]
	if not (known and ns.TaxiNodes) then return nil end
	local pos, best, bd = {}, nil, nil
	for id in pairs(known) do
		local n = ns.TaxiNodes[id]
		local c = n and n[1]
		if c and pos[c] == nil then
			local p = C_Map.GetPlayerMapPosition(c, "player")
			local x, y
			if p then x, y = p:GetXY() end
			pos[c] = (x and not (x == 0 and y == 0)) and { x, y } or false
		end
		local pp, size = c and pos[c], c and ns.TaxiContinentSize and ns.TaxiContinentSize[c]
		if pp and size then
			local dx, dy = (n[2] - pp[1]) * size[1], (n[3] - pp[2]) * size[2]
			local d = dx * dx + dy * dy
			if not bd or d < bd then best, bd = n, d end
		end
	end
	if not best then return nil end
	return left, best[4], best[1], best[2], best[3]
end
-- the minutes in the step window count down, the line goes once the hearthstone is ready
C_Timer.NewTicker(30, function()
	local steps, idx = nil, nil
	if ns.GuideState then steps, idx = ns.GuideState() end
	local s = steps and idx and steps[idx]
	if s and s.k == "hearth" and ns.GuideRefresh then pcall(ns.GuideRefresh) end
end)

-- the professions with their skill (the planner leaves out quests that need one the character lacks): skill line ids
-- by the client's names (the classic skill list has no ids). nil when unknown - a collapsed header hides lines, or a
-- client language not listed here: the line then stays out and the planner takes no profession quest.
local PROFESSION = {
	Alchemy = 171, Blacksmithing = 164, Cooking = 185, Enchanting = 333, Engineering = 202, ["First Aid"] = 129,
	Fishing = 356, Herbalism = 182, Leatherworking = 165, Mining = 186, Skinning = 393, Tailoring = 197,
	Alchimie = 171, Schmiedekunst = 164, Kochkunst = 185, Verzauberkunst = 333, Ingenieurskunst = 202,
	["Erste Hilfe"] = 129, Angeln = 356, ["Kräuterkunde"] = 182, Lederverarbeitung = 165, Bergbau = 186,
	["Kürschnerei"] = 393, Schneiderei = 197,
}
local PROFESSION_LOCALES = { enUS = true, enGB = true, deDE = true }
local function professions()
	if not (GetNumSkillLines and GetSkillLineInfo) or not PROFESSION_LOCALES[GetLocale()] then return nil end
	local out = {}
	for i = 1, GetNumSkillLines() do
		local name, isHeader, isExpanded, rank = GetSkillLineInfo(i)
		if isHeader and not isExpanded then return nil end
		local id = not isHeader and PROFESSION[name]
		if id then out[#out + 1] = id .. ":" .. (tonumber(rank) or 0) end
	end
	return table.concat(out, ",")
end

local function sessionString()
	local name, realm = UnitFullName("player")
	realm = (realm and realm ~= "") and realm or (GetRealmName() or "")
	local _, race = UnitRace("player")
	local _, class = UnitClass("player")
	local lines = { "v=1" }
	lines[#lines + 1] = "c=" .. table.concat({ name or "?", realm, race or "", class or "", UnitFactionGroup("player") or "",
		UnitLevel("player"), UnitXP("player"), UnitXPMax("player") }, "|")
	local mapID = C_Map.GetBestMapForUnit("player")
	local p = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
	if p then
		local x, y = p:GetXY()
		lines[#lines + 1] = ("p=%d|%.5f|%.5f"):format(mapID, x, y)
	end
	lines[#lines + 1] = "h=" .. (GetBindLocation() or "")
	local hc = hasHearthstone() and readyAt("item")
	if hc then lines[#lines + 1] = "hc=" .. hc end
	local rc = knowsRecall() and readyAt("spell")
	if rc then lines[#lines + 1] = "rc=" .. rc end
	local d, nd = completed()
	lines[#lines + 1] = "d=" .. d
	local l, nl = questLog()
	lines[#lines + 1] = "l=" .. l
	local known = {}
	for id in pairs((madefour_saga_db and madefour_saga_db.taxi and madefour_saga_db.taxi[charKey()]) or {}) do known[#known + 1] = id end
	table.sort(known)
	for i, id in ipairs(known) do known[i] = b36(id) end
	lines[#lines + 1] = "t=" .. table.concat(known, ",")
	local maps = {}
	for _, c in ipairs(CONTINENTS) do if mapsSeen()[c] then maps[#maps + 1] = tostring(c) end end
	lines[#lines + 1] = "tc=" .. table.concat(maps, ",")
	lines[#lines + 1] = "r=" .. reputations()
	lines[#lines + 1] = "m=" .. (GetMoney() or 0)
	local sk = professions()
	if sk then lines[#lines + 1] = "sk=" .. sk end
	lines[#lines + 1] = "s=" .. date("%Y-%m-%d %H:%M:%S")
	return "SAGA1:" .. base64(table.concat(lines, "\n")), nd, nl, #known
end

-- the window: one text field, selected, so Ctrl+C copies it
local win
local function show(text, info)
	if not win then
		win = CreateFrame("Frame", "madefour_saga_sessionframe", UIParent, "BackdropTemplate")
		win:SetSize(520, 120); win:SetPoint("CENTER"); win:SetFrameStrata("DIALOG")
		win:SetBackdrop({ bgFile = "Interface/Tooltips/UI-Tooltip-Background", edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
			edgeSize = 14, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		win:SetBackdropColor(0, 0, 0, 0.92)
		win:EnableMouse(true); win:SetMovable(true); win:RegisterForDrag("LeftButton")
		win:SetScript("OnDragStart", win.StartMoving); win:SetScript("OnDragStop", win.StopMovingOrSizing)
		win.title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		win.title:SetPoint("TOPLEFT", 12, -10)
		win.info = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		win.info:SetPoint("TOPLEFT", 12, -30); win.info:SetJustifyH("LEFT")
		local eb = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
		eb:SetSize(490, 24); eb:SetPoint("BOTTOMLEFT", 16, 16); eb:SetAutoFocus(false); eb:SetMaxLetters(0)
		eb:SetScript("OnEscapePressed", function() win:Hide() end)
		eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
		eb:SetScript("OnMouseUp", function(self) self:HighlightText() end)
		eb:SetScript("OnTextChanged", function(self, user) if user then self:SetText(win.text); self:HighlightText() end end)
		win.eb = eb
		local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -2, -2)
	end
	win.text = text
	win.title:SetText(L["made four Saga: game state"])
	win.info:SetText(info .. L["\nCtrl+C copies. With automatic sync, made four Data hands it over after /reload. Esc closes."])
	win.eb:SetText(text); win:Show(); win.eb:SetFocus(); win.eb:HighlightText()
end

madefour_saga_CharKey = charKey

-- Automatic session: the game state goes to made four Data as the state "session" ({ text, at, locale }) - the made four
-- app or an export takes it out - and a local copy stays in madefour_saga_db.session; kept current on every /reload and
-- logout without /m4-saga session. At logout (and sometimes while leaving the world) the client hands out empty
-- values (no completed quests, XP max 0, no position, see State.lua): such a snapshot never replaces the last
-- good one. Good snapshots are taken after login, on quest/level/zone changes, every 2 minutes and when leaving
-- the world.
local lastGood = 0   -- completed-quest count of the last stored snapshot (completed quests never shrink)
local function storeSession(force)
	local ok, s, nd, nl, nt = pcall(sessionString)
	if not ok then return false, s end
	local good = (UnitXPMax("player") or 0) > 0 and (UnitLevel("player") or 0) > 0
		and (nd > 0 or (lastGood == 0 and UnitLevel("player") <= 2)) and nd >= lastGood
		and C_Map.GetBestMapForUnit("player") ~= nil
	if not good and not force then return false end
	lastGood = math.max(lastGood, nd)
	-- also handed to made four Data (written on /reload): the planner gets it without the clipboard
	-- (streaming clients like Moonlight don't pass the clipboard through)
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.session = { text = s, at = date("%Y-%m-%d %H:%M:%S"), char = charKey() }
	ns.Put("session", { text = s, at = GetServerTime(), locale = GetLocale and GetLocale() or nil })
	return true, s, nd, nl, nt
end

local af = CreateFrame("Frame")
af:RegisterEvent("PLAYER_ENTERING_WORLD")
af:RegisterEvent("PLAYER_LEAVING_WORLD")
af:RegisterEvent("PLAYER_LOGOUT")
af:RegisterEvent("QUEST_TURNED_IN")
af:RegisterEvent("QUEST_ACCEPTED")
af:RegisterEvent("PLAYER_LEVEL_UP")
af:RegisterEvent("ZONE_CHANGED_NEW_AREA")
-- timed for the lag recorder (Core.lua)
local function timedStore() ns.Time("session:store", storeSession, false) end
af:SetScript("OnEvent", function(_, event)
	if event == "QUEST_TURNED_IN" or event == "PLAYER_ENTERING_WORLD" then doneCache.dirty = true end
	if event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_LOGOUT" then
		storeSession(false)   -- only if the client still hands out real values
	elseif event == "PLAYER_ENTERING_WORLD" then
		C_Timer.After(4, timedStore)
	else
		-- the completed list lags a moment behind a turn-in
		C_Timer.After(3, timedStore)
	end
end)
C_Timer.NewTicker(120, timedStore)

madefour_saga_Session = function()
	local ok, s, nd, nl, nt = storeSession(true)
	if not ok then print(L["|cffe6b85cmade four Saga|r: game state failed: "] .. tostring(s)); return end
	print(L["|cff34c759made four Saga|r: Game state saved – made four Data hands it over (automatic sync or export)."])
	show(s, (L["%d characters · %d quests done · %d in the quest log · %s"]):format(#s, nd, nl,
		nt > 0 and (nt .. L[" known flight points"]) or L["|cffff9f0aFlight points unknown – visit a flight master first (open the flight map)!|r"]))
end
