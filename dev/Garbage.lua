-- dev/Garbage.lua (development only): /m4-saga dev garbage - an overlay of what Saga costs while playing, made to be
-- screenshotted. Per measured part (ns.Time): the garbage it creates (KB/s; new Lua objects that are dropped again
-- and make the memory climb until a collection, felt as a hitch), calls per second, KB and ms per call, the worst
-- call - all over the last WINDOW seconds. Above: Saga's memory (now, low and high in the window), how fast it really
-- rises against what the measured parts explain (the rest comes from unmeasured code), and the whole Lua memory.
-- "Reset" starts the window anew. Position and shown state are kept (madefour_saga_db.devOverlay).
-- /m4-saga dev garbage reset - the same from the chat.
local ADDON, ns = ...

local WINDOW, EVERY, ROWS, ROW_H = 60, 2, 14, 14
local COLS = {
	{ "part", 150, "LEFT" }, { "KB/s", 62, "RIGHT" }, { "calls/s", 58, "RIGHT" }, { "KB/call", 62, "RIGHT" },
	{ "ms/call", 58, "RIGHT" }, { "ms max", 58, "RIGHT" },
}
local panel, head1, head2, head3, colHead, rows, ticker = nil, nil, nil, nil, {}, {}, nil
local MEM_EVERY, memAt = 30, nil
local hist = {}   -- { t, fn = { name -> { kb, n, ms } }, mem = Saga KB, lua = all Lua KB }

local function saved()
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.devOverlay = madefour_saga_db.devOverlay or {}
	return madefour_saga_db.devOverlay
end

local function snapshot()
	local p = madefour_saga_db and madefour_saga_db.perf
	local fn = {}
	for name, f in pairs(p and p.fn or {}) do fn[name] = { kb = f.kb or 0, n = f.n or 0, ms = f.total or 0, max = f.max or 0 } end
	-- (UpdateAddOnMemoryUsage walks every addon's memory - with a few hundred MB of Lua it stalls the game for 100 ms
	-- and more, and the client's profiler counts that as Saga's time: so only every MEM_EVERY seconds, Saga's figure in
	-- between is the last one read)
	if UpdateAddOnMemoryUsage and (not memAt or GetTime() - memAt >= MEM_EVERY) then
		memAt = GetTime()
		pcall(UpdateAddOnMemoryUsage)
	end
	return { t = GetTime(), fn = fn, mem = GetAddOnMemoryUsage and GetAddOnMemoryUsage(ADDON) or 0, lua = collectgarbage("count") }
end

local function mb(kb) return kb >= 1024 and ("%.1f MB"):format(kb / 1024) or ("%.0f KB"):format(kb) end
local function heat(kbs)   -- red / yellow / green by garbage per second
	if kbs >= 20 then return "|cffff5a4a" elseif kbs >= 5 then return "|cffffd100" end
	return "|cff34c759"
end

-- how fast a memory figure rises: only the rising intervals count (a collection in between drops it)
local function rise(key)
	local up, secs = 0, 0
	for i = 2, #hist do
		local d = hist[i][key] - hist[i - 1][key]
		if d > 0 then up, secs = up + d, secs + (hist[i].t - hist[i - 1].t) end
	end
	return secs > 0 and up / secs or 0
end

