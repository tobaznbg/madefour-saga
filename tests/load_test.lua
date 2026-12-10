-- luajit tests/load_test.lua: loads made four Data, made four Recorder and Saga against a stubbed game (unknown API
-- returns a neutral value), logs in and enters the world, and reports every Lua error on the way - the gross mistakes
-- of a refactor (a nil global, a missing function, too many locals) show here before the game.
local errors = {}
local frames = {}
local function neutral() return nil end
local mt
local function stub(name)
	local o = { scripts = {}, events = {}, _shown = true, _name = name }
	return setmetatable(o, mt)
end
mt = { __index = function(t, k)
	if type(k) ~= "string" or k:match("^[a-z_]") then return nil end
	if k:match("^Get.*Width$") or k:match("^Get.*Height$") or k == "GetStringWidth" or k == "GetStringHeight" or k == "GetScale" or k == "GetEffectiveScale" then return function() return 100 end end
	if k == "GetFrameLevel" then return function() return 5 end end
	if k == "GetNumPoints" then return function() return 0 end end
	if k == "GetText" then return function(self) return self._text or "" end end
	if k == "SetText" then return function(self, v) self._text = v end end
	if k == "IsShown" or k == "IsVisible" then return function(self) return self._shown end end
	if k == "Show" then return function(self) self._shown = true end end
	if k == "Hide" then return function(self) self._shown = false end end
	if k == "SetScript" then return function(self, s, fn) self.scripts[s] = fn end end
	if k == "HookScript" then return function(self, s, fn) self.scripts[s] = fn end end
	if k == "GetScript" then return function(self, s) return self.scripts[s] end end
	if k == "RegisterEvent" or k == "RegisterUnitEvent" then return function(self, e) self.events[e] = true end end
	if k:match("^Create") or k:match("^Get.*Frame") or k == "GetParent" or k == "GetFontString" or k:match("Texture$") then
		return function() local s = stub(k); frames[#frames + 1] = s; return s end
	end
	return neutral
end }
local anything
anything = setmetatable({}, { __call = function() return nil end, __index = function() return anything end })
setmetatable(_G, { __index = function(_, k)
	if type(k) == "string" and (k:match("^madefour_") or k:match("^M4") or k:match("^SLASH_")) then return nil end
	return anything
end })
CreateFrame = function(_, name) local f = stub("frame"); frames[#frames + 1] = f; if name then rawset(_G, name, f) end; return f end
UIParent, WorldFrame, Minimap, WorldMapFrame = stub("UIParent"), stub("WorldFrame"), stub("Minimap"), stub("WorldMapFrame")
UISpecialFrames, StaticPopupDialogs, SlashCmdList = {}, {}, {}
tinsert, tremove, wipe = table.insert, table.remove, function(t) for k in pairs(t) do t[k] = nil end return t end
strsplit = function(sep, s) local out = {} for p in (s .. sep):gmatch("(.-)" .. sep:gsub("%-", "%%-")) do out[#out + 1] = p end return unpack(out) end
UnitFullName = function() return "Lyra", "Forever" end
UnitName = function() return "Lyra" end
GetRealmName = function() return "Forever" end
UnitLevel = function() return 12 end
GetServerTime = function() return 1796800000 end
GetTime = function() return 1000 end
GetLocale = function() return "deDE" end
date, time = os.date, os.time
issecretvalue = function() return false end
debugprofilestop = function() return os.clock() * 1000 end
QuestMapFrame = false   -- (not opened yet)
-- an empty quest log
C_QuestLog = setmetatable({ GetNumQuestLogEntries = function() return 0, 0 end, GetInfo = function() return nil end,
	GetLogIndexForQuestID = function() return nil end, IsQuestFlaggedCompleted = function() return false end,
	GetQuestIDForLogIndex = function() return nil end }, { __index = function() return anything end })
GetNumQuestLogEntries = function() return 0, 0 end
hooksecurefunc = function() end
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return { Cancel = function() end } end, NewTimer = function() return { Cancel = function() end } end }
geterrorhandler = function() return function(e) errors[#errors + 1] = tostring(e) end end
seterrorhandler = function() end
local function load(dir, toc, name)
	local ns = {}
	for line in io.lines(dir .. "/" .. toc) do
		if not line:match("^#") and line:match("%S") then
			local f = dir .. "/" .. line:gsub("\\", "/"):gsub("%s+$", "")
			local chunk, err = loadfile(f)
			if not chunk then errors[#errors + 1] = err
			else
				local ok, e = pcall(chunk, name, ns)
				if not ok then errors[#errors + 1] = f .. ": " .. tostring(e) end
			end
		end
	end
	return ns
end
load("../madefour-data", "madefour-data.toc", "madefour-data")
load("../madefour-recorder", "madefour-recorder.toc", "madefour-recorder")
local ns = load(".", "madefour-saga.toc", "madefour-saga")
local function fire(event, ...)
	for _, f in ipairs(frames) do
		if f.scripts.OnEvent and f.events[event] then
			local ok, e = pcall(f.scripts.OnEvent, f, event, ...)
			if not ok then errors[#errors + 1] = event .. ": " .. tostring(e) end
		end
	end
end
local function runTimers(rounds)
	for _ = 1, rounds or 3 do
		local list = timers; timers = {}
		for _, fn in ipairs(list) do
			local ok, e = pcall(fn)
			if not ok then errors[#errors + 1] = "timer: " .. tostring(e) end
		end
	end
end
-- a plan delivered by the app (madefour-data-inbox/saga.lua)
madefour_data_inbox = { saga = { v = 1, at = 1796799000, ack = {}, chars = { ["Forever-Lyra"] = {
	plan = { id = "p1", char = "Forever-Lyra", name = "Stufe 12-20", steps = {
		{ k = "travel", purpose = "accept", q = 93737, nid = 1, n = "zum Questgeber", m = 1458, x = 0.5, y = 0.5 },
		{ k = "accept", q = 93737, nid = 1, n = "Das kaputte Konstrukt", npc = "Riaani", m = 1458, x = 0.51, y = 0.52,
		  hints = { { code = "rareSkip" } } },
		{ k = "travel", purpose = "fm", fp = 25, m = 1413, x = 0.5, y = 0.3 },
		{ k = "fly", vehicle = "flight", from_fp = 25, to_fp = 23, to = "Orgrimmar, Durotar" },
		{ k = "grind", to_lvl = 14, sec = 900, m = 1411, x = 0.5, y = 0.5 },
	} },
	dungeons = { { key = "Ragefire Chasm", name = "Der Flammenschlund", minLevel = 13, maxLevel = 18 } } } },
	all = { latest = "0.39.0" } } }
fire("ADDON_LOADED", "madefour-saga")
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD", true, false)
runTimers(4)
assert(ns.CurrentPlan and ns.CurrentPlan() and ns.CurrentPlan().id == "p1", "the plan from Data is shown")
assert(ns.Dungeons and #ns.Dungeons.List() == 1, "the dungeons from Data")
-- Saga's state reaches Data as "session", a bug report as "bug"
assert(type(madefour_saga_db) == "table", "Saga's saved variables")
assert(type(ns.Send) == "function" and type(ns.Get) == "function", "the Data bridge")
ns.Send("bug", { q = 1, txt = "test" })
local box = madefour_data_db.chars["Forever-Lyra"].saga
assert(box and #box.events == 1 and box.events[1].e == "bug", "a bug report reached Data")
-- the flight map opened at the flight point the walk leads to (its fp): the walk is done, whatever the coordinates say;
-- opened at another node it stays
local QSctx = ns.QuestState.ctx
Enum = { FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 } }
GetTaxiMapID = function() return 1 end
local at = 23
C_TaxiMap = { GetAllTaxiNodes = function()
	return { { nodeID = 23, name = "Orgrimmar, Durotar", state = at == 23 and 0 or 1 },
		{ nodeID = 25, name = "Crossroads, The Barrens", state = at == 25 and 0 or 1 } }
end }
QSctx.G.idx = 3
ns.GuideProgress.onTaxiMap()
assert(QSctx.G.idx == 3, "the flight map at another node leaves the walk to the flight master")
at = 25
ns.GuideProgress.onTaxiMap()
assert(QSctx.G.idx == 4, "the flight map at the walk's flight point finishes the walk (now the flight)")
assert(QSctx.G.lastTaxiMap and QSctx.G.lastTaxiMap.here == 25, "the node the map was opened at is kept for reading")
runTimers(2)
-- development commands (dev/, not in releases) still work
if ns.dev and ns.dev.garbage then
	local ok, err = pcall(ns.dev.garbage.fn, ""); assert(ok, "dev garbage overlay: " .. tostring(err))
	ok, err = pcall(ns.dev.garbage.fn, "reset"); assert(ok, "dev garbage reset: " .. tostring(err))
end
if #errors > 0 then
	print(#errors .. " Lua errors:")
	for i = 1, math.min(#errors, 25) do print("  " .. errors[i]) end
	os.exit(1)
end
print("saga load ok")
