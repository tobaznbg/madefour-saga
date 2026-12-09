-- sense/Kills.lua: a mob the player fought died - fires "kill" (npc id). For the collect step (the nearest spawn
-- place counts as visited) and the dungeon run. Without the combat log (forbidden to addons on Forever): a hostile
-- unit the player was in combat with (target, mouseover, nameplates) whose health shows it dead, not tapped by others.
-- Secret values (the client hides some in fights) are never compared. Off in raids, battlegrounds and arenas.
local _, ns = ...

local engaged, n = {}, 0   -- guid -> true while fought, false once counted
local quiet = false

local function secret(v) return issecretvalue ~= nil and v ~= nil and issecretvalue(v) end
local function npcID(guid)
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

local function onHealth(unit)
	if quiet or not unit then return end
	if not (unit == "target" or unit == "mouseover" or unit:sub(1, 9) == "nameplate") then return end
	local g = UnitGUID(unit)
	if not g or secret(g) or engaged[g] == false then return end
	local dead = UnitIsDead(unit)
	if secret(dead) then return end
	if dead then
		if engaged[g] then
			local tapped = UnitIsTapDenied(unit)
			if not secret(tapped) and not tapped then
				engaged[g] = false
				local id = npcID(g)
				if id then ns.Fire("kill", id) end
			end
		end
	else
		local hostile, threat = UnitCanAttack("player", unit), UnitThreatSituation("player", unit)
		if UnitAffectingCombat("player") and not secret(hostile) and hostile and threat ~= nil and not secret(threat) then
			if engaged[g] == nil then n = n + 1 end
			engaged[g] = true
		end
	end
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "UNIT_HEALTH", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do pcall(f.RegisterEvent, f, e) end
f:SetScript("OnEvent", function(_, event, unit)
	if event == "UNIT_HEALTH" then onHealth(unit)
	elseif event == "PLAYER_REGEN_ENABLED" then
		-- a moment after the fight: what was fought and did not die is forgotten (a kill shows right after)
		C_Timer.After(5, function() if not UnitAffectingCombat("player") and n > 200 then wipe(engaged); n = 0 end end)
	else
		local inside, kind = IsInInstance()
		quiet = (inside and (kind == "raid" or kind == "pvp" or kind == "arena")) and true or false
	end
end)
