-- logic/XpRate.lua: XP per hour of this login.
--   ns.XpRate.Update() -> XP gained since the last call (call on PLAYER_XP_UPDATE)   ns.XpRate.Rate() -> XP/h or nil
--   ns.XpRate.GroupDigits(n) -> "12.345"
local _, ns = ...
local X = {}
ns.XpRate = X

-- XP gained (kills, quests, all) over the last XP_WINDOW seconds of this login; the rate counts from the first
-- gain seen, so it is not diluted by the minutes before. ETA = XP to the next level / rate.
local XP_WINDOW = 1800
local xpGains, xpPrev, xpPrevMax, xpPrevLvl, xpSince = {}, nil, nil, nil, nil
local function onXPUpdate()
	local xp, mx, lvl = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
	if not mx or mx == 0 then return end
	local d
	if xpPrev then
		d = (lvl > xpPrevLvl) and ((xpPrevMax - xpPrev) + xp) or (xp - xpPrev)
		if d > 0 then
			local now = GetTime()
			xpSince = xpSince or now
			xpGains[#xpGains + 1] = { now, d }
		end
	end
	xpPrev, xpPrevMax, xpPrevLvl = xp, mx, lvl
	return d
end
local function xpRate()
	local now = GetTime()
	while xpGains[1] and now - xpGains[1][1] > XP_WINDOW do table.remove(xpGains, 1) end
	if not xpSince then return end
	local span = math.min(XP_WINDOW, now - xpSince)
	if span < 120 then return end   -- too soon for a number
	local sum = 0
	for _, g in ipairs(xpGains) do sum = sum + g[2] end
	return sum / span * 3600
end
local function groupDigits(n)
	local s = tostring(math.floor(n + 0.5))
	return (s:reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", ""))
end

X.Update, X.Rate, X.GroupDigits = onXPUpdate, xpRate, groupDigits
