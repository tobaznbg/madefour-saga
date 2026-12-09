-- ui/menu/Settings.lua: the player's choices, kept in madefour_saga_db.settings, and their page in the game's options.
--   ns.Setting(key) -> value (the default when never set); ns.SetSetting(key, value) saves it and fires "settings"
--   (ns.On("settings", fn(key, value))); ns.OpenSettings() opens the page.
local ADDON, ns = ...
local L = ns.L

-- every option with its default; a section groups them under a gold heading
local SECTIONS = {
	{ title = L["Immersion"], options = {
		{ key = "plateChance", default = false, label = L["Show the drop chance on nameplates"],
		  tip = L["Shows next to the bag symbol over a mob how often it drops the quest item (in percent)."] },
		{ key = "caveNoRoute", default = true, label = L["No guidance in quest caves"],
		  tip = L["If a quest is in a cave or you just come from one, the guide shows no line, arrow or distance there - you find the way yourself. Caves you only pass through are guided as usual."] },
		{ key = "miniGivers", default = true, label = L["Gold ring on the minimap for the plan's quest givers"],
		  tip = L["A gold ring around the ! of the quest givers whose quest the plan wants you to take now (until the next flight / hearthstone). Blizzard's ! itself cannot be changed."] },
		{ key = "lootSparkle", default = true, label = L["Let quest items sparkle"],
		  tip = L["Turns on the game's sparkle effect for lootable quest objects. It only shows without outline mode, so the outline is turned off (no outline on mouse-over, no highlight of your own character). Takes effect after restarting the game. Off: outline back to high, sparkle off - also after a restart."] },
	} },
	{ title = L["Quest list"], options = {
		{ key = "questList", default = true, label = L["Own quest list instead of Blizzard's objective tracker"],
		  tip = L["Shows the quests sorted by the plan (Now, Ready to turn in, Open, Not in the plan, Group & dungeon) in the style of Blizzard's objective tracker and hides Blizzard's tracker. Off: Blizzard's list comes back."] },
		{ key = "navPortrait", default = true, label = L["NPC picture in the quest list"],
		  tip = L["Shows a small picture of the NPC on the left of the quest list's Now entry (quest giver, turn-in NPC or the objective's mob)."] },
		{ key = "navWindow", default = true, label = L["Navigator above the quest list"],
		  tip = L["Shows the current step in the navigator with an NPC portrait, docked above the quest list (with the own quest list off: free to move). Off: the step shows as the Now entry in the quest list."] },
	} },
}
local DEFAULT = {}
for _, sec in ipairs(SECTIONS) do for _, o in ipairs(sec.options) do DEFAULT[o.key] = o.default end end

local function db()
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.settings = madefour_saga_db.settings or {}
	return madefour_saga_db.settings
end

function ns.Setting(key)
	local v = db()[key]
	if v == nil then return DEFAULT[key] end
	return v
end

function ns.SetSetting(key, value)
	db()[key] = value
	if ns.Fire then ns.Fire("settings", key, value) end
end

-- the page in the game's own options (Options › AddOns › made four Saga), in the look of the other made four addons:
-- what Saga does, then the sections, each checkbox with a grey line saying what it does. /m4-saga einstellungen and
-- Shift+click on the minimap button open it.
local NAME = "made four Saga"
local TEXT_W = 560
local category