local function refresh()
	local now = snapshot()
	hist[#hist + 1] = now
	while #hist > 2 and now.t - hist[2].t >= WINDOW do table.remove(hist, 1) end
	local first = hist[1]
	local secs = math.max(1, now.t - first.t)
	local list, measured = {}, 0
	for name, v in pairs(now.fn) do
		local b = first.fn[name] or { kb = 0, n = 0, ms = 0 }
		if v.n < b.n then b = { kb = 0, n = 0, ms = 0 } end   -- (counted anew since the first look)
		local n = v.n - b.n
		if n > 0 then
			local kb = v.kb - b.kb
			list[#list + 1] = { name = name, kbs = kb / secs, cps = n / secs, kbc = kb / n, msc = (v.ms - b.ms) / n, max = v.max }
			measured = measured + kb
		end
	end
	table.sort(list, function(a, b) return a.kbs > b.kbs end)
	local lo, hi = math.huge, 0
	for _, h in ipairs(hist) do lo, hi = math.min(lo, h.mem), math.max(hi, h.mem) end
	local real, explained = rise("mem"), measured / secs
	head2:SetText(("Saga %s  |cff8e8e93(low %s · high %s in %d s)|r    all Lua %s"):format(mb(now.mem), mb(lo), mb(hi),
		math.floor(secs + 0.5), mb(now.lua)))
	local trust = ns.GeoState and ns.GeoState()
	head3:SetText(("rises %s%.1f KB/s|r  ·  measured parts %.1f KB/s  ·  unmeasured %.1f KB/s  ·  all Lua rises %.0f KB/s  ·  position %s")
		:format(heat(real), real, explained, math.max(0, real - explained), rise("lua"),
			trust == true and "|cff34c759UnitPosition|r" or trust == false and "|cffff5a4amap (no match)|r" or "map (checking)"))
	for i = 1, ROWS do
		local r, v = rows[i], list[i]
		if v then
			r[1]:SetText(v.name)
			r[2]:SetText(heat(v.kbs) .. ("%.2f"):format(v.kbs) .. "|r")
			r[3]:SetText(("%.1f"):format(v.cps))
			r[4]:SetText(("%.2f"):format(v.kbc))
			r[5]:SetText(("%.3f"):format(v.msc))
			r[6]:SetText(("%.1f"):format(v.max))
			for c = 1, #COLS do r[c]:Show() end
		else
			for c = 1, #COLS do r[c]:Hide() end
		end
	end
	local shown = math.min(ROWS, #list)
	panel:SetHeight(84 + math.max(1, shown) * ROW_H + 10)
end

local function reset()
	hist = {}
	if panel and panel:IsShown() then refresh() end
end

local function build()
	panel = CreateFrame("Frame", "madefour_saga_devoverlay", UIParent, "BackdropTemplate")
	local w = 24
	for _, c in ipairs(COLS) do w = w + c[2] end
	panel:SetSize(w, 200)
	panel:SetFrameStrata("MEDIUM")
	panel:SetClampedToScreen(true)
	panel:SetMovable(true); panel:EnableMouse(true); panel:RegisterForDrag("LeftButton")
	if panel.SetBackdrop then
		panel:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
			edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		panel:SetBackdropColor(0.03, 0.03, 0.05, 0.9)
		panel:SetBackdropBorderColor(0.4, 0.4, 0.45, 0.9)
	end
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local p, _, rp, x, y = self:GetPoint()
		saved().pos = { p, rp, x, y }
	end)
	local pos = saved().pos
	if pos then panel:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else panel:SetPoint("CENTER", 0, 120) end

	head1 = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	head1:SetPoint("TOPLEFT", 12, -10)
	head1:SetText("|cff34c759made four Saga|r  ·  dev memory  |cff8e8e93(" .. (ns.VERSION or "") .. ")|r")
	local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
	close:SetSize(22, 22); close:SetPoint("TOPRIGHT", -3, -3)
	close:SetScript("OnClick", function() panel:Hide(); saved().shown = nil end)
	local rb = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	rb:SetSize(64, 20); rb:SetPoint("RIGHT", close, "LEFT", -2, 0); rb:SetText("Reset")
	rb:SetScript("OnClick", reset)
	head2 = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	head2:SetPoint("TOPLEFT", 12, -32); head2:SetJustifyH("LEFT")
	head3 = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	head3:SetPoint("TOPLEFT", 12, -47); head3:SetJustifyH("LEFT")

	local x = 12
	local line = panel:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(0.5, 0.5, 0.55, 0.5); line:SetHeight(1)
	line:SetPoint("TOPLEFT", 12, -80); line:SetPoint("TOPRIGHT", -12, -80)
	for c, col in ipairs(COLS) do
		local h = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		h:SetPoint("TOPLEFT", x, -66); h:SetWidth(col[2] - 4); h:SetJustifyH(col[3]); h:SetText(col[1])
		colHead[c] = h
		for i = 1, ROWS do
			rows[i] = rows[i] or {}
			local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetPoint("TOPLEFT", x, -84 - (i - 1) * ROW_H); fs:SetWidth(col[2] - 4); fs:SetJustifyH(col[3])
			fs:SetWordWrap(false)
			rows[i][c] = fs
		end
		x = x + col[2]
	end
	panel:SetScript("OnShow", function()
		refresh()
		ticker = ticker or C_Timer.NewTicker(EVERY, function() if panel:IsShown() then refresh() end end)
	end)
	panel:SetScript("OnHide", function() if ticker then ticker:Cancel(); ticker = nil end end)
	panel:Hide()
end

local function toggle(on)
	if not panel then build() end
	if on == nil then on = not panel:IsShown() end
	if on then panel:Show(); saved().shown = true else panel:Hide(); saved().shown = nil end
end

ns.DevCommand("garbage", "overlay: what Saga costs while playing (garbage KB/s, calls, ms per part); 'reset' starts anew", function(arg)
	if arg == "reset" then reset(); print("|cff34c759made four Saga|r: garbage window reset") return end
	toggle()
end)

-- shown again after /reload when it was open
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function() if madefour_saga_db and madefour_saga_db.devOverlay and madefour_saga_db.devOverlay.shown then toggle(true) end end)
