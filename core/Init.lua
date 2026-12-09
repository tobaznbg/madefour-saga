-- core/Init.lua: made four Saga - the base every other file builds on: the internal event bus (ns.On / ns.Fire), the
-- character key, the saved variables (madefour_saga_db), and the bridge to
-- made four Data, the only door to the outside: what Saga receives (plan, guides, dungeons, the latest version) comes
-- from madefour_data.Get, what it sends (game state, bug reports, quests not offered, ratings) goes through
-- madefour_data.Put / Send. Saga keeps nothing for the outside itself and knows no other made four addon.
local ADDON, ns = ...
local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = meta and meta(ADDON, "Version") or "?"
ns.ADDON = ADDON

-- event bus: "step" (index), "guide" (id), "guideview", "settings" (key, value), "kill" (npc id), "landed", "taximap"
-- (flight map opened or a new flight point learned), "hearth" (hearthstone / Astral Recall cast),
-- "inbox" (a plan came in while playing)
local listeners = {}
function ns.On(name, fn)
	listeners[name] = listeners[name] or {}
	table.insert(listeners[name], fn)
end
function ns.Fire(name, ...)
	for _, fn in ipairs(listeners[name] or {}) do
		local ok, err = pcall(fn, ...)
		if not ok and geterrorhandler then geterrorhandler()(err) end
	end
end

-- development commands: /m4-saga dev <name> (the files in dev/, left out of releases)
ns.dev = {}
function ns.DevCommand(name, help, fn) ns.dev[name] = { help = help, fn = fn } end

-- the character: "Realm-Name" (the realm from UnitFullName; Forever's GetRealmName can be empty)
-- kept once name and realm are known (asked in loops many times a second: no new string each time)
local charKey
function ns.CharKey()
	if charKey then return charKey end
	local name, realm = UnitFullName("player")
	if not realm or realm == "" then realm = GetRealmName() end
	local key = (realm and realm ~= "" and realm or "?") .. "-" .. (name or "?")
	if name and realm and realm ~= "" then charKey = key end
	return key
end
madefour_saga_CharKey = ns.CharKey   -- (other files use the global; goes with the refactor)

-------------------------------------------------------------------------------
-- saved variables
-------------------------------------------------------------------------------
-- madefour_saga_db is Saga's own and stays on this computer. Fields that belong to no part of Saga any more are taken
-- out once the file is loaded.
local NOT_SAGA = { rec = true, recOther = true, recSent = true, recLevel = true, recAsk = true, recRepH = true,
	recSkillH = true, casts = true, castChat = true, lootDiag = true, objLog = true, chars = true, maps = true,
	questNames = true, itemNames = true, kills = true }
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
	if name ~= ADDON then return end
	self:UnregisterEvent("ADDON_LOADED")
	madefour_saga_db = type(madefour_saga_db) == "table" and madefour_saga_db or {}
	for k in pairs(NOT_SAGA) do madefour_saga_db[k] = nil end
end)

-------------------------------------------------------------------------------
-- made four Data
-------------------------------------------------------------------------------
local D = madefour_data
if D then D.Register("saga", { name = "made four Saga", max = 5000 }) end
-- an event for the outside: "bug", "na" (a quest not offered), "rating"
function ns.Send(kind, fields) if D then return D.Send("saga", kind, fields) end end
-- a state for the outside, the newest wins: "session" (the game state for planning)
function ns.Put(key, value) if D then return D.Put("saga", key, value) end end
-- what came in for this character: "plan" (with plan.guides), "dungeons", "latest" (the newest Saga version)
function ns.Get(key) if D then return D.Get("saga", key) end end
-- what came in, in the shape ui/hud/StepWindow.lua collect() reads
function ns.InboxData() return { plan = ns.Get("plan"), dungeons = ns.Get("dungeons") } end
if D and D.On then D.On("inbox", function(id) if id == "saga" then ns.Fire("inbox") end end) end
