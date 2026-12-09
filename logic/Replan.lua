-- logic/Replan.lua: a new plan asked for in the game. The game writes nothing out before /reload, so the request is a
-- state for made four Data ("replan": the click's server time and, for a dungeon's pre-quest guide, the dungeon),
-- then the game reloads: the made four app sends it in at once, the cloud starts the plan, and the app says when it
-- is done (the plan comes into the game with the next /reload). Until a newer guide of that kind has come in, the
-- request is pending: the plan window says so, and each load repeats it in the chat.
local _, ns = ...
local L = ns.L

local R = {}
ns.Replan = R
local STALE = 30 * 60   -- a request older than this is no longer waited for (the cloud does not take it either)

local function db()
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.replan = madefour_saga_db.replan or {}
	return madefour_saga_db.replan
end

-- the newest guide of a kind (dungeon nil: the level plan) among the character's guides: its id
local function newestId(dungeon)
	local best
	for _, g in ipairs(ns.Guides and ns.Guides() or {}) do
		local kind = g.kind or "level"
		local fits = dungeon and (kind == "dungeon" and ns.Dungeons and ns.Dungeons.Match(g.dungeon or "") == ns.Dungeons.Match(dungeon))
			or (not dungeon and kind == "level")
		if fits and (not best or tostring(g.createdAt or g.id) > tostring(best.createdAt or best.id)) then best = g end
	end
	return best and tostring(best.id or best.createdAt) or ""
end

-- the request of this character still waited for: { at, dungeon, before } or nil
function R.Pending()
	local r = db()[ns.CharKey()]
	if not r then return nil end
	if GetServerTime() - (r.at or 0) > STALE or newestId(r.dungeon) ~= (r.before or "") then
		db()[ns.CharKey()] = nil
		return nil
	end
	return r
end

-- the line for the plan window and the chat: "New plan requested at 15:47 ..."
function R.Text(r)
	r = r or R.Pending()
	if not r then return nil end
	local what = r.dungeon and (L["Pre-quests "] .. tostring((ns.Dungeons and ns.Dungeons.Match(r.dungeon) or {}).name or r.dungeon)) or L["New plan"]
	return (L["%s requested at %s - the made four app tells you when it is done, then /reload."]):format(what, date("%H:%M", r.at))
end

StaticPopupDialogs["MADEFOUR_SAGA_REPLAN"] = {
	text = "%s",
	button1 = L["Request"], button2 = L["Cancel"],
	OnAccept = function(_, data)
		if not ns.Put("replan", { at = data.at, dungeon = data.dungeon }) then
			print(L["|cff34c759made four Saga|r: made four Data is missing - the request cannot go out."])
			return
		end
		db()[ns.CharKey()] = { at = data.at, dungeon = data.dungeon, before = newestId(data.dungeon) }
		ReloadUI()
	end,
	timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- ask for a new plan (dungeon: a dungeon's key or name for its pre-quest guide; nil: the level plan)
function R.Request(dungeon)
	if not madefour_data then
		print(L["|cff34c759made four Saga|r: made four Data is missing - the request cannot go out."])
		return
	end
	local what = dungeon and (L["Pre-quests "] .. tostring((ns.Dungeons and ns.Dungeons.Match(dungeon) or {}).name or dungeon)) or L["New plan"]
	local text = what .. "\n\n" .. L["The game reloads briefly (/reload) so the made four app gets the request. It plans in the cloud and tells you when the plan is done."]
	local p = StaticPopup_Show("MADEFOUR_SAGA_REPLAN", text)
	if p then p.data = { at = GetServerTime(), dungeon = dungeon } end
end

-- each load while a request is pending: say so once
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function(self)
	self:UnregisterAllEvents()
	C_Timer.After(5, function()
		local t = R.Text()
		if t then print(L["|cff34c759made four Saga|r: "] .. t) end
	end)
end)
