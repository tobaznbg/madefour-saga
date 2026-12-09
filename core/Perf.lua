-- core/Perf.lua: Saga's own lag recorder (ns.Time around the handlers) and ns.InCave. (The map dump moved to made four
-- Recorder: /m4-recorder dev maps.)

local ADDON, ns = ...

-- Lag recorder (read-only): every frame that takes longer than HITCH seconds is kept with time, length, zone and
-- how much of it was this addon's own code (ns.Time wraps the handlers of the other files). Per handler: calls,
-- total and longest time. All in madefour_saga_db.perf for this session only (reset at login), written on
-- /reload or logout, so it can be read from the SavedVariables file without any command.
local HITCH, LOADING, KEEP, SAGA_MS = 0.04, 5, 300, 5
-- (also every frame in which the client's profiler counts SAGA_MS or more for Saga, whatever the frame's length: so
-- short stutters of Saga's own show up, also from code ns.Time does not wrap)
local perf, frameMs, frameWho = nil, 0, {}

local function perfDB()
	if not perf then
		madefour_saga_db = madefour_saga_db or {}
		perf = { since = date("%Y-%m-%d %H:%M:%S"), frames = 0, hitches = {}, fn = {} }
		madefour_saga_db.perf = perf
	end
	return perf
end

-- per handler also the memory it takes (KB of new Lua objects - garbage once dropped; a collection inside the call
-- makes the difference negative, then it does not count)
-- (measured parts may sit inside each other: only the outermost one counts for the frame's own time)
local gcCount, depth = collectgarbage, 0
function ns.Time(name, fn, ...)
	local kb0 = gcCount("count")
	local t0 = debugprofilestop()
	depth = depth + 1
	fn(...)
	depth = depth - 1
	local ms = debugprofilestop() - t0
	local kb = gcCount("count") - kb0
	local p = perfDB()
	local f = p.fn[name]
	if not f then f = { n = 0, total = 0, max = 0, kb = 0 }; p.fn[name] = f end
	if kb > 0 then f.kb = (f.kb or 0) + kb end
	f.n, f.total = f.n + 1, f.total + ms
	if ms > f.max then f.max = ms end
	if depth == 0 then frameMs = frameMs + ms end
	if ms >= 1 then frameWho[name] = (frameWho[name] or 0) + ms end
end

-- the same for a part whose answer is needed (up to four values come back)
function ns.TimeR(name, fn, ...)
	local kb0 = gcCount("count")
	local t0 = debugprofilestop()
	depth = depth + 1
	local a, b, c, d = fn(...)
	depth = depth - 1
	local ms = debugprofilestop() - t0
	local kb = gcCount("count") - kb0
	local f = perfDB().fn[name]
	if not f then f = { n = 0, total = 0, max = 0, kb = 0 }; perfDB().fn[name] = f end
	if kb > 0 then f.kb = (f.kb or 0) + kb end
	f.n, f.total = f.n + 1, f.total + ms
	if ms > f.max then f.max = ms end
	return a, b, c, d
end

-- the speed can be a secret value (Midnight-style restrictions): no comparison then
local function moving()
	local v = GetUnitSpeed("player")
	if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
	return v > 0 or nil
end

-- this session's numbers only: the ones of the last session (read from the SavedVariables file) are dropped when the
-- saved variables arrive, before anything reads them
local reset = CreateFrame("Frame")
reset:RegisterEvent("ADDON_LOADED")
reset:SetScript("OnEvent", function(self, _, name)
	if name ~= ADDON then return end
	self:UnregisterEvent("ADDON_LOADED")
	perf = nil
	if type(madefour_saga_db) == "table" then madefour_saga_db.perf = nil end
	perfDB().loadedAt = GetTime()   -- (the first seconds after loading are left out: loading stalls anyway)
end)

-- what the client's own profiler counts as Saga's time in this frame and at most since loading (it measures all of
-- Saga's code, also the parts ns.Time does not wrap): "last / peak" in ms, nil without the profiler
local function profiled()
	local P, M = C_AddOnProfiler, Enum and Enum.AddOnProfilerMetric
	if not (P and M and P.GetAddOnMetric and M.LastTime and M.PeakTime) then return nil end
	local ok, last, peak = pcall(function() return P.GetAddOnMetric(ADDON, M.LastTime), P.GetAddOnMetric(ADDON, M.PeakTime) end)
	if not ok then return nil end
	return ("%.1f / %.0f"):format(last or 0, peak or 0)
end

local hf = CreateFrame("Frame")
hf:SetScript("OnUpdate", function(_, elapsed)
	local p = perfDB()
	p.frames = p.frames + 1
	local P, M = C_AddOnProfiler, Enum and Enum.AddOnProfilerMetric
	local last = P and M and M.LastTime and P.GetAddOnMetric and P.GetAddOnMetric(ADDON, M.LastTime) or 0
	if (elapsed > HITCH or last >= SAGA_MS) and elapsed < LOADING and GetTime() > (p.loadedAt or 0) + 10 then
		local who = {}
		for name, ms in pairs(frameWho) do who[#who + 1] = ("%s %.0f"):format(name, ms) end
		local h = p.hitches
		h[#h + 1] = { at = date("%H:%M:%S"), sagaMs = math.floor(last * 10) / 10, t = math.floor(GetTime() * 10) / 10, ms = math.floor(elapsed * 1000),
			ours = math.floor(frameMs * 10) / 10, who = #who > 0 and table.concat(who, ", ") or nil,
			zone = GetZoneText(), combat = InCombatLockdown() or nil, moving = moving(), saga = profiled() }
		if #h > KEEP then table.remove(h, 1) end
	end
	frameMs, depth = 0, 0   -- (a handler that errored left depth up)
	if next(frameWho) then wipe(frameWho) end
end)

function ns.InCave()
	return IsIndoors() and not IsResting() and not IsInInstance()
end
