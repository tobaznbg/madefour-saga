-- luajit tests/steptext_test.lua: logic/StepText.lua words every step kind of the plan
-- from its ids with the client's names, and falls back to the planner's text while the client knows none.
local function load(locale)
	GetLocale = function() return locale end
	local ns = {}
	assert(loadfile("core/Locale.lua"))("madefour-saga", ns)
	if locale == "deDE" then assert(loadfile("locale/deDE.lua"))("madefour-saga", ns) end
	ns.TaxiNodes = { [23] = { 1414, 0.58, 0.45, "Orgrimmar, Durotar" }, [25] = { 1414, 0.53, 0.54, "Crossroads, Brachland" } }
	ns.NpcName = function(id) return ({ [3370] = "Urtrun Clanbringer" })[id] end
	ns.Dungeons = { List = function() return { { key = "Ragefire Chasm", name = "Ragefire Chasm" } } end }
	assert(loadfile("logic/StepText.lua"))("madefour-saga", ns)
	return ns.StepText
end
C_QuestLog = { GetTitleForQuestID = function(q) return ({ [840] = "Conscript of the Horde" })[q] end }
C_Map = { GetMapInfo = function(id) return ({ [1454] = { name = "Orgrimmar" } })[id] end }
madefour_saga_db = { taxiNames = { enUS = { [25] = "The Crossroads, The Barrens" } } }

local T = load("enUS")
local function eq(got, want) assert(got == want, ("got %q, want %q"):format(tostring(got), tostring(want))) end
-- quests: the client's title; unknown to the client: the plan's text, else the id
eq(T.Line({ k = "accept", q = 840, n = "Rekrut der Horde" }), "Accept: Conscript of the Horde")
eq(T.Name({ k = "turnin", q = 999, n = "Fallback" }), "Fallback")
eq(T.Name({ k = "objective", q = 998 }), "Quest 998")
-- ways
eq(T.Head({ k = "travel", purpose = "objective", q = 840 }), "Walk to the quest area")
eq(T.Name({ k = "travel", purpose = "turnin", q = 840 }), "Conscript of the Horde")
eq(T.Name({ k = "travel", purpose = "fm", fp = 25 }), "The Crossroads, The Barrens")   -- seen on a flight map
eq(T.Name({ k = "travel", purpose = "fm", fp = 23, n = "zu Flugmeister Orgrimmar" }), "zu Flugmeister Orgrimmar")
eq(T.Name({ k = "travel", purpose = "inn", nid = 3370 }), "Urtrun Clanbringer")
eq(T.Head({ k = "travel", purpose = "place", place = "dungeon", dungeon = "Ragefire Chasm" }), "Walk to the dungeon")
eq(T.Name({ k = "travel", purpose = "place", place = "dungeon", dungeon = "Ragefire Chasm" }), "Ragefire Chasm")
eq(T.Head({ k = "travel" }), "Walk")   -- (an older plan without purpose)
-- flights and rides
eq(T.Line({ k = "fly", vehicle = "flight", from_fp = 25, to_fp = 23, to = "Orgrimmar, Durotar" }), "Fly: The Crossroads, The Barrens > Orgrimmar, Durotar")
eq(T.FlyName({ k = "fly", vehicle = "flight", from_fp = 25, to_fp = 23, to = "Orgrimmar, Durotar" }),
	"|TInterface\\ChatFrame\\ChatFrameExpandArrow:14:14:0:0|t Orgrimmar |cff8e8e93· Durotar|r\n|cff8e8e93from The Crossroads|r")
eq(T.FlyName({ k = "fly", vehicle = "zeppelin", to = "Undercity" }), nil)
eq(T.Head({ k = "fly", vehicle = "zeppelin", from_dock = "dock:org-uc", to_dock = "dock:uc-org", to = "Undercity" }), "Zeppelin")
eq(T.Name({ k = "fly", vehicle = "zeppelin", to = "Undercity" }), "to Undercity")
eq(T.Line({ k = "learn", fp = 25 }), "Learn flight point: The Crossroads, The Barrens")
eq(T.Line({ k = "hearth", area = 1454, nid = 6929 }), "Hearthstone: Orgrimmar")
eq(T.Line({ k = "bind", nid = 3370, area = 1454 }), "Bind hearthstone: Urtrun Clanbringer (Orgrimmar)")
eq(T.Line({ k = "grind", to_lvl = 12, sec = 1500 }), "Kill mobs: up to level 12 (about 25 min)")
eq(T.Line({ k = "abandon", q = 840 }), "Abandon quest: Conscript of the Horde")
eq(T.Line({ k = "run", dungeon = "Ragefire Chasm" }), "Run the dungeon: Ragefire Chasm")
-- hints
eq(T.Hint({ hints = { { code = "itemStart", item = 1 }, { code = "dungeonKeep", dungeon = "Ragefire Chasm" } } }), "Keep it in the log for Ragefire Chasm.")
eq(T.Hint({ k = "accept" }), nil)

-- German client: German words; the flight point seen only in English is not taken, the built-in name is
T = load("deDE")
eq(T.Line({ k = "grind", to_lvl = 12, sec = 3700 }), "Mobs töten: bis Stufe 12 (ca. 1 h 02 min)")
eq(T.Line({ k = "learn", fp = 25 }), "Flugpunkt lernen: Crossroads, Brachland")
eq(T.Head({ k = "travel", purpose = "fm", fp = 25 }), "Laufen zum Flugmeister")
print("steptext ok")