local function build()
	local p = CreateFrame("Frame")
	p.name = NAME
	local items = {}   -- { region, x, gapBefore, height() } laid out top to bottom (layout)
	local function add(region, x, gap, h) items[#items + 1] = { r = region, x = x, gap = gap, h = h } return region end
	local function text(font, w)
		local s = p:CreateFontString(nil, "OVERLAY", font)
		if w then s:SetWidth(w); s:SetJustifyH("LEFT"); s:SetSpacing(3) end
		return s
	end
	local title = add(text("GameFontHighlightHuge"), 20, 14)
	if not title:GetFont() then title:SetFontObject("GameFontNormalLarge") end
	title:SetText(NAME)
	local about = add(text("GameFontHighlight", TEXT_W), 20, 12)
	about:SetText(L["Saga guides you through your plan step by step – arrow, distance, quest list and map. The plan comes through made four Data: from the app, or as text by import."])

	local function row(x, gap, label, desc)
		local holder = CreateFrame("Frame", nil, p)
		holder:SetSize(TEXT_W, 10)
		local cb = CreateFrame("CheckButton", nil, holder, "UICheckButtonTemplate")
		cb:SetPoint("TOPLEFT", 0, 4)
		cb:SetSize(26, 26)
		local l = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		l:SetPoint("TOPLEFT", 32, 0); l:SetText(label)
		local d = holder:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		d:SetPoint("TOPLEFT", l, "BOTTOMLEFT", 0, -3); d:SetWidth(TEXT_W - x - 40); d:SetJustifyH("LEFT"); d:SetText(desc)
		add(holder, x, gap, function() return math.max(22, (l:GetStringHeight() or 12) + 3 + (d:GetStringHeight() or 10)) end)
		return cb
	end

	local boxes = {}
	for _, sec in ipairs(SECTIONS) do
		local h = add(text("GameFontNormal"), 20, 22)
		h:SetText(sec.title)
		local rule = p:CreateTexture(nil, "ARTWORK"); rule:SetColorTexture(1, 1, 1, 0.1); rule:SetSize(TEXT_W - 160, 1)
		rule:SetPoint("LEFT", h, "RIGHT", 10, 0)
		for i, o in ipairs(sec.options) do
			local cb = row(32, i == 1 and 10 or 12, o.label, o.tip)
			cb:SetScript("OnClick", function(self) ns.SetSetting(o.key, self:GetChecked() and true or false) end)
			boxes[o.key] = cb
		end
	end

	local function layout()
		local y = 0
		for _, it in ipairs(items) do
			y = y - it.gap
			it.r:ClearAllPoints()
			it.r:SetPoint("TOPLEFT", p, "TOPLEFT", it.x, y)
			local h = it.h and it.h() or (it.r.GetStringHeight and it.r:GetStringHeight()) or 12
			if it.r.SetHeight and it.h then it.r:SetHeight(h) end
			y = y - h
		end
	end
	p:SetScript("OnShow", function()
		for key, cb in pairs(boxes) do cb:SetChecked(ns.Setting(key) and true or false) end
		layout()
		C_Timer.After(0, layout)   -- (text heights are exact only once drawn)
	end)
	return p
end

local function register()
	if category then return end
	local p = build()
	if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
		category = Settings.RegisterCanvasLayoutCategory(p, NAME)
		Settings.RegisterAddOnCategory(category)
	elseif InterfaceOptions_AddCategory then
		InterfaceOptions_AddCategory(p)
		category = p
	end
end

function ns.OpenSettings()
	register()
	if Settings and Settings.OpenToCategory and category and category.GetID then
		Settings.OpenToCategory(category:GetID())
	elseif InterfaceOptionsFrame_OpenToCategory and category then
		InterfaceOptionsFrame_OpenToCategory(category)
		InterfaceOptionsFrame_OpenToCategory(category)
	end
end
ns.SettingsToggle = ns.OpenSettings
madefour_saga_SettingsToggle = ns.OpenSettings

do
	local f = CreateFrame("Frame")
	f:RegisterEvent("PLAYER_LOGIN")
	f:SetScript("OnEvent", register)
end

-- Loot sparkles: the game's sparkle on lootable quest objects only shows with the outline mode off and
-- outlineModeShowLootEffectWhenDisabled on. Graphics presets reset these, so they are set at login, after combat and
-- after every change of them or of the graphics quality. Switched off: outline back to 2 ("Hoch") and the sparkle off,
-- once, and only when this addon had set them. Both directions need a full game restart (/reload is not enough).
do
	local ON = { outlineModeShowLootEffectWhenDisabled = "1", graphicsOutlineMode = "0", OutlineEngineMode = "0",
		raidGraphicsOutlineMode = "0", RAIDOutlineEngineMode = "0" }
	local OFF = { outlineModeShowLootEffectWhenDisabled = "0", graphicsOutlineMode = "2", OutlineEngineMode = "2",
		raidGraphicsOutlineMode = "2", RAIDOutlineEngineMode = "2" }
	local WATCH = { graphicsquality = true, raidgraphicsquality = true }
	for k in pairs(ON) do WATCH[k:lower()] = true end
	local busy, pending = false, false
	local function setAll(t)
		if not (C_CVar and C_CVar.GetCVar and C_CVar.SetCVar) then return false end
		local changed = false
		busy = true
		for k, v in pairs(t) do
			local cur = C_CVar.GetCVar(k)
			if cur ~= nil and cur ~= v and pcall(C_CVar.SetCVar, k, v) then changed = true end
		end
		busy = false
		return changed
	end
	local function apply()
		if not ns.Setting("lootSparkle") then return end
		if InCombatLockdown() then pending = true return end
		local first = not (madefour_saga_db and madefour_saga_db.sparkleSet)
		local changed = setAll(ON)
		madefour_saga_db = madefour_saga_db or {}
		madefour_saga_db.sparkleSet = true
		if changed and first then
			print(L["|cff34c759made four Saga|r: quest items sparkle from the next game restart (outline off for it; turn off in /m4-saga einstellungen)."])
		end
	end
	local f = CreateFrame("Frame")
	f:RegisterEvent("PLAYER_LOGIN")
	f:RegisterEvent("PLAYER_REGEN_ENABLED")
	pcall(f.RegisterEvent, f, "CVAR_UPDATE")
	f:SetScript("OnEvent", function(_, ev, name)
		if ev == "PLAYER_LOGIN" then
			apply()
			C_Timer.After(5, apply)   -- (account settings may arrive late)
		elseif ev == "PLAYER_REGEN_ENABLED" then
			if pending then pending = false; apply() end
		elseif not busy and type(name) == "string" and WATCH[name:lower()] then
			C_Timer.After(1, apply)
		end
	end)
	if ns.On then
		ns.On("settings", function(key, value)
			if key ~= "lootSparkle" then return end
			if value then apply()
			elseif madefour_saga_db and madefour_saga_db.sparkleSet then
				if InCombatLockdown() then return end
				setAll(OFF)
				madefour_saga_db.sparkleSet = nil
				print(L["|cff34c759made four Saga|r: sparkle off, outline back to high - takes effect after a game restart (/reload is not enough)."])
			end
		end)
	end
end
