-- ui/hud/QuestNav.lua: the guide's step as the first block of the quest list (ui/hud/QuestList.lua) - what to do and
-- the distance in the small top line, the quest, the NPC, the objectives, rate and < > as small buttons, the NPC's
-- portrait left of it. The texts are the step window's (ns.GuideView). QuestList hands over its frame and look (QN.env).
local ADDON, ns = ...
local L = ns.L

local QN = { env = nil, nav = nil }
ns.QuestNav = QN
local env   -- (set with QN.Init by QuestList.lua: frame(), openQuest, W, LINE_GAP, C_NORMAL, font)
function QN.Init(e) env = e; QN.env = e end

-- the step block ----------------------------------------------------------------------------------------------------
-- each line of text cut with "..." to fit width, so no line wraps
local measure
local function fitLines(el, text, width)
	if not text or text == "" or not width or width <= 0 then return text end
	if not measure then
		measure = UIParent:CreateFontString(nil, "BACKGROUND")
		measure:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100); measure:SetAlpha(0); measure:SetWordWrap(false)
	end
	local f, sz, fl = el:GetFont()
	if f then measure:SetFont(f, sz, fl or "") else measure:SetFontObject(el:GetFontObject()) end
	local function w(t)
		measure:SetText(t)
		return (measure.GetUnboundedStringWidth and measure:GetUnboundedStringWidth()) or measure:GetStringWidth() or 0
	end
	local out = {}
	for line in (text .. "\n"):gmatch("(.-)\n") do
		if w(line) > width then
			local body, tail = line:match("^(.-)(|r)$")
			body, tail = body or line, tail or ""
			local chars = {}
			for ch in body:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
			local lo, hi = 0, #chars
			while lo < hi do
				local mid = math.floor((lo + hi + 1) / 2)
				if w(table.concat(chars, "", 1, mid) .. "..." .. tail) <= width then lo = mid else hi = mid - 1 end
			end
			line = table.concat(chars, "", 1, lo) .. "..." .. tail
		end
		out[#out + 1] = line
	end
	return table.concat(out, "\n")
end
local NAV_ORDER = { { "head", 0 }, { "name", 3 }, { "who", 2 }, { "objs", 4 }, { "npc", 4 }, { "hint", 3 } }
local PORT, PORT_GAP = 64, 8   -- the NPC portrait left of the block (px), and the room to the text
local function portraitOn() return not ns.Setting or ns.Setting("navPortrait") ~= false end
-- the NPC as a model (the same as the floating window's, StepWindow.lua showPortrait): a creature the client has no data
-- of yet stays empty and is asked again after 2 s
local function setPortrait(n, id)
	local m = n.port.model
	local empty = not (m.GetModelFileID and m:GetModelFileID())
	if n.port.id ~= id or (empty and GetTime() - (n.port.at or 0) > 2) then
		n.port.id, n.port.at = id, GetTime()
		if m.ClearModel then m:ClearModel() end
		pcall(m.SetCreature, m, id)
		if m.SetPortraitZoom then m:SetPortraitZoom(0.65) end
		if m.SetCamDistanceScale then m:SetCamDistanceScale(1) end
	end
end
local function navButton(parent, w, h)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	return b
end
local function newNav()
	local n = CreateFrame("Button", nil, env.frame().content)
	n:SetWidth(env.W - 16)
	n:RegisterForClicks("LeftButtonUp")
	local function fs(fontName, indent, wrap)
		local t = n:CreateFontString(nil, "OVERLAY", fontName)
		t:SetJustifyH("LEFT"); t:SetWidth(env.W - 16 - (indent or 0)); t:SetWordWrap(wrap ~= false)
		t.indent = indent or 0
		return t
	end
	-- top line: what to do (gold, small) and the way still to go (white, right)
	n.dist = n:CreateFontString(nil, "OVERLAY", env.font("ObjectiveTrackerLineFont", "GameFontHighlightSmall"))
	n.dist:SetPoint("TOPRIGHT", 0, 0); n.dist:SetJustifyH("RIGHT")
	n.head = fs(env.font("ObjectiveTrackerLineFont", "GameFontNormalSmall"), 0, false)
	n.head:SetTextColor(1, 0.82, 0)
	n.head:SetPoint("RIGHT", n.dist, "LEFT", -6, 0)
	-- the quest: like the tracker's quest titles (gold), the rest as its objective lines (0.8 grey)
	n.name = fs(env.font("ObjectiveTrackerLineFont", "GameFontNormal"), 0)
	do local c = rawget(_G, "OBJECTIVE_TRACKER_BLOCK_HEADER_COLOR"); if c then n.name:SetTextColor(c.r, c.g, c.b) else n.name:SetTextColor(1, 0.82, 0) end end
	if n.name.SetMaxLines then n.name:SetMaxLines(2) end
	n.who = fs(env.font("ObjectiveTrackerLineFont", "GameFontHighlightSmall"), 0, false)
	n.who:SetTextColor(env.C_NORMAL[1], env.C_NORMAL[2], env.C_NORMAL[3])
	n.objs = fs(env.font("ObjectiveTrackerLineFont", "GameFontHighlightSmall"), 0)   -- (each line cut to fit: fitLines)
	n.objs:SetTextColor(env.C_NORMAL[1], env.C_NORMAL[2], env.C_NORMAL[3])
	if n.objs.SetSpacing then n.objs:SetSpacing(env.LINE_GAP) end
	n.npc = fs("GameFontDisableSmall", 0, false)
	n.npc:SetWidth(env.W - 16 - 96)
	n.hint = fs("GameFontRedSmall", 0)
	-- the NPC portrait: the model on the scene, no frame (the tracker has no ground either)
	local pf = CreateFrame("Frame", nil, n)
	pf:SetSize(PORT, PORT)
	pf:SetPoint("TOPLEFT", 0, 0)
	pf.model = CreateFrame("PlayerModel", nil, pf)
	pf.model:SetPoint("TOPLEFT", 2, -2)
	pf.model:SetPoint("BOTTOMRIGHT", -2, 2)
	pf:Hide()
	n.port = pf
	-- bottom right: rate, back, on (dim until the mouse is on them)
	local function arrow(dir, fn)
		local b = navButton(n, 16, 16)
		b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Up")
		b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Down")
		b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		b:SetAlpha(0.6)
		b:SetScript("OnEnter", function(self)
			self:SetAlpha(1)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:AddLine(dir == "Next" and L["Skip step"] or L["One step back"], 1, 1, 1)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(self) self:SetAlpha(0.6); GameTooltip:Hide() end)
		b:SetScript("OnClick", fn)
		return b
	end
	n.nextBtn = arrow("Next", function() if ns.GuideNav then ns.GuideNav.next() end end)
	n.prevBtn = arrow("Prev", function() if ns.GuideNav then ns.GuideNav.prev() end end)
	n.rateBtn = navButton(n, 50, 14)
	local rt = n.rateBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	rt:SetPoint("RIGHT"); rt:SetText(L["Rate"])
	n.rateBtn:SetFontString(rt)
	n.rateBtn:SetScript("OnEnter", function() rt:SetTextColor(1, 0.82, 0) end)
	n.rateBtn:SetScript("OnLeave", function() rt:SetTextColor(0.5, 0.5, 0.5) end)
	n.rateBtn:SetScript("OnClick", function(self) if ns.GuideNav then ns.GuideNav.rate(self) end end)
	-- "Bug": report that the quest or the guide's step is broken
	n.bugBtn = navButton(n, 22, 14)
	local bt = n.bugBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	bt:SetPoint("RIGHT"); bt:SetText("Bug")
	n.bugBtn:SetFontString(bt)
	n.bugBtn:SetScript("OnEnter", function(self)
		bt:SetTextColor(1, 0.3, 0.3)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine(L["Report a problem"], 1, 1, 1)
		GameTooltip:AddLine(L["Quest or guide step broken? Goes to the planner."], 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	n.bugBtn:SetScript("OnLeave", function() bt:SetTextColor(0.5, 0.5, 0.5); GameTooltip:Hide() end)
	n.bugBtn:SetScript("OnClick", function(self) if ns.ReportOpen then ns.ReportOpen(self:GetParent().q, "list") end end)
	n:SetScript("OnEnter", function(self)
		if not (self.q and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(self.q)) then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine(C_QuestLog.GetTitleForQuestID(self.q) or tostring(self.q), 1, 1, 1)
		GameTooltip:AddLine(L["Click: open in the quest log"], 0.5, 0.5, 0.5)
		GameTooltip:Show()
	end)
	n:SetScript("OnLeave", function() GameTooltip:Hide() end)
	n:SetScript("OnClick", function(self)
		local q = self.q
		if q then env.openQuest(q) end
	end)
	-- the distance follows every few frames; any other change of the step lays the list out again
	local acc = 0
	local function follow(self)
		local d = ns.GuideDist and ns.GuideDist() or ""
		if d ~= self.distText then self.distText = d; self.dist:SetText(d) end
		local v = ns.GuideView and ns.GuideView()
		local key = v and table.concat({ v.head, v.name, v.who, v.objs, v.npc, v.hint, tostring(v.rate), tostring(v.pid) }, "\031") or "off"
		if key ~= self.key then self.key = key; if self.onChange then self.onChange() end end
		if self.port:IsShown() and self.port.id then setPortrait(self, self.port.id) end   -- (an empty model asked again)
	end
	n:SetScript("OnUpdate", function(self, el)
		acc = acc + el
		if acc < 0.1 then return end
		acc = 0
		ns.Time("questlist:follow", follow, self)
	end)
	QN.nav = n
	return n
end

-- fills the step block and lays it out; returns its height. textOnly (in combat): the rows below hold secure
-- buttons and cannot move - the texts change, but the lines are held to what was laid out (the rest when the fight ends)
local function fillNav(v, textOnly)
	local n = QN.nav or newNav()
	n.q = v.q
	n.key = table.concat({ v.head, v.name, v.who, v.objs, v.npc, v.hint, tostring(v.rate), tostring(v.pid) }, "\031")
	n.distText = v.dist
	n.dist:SetText(v.dist)
	for _, e in ipairs(NAV_ORDER) do n[e[1]]:SetText(v[e[1]] or "") end
	n.objs:SetText(fitLines(n.objs, v.objs or "", n.objs:GetWidth()))
	n.rateBtn:SetShown(v.rate)
	n.bugBtn:SetShown(v.stepping or v.q ~= nil)
	n.nextBtn:SetShown(v.stepping); n.prevBtn:SetShown(v.stepping)
	if textOnly then
		-- the portrait only where the layout left room for it
		if n.portRoom and v.pid and portraitOn() then setPortrait(n, v.pid); n.port:Show() else n.port:Hide() end
		for _, e in ipairs(NAV_ORDER) do
			local el = n[e[1]]
			if el.SetMaxLines and el.lines then el:SetMaxLines(math.max(1, e[1] == "name" and math.min(2, el.lines) or el.lines)) end
		end
		return n.height or 0
	end
	-- top line: the action left of the distance (the distance takes what it needs)
	n.dist:SetWidth(0)
	local dw = (n.dist.GetUnboundedStringWidth and n.dist:GetUnboundedStringWidth()) or n.dist:GetStringWidth() or 0
	n.dist:SetWidth(math.min(110, dw + 2))
	-- the portrait left, the text column right of it
	local port = v.pid and portraitOn() and true or false
	n.portRoom = port
	if port then setPortrait(n, v.pid); n.port:Show() else n.port:Hide() end
	local px = port and (PORT + PORT_GAP) or 0
	n.head:ClearAllPoints()
	n.head:SetPoint("TOPLEFT", px, 0)
	n.head:SetPoint("RIGHT", n.dist, "LEFT", -6, 0)
	local h, prev = 0, nil
	for _, e in ipairs(NAV_ORDER) do
		local el, gap = n[e[1]], e[2]
		if e[1] ~= "head" then el:SetWidth(env.W - 16 - px - el.indent - (e[1] == "npc" and 96 or 0)) end
		if e[1] == "objs" then el:SetText(fitLines(el, v.objs or "", el:GetWidth() - 2)) end
		if el.SetMaxLines then el:SetMaxLines(e[1] == "name" and 2 or 0) end
		local shown = (el:GetText() or "") ~= ""
		el:SetShown(shown)
		el.lines = nil
		if shown then
			if prev then
				el:ClearAllPoints()
				el:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", el.indent - (prev.indent or 0), -gap)
				h = h + gap
			elseif e[1] ~= "head" then
				-- no action line (e.g. leaving a cave): the first line under the distance's line, if there is one
				local top = (n.dist:GetText() or "") ~= "" and 14 or 0
				el:ClearAllPoints()
				el:SetPoint("TOPLEFT", n, "TOPLEFT", px + el.indent, -top)
				h = h + top
			end
			if e[1] == "head" and (n.dist:GetText() or "") == "" then el:SetPoint("RIGHT", n, "RIGHT", 0, 0) end
			h = h + math.max(el:GetStringHeight() or 0, e[1] == "head" and 12 or 0)
			el.lines = el.GetNumLines and el:GetNumLines() or nil
			prev = el
		end
	end
	h = math.max(h, 12)
	-- (the text beside the portrait is mostly taller; else the block is as tall as the portrait)
	if port then h = math.max(h, PORT) end
	-- the buttons: on the dim time line, else a line of their own
	n.nextBtn:ClearAllPoints()
	if n.npc:IsShown() then
		n.nextBtn:SetPoint("RIGHT", n.npc, "RIGHT", 96, 0)
	else
		n.nextBtn:SetPoint("TOPRIGHT", n, "TOPRIGHT", 0, -h - 4)
		h = h + 20
	end
	n.prevBtn:ClearAllPoints(); n.prevBtn:SetPoint("RIGHT", n.nextBtn, "LEFT", -2, 0)
	n.rateBtn:ClearAllPoints(); n.rateBtn:SetPoint("RIGHT", n.prevBtn, "LEFT", -6, 0)
	n.bugBtn:ClearAllPoints(); n.bugBtn:SetPoint("RIGHT", n.rateBtn:IsShown() and n.rateBtn or n.prevBtn, "LEFT", -6, 0)
	n.height = math.floor(h + 2.5)
	n:SetHeight(n.height)
	return n.height
end

QN.New, QN.Fill = newNav, fillNav
