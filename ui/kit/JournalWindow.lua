-- ui/kit/JournalWindow.lua: a window in the look of Blizzard's Adventure Guide (the encounter journal): portrait frame,
-- a breadcrumb bar ("Home" > page > item), a search box top right, the content inset and the tabs at the bottom.
-- Same calls as NativeWindow, so a window can switch between both:
--   local w = ns.JournalWindow.New{ name = "frame_name", title = "Title", icon = "Interface\\Icons\\…", home = "Home" }
--   w:AddTab{ key = "dungeons", title = "Dungeons", build = function(page, w) … end, onShow = function(page, w) … end,
--     search = function(query, page, w) … end }   -- search: the box is shown on this tab and calls it on each change
--   w:SelectTab(key); w:Show(); w:Toggle(); w.frame
--   w:SetCrumbs({ { name = "Dungeon", onClick = fn } … })   -- the bar after "Home" (Home selects the current tab again)
-- Building blocks of the journal's instance list:
--   ns.JournalWindow.InstanceButton(parent) -> button with .bg (the dungeon picture), .name, .range, .status
--   ns.JournalWindow.TierBackground(texture)  the journal's Classic background on a texture
-- The parts are taken from the client where it has them (templates, atlases) - every one has a plain fallback.
local ADDON, ns = ...
local L = ns.L

local JW = {}
ns.JournalWindow = JW
JW.__index = JW

