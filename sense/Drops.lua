-- sense/Drops.lua: what the player's own corpses had - for the drop chance on the map when the plan brings none
-- (map/*Route.lua dropChance). Per looted corpse once: madefour_saga_db.lootLog = { { id, src = "npc" | "obj",
-- items = "*11478:1,4306:2" (* = quest item), at }, ... } (the newest 5000).
local _, ns = ...

local looted, nLooted = {}, 0
local function secret(v) return issecretvalue ~= nil and v ~= nil and issecretvalue(v) end
local function kindOf(guid)
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind == "Creature" or kind == "Vehicle" then return "npc", tonumber(id) end
	if kind == "GameObject" then return "obj", tonumber(id) end
end

local function onLoot()
	if not GetNumLootItems then return end
	local bySource, loose = {}, {}
	for slot = 1, GetNumLootItems() do
		local link = GetLootSlotLink and GetLootSlotLink(slot)
		local itemID = link and not secret(link) and tonumber(link:match("item:(%d+)"))
		local _, _, qty, _, _, _, isQuest = GetLootSlotInfo(slot)
		if itemID then
			local e = itemID .. ":" .. ((qty and not secret(qty)) and qty or 1)
			if isQuest and not secret(isQuest) then table.insert(loose, 1, "*" .. e) else loose[#loose + 1] = e end
		end
		local src = GetLootSourceInfo and { GetLootSourceInfo(slot) } or {}
		for i = 1, #src - 1, 2 do
			local g = src[i]
			if g and not secret(g) then
				local t = bySource[g]
				if not t then t = {}; bySource[g] = t end
				if itemID then
					local num = src[i + 1] or qty or 1
					if secret(num) then num = 1 end
					local e = itemID .. ":" .. num
					if isQuest and not secret(isQuest) then table.insert(t, 1, "*" .. e) else t[#t + 1] = e end
				end
			end
		end
	end
	-- no source known: the dead target is the corpse, with every item of the window
	local tg = UnitGUID("target")
	if tg and not secret(tg) and not next(bySource) then
		local dead = UnitIsDead("target")
		if not secret(dead) and dead then bySource[tg] = loose end
	end
	for g, items in pairs(bySource) do
		if not looted[g] then
			looted[g] = true
			nLooted = nLooted + 1
			local src, id = kindOf(g)
			if src and id then
				local s = table.concat(items, ",")
				if #s > 120 then s = s:sub(1, 120):gsub(",[^,]*$", "") end
				madefour_saga_db.lootLog = madefour_saga_db.lootLog or {}
				local ll = madefour_saga_db.lootLog
				ll[#ll + 1] = { id = id, src = src, items = s, at = date("%Y-%m-%d %H:%M:%S") }
				if #ll > 5000 then table.remove(ll, 1) end
			end
		end
	end
	if nLooted > 500 then wipe(looted); nLooted = 0 end
end

local f = CreateFrame("Frame")
f:RegisterEvent("LOOT_OPENED")
f:SetScript("OnEvent", function() pcall(onLoot) end)
