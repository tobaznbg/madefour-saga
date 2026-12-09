-- ui/menu/DungeonJournal.lua: the plan window's tab "Dungeons" in the Adventure Guide's look (JournalWindow.lua).
--   the list: every dungeon of the made four app as a tile of the journal's instance list (picture, name, levels,
--             state), a filter (all / now / later / done) and the window's search box
--   a dungeon: the journal's open book - left the bosses with their portraits, right the page of the side tab:
--             overview (lore picture and text, or the boss's text), loot, abilities, model and the made four quests
--             (state, quests before and inside, entrance); the bar after "Home" names dungeon and boss
-- Bosses, loot and abilities: ids in the dungeon entry (see below); the client gives names, models and texts.
local ADDON, ns = ...
local L = ns.L

local DJ = { filter = "all", query = "", tiles = {}, bosses = {}, rows = {}, tab = "overview", }
ns.DungeonJournal = DJ

local EJTEX = "Interface\\EncounterJournal\\UI-EncounterJournalTextures"
local COLS, GAP_X, GAP_Y = 4, 16, 15
local ORDER = { now = 1, later = 2, done = 3 }
local FILTERS = { { "all", L["All dungeons"] }, { "now", L["Available now"] }, { "later", L["Later"] }, { "done", L["Done"] } }
local INK = { 0.25, 0.15, 0.02 }            -- (the journal's text on parchment)
local HEAD = { 0.902, 0.788, 0.671 }        -- (the journal's page titles)
local C = { label = "|cff5a2a00", ok = "|cff1e6b1e", no = "|cff9a1a10", grey = "|cff6b5a45" }
-- (texture coordinates in EJTEX, as the journal's XML has them)
local TAB_UP = { 0.25585938, 0.37890625, 0.90332031, 0.95898438 }
local TAB_SEL = { 0.12890625, 0.25195313, 0.90332031, 0.95898438 }
local TAB_HI = { 0.00195313, 0.12500000, 0.90332031, 0.95898438 }
local BOSS_UP = { 0.00195313, 0.63671875, 0.21386719, 0.26757813 }
local BOSS_DOWN = { 0.00195313, 0.63671875, 0.10253906, 0.15625000 }
local BOSS_HI = { 0.00195313, 0.63671875, 0.15820313, 0.21191406 }
local LEFT_HEAD = { 0, 0.755859375, 0.9599609375, 1 }
local RIGHT_HEAD = { 0.755859375, 0, 0.9599609375, 1 }
local TABS = {
	{ key = "overview", tip = L["Overview"], icon = { 0.85546875, 0.94921875, 0.52441406, 0.56640625 }, sel = { 0.90234375, 0.99609375, 0.26953125, 0.31152344 } },
	{ key = "loot", tip = L["Loot"], icon = { 0.73046875, 0.82421875, 0.61816406, 0.66015625 }, sel = { 0.63281250, 0.72656250, 0.61816406, 0.66015625 } },
	{ key = "abilities", tip = L["Abilities"], icon = { 0.904296875, 0.99609375, 0.70703125, 0.748046875 }, sel = { 0.806640625, 0.8984375, 0.70703125, 0.748046875 } },
	{ key = "model", tip = L["Model"], icon = { 0.90234375, 1, 0.662109375, 0.705078125 }, sel = { 0.8046875, 0.900390625, 0.662109375, 0.705078125 } },
	{ key = "quests", tip = L["Quests"], tex = "Interface\\GossipFrame\\AvailableQuestIcon" },
}
local LEFT_W, RIGHT_X = 390, 404

local function coords(t, c) t:SetTexCoord(c[1], c[2], c[3], c[4]) end
local function ejTex(parent, layer, c, sub)
	local t = parent:CreateTexture(nil, layer, nil, sub)
	t:SetTexture(EJTEX)
	coords(t, c)
	return t
end
local function ink(fs) fs:SetTextColor(INK[1], INK[2], INK[3]) end

-- a scrolling text on the parchment
local function scrollText(parent, width)
	local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
	local child = CreateFrame("Frame", nil, sf)
	child:SetSize(width, 10)
	sf:SetScrollChild(child)
	local fs = child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	ns.JournalWindow.Font(fs, "QuestFont", "GameFontHighlight")
	fs:SetPoint("TOPLEFT", 2, -2)
	fs:SetWidth(width - 6)
	fs:SetJustifyH("LEFT")
	fs:SetJustifyV("TOP")
	fs:SetSpacing(3)
	ink(fs)
	function sf.Set(text)
		fs:SetText(text or "")
		child:SetHeight(math.max(10, (fs:GetStringHeight() or 0) + 10))
		sf:SetVerticalScroll(0)
		DJ.fitBar(sf, child:GetHeight())
	end
	return sf
end

-- a scroll bar only when the content is longer than its frame
function DJ.fitBar(sf, h)
	local bar = rawget(sf, "ScrollBar") or (sf:GetName() and _G[sf:GetName() .. "ScrollBar"])
	if type(bar) ~= "table" then return end
	local more = (h or 0) > (sf:GetHeight() or 0) + 2
	bar:SetShown(more)
	if not more then sf:SetVerticalScroll(0) end
end

-- the dungeon's data (made four Data, in the dungeon entry) -----------------------------------------------------
-- Only ids are kept up - names, models, icons, tooltips and texts come from the client:
--   d.desc   = "…"                                   a few lines about the dungeon (optional)
--   d.bosses = { { npc = 3914,                         the boss's creature id (name and model from the client)
--                  name = "…",                         fallback while the client does not know the name yet
--                  note = "…",                         a few lines about the fight (optional)
--                  loot = { itemID, … },               what it drops
--                  spells = { spellID, … } }, … }      its abilities, in the order of the fight
--   d.loot   = { itemID, … }                         loot of the dungeon not tied to a boss (trash, chests)

local function bossesOf(d)
	local out = {}
	for i, b in ipairs(type(d and d.bosses) == "table" and d.bosses or {}) do
		if type(b) == "table" and b.npc then
			out[#out + 1] = { id = i, npc = b.npc, name = (ns.NpcName and ns.NpcName(b.npc)) or b.name or ("NPC " .. b.npc),
				desc = b.note, loot = type(b.loot) == "table" and b.loot or {}, spells = type(b.spells) == "table" and b.spells or {} }
		end
	end
	return out
end

local getItem = (C_Item and C_Item.GetItemInfo) or GetItemInfo
-- the loot of one boss, else of all bosses and the dungeon: { itemID, name, link, quality, icon, slot, kind };
-- missing = the client has not loaded every item yet
local function lootOf(d, boss)
	local ids, seen = {}, {}
	local function add(list) for _, id in ipairs(list or {}) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end end
	if boss then add(boss.loot)
	else
		for _, b in ipairs(bossesOf(d)) do add(b.loot) end
		add(type(d.loot) == "table" and d.loot or nil)
	end
	local out, missing = {}, false
	for _, id in ipairs(ids) do
		local name, link, quality, _, _, kind, sub, _, equip, icon = getItem(id)
		if not name then
			missing = true
			if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
			icon = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id))
		end
		out[#out + 1] = { itemID = id, name = name, link = link, itemQuality = quality, icon = icon,
			slot = equip and equip ~= "" and _G[equip] or kind, armorType = sub }
	end
	return out, missing
end

local function spellOf(id)
	local name, icon
	if C_Spell and C_Spell.GetSpellInfo then
		local i = C_Spell.GetSpellInfo(id)
		if i then name, icon = i.name, i.iconID end
	elseif GetSpellInfo then
		local n, _, ic = GetSpellInfo(id)
		name, icon = n, ic
	end
	local desc = (C_Spell and C_Spell.GetSpellDescription and C_Spell.GetSpellDescription(id))
		or (GetSpellDescription and GetSpellDescription(id)) or ""
	return name, icon, desc
end

-- a boss's abilities as text (icon and name, the client's description under it); missing = texts still loading
local function abilitiesOf(boss)
	local lines, missing = {}, false
	for _, id in ipairs(boss and boss.spells or {}) do
		local name, icon, desc = spellOf(id)
		if not name or desc == "" then
			missing = true
			if C_Spell and C_Spell.RequestLoadSpellData then C_Spell.RequestLoadSpellData(id) end
		end
		lines[#lines + 1] = (icon and ("|T" .. icon .. ":16:16:0:-2|t ") or "") .. C.label .. (name or ("Spell " .. id)) .. "|r"
		if desc ~= "" then lines[#lines + 1] = desc end
		lines[#lines + 1] = " "
	end
	return table.concat(lines, "\n"), missing
end

-- the list of tiles ----------------------------------------------------------------------------------------------

local function groupOf(st) return (st.ran or st.run or st.guide) and "now" or (st.done and "done") or "later" end

function DJ.list()
	local D = ns.Dungeons
	local out = {}
	for _, d in ipairs(D and D.List() or {}) do
		local st = D.State(d)
		local g = groupOf(st)
		local name = tostring(d.name or d.key)
		if (DJ.filter == "all" or DJ.filter == g) and (DJ.query == "" or name:lower():find(DJ.query, 1, true)) then
			out[#out + 1] = { d = d, st = st, g = g, name = name }
		end
	end
	table.sort(out, function(a, b)
		if a.g ~= b.g then return ORDER[a.g] < ORDER[b.g] end
		local la, lb = a.d.readyLevel or a.d.minLevel or 0, b.d.readyLevel or b.d.minLevel or 0
		if la ~= lb then return la < lb end
		return a.name < b.name
	end)
	return out
end

local function levels(d)
	if d.minLevel and d.maxLevel and d.minLevel ~= d.maxLevel then return d.minLevel .. "–" .. d.maxLevel end
	return tostring(d.minLevel or d.maxLevel or "")
end

function DJ.fill()
	if not DJ.grid then return end
	local JW, D = ns.JournalWindow, ns.Dungeons
	local W, H = JW.BUTTON_W, JW.BUTTON_H
	local items = DJ.list()
	for i, e in ipairs(items) do
		local t = DJ.tiles[i]
		if not t then
			t = JW.InstanceButton(DJ.grid)
			t.range:SetWidth(44); t.range:SetWordWrap(false)
			t.status:SetWidth(W - 56); t.status:SetWordWrap(false)
			DJ.tiles[i] = t
		end
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", ((i - 1) % COLS) * (W + GAP_X), -5 - math.floor((i - 1) / COLS) * (H + GAP_Y))
		D.SetPicture(t.bg, e.d, W, H)
		t.bg:SetDesaturated(e.st.done and not e.st.ran)
		t.name:SetText(e.name)
		t.range:SetText(levels(e.d))
		local txt, col = D.Status(e.d, e.st)
		t.status:SetText(txt or "")
		if col then t.status:SetTextColor(col[1], col[2], col[3]) else t.status:SetTextColor(0.85, 0.85, 0.85) end
		local d = e.d
		t:SetScript("OnClick", function() DJ.open(d) end)
		t:Show()
	end
	for i = #items + 1, #DJ.tiles do DJ.tiles[i]:Hide() end
	DJ.grid:SetHeight(math.max(10, math.ceil(#items / COLS) * (H + GAP_Y) + 5))
	local none = #items == 0
	DJ.empty:SetShown(none)
	if none then
		DJ.empty:SetText(((D and #D.List() or 0) > 0) and L["No dungeon matches."] or L["No dungeon data yet. It comes with the next plan."])
	end
end

-- the book -------------------------------------------------------------------------------------------------------

local function bossButton(i)
	local b = DJ.bosses[i]
	if b then return b end
	b = CreateFrame("Button", nil, DJ.p.list)
	b:SetSize(325, 55)
	b:SetNormalTexture(EJTEX); coords(b:GetNormalTexture(), BOSS_UP)
	b:SetPushedTexture(EJTEX); coords(b:GetPushedTexture(), BOSS_DOWN)
	b:SetHighlightTexture(EJTEX, "ADD"); coords(b:GetHighlightTexture(), BOSS_HI)
	b.sel = ejTex(b, "ARTWORK", BOSS_HI)
	b.sel:SetAllPoints()
	b.sel:SetBlendMode("ADD")
	b.sel:Hide()
	b.model = CreateFrame("PlayerModel", nil, b)   -- (the portrait: the creature's model, its face)
	b.model:SetSize(76, 47)
	b.model:SetPoint("LEFT", 14, 1)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ns.JournalWindow.Font(b.text, "GameFontNormalMed3", "GameFontNormal")
	b.text:SetSize(200, 40)
	b.text:SetPoint("LEFT", 105, -3)
	b.text:SetJustifyH("LEFT")
	b.text:SetTextColor(0.827, 0.659, 0.463)
	b:SetPoint("TOPLEFT", 6, -16 - (i - 1) * 64)
	DJ.bosses[i] = b
	return b
end

local function lootRow(i)
	local r = DJ.rows[i]
	if r then return r end
	local p = DJ.p
	r = CreateFrame("Button", nil, p.lootList)
	r:SetSize(350, 42)
	r:SetPoint("TOPLEFT", 0, -(i - 1) * 44)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(34, 34)
	r.icon:SetPoint("LEFT", 4, 0)
	r.border = r:CreateTexture(nil, "OVERLAY")
	r.border:SetPoint("TOPLEFT", r.icon, -1, 1)
	r.border:SetPoint("BOTTOMRIGHT", r.icon, 1, -1)
	r.border:SetColorTexture(0, 0, 0, 0)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -2)
	r.name:SetWidth(290)
	r.name:SetJustifyH("LEFT")
	r.name:SetWordWrap(false)
	r.slot = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	r.slot:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 2)
	ink(r.slot)
	r.armor = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	r.armor:SetPoint("BOTTOMRIGHT", -8, 4)
	ink(r.armor)
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.6, 0.15)
	r:SetScript("OnEnter", function(self)
		if not self.item then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if self.item.link then GameTooltip:SetHyperlink(self.item.link) elseif self.item.itemID then GameTooltip:SetItemByID(self.item.itemID) end
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", function(self)
		if self.item and self.item.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then HandleModifiedItemClick(self.item.link) end
	end)
	DJ.rows[i] = r
	return r
end

local function questText(d)
	local D = ns.Dungeons
	local st = D.State(d)
	local txt = D.Status(d, st)
	local G_, OK, NO, GR = C.label, C.ok, C.no, C.grey
	local lines = { G_ .. "Status:|r " .. (st.run and OK or "") .. txt .. "|r" }
	local lvl = UnitLevel("player") or 0
	lines[#lines + 1] = G_ .. L["Pre-quest guide:|r "] .. (st.done and (GR .. "–|r") or (st.guide and (OK .. L["can start|r"]))
		or (NO .. (L["from level %d (you are %d)|r"]):format(d.readyLevel or d.minLevel or 0, lvl)))
	lines[#lines + 1] = G_ .. L["Run:|r "] .. (st.done and (GR .. "erledigt|r") or (st.run and (OK .. "bereit|r"))
		or (lvl < (d.minLevel or 0) and (NO .. (L["from level %d|r"]):format(d.minLevel)) or (NO .. (L["%d pre-quests not in the log|r"]):format(#st.missing))))
	if type(d.prepare) == "table" and #d.prepare > 0 then
		lines[#lines + 1] = " "
		lines[#lines + 1] = G_ .. L["Take before:|r"]
		for _, q in ipairs(d.prepare) do
			local where = C_QuestLog.GetLogIndexForQuestID(q) and (OK .. L["in the log|r"])   -- (done = no longer in the log: the run is past)
				or ((C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q)) and (GR .. "erledigt|r"))
				or (NO .. "fehlt|r")
			lines[#lines + 1] = "   " .. D.QuestName(q) .. "  " .. where
		end
	end
	if type(d.inside) == "table" and #d.inside > 0 then
		lines[#lines + 1] = " "
		lines[#lines + 1] = G_ .. L["In the dungeon:|r"]
		for _, q in ipairs(d.inside) do lines[#lines + 1] = "   " .. D.QuestName(q) end
	end
	local e = d.entrance
	if e and e.m then
		local info = C_Map.GetMapInfo(e.m)
		lines[#lines + 1] = " "
		lines[#lines + 1] = G_ .. L["Entrance:|r "] .. (info and info.name or (L["Map "] .. e.m))
			.. (e.x and ("  %.1f, %.1f"):format(e.x * 100, e.y * 100) or "")
	end
	return table.concat(lines, "\n"), st
end

-- the pre-quest guide: its steps, done ones grey, the current one green
local function guideText(d)
	local G_, OK, GR = C.label, C.ok, C.grey
	local lines = {}
	-- (a pre-quest guide of this dungeon asked for and not here yet: logic/Replan.lua)
	local r = ns.Replan and ns.Replan.Pending()
	if r and r.dungeon and ns.Dungeons.Match and ns.Dungeons.Match(r.dungeon) == d then
		lines[#lines + 1] = OK .. ns.Replan.Text(r) .. "|r"
		lines[#lines + 1] = " "
	end
	local g = ns.Dungeons.PlannedBy and ns.Dungeons.PlannedBy(d)
	if g and type(g.steps) == "table" then
		local at = ns.Plan and ns.Plan.GuideStep and ns.Plan.GuideStep(g) or 1
		lines[#lines + 1] = G_ .. (L["Pre-quest guide “%s”:|r"]):format(tostring(g.name or "Plan"))
		for i, s in ipairs(g.steps) do
			if i > 60 then lines[#lines + 1] = "   …" break end
			local col = (i < at and GR) or (i == at and OK) or ""
			lines[#lines + 1] = ("   %s%d. %s%s"):format(col, i, ns.StepText and ns.StepText.Line(s) or (s.n or s.k), col ~= "" and "|r" or "")
		end
	else
		lines[#lines + 1] = GR .. L["The pre-quest guide comes through made four Data."] .. "|r"
	end
	return table.concat(lines, "\n"), g
end

-- the made four buttons: entrance as waypoint, the banner back, the pre-quest guide into the step window
local function wire(way, unhide, guide, d, g, plan)
	local D = ns.Dungeons
	-- this dungeon's pre-quest guide from the cloud (logic/Replan.lua: asks, then reloads the game)
	if plan then
		plan:SetShown(ns.Replan ~= nil)
		plan:SetScript("OnClick", function() if ns.Replan then ns.Replan.Request(d.key or d.name) end end)
	end
	way:SetShown(d.entrance ~= nil)
	way:SetScript("OnClick", function()
		if D.Waypoint(d) then print(L["|cff34c759made four Saga|r: Waypoint to the entrance of "] .. (d.name or d.key) .. L[" set."])
		else print(L["|cff34c759made four Saga|r: Waypoint did not work."]) end
	end)
	unhide:SetShown(D.BannerHidden and D.BannerHidden(d.key) or false)
	unhide:SetScript("OnClick", function()
		D.ShowBanner(d.key)
		unhide:Hide()
	end)
	local cur = ns.CurrentPlan and ns.CurrentPlan()
	guide:SetShown(g ~= nil and ns.SelectGuide ~= nil and not (cur and cur.id == g.id))
	guide:SetScript("OnClick", function()
		if g and ns.SelectGuide then ns.SelectGuide(g) end
		DJ.showRight()
	end)
end
local function button(parent, text)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(170, 24)
	b:SetText(text)
	return b
end

local function buildPage(page, w)
	local JW = ns.JournalWindow
	local p = CreateFrame("Frame", nil, page)
	p:SetAllPoints()
	p:Hide()
	DJ.p = p
	local book = p:CreateTexture(nil, "BACKGROUND")
	book:SetAllPoints()
	book:SetTexture("Interface\\EncounterJournal\\UI-EJ-JournalBG")
	book:SetTexCoord(0, 0.766601562, 0, 0.830078125)
	-- left page: the dungeon's name and its bosses
	local lh = ejTex(p, "BACKGROUND", LEFT_HEAD, 3)
	lh:SetPoint("TOPLEFT", 0, -11)
	lh:SetSize(386, 39)
	p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	p.title:SetPoint("TOPLEFT", 22, -24)
	p.title:SetWidth(260)
	p.title:SetJustifyH("LEFT")
	p.title:SetWordWrap(false)
	p.title:SetTextColor(HEAD[1], HEAD[2], HEAD[3])
	p.levels = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	p.levels:SetPoint("TOPRIGHT", p, "TOPLEFT", 372, -26)
	p.levels:SetTextColor(HEAD[1], HEAD[2], HEAD[3], 0.8)
	local sf = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", 12, -60)
	sf:SetPoint("BOTTOMLEFT", 12, 10)
	sf:SetWidth(345)
	p.list = CreateFrame("Frame", nil, sf)
	p.list:SetSize(340, 10)
	sf:SetScrollChild(p.list)
	p.listSF = sf
	-- without bosses in the data: the made four state and quests on the left page, the buttons under them
	p.left = scrollText(p, 340)
	p.left:SetPoint("TOPLEFT", 22, -62)
	p.left:SetPoint("BOTTOMLEFT", 22, 66)
	p.left:SetWidth(340)
	p.way = button(p, L["Entrance as waypoint"])
	p.way:SetPoint("BOTTOMLEFT", 20, 12)
	p.unhide = button(p, L["Show the banner again"])
	p.unhide:SetPoint("BOTTOM", p.way, "TOP", 0, 4)
	p.plan = button(p, L["Plan the pre-quests"])
	p.plan:SetPoint("LEFT", p.way, "RIGHT", 6, 0)
	-- right page: a header (all but the dungeon's overview) and one pane per side tab
	local RW = LEFT_W - 16
	p.rhead = ejTex(p, "BACKGROUND", RIGHT_HEAD, 3)
	p.rhead:SetPoint("TOPRIGHT", 0, -11)
	p.rhead:SetSize(386, 39)
	p.rtitle = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	p.rtitle:SetPoint("TOPLEFT", RIGHT_X + 8, -24)
	p.rtitle:SetWidth(RW - 20)
	p.rtitle:SetJustifyH("LEFT")
	p.rtitle:SetWordWrap(false)
	p.rtitle:SetTextColor(HEAD[1], HEAD[2], HEAD[3])
	p.panes = {}
	local function pane(key)
		local f = CreateFrame("Frame", nil, p)
		f:SetPoint("TOPLEFT", RIGHT_X, -8)
		f:SetPoint("BOTTOMRIGHT", -12, 8)
		p.panes[key] = f
		return f
	end
	-- overview: the lore picture with the name banner and the text under it; a boss: its text
	local ov = pane("overview")
	ov.lore = ov:CreateTexture(nil, "BACKGROUND", nil, 2)
	ov.lore:SetSize(RW, math.floor(RW * 330 / 390))
	ov.lore:SetPoint("TOP", ov, "TOP", 0, -2)
	ov.banner = JW.NameBanner(ov)
	ov.banner:SetSize(RW - 30, 64)
	ov.banner:SetPoint("TOP", ov.lore, "TOP", 0, -28)
	ov.name = ov:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	JW.Font(ov.name, "QuestFont_Super_Huge", "GameFontNormalHuge")
	ov.name:SetPoint("CENTER", ov.banner, "CENTER", 0, 4)
	ov.name:SetWidth(RW - 50)
	ov.name:SetWordWrap(false)
	ov.text = scrollText(ov, RW - 26)
	ov.guide = button(ov, L["Show this guide"])
	ov.guide:SetPoint("BOTTOMRIGHT", -4, 4)
	-- loot
	local lo = pane("loot")
	local lsf = CreateFrame("ScrollFrame", nil, lo, "UIPanelScrollFrameTemplate")
	lsf:SetPoint("TOPLEFT", 0, -50)
	lsf:SetPoint("BOTTOMRIGHT", -24, 4)
	p.lootList = CreateFrame("Frame", nil, lsf)
	p.lootList:SetSize(350, 10)
	lsf:SetScrollChild(p.lootList)
	lo.sf = lsf
	lo.none = lo:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	JW.Font(lo.none, "QuestFont", "GameFontNormal")
	lo.none:SetPoint("TOPLEFT", 16, -64)
	lo.none:SetWidth(RW - 40)
	lo.none:SetJustifyH("LEFT")
	ink(lo.none)
	-- abilities
	local ab = pane("abilities")
	ab.text = scrollText(ab, RW - 26)
	ab.text:SetPoint("TOPLEFT", 8, -52)
	ab.text:SetPoint("BOTTOMRIGHT", -24, 6)
	-- model
	local mo = pane("model")
	mo.model = CreateFrame("PlayerModel", nil, mo)
	mo.model:SetPoint("TOPLEFT", 4, -50)
	mo.model:SetPoint("BOTTOMRIGHT", -4, 4)
	mo.none = mo:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	JW.Font(mo.none, "QuestFont", "GameFontNormal")
	mo.none:SetPoint("TOPLEFT", 16, -64)
	ink(mo.none)
	-- the made four quests and the buttons
	local qu = pane("quests")
	qu.text = scrollText(qu, RW - 26)
	qu.text:SetPoint("TOPLEFT", 8, -52)
	qu.text:SetPoint("BOTTOMRIGHT", -24, 64)
	qu.way = button(qu, L["Entrance as waypoint"])
	qu.way:SetPoint("BOTTOMRIGHT", -4, 6)
	-- (the banner hidden by a right click: back with this button)
	qu.unhide = button(qu, L["Show the banner again"])
	qu.unhide:SetPoint("BOTTOM", qu.way, "TOP", 0, 4)
	-- (the pre-quest guide into the step window)
	qu.guide = button(qu, L["Show this guide"])
	qu.guide:SetPoint("BOTTOMLEFT", 4, 6)
	qu.plan = button(qu, L["Plan the pre-quests"])
	qu.plan:SetPoint("BOTTOM", qu.guide, "TOP", 0, 4)
	-- the side tabs at the window's right edge (the journal's encounter tabs)
	p.tabs = {}
	for i, t in ipairs(TABS) do
		local b = CreateFrame("Button", nil, p)
		b:SetSize(63, 57)
		b:SetPoint("TOPLEFT", w.frame, "TOPRIGHT", -12, -95 - (i - 1) * 55)
		b.bg = ejTex(b, "BACKGROUND", TAB_UP)
		b.bg:SetAllPoints()
		b:SetHighlightTexture(EJTEX, "ADD")
		coords(b:GetHighlightTexture(), TAB_HI)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		if t.icon then
			b.icon:SetTexture(EJTEX)
			b.icon:SetSize(48, 43)
			b.icon:SetPoint("RIGHT", -6, 0)
		else
			b.icon:SetTexture(t.tex)
			b.icon:SetSize(26, 26)
			b.icon:SetPoint("RIGHT", -17, 0)
		end
		b.def = t
		b:SetScript("OnClick", function() DJ.setTab(t.key) end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(t.tip)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		p.tabs[t.key] = b
	end
end

-- the right page of the current tab
function DJ.showRight(tries)
	local p, d = DJ.p, DJ.cur
	if not (p and d) then return end
	local tab, boss = DJ.tab, DJ.boss
	local bosses = bossesOf(d)
	for k, f in pairs(p.panes) do f:SetShown(k == tab) end
	for k, b in pairs(p.tabs) do
		local sel = k == tab
		coords(b.bg, sel and TAB_SEL or TAB_UP)
		if b.def.icon then coords(b.icon, sel and b.def.sel or b.def.icon) end
	end
	local instOverview = tab == "overview" and not boss
	p.rhead:SetShown(not instOverview)
	p.rtitle:SetShown(not instOverview)
	p.rtitle:SetText(boss and boss.name or tostring(d.name or d.key))
	local f = p.panes[tab]
	local known = #bosses > 0
	for _, b in pairs(p.tabs) do b:SetShown(known) end
	if tab == "overview" then
		f.lore:SetShown(not boss); f.banner:SetShown(not boss); f.name:SetShown(not boss)
		f.text:ClearAllPoints()
		f.guide:Hide()
		if boss then
			f.text:SetPoint("TOPLEFT", 8, -52)
			f.text:SetPoint("BOTTOMRIGHT", -24, 6)
			f.text.Set(boss.desc or "")
		else
			-- (the picture between the loading screen's bars, 1.83 : 1; under it the text and, without bosses, the guide)
			local RW = f.lore:GetWidth()
			f.lore:SetHeight(math.floor(RW / 1.83))
			ns.Dungeons.SetPicture(f.lore, d, RW, math.floor(RW / 1.83))
			f.name:SetText(tostring(d.name or d.key))
			f.text:SetPoint("TOPLEFT", f.lore, "BOTTOMLEFT", 8, -10)
			local desc = type(d.desc) == "string" and d.desc ~= "" and d.desc or ""
			if known then
				f.text:SetPoint("BOTTOMRIGHT", -24, 6)
				f.text.Set(desc)
			else
				local text, g = guideText(d)
				f.text:SetPoint("BOTTOMRIGHT", -24, 34)
				f.text.Set((desc ~= "" and (desc .. "\n \n") or "") .. text)
				wire(p.way, p.unhide, f.guide, d, g, p.plan)
			end
		end
	elseif tab == "loot" then
		local items, missing = lootOf(d, boss)
		for i, it in ipairs(items) do
			local r = lootRow(i)
			r.item = it
			r.icon:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			local q = it.itemQuality or it.quality
			local col = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
			r.name:SetText(it.name or RETRIEVING_ITEM_INFO or "…")
			if col then r.name:SetTextColor(col.r, col.g, col.b) else r.name:SetTextColor(0.1, 0.1, 0.5) end
			r.slot:SetText(it.slot or "")
			r.armor:SetText(it.armorType or "")
			r:Show()
		end
		for i = #items + 1, #DJ.rows do DJ.rows[i]:Hide() end
		p.lootList:SetHeight(math.max(10, #items * 44))
		f.sf:SetVerticalScroll(0)
		f.none:SetShown(#items == 0)
		f.none:SetText(L["No loot entered for this yet."])
		-- (names the client has not loaded yet: again in a moment)
		tries = tries or 0
		if missing and tries < 5 then
			C_Timer.After(0.6, function() if DJ.cur == d and DJ.tab == "loot" and p:IsVisible() then DJ.showRight(tries + 1) end end)
		end
	elseif tab == "abilities" then
		if boss then
			local text, missing = abilitiesOf(boss)
			f.text.Set(text ~= "" and text or L["No abilities entered for this boss yet."])
			tries = tries or 0
			if missing and tries < 5 then
				C_Timer.After(0.6, function() if DJ.boss == boss and DJ.tab == "abilities" and p:IsVisible() then DJ.showRight(tries + 1) end end)
			end
		else
			f.text.Set(L["Pick a boss on the left."])
		end
	elseif tab == "model" then
		local b = boss or bosses[1]
		local m = f.model
		if b and b.npc then
			m:Show()
			f.none:Hide()
			if m.ClearModel then m:ClearModel() end
			pcall(m.SetCreature, m, b.npc)
			if m.SetCamDistanceScale then m:SetCamDistanceScale(1.2) end
			if not boss then p.rtitle:SetText(b.name) end
		else
			m:Hide()
			f.none:Show()
			f.none:SetText(L["No model."])
		end
	elseif tab == "quests" then
		local status = questText(d)
		local text, g = guideText(d)
		f.text.Set(status .. "\n \n" .. text)
		wire(f.way, f.unhide, f.guide, d, g, f.plan)
	end
end

function DJ.setTab(key)
	DJ.tab = key
	DJ.showRight()
end

-- a dungeon's book (boss: that boss selected); the bar: Home > dungeon > boss
function DJ.open(d, boss)
	local p = DJ.p
	if not (p and d) then return end
	DJ.cur, DJ.boss = d, boss
	if not boss or DJ.tab == "quests" then DJ.tab = (not boss and DJ.tab == "quests") and "quests" or "overview" end
	if boss and DJ.tab == "quests" then DJ.tab = "overview" end
	DJ.listLayer:Hide()
	p:Show()
	local crumbs = { { name = tostring(d.name or d.key), onClick = function() DJ.open(d) end } }
	if boss then crumbs[2] = { name = boss.name } end
	if DJ.w then DJ.w:SetCrumbs(crumbs) end
	local st = ns.Dungeons.State(d)
	p.title:SetText(tostring(d.name or d.key))
	p.levels:SetText((L["Level %s–%s%s"]):format(tostring(d.minLevel or "?"), tostring(d.maxLevel or "?"),
		d.hours and (" · ca. %s h"):format(("%.1f"):format(d.hours):gsub("%.", ",")) or ""))
	local bosses = bossesOf(d)
	for i, b in ipairs(bosses) do
		local btn = bossButton(i)
		btn.text:SetText(b.name)
		if btn.npc ~= b.npc then
			btn.npc = b.npc
			if btn.model.ClearModel then btn.model:ClearModel() end
			pcall(btn.model.SetCreature, btn.model, b.npc)
			if btn.model.SetPortraitZoom then btn.model:SetPortraitZoom(1) end
		end
		btn.sel:SetShown(boss ~= nil and boss.id == b.id)
		btn:SetScript("OnClick", function() DJ.open(d, b) end)
		btn:Show()
	end
	for i = #bosses + 1, #DJ.bosses do DJ.bosses[i]:Hide() end
	p.list:SetHeight(math.max(10, #bosses * 64 + 20))
	-- the left page: the bosses, or without them the made four state and quests (then only the overview)
	local known = #bosses > 0
	p.listSF:SetShown(known)
	p.left:SetShown(not known); p.way:SetShown(not known); p.unhide:SetShown(not known); p.plan:SetShown(not known)
	if known then
		DJ.fitBar(p.listSF, p.list:GetHeight())
	else
		DJ.tab = "overview"
		p.left.Set((questText(d)))
	end
	p.title:SetTextColor(HEAD[1], HEAD[2], HEAD[3], (st.done and not st.ran) and 0.6 or 1)
	DJ.showRight()
end

-- "Home" and the tab: the tiles again
function DJ.home()
	DJ.cur, DJ.boss = nil, nil
	if DJ.p then DJ.p:Hide() end
	if DJ.listLayer then DJ.listLayer:Show() end
	DJ.fill()
end

function DJ.search(query)
	DJ.query = query or ""
	if DJ.cur then
		if DJ.w then DJ.w:SetCrumbs({}) end
		DJ.cur, DJ.boss = nil, nil
		DJ.p:Hide()
		DJ.listLayer:Show()
	end
	DJ.fill()
end

function DJ.build(page, w)
	local JW = ns.JournalWindow
	DJ.w = w
	local list = CreateFrame("Frame", nil, page)
	list:SetAllPoints()
	DJ.listLayer = list
	local bg = list:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	JW.TierBackground(bg)
	local title = list:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	JW.Font(title, "GameFontNormalLarge2", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 20, -15)
	title:SetText(L["Dungeons"])
	-- the filter (as the journal's expansion dropdown)
	local okD, dd = pcall(CreateFrame, "DropdownButton", nil, list, "WowStyle1DropdownTemplate")
	if okD and type(dd) == "table" and dd.SetupMenu then
		dd:SetWidth(190)
		dd:SetPoint("TOPRIGHT", -24, -12)
		dd:SetupMenu(function(_, root)
			for _, f in ipairs(FILTERS) do
				root:CreateRadio(f[2], function() return DJ.filter == f[1] end, function() DJ.filter = f[1]; DJ.fill() end)
			end
		end)
	else
		local b = CreateFrame("Button", nil, list, "UIPanelButtonTemplate")
		b:SetSize(190, 24)
		b:SetPoint("TOPRIGHT", -24, -12)
		local function label()
			for _, f in ipairs(FILTERS) do if f[1] == DJ.filter then b:SetText(f[2]) end end
		end
		b:SetScript("OnClick", function()
			for i, f in ipairs(FILTERS) do
				if f[1] == DJ.filter then DJ.filter = FILTERS[i % #FILTERS + 1][1] break end
			end
			label(); DJ.fill()
		end)
		label()
	end
	local sf = CreateFrame("ScrollFrame", nil, list, "UIPanelScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", 14, -50)
	sf:SetPoint("BOTTOMRIGHT", -28, 6)
	local child = CreateFrame("Frame", nil, sf)
	child:SetSize(COLS * JW.BUTTON_W + (COLS - 1) * GAP_X, 10)
	sf:SetScrollChild(child)
	DJ.grid = child
	DJ.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisableLarge")
	DJ.empty:SetPoint("CENTER", 0, -20)
	buildPage(page, w)
end

function DJ.refresh()
	if DJ.cur and DJ.p and DJ.p:IsShown() then
		if DJ.tab == "quests" then DJ.showRight() end
	else
		DJ.fill()
	end
end
-- (Dungeons.lua calls this on each check: quest log, level)
if ns.Dungeons then
	ns.Dungeons.onChange = function() if DJ.listLayer and DJ.listLayer:GetParent():IsVisible() then DJ.refresh() end end
end