local EJTEX = "Interface\\EncounterJournal\\UI-EncounterJournalTextures"
-- (texture coordinates of the journal's instance button and name banner in EJTEX)
-- (the top 6 px left out: this client's file shows a strip of the next part there)
JW.BUTTON_UP = { 0.00195313, 0.34179688, 0.43457031, 0.52246094 }
JW.BUTTON_DOWN = { 0.00195313, 0.34179688, 0.33886719, 0.42675781 }
JW.BUTTON_HIGHLIGHT = { 0.34570313, 0.68554688, 0.33886719, 0.42675781 }
JW.NAME_BG = { 0.34570313, 0.84570313, 0.42871094, 0.49121094 }
JW.BUTTON_W, JW.BUTTON_H = 174, 96

local function try(objType, parent, template, name)
	local ok, f = pcall(CreateFrame, objType, name, parent, template)
	return ok and f or nil
end
local function hasAtlas(a)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(a) ~= nil
end
local function font(fs, ...)
	for i = 1, select("#", ...) do
		local name = select(i, ...)
		if rawget(_G, name) then fs:SetFontObject(name) return end
	end
end
JW.Font = font

function JW.TierBackground(tex)
	if hasAtlas("UI-EJ-Classic") then tex:SetAtlas("UI-EJ-Classic")
	else tex:SetTexture("Interface\\EncounterJournal\\UI-EJ-Classic") end
end

function JW.New(opts)
	-- (the pages use the profession list's templates: NativeWindow.Split)
	if not rawget(_G, "ProfessionsFrame") then
		local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
		if load then pcall(load, "Blizzard_Professions") end
	end
	local self = setmetatable({ tabs = {}, order = {}, tabButtons = {} }, JW)
	local f = try("Frame", UIParent, "PortraitFrameTemplate", opts.name)
		or try("Frame", UIParent, "ButtonFrameTemplate", opts.name) or CreateFrame("Frame", opts.name, UIParent)
	self.frame = f
	f:SetSize(opts.width or 800, opts.height or 496)   -- (the Adventure Guide's size)
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:Hide()
	if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
	if f.SetPortraitToAsset then pcall(f.SetPortraitToAsset, f, opts.icon)
	else
		local container = rawget(f, "PortraitContainer")
		local portrait = rawget(f, "portrait") or (type(container) == "table" and rawget(container, "portrait"))
		if type(portrait) == "table" and SetPortraitToTexture then pcall(SetPortraitToTexture, portrait, opts.icon) end
	end
	if f.SetTitle then pcall(f.SetTitle, f, opts.title or "")
	else
		local container = rawget(f, "TitleContainer")
		local title = rawget(f, "TitleText") or (type(container) == "table" and rawget(container, "TitleText"))
		if type(title) == "table" then title:SetText(opts.title or "") end
	end
	local own = rawget(f, "Inset")
	if type(own) == "table" then own:Hide() end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(fr) fr:StartMoving() end)
	f:SetScript("OnDragStop", function(fr) fr:StopMovingOrSizing() end)
	if opts.name and UISpecialFrames then tinsert(UISpecialFrames, opts.name) end
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)

	-- the content inset (as the journal's: 60 below the top)
	local inset = try("Frame", f, "InsetFrameTemplate") or CreateFrame("Frame", nil, f)
	inset:SetPoint("TOPLEFT", 4, -60)
	inset:SetPoint("BOTTOMRIGHT", -4, 5)
	self.inset = inset
	local area = CreateFrame("Frame", nil, inset)
	area:SetPoint("TOPLEFT", 3, -3)
	area:SetPoint("BOTTOMRIGHT", -3, 3)
	self.area = area

	-- the breadcrumb bar: Blizzard's NavBar where the client has it, else plain buttons
	self.homeName = opts.home or L["Home"]
	local nav = try("Frame", f, "NavBarTemplate")
	if nav and NavBar_Initialize and NavBar_AddButton and NavBar_Reset and rawget(nav, "home") then
		nav:SetSize(500, 34)
		nav:SetPoint("TOPLEFT", 61, -22)
		local ok = pcall(NavBar_Initialize, nav, "NavButtonTemplate",
			{ name = self.homeName, OnClick = function() self:Home() end }, nav.home, nav.overflow)
		if ok then
			self.nav = nav
			-- (the Home button is made for "Home": as wide as the text in this language)
			local home = rawget(nav, "home")
			local text = type(home) == "table" and (rawget(home, "text") or (home.GetFontString and home:GetFontString()))
			if type(text) == "table" and text.GetStringWidth then
				pcall(home.SetWidth, home, math.max(home:GetWidth() or 0, (text:GetStringWidth() or 0) + 36))
			end
		else
			nav:Hide()
		end
	elseif nav then
		nav:Hide()
	end
	if not self.nav then
		local bar = CreateFrame("Frame", nil, f)
		bar:SetPoint("TOPLEFT", 64, -30)
		bar:SetSize(500, 22)
		bar.buttons = {}
		self.plainNav = bar
	end

	-- the search box top right (shown on tabs with a search)
	local sb = try("EditBox", f, "SearchBoxTemplate")
	if sb then
		sb:SetSize(210, 20)
		sb:SetPoint("TOPRIGHT", -10, -32)
		sb:SetAutoFocus(false)
		sb:HookScript("OnTextChanged", function(edit)
			local tab = self.current and self.tabs[self.current]
			if tab and tab.def.search and tab.page then ns.Safe(tab.def.search, (edit:GetText() or ""):lower(), tab.page, self) end
		end)
		sb:Hide()
		self.search = sb
	end
	return self
end

-- the bar after "Home"
local function plainCrumbs(self, list)
	local bar = self.plainNav
	local items = { { name = self.homeName, onClick = function() self:Home() end } }
	for _, c in ipairs(list or {}) do items[#items + 1] = c end
	for i, c in ipairs(items) do
		local b = bar.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, bar)
			b:SetHeight(22)
			b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			b.text:SetPoint("LEFT", 0, 0)
			b:SetFontString(b.text)
			b:SetHighlightFontObject("GameFontHighlight")
			b.sep = bar:CreateFontString(nil, "OVERLAY", "GameFontDisable")
			b.sep:SetText(">")
			bar.buttons[i] = b
		end
		b:ClearAllPoints()
		if i == 1 then b:SetPoint("LEFT", bar, "LEFT", 0, 0)
		else b:SetPoint("LEFT", bar.buttons[i - 1].sep, "RIGHT", 6, 0) end
		b.text:SetText(c.name)
		b:SetWidth((b.text:GetStringWidth() or 40) + 2)
		b.sep:ClearAllPoints()
		b.sep:SetPoint("LEFT", b, "RIGHT", 6, 0)
		b.sep:SetShown(i < #items)
		b:SetScript("OnClick", function() if c.onClick then c.onClick() end end)
		b:Show()
	end
	for i = #items + 1, #bar.buttons do bar.buttons[i]:Hide(); bar.buttons[i].sep:Hide() end
end

function JW:SetCrumbs(list)
	if self.nav then
		pcall(NavBar_Reset, self.nav)
		for _, c in ipairs(list or {}) do
			pcall(NavBar_AddButton, self.nav, { name = c.name, OnClick = function() if c.onClick then c.onClick() end end })
		end
	elseif self.plainNav then
		plainCrumbs(self, list)
	end
end

-- "Home": the current tab from its start (its def.home), the bar back to Home only
function JW:Home()
	self:SetCrumbs({})
	local tab = self.current and self.tabs[self.current]
	if tab and tab.def.home and tab.page then ns.Safe(tab.def.home, tab.page, self) end
end

-- a tab at the bottom and its page (built on first selection)
function JW:AddTab(def)
	local f = self.frame
	local i = #self.order + 1
	local t = try("Button", f, "PanelTabButtonTemplate", f:GetName() and (f:GetName() .. "Tab" .. i) or nil)
	if t then
		t:SetID(i)
		t:SetText(def.title)
		if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, t, 0) end
		t:ClearAllPoints()
		if i == 1 then t:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 11, 2)
		else t:SetPoint("LEFT", self.tabButtons[i - 1], "RIGHT", 3, 0) end
		t:SetScript("OnClick", function()
			if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB) end
			self:SelectTab(def.key)
		end)
		self.tabButtons[i] = t
		f.Tabs = self.tabButtons
		if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, f, i) end
	end
	self.tabs[def.key] = { def = def, button = t, id = i }
	self.order[i] = def.key
