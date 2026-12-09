-- sense/Flight.lua: the flight under way, for the step window ("5:19 / 8:02"): where it goes, seconds since take-off,
-- and how long this route took the last time (kept per route in madefour_saga_db.flightTimes). Fires "landed".
local _, ns = ...

local from, to, startAt, ticker

local function nodeName(slot)
	return TaxiNodeName and TaxiNodeName(slot) or nil
end

local f = CreateFrame("Frame")
f:RegisterEvent("TAXIMAP_OPENED")
f:SetScript("OnEvent", function()
	from = nil
	local n = NumTaxiNodes and NumTaxiNodes() or 0
	for i = 1, n do
		if TaxiNodeGetType and TaxiNodeGetType(i) == "CURRENT" then from = nodeName(i) end
	end
end)

local function watch()
	if UnitOnTaxi("player") then
		startAt = startAt or GetTime()
		return
	end
	if startAt then   -- landed
		local d = math.floor(GetTime() - startAt + 0.5)
		if from and to and d > 5 then
			madefour_saga_db.flightTimes = madefour_saga_db.flightTimes or {}
			madefour_saga_db.flightTimes[from .. " > " .. to] = d
		end
		ns.Fire("landed", from, to)
		from, to, startAt = nil, nil, nil
		if ticker then ticker:Cancel(); ticker = nil end
	elseif ticker and ticker.waited and ticker.waited > 10 then   -- (never took off)
		ticker:Cancel(); ticker = nil
	elseif ticker then
		ticker.waited = (ticker.waited or 0) + 1
	end
end

if TakeTaxiNode then
	hooksecurefunc("TakeTaxiNode", function(slot)
		to = nodeName(slot)
		if ticker then ticker:Cancel() end
		ticker = C_Timer.NewTicker(1, watch)
	end)
end

-- a hearthstone or Astral Recall cast: the guide passes its hearth step (logic/Progress.lua onHearth)
local HEARTH_SPELLS = { [8690] = true, [556] = true }
local hf = CreateFrame("Frame")
hf:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
hf:SetScript("OnEvent", function(_, _, _, _, spellID)
	if issecretvalue and spellID ~= nil and issecretvalue(spellID) then return end
	if HEARTH_SPELLS[spellID] then ns.Fire("hearth") end
end)

-- the flight under way: seconds since take-off, the known duration of this route (nil if never flown), where to
function ns.Flight()
	if not startAt then return nil end
	local known = from and to and madefour_saga_db.flightTimes and madefour_saga_db.flightTimes[from .. " > " .. to]
	return GetTime() - startAt, known, to
end
