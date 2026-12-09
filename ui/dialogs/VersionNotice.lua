-- Is this addon out of date?
-- Two sources, the newer one wins:
--   1. made four Data (ns.Get("latest"), delivered by the made four app or an import): the latest version string; formerly made four Data.addon = { latest = "0.25.0" }
--      - the server's latest release, the reliable one
--   2. other players with the addon: on login and when a group forms, each sends its version over the hidden addon
--      channel (prefix "MFSAGA", to party / raid / guild); a newer one heard counts as the latest too
-- Out of date: a line in the chat at every login, and once per new version a dialog. Nothing is downloaded here - the
-- made four app app updates the addon.

local ADDON, ns = ...
local L = ns.L
local PREFIX = "MFSAGA"

local function meta(key)
	local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
	return get and get(ADDON, key)
end
local MINE = meta("Version") or "0"

-- "0.25.0" -> -1 / 0 / 1 against another version
local function cmp(a, b)
	local pa, pb = {}, {}
	for n in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
	for n in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
	for i = 1, math.max(#pa, #pb) do
		local x, y = pa[i] or 0, pb[i] or 0
		if x ~= y then return x < y and -1 or 1 end
	end
	return 0
end
ns.VersionCompare = cmp
ns.AddonVersion = MINE

local told = {}   -- versions already said this session
StaticPopupDialogs["MADEFOUR_SAGA_OUTDATED"] = {
	text = L["|cff34c759made four Saga|r is out of date.\n\nYou have %s, the current one is %s.\n\nStart the made four app - it updates the addon. Then restart WoW."],
	button1 = OKAY or "OK",
	timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

local function tell(latest, src)
	if not latest or cmp(MINE, latest) >= 0 or told[latest] then return end
	told[latest] = true
	print((L["|cff34c759made four Saga|r: |cffff4040Your version %s is out of date|r – the current one is %s%s. Start the made four app, it updates the addon."])
		:format(MINE, latest, src == "peer" and L[" (from another player)"] or ""))
	madefour_saga_db = madefour_saga_db or {}
	-- the dialog once per new version (the chat line at every login)
	if madefour_saga_db.outdatedShown ~= latest then
		madefour_saga_db.outdatedShown = latest
		StaticPopup_Show("MADEFOUR_SAGA_OUTDATED", MINE, latest)
	end
end

local function fromData()
	local latest = ns.Get("latest")
	if type(latest) ~= "string" then latest = nil end
	if latest then tell(latest, "data") end
end

-- the addon channel
local lastSent = {}
local function send(channel)
	if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
	if lastSent[channel] and GetTime() - lastSent[channel] < 60 then return end
	lastSent[channel] = GetTime()
	pcall(C_ChatInfo.SendAddonMessage, PREFIX, "V:" .. MINE, channel)
end
local function announce()
	if IsInRaid and IsInRaid() then send("RAID") elseif IsInGroup and IsInGroup() then send("PARTY") end
	if IsInGuild and IsInGuild() then send("GUILD") end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("CHAT_MSG_ADDON")
f:SetScript("OnEvent", function(_, ev, prefix, msg, _, sender)
	if ev == "PLAYER_LOGIN" then
		if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
		C_Timer.After(8, function() fromData(); announce() end)
	elseif ev == "GROUP_ROSTER_UPDATE" then
		C_Timer.After(2, announce)
	elseif ev == "CHAT_MSG_ADDON" and not (issecretvalue and (issecretvalue(prefix) or issecretvalue(msg) or issecretvalue(sender)))
		and prefix == PREFIX and type(msg) == "string" then   -- (secret in instances on this client)
		local v = msg:match("^V:([%d%.]+)$")
		if v and sender ~= UnitName("player") then
			if cmp(v, MINE) > 0 then tell(v, "peer")
			-- an older one in the group: our version back once, so it learns of the newer one too
			elseif cmp(v, MINE) < 0 then C_Timer.After(1, announce) end
		end
	end
end)