end

function JW:SelectTab(key)
	local tab = self.tabs[key]
	if not tab then return end
	for k, other in pairs(self.tabs) do
		if other.page then other.page:SetShown(k == key) end
	end
	if PanelTemplates_SetTab then pcall(PanelTemplates_SetTab, self.frame, tab.id) end
	if not tab.page then
		tab.page = CreateFrame("Frame", nil, self.area)
		tab.page:SetAllPoints(self.area)
		if tab.def.build then ns.Safe(tab.def.build, tab.page, self) end
	end
	tab.page:Show()
	self.current = key
	if self.search then
		self.search:SetShown(tab.def.search and true or false)
		if self.search:GetText() ~= "" then self.search:SetText("") end
	end
	self:SetCrumbs({})
	if tab.def.onShow then ns.Safe(tab.def.onShow, tab.page, self) end
end

function JW:Show()
	self.frame:Show()
	self.frame:Raise()
	if not self.current and self.order[1] then self:SelectTab(self.order[1]) end
end

function JW:Toggle()
	if self.frame:IsShown() then self.frame:Hide() else self:Show() end
end

-- the journal's instance button: picture, name at the top (QuestTitleFontBlackShadow), a line bottom left and right
function JW.InstanceButton(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(JW.BUTTON_W, JW.BUTTON_H)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	local function frameTex(layerTex, c)
		layerTex:SetTexture(EJTEX)
		layerTex:SetTexCoord(c[1], c[2], c[3], c[4])
		layerTex:SetAllPoints()
	end
	b:SetNormalTexture(EJTEX); frameTex(b:GetNormalTexture(), JW.BUTTON_UP)
	b:SetPushedTexture(EJTEX); frameTex(b:GetPushedTexture(), JW.BUTTON_DOWN)
	b:SetHighlightTexture(EJTEX, "ADD"); frameTex(b:GetHighlightTexture(), JW.BUTTON_HIGHLIGHT)
	b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	font(b.name, "QuestTitleFontBlackShadow", "QuestFont_Large")
	b.name:SetWidth(150)
	b.name:SetPoint("TOP", 0, -15)
	b.range = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	b.range:SetPoint("BOTTOMLEFT", 7, 7)
	b.range:SetJustifyH("LEFT")
	b.status = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	b.status:SetPoint("BOTTOMRIGHT", -8, 8)
	b.status:SetJustifyH("RIGHT")
	return b
end

-- the name banner of the journal's instance page (behind a big title)
function JW.NameBanner(parent)
	local t = parent:CreateTexture(nil, "ARTWORK")
	t:SetTexture(EJTEX)
	local c = JW.NAME_BG
	t:SetTexCoord(c[1], c[2], c[3], c[4])
	t:SetSize(256, 64)
	return t
end
