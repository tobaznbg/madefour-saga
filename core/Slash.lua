-- core/Slash.lua: /m4-saga - the commands of made four Saga; and the NPC names the step
-- window shows (asked from the client in its language, kept in madefour_saga_db.npcNames). Harvesting names for the
-- tools and the map dump live in made four Recorder (/m4-recorder dev names | maps).
local _, ns = ...
local L = ns.L

local tip = CreateFrame("GameTooltip", "madefour_saga_nametip", nil, "GameTooltipTemplate")
tip:SetOwner(WorldFrame, "ANCHOR_NONE")
local function npcName(id)
	local link = ("unit:Creature-0-0-0-0-%d-0000000000"):format(id)
	-- the client's tooltip data without a frame, where it has it
	if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
		local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
		local line = ok and type(data) == "table" and data.lines and data.lines[1]
		local t = line and line.leftText
		if issecretvalue and issecretvalue(t) then t = nil end
		if type(t) == "string" and t ~= "" and t ~= RETRIEVING_DATA then return t end
	end
	tip:SetOwner(WorldFrame, "ANCHOR_NONE")   -- each time: a hidden tooltip loses its owner
	tip:ClearLines()
	tip:SetHyperlink(link)
	local t = _G["madefour_saga_nametipTextLeft1"] and _G["madefour_saga_nametipTextLeft1"]:GetText()
	if t and t ~= "" and t ~= RETRIEVING_DATA then return t end
end

-- one NPC's name for the step window: the stored name, else asked now and kept; nil until the server answered (the
-- window asks again on its next refresh)
local _, ns = ...
ns.NpcName = function(id)
	id = tonumber(id)
	if not id then return nil end
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.npcNames = madefour_saga_db.npcNames or {}
	local db = madefour_saga_db.npcNames
	if db[id] then return db[id] end
	local ok, t = pcall(npcName, id)
	if ok and t then db[id] = t; return t end
	-- not known to the client yet: the name the plan brings along (plan.npcNames = { id, "Name", id, "Name",... } like
	-- mobs2, from the server) - not kept, the game's own name replaces it once known
	local plan = ns.CurrentPlan and ns.CurrentPlan()
	local names = plan and plan.npcNames
	if type(names) ~= "table" then return nil end
	if plan.npcNameMap == nil or plan.npcNameMap.src ~= names then
		local map = { src = names }
		for i = 1, #names - 1, 2 do
			if type(names[i]) == "number" and type(names[i + 1]) == "string" then map[names[i]] = names[i + 1] end
		end
		plan.npcNameMap = map
	end
	return plan.npcNameMap[id]
end

madefour_saga_ReloadAt = GetTime()

SLASH_MADEFOURSAGA1 = "/m4-saga"
SlashCmdList.MADEFOURSAGA = function(msg)
	local cmd = (msg or ""):lower()
	if cmd:match("^dev") then
		local name, args = cmd:match("^dev%s*(%S*)%s*(.-)$")
		local c = ns.dev[name or ""]
		if c then c.fn(args) return end
		if next(ns.dev) == nil then print(L["|cff34c759made four Saga|r: Development commands are not part of this version."]) return end
		local names = {}
		for n, d in pairs(ns.dev) do names[#names + 1] = "  /m4-saga dev " .. n .. " – " .. d.help end
		table.sort(names)
		print(L["|cff34c759made four Saga|r: Development commands:\n"] .. table.concat(names, "\n"))
		return
	end
	if cmd:match("^session") then madefour_saga_Session()
	elseif cmd:match("^einst") or cmd:match("^settings") or cmd:match("^optionen") then if madefour_saga_SettingsToggle then madefour_saga_SettingsToggle() end
	elseif cmd:match("^neu") or cmd:match("^replan") then if ns.Replan then ns.Replan.Request(nil) end
	elseif cmd:match("^plan") then if madefour_saga_PlanToggle then madefour_saga_PlanToggle() end
	elseif cmd:match("^guides") then madefour_saga_GuideCmd("guides", cmd:match("^guides%s+(%d+)"))
	elseif cmd:match("^guide") then madefour_saga_GuideCmd("guide")
	elseif cmd:match("^skip") then madefour_saga_GuideCmd("skip")
	elseif cmd:match("^back") then madefour_saga_GuideCmd("back")
	elseif cmd:match("^karte") or cmd:match("^map") then madefour_saga_MapRouteCmd()
	elseif cmd:match("^plak") then madefour_saga_PlateCmd()
	elseif cmd:match("^bannerbild") then   -- the picture of the "Dungeons verfügbar" banner: the next candidate
		if ns.Dungeons and ns.Dungeons.NextMultiArt then
			local i, n, path = ns.Dungeons.NextMultiArt()
			print((L["|cff34c759made four Saga|r: Banner picture %d/%d: %s"]):format(i, n, path))
		end
	elseif cmd:match("^banner") then
		if ns.Dungeons and ns.Dungeons.ShowBanner then ns.Dungeons.ShowBanner(); print(L["|cff34c759made four Saga|r: Dungeon banner shown again."]) end
	elseif cmd:match("^dungeon") then if ns.Dungeons and ns.Dungeons.Demo then ns.Dungeons.Demo() end
	elseif cmd:match("^cpu") then
		-- which addons use the most CPU since the last /reload (needs "/console scriptProfile 1" + /reload;
		-- profiling itself costs frame time: switch it off again with "/console scriptProfile 0" + /reload)
		if not GetCVarBool("scriptProfile") then
			print(L["|cff34c759made four Saga|r: first |cffffd100/console scriptProfile 1|r and |cffffd100/reload|r, play a few minutes, then /m4-saga cpu"])
			return
		end
		UpdateAddOnCPUUsage()
		local num = (C_AddOns and C_AddOns.GetNumAddOns or GetNumAddOns)()
		local info = C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo
		local list, total = {}, 0
		for i = 1, num do
			local ms = GetAddOnCPUUsage(i) or 0
			if ms > 0 then list[#list + 1] = { (info(i)), ms }; total = total + ms end
		end
		table.sort(list, function(a, b) return a[2] > b[2] end)
		print((L["|cff34c759made four Saga|r: CPU since /reload (%.0f s), total %.0f ms:"]):format(GetTime() - (madefour_saga_ReloadAt or 0), total))
		for i = 1, math.min(10, #list) do print(("  %d. %s  %.0f ms"):format(i, list[i][1], list[i][2])) end
	else
		print(L["|cff34c759made four Saga|r: /m4-saga einstellungen  – settings (also Shift-click on the minimap button)"])
		print(L["|cff34c759made four Saga|r: /m4-saga guide  – step window on / off;  /m4-saga skip / back  – step forward / back"])
		print(L["|cff34c759made four Saga|r: /m4-saga guides  – show and pick the active guides;  /m4-saga guides 2  – show guide 2"])
		print(L["|cff34c759made four Saga|r: /m4-saga neu  – ask the cloud for a new plan (the game reloads, the app tells you when it is done)"])
		print(L["|cff34c759made four Saga|r: /m4-saga karte  – route of the next steps on the world map on / off"])
		print(L["|cff34c759made four Saga|r: /m4-saga plaketten  – nameplates of friendly NPCs on / off (a symbol over the next NPC)"])
		print(L["|cff34c759made four Saga|r: /m4-saga session  – your game state as text"])
	end
end
