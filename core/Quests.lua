-- core/Quests.lua: a quest's objectives without garbage. C_QuestLog.GetQuestObjectives builds a new table of tables on
-- every call, and the guide, the quest list and the maps ask several times a second for the same quests. The answer
-- is kept until the quest log changes (its events), at most CACHE seconds. Read only: callers never change it.
--   ns.Objectives(q) -> the game's objectives list of quest q (nil like the game when it has none)
local _, ns = ...

local CACHE = 30   -- (a safety net only: the quest log's events clear it - a short time made it miss most asks)
local cache, info, at = {}, {}, 0

local function clear() wipe(cache); wipe(info) end

function ns.Objectives(q)
	if not q then return nil end
	local now = GetTime()
	if now - at > CACHE then clear(); at = now end
	local v = cache[q]
	if v == nil then
		v = C_QuestLog.GetQuestObjectives(q) or false
		cache[q] = v
	end
	return v or nil
end

-- the quest log's entry i (C_QuestLog.GetInfo: a new table of some twenty fields on every call; the guide, "Hier auch"
-- and the quest list walk the whole log several times a second) - kept like the objectives. Read only.
function ns.QuestInfo(i)
	if not i then return nil end
	local now = GetTime()
	if now - at > CACHE then clear(); at = now end
	local v = info[i]
	if v == nil then
		v = C_QuestLog.GetInfo(i) or false
		info[i] = v
	end
	return v or nil
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "QUEST_LOG_UPDATE", "UNIT_QUEST_LOG_CHANGED", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED",
	"QUEST_WATCH_UPDATE", "PLAYER_ENTERING_WORLD" }) do
	pcall(f.RegisterEvent, f, e)
end
f:SetScript("OnEvent", clear)
