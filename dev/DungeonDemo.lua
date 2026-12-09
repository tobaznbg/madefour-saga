-- dev/DungeonDemo.lua: /m4-saga dev dungeondemo - fills Shadowfang Keep's entry with sample bosses, loot and spells
-- (the data format of ui/menu/DungeonJournal.lua) for this session and opens it in the plan window's dungeon book.
local ADDON, ns = ...

local SAMPLE = {
	desc = "Sample data: bosses, loot and abilities as made four Data would send them.",
	bosses = {
		{ npc = 3914, name = "Rethilgore" },
		{ npc = 3886, name = "Razorclaw the Butcher" },
		{ npc = 3887, name = "Baron Silverlaine", loot = { 6321 } },
		{ npc = 4278, name = "Commander Springvale" },
		{ npc = 4279, name = "Odo the Blindwatcher", loot = { 6318 } },
		{ npc = 4274, name = "Fenrus the Devourer" },
		{ npc = 3927, name = "Wolf Master Nandos" },
		{ npc = 4275, name = "Archmage Arugal", note = "Teleports around the room and curses one player.",
			loot = { 6324, 6392, 6220 }, spells = { 7588, 7803, 7621 } },
	},
}

-- /m4-saga dev ejcheck: what this client's encounter journal knows (tiers, Shadowfang Keep by its id, instances of
-- the first tier, bosses) - every call under pcall, every answer printed
ns.DevCommand("ejcheck", "what the client's encounter journal knows (tiers, instances, bosses)", function()
	local function say(label, ok, ...)
		local out = {}
		for i = 1, select("#", ...) do out[#out + 1] = tostring((select(i, ...))) end
		print(("|cff34c759EJ|r %s: %s %s"):format(label, ok and "ok" or "ERROR", table.concat(out, " | "):sub(1, 200)))
	end
	for _, fn in ipairs({ "EJ_GetNumTiers", "EJ_SelectTier", "EJ_GetInstanceByIndex", "EJ_GetInstanceInfo",
		"EJ_GetEncounterInfoByIndex", "EJ_GetCreatureInfo", "EJ_GetNumLoot" }) do
		print(("|cff34c759EJ|r %s: %s"):format(fn, type(_G[fn])))
	end
	if EJ_GetNumTiers then say("tiers", pcall(EJ_GetNumTiers)) end
	if EJ_GetInstanceInfo then say("instance 64", pcall(EJ_GetInstanceInfo, 64)) end
	if EJ_SelectTier and EJ_GetInstanceByIndex then
		pcall(EJ_SelectTier, 1)
		for i = 1, 3 do say("tier 1, dungeon " .. i, pcall(EJ_GetInstanceByIndex, i, false)) end
	end
	if EJ_GetEncounterInfoByIndex then say("boss 1 of 64", pcall(EJ_GetEncounterInfoByIndex, 1, 64)) end
end)

ns.DevCommand("dungeondemo", "Shadowfang Keep with sample bosses, loot and abilities in the plan window's dungeon book", function()
	local D = ns.Dungeons
	for _, d in ipairs(D and D.List() or {}) do
		local s = ((d.key or "") .. " " .. (d.name or "")):lower()
		if s:find("shadowfang", 1, true) or s:find("schattenfang", 1, true) then
			for k, v in pairs(SAMPLE) do d[k] = v end
			if ns.PlanShowTab then ns.PlanShowTab("dungeons") end
			if ns.DungeonJournal and ns.DungeonJournal.open then ns.DungeonJournal.open(d) end
			print("|cff34c759made four Saga|r dev: sample data in " .. tostring(d.name or d.key))
			return
		end
	end
	print("|cff34c759made four Saga|r dev: no Shadowfang Keep entry in the dungeon list")
end)
