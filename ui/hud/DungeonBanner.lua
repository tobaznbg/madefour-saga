-- ui/hud/DungeonBanner.lua: the dungeon banner between the step window and the quest list - the dungeon's picture,
-- its name and state ("BEREIT"), several dungeons at once; the dungeon pictures for the plan window too.
local ADDON, ns = ...
local L = ns.L
local D = ns.Dungeons   -- (logic/Dungeons.lua)
local add = D.Add
local function flagged(q) return C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q) or false end
local function charKey() return (madefour_saga_CharKey and madefour_saga_CharKey()) or (UnitName("player") or "?") end

-- the banner: the dungeon's loading screen, its name, "BEREIT"; between the navi window and the quest list
-- (QuestList.lua stack places it). Click: the entrance as waypoint; right click: away for this dungeon. /m4-saga
-- dungeon shows it for Lordaeron as a demo.
local IMG = "Interface/Glues/LoadingScreens/LoadScreen"
local IMAGES = {
	{ "lordaeron", "RuinsOfLordaeronBattlegrounds" }, { "ragefire", "RagefireChasm" }, { "flammenschlund", "RagefireChasm" },
	{ "deadmines", "Deadmines" }, { "todesminen", "Deadmines" }, { "wailing", "WailingCaverns" }, { "höhlen des wehklagens", "WailingCaverns" },
	{ "shadowfang", "ShadowfangKeep" }, { "burg schattenfang", "ShadowfangKeep" }, { "razorfen kraul", "RazorfenKraul" },
	{ "kral der klingenhauer", "RazorfenKraul" }, { "blackfathom", "BlackfathomDeeps" }, { "tiefschwarze grotte", "BlackfathomDeeps" },
	{ "stockade", "StormwindStockade" }, { "verlies", "StormwindStockade" },
}
function D.Image(d)
	if d.image then return d.image end
	local s = ((d.key or "") .. " " .. (d.name or "")):lower()
	for _, e in ipairs(IMAGES) do if s:find(e[1], 1, true) then return IMG .. e[2] end end
	return IMG .. "EasternKingdom"
end

-- the dungeon journal's picture of a dungeon: the button image of the journal's instance list, matched by name in the
-- client's language (the made four app's name is the client's, the key English); nil without the journal API or without
-- a match. D.Image stays the fallback.
D.JOURNAL_COORD = { 0, 0.68359375, 0, 0.7421875 }   -- the part of a button image the journal shows (174 x 95 of 256 x 128)
local jlist, jof = nil, {}
D.JOURNAL_IDS = {
	{ "ragefire", 226 }, { "flammenschlund", 226 }, { "deadmines", 63 }, { "todesminen", 63 }, { "wailing", 240 },
	{ "wehklagens", 240 }, { "shadowfang", 64 }, { "schattenfang", 64 }, { "blackfathom", 227 }, { "tiefschwarze", 227 },
	{ "stockade", 238 }, { "verlies", 238 }, { "gnomeregan", 231 }, { "razorfen kraul", 233 }, { "kral der klingenhauer", 233 },
	{ "razorfen downs", 234 }, { "hügel der klingenhauer", 234 }, { "scarlet halls", 311 }, { "scharlachroten hallen", 311 },
	{ "scarlet monastery", 316 }, { "scharlachrote kloster", 316 }, { "uldaman", 239 }, { "zul'farrak", 241 },
	{ "maraudon", 232 }, { "sunken temple", 237 }, { "atal'hakkar", 237 }, { "versunkene tempel", 237 },
	{ "blackrock depths", 228 }, { "schwarzfelstiefen", 228 }, { "lower blackrock", 229 }, { "unteren schwarzfelsspitze", 229 },
	{ "dire maul", 230 }, { "düsterbruch", 230 }, { "scholomance", 246 }, { "stratholme", 236 },
}
local function jnorm(s)
	s = tostring(s or ""):lower()
	for _, a in ipairs({ "der ", "die ", "das ", "the " }) do
		if s:sub(1, #a) == a then s = s:sub(#a + 1) break end
	end
	return s
end
local function journalList()
	if jlist then return jlist end
	jlist = {}
	if not (EJ_GetInstanceByIndex and EJ_SelectTier and EJ_GetNumTiers) then return jlist end
	pcall(function()
		local cur = EJ_GetCurrentTier and EJ_GetCurrentTier()
		for tier = 1, EJ_GetNumTiers() do
			EJ_SelectTier(tier)
			for i = 1, 80 do
				local jid, name, desc, _, button, lore = EJ_GetInstanceByIndex(i, false)
				if not jid then break end
				jlist[#jlist + 1] = { id = jid, n = jnorm(name), name = name, desc = desc, button = button, lore = lore }
			end
		end
		if cur then EJ_SelectTier(cur) end
	end)
	-- a button image shared by several instances is that placeholder, no picture of the dungeon
	local seen = {}
	for _, e in ipairs(jlist) do if e.button then seen[e.button] = (seen[e.button] or 0) + 1 end end
	for _, e in ipairs(jlist) do if e.button and seen[e.button] > 1 then e.button = nil end end
	return jlist
end
function D.Journal(d)
	if not (d and d.key) then return end
	local hit = jof[d.key]
	if hit ~= nil then return hit or nil end
	local a, b = jnorm(d.name), jnorm(d.key)
	for _, e in ipairs(journalList()) do
		if e.n == a or e.n == b then hit = e break end
	end
	if not hit then   -- (a longer or shorter name of the same dungeon: one contains the other)
		for _, e in ipairs(journalList()) do
			if #e.n >= 5 and #a >= 5 and (a:find(e.n, 1, true) or e.n:find(a, 1, true)) then hit = e break end
		end
	end
	if not hit and EJ_GetInstanceInfo then   -- (the journal's id of a classic dungeon, by its English or German name)
		local s = ((d.key or "") .. " " .. (d.name or "")):lower()
		for _, e in ipairs(D.JOURNAL_IDS) do
			if s:find(e[1], 1, true) then
				local ok, name, desc, _, button, lore = pcall(EJ_GetInstanceInfo, e[2])
				if ok and name then hit = { id = e[2], n = jnorm(name), name = name, desc = desc, button = button, lore = lore } end
				break
			end
		end
	end
	jof[d.key] = hit or false
	return hit
end
-- a texture shows the dungeon's picture: the journal's button image, else the loading screen as a strip w x h
function D.SetPicture(tex, d, w, h)
	local j = D.Journal(d)
	if j and j.button then
		tex:SetTexture(j.button)
		local c = D.JOURNAL_COORD
		-- (the journal's part is 174 x 95: cut to the frame's proportions around its middle)
		local want, have = h / w, 95 / 174
		if want < have then
			local k = (c[4] - c[3]) * want / have
			local mid = (c[3] + c[4]) / 2
			tex:SetTexCoord(c[1], c[2], mid - k / 2, mid + k / 2)
		else
			local k = (c[2] - c[1]) * have / want
			local mid = (c[1] + c[2]) / 2
			tex:SetTexCoord(mid - k / 2, mid + k / 2, c[3], c[4])
		end
		return true
	end
	if j and j.lore and j.lore ~= "" and j.lore ~= 0 then   -- (no button image: the lore picture, 390 x 336 of 512 x 512)
		tex:SetTexture(j.lore)
		local c = { 0, 0.76171875, 0, 0.65625 }
		local want, have = h / w, 336 / 390
		if want < have then
			local k = (c[4] - c[3]) * want / have
			tex:SetTexCoord(c[1], c[2], (c[3] + c[4]) / 2 - k / 2, (c[3] + c[4]) / 2 + k / 2)
		else
			local k = (c[2] - c[1]) * have / want
			tex:SetTexCoord((c[1] + c[2]) / 2 - k / 2, (c[1] + c[2]) / 2 + k / 2, c[3], c[4])
		end
		return true
	end
	tex:SetTexture(D.Image(d))
	-- (a loading screen: 4:3 squeezed into a square, gold bars at the top and bottom - only the picture between them,
	-- cut to w x h around its middle)
	local y1, y2 = 0.085, 0.815
	local have, want = 4 / (3 * (y2 - y1)), w / h
	if want > have then
		local k, m = (y2 - y1) * have / want, (y1 + y2) / 2
		tex:SetTexCoord(0, 1, m - k / 2, m + k / 2)
	else
		local k = want / have
		tex:SetTexCoord(0.5 - k / 2, 0.5 + k / 2, y1, y2)
	end
	return false
end

local BW, BH = 330, 96   -- (as wide as the quest list)
local BH_FOLD = 26
function D.Folded()
	local t = madefour_saga_db and madefour_saga_db.dungeonBannerFold
	return (t and t[charKey()]) and true or false
end
local banner
local function hidden()
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.dungeonBannerOff = madefour_saga_db.dungeonBannerOff or {}
	local t = madefour_saga_db.dungeonBannerOff[charKey()] or {}
	madefour_saga_db.dungeonBannerOff[charKey()] = t
	return t
end
local function grad(t, a1, a2)   -- (vertical: a1 at the bottom, a2 at the top)
	if t.SetGradient and CreateColor then pcall(t.SetGradient, t, "VERTICAL", CreateColor(0, 0, 0, a1), CreateColor(0, 0, 0, a2))
	elseif t.SetGradientAlpha then t:SetGradientAlpha("VERTICAL", 0, 0, 0, a1, 0, 0, 0, a2) end
end
local function build()
	local b = CreateFrame("Button", "madefour_saga_dungeonbanner", UIParent)
	b:SetSize(BW, BH)
	b:SetFrameStrata("LOW")
	b:SetClampedToScreen(true)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:Hide()
	b.img = b:CreateTexture(nil, "ARTWORK")
	b.img:SetAllPoints()
	-- (the loading screens are 4:3 squeezed into a square: a strip across the middle, as wide as the banner)
	local f = (BH / BW) * (4 / 3)
	b.img:SetTexCoord(0, 1, 0.5 - f / 2, 0.5 + f / 2)
	local shade = b:CreateTexture(nil, "ARTWORK", nil, 2)
	shade:SetTexture("Interface/Buttons/WHITE8X8")
	shade:SetPoint("BOTTOMLEFT"); shade:SetPoint("BOTTOMRIGHT"); shade:SetHeight(BH * 0.7)
	grad(shade, 0.9, 0)
	b.shade = shade
	b.more = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.more:SetPoint("TOPRIGHT", -30, -10)
	-- fold: the tracker's red minus / plus top right; folded a thin strip with the name and the state, kept per character
	local fold = CreateFrame("Button", nil, b)
	fold:SetSize(16, 16)
	fold:SetPoint("TOPRIGHT", -6, -6)
	fold:SetAlpha(0.8)
	fold.sign = function()
		local key = D.Folded() and "expand" or "collapse"
		local n = fold:GetNormalTexture() or fold:CreateTexture(nil, "ARTWORK")
		if not fold:GetNormalTexture() then fold:SetNormalTexture(n) end
		if not (ns.TrackerAtlas and ns.TrackerAtlas(n, "ui-questtrackerbutton-" .. key .. "-all", true)) then
			fold:SetNormalTexture(D.Folded() and "Interface/Buttons/UI-PlusButton-Up" or "Interface/Buttons/UI-MinusButton-Up")
		end
	end
	fold:SetScript("OnClick", function()
		madefour_saga_db.dungeonBannerFold = madefour_saga_db.dungeonBannerFold or {}
		madefour_saga_db.dungeonBannerFold[charKey()] = not D.Folded() or nil
		D.Banner()
	end)
	fold:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine(D.Folded() and L["Expand"] or L["Collapse"], 1, 1, 1)
		GameTooltip:Show()
	end)
	fold:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b.fold = fold
	b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	b.title:SetPoint("BOTTOMLEFT", 10, 24)
	b.title:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b.title:SetJustifyH("LEFT")
	b.title:SetShadowOffset(1, -1)
	b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.sub:SetPoint("BOTTOMLEFT", 10, 9)
	b.sub:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b.sub:SetJustifyH("LEFT")
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(); hl:SetColorTexture(1, 0.85, 0.4, 0.08)
	b:SetScript("OnClick", function(self, btn)
		if self.multi then   -- (several dungeons: the overview; right click hides them all, each in its state)
			if btn == "RightButton" then
				for _, x in ipairs(self.multi) do hidden()[x.key] = self.states[x].state end
				D.Banner()
			else
				D.Overview()
			end
			return
		end
		local d = self.d
		if not d then return end
		if btn == "RightButton" then
			if self.demo then D.demo = nil else hidden()[d.key] = self.state end   -- (away for this state: "run" comes again)
			D.Banner()
			return
		end
		if self.state ~= "ran" and D.Waypoint(d) then print(L["|cff34c759made four Saga|r: Waypoint to the entrance of "] .. (d.name or d.key) .. L[" set."]) end
	end)
	b:SetScript("OnEnter", function(self)
		if self.multi then
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:AddLine(L["Dungeons available"], 1, 0.82, 0)
			for _, x in ipairs(self.multi) do
				local txt, col = D.Status(x)
				col = col or { 0.8, 0.8, 0.8 }
				GameTooltip:AddDoubleLine(x.name or x.key, txt, 1, 1, 1, col[1], col[2], col[3])
			end
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(L["Click: overview (plan window, tab Dungeons)"], 1, 1, 1)
			GameTooltip:AddLine(L["Right-click: hide (show again: tab Dungeons, or /m4-saga banner)"], 0.6, 0.6, 0.6, true)
			GameTooltip:Show()
			return
		end
		local d = self.d
		if not d then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine(d.name or d.key, 1, 0.82, 0)
		if self.state == "ran" then
			GameTooltip:AddLine(L["Run done. Turn in now:"], 1, 0.82, 0, true)
			for _, q in ipairs(self.missing or {}) do GameTooltip:AddLine("  " .. D.QuestName(q), 1, 1, 1) end
		elseif self.state == "run" then
			GameTooltip:AddLine(L["Ready for the run – every pre-quest in the log."], 0.2, 0.85, 0.35, true)
		else
			local by = D.PlannedBy(d)
			GameTooltip:AddLine(by and (L["The pre-quests are planned in the guide “%s”."]):format(tostring(by.name or "Plan"))
				or L["The pre-quests can start. The pre-quest guide comes through made four Data."], 1, 0.82, 0, true)
			local miss = self.missing or {}
			if #miss > 0 then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(L["Take before:"], 1, 0.82, 0)
				for _, q in ipairs(miss) do GameTooltip:AddLine("  " .. D.QuestName(q), 1, 1, 1) end
			end
		end
		if d.entrance and self.state ~= "ran" then GameTooltip:AddLine(L["Click: entrance as waypoint"], 1, 1, 1) end
		GameTooltip:AddLine(L["Right-click: hide (show again: plan window, tab Dungeons, or /m4-saga banner)"], 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

-- where: the quest list's stack places it (under the docked navi window, over the list); without the list under
-- the navi window
local function place()
	local ql, nav = _G.madefour_saga_questlist, _G.madefour_saga_guideframe
	if ql and ql:IsShown() and ns.QuestListStack then ns.QuestListStack() return end
	banner:ClearAllPoints()
	if nav and nav:IsShown() then banner:SetPoint("TOPRIGHT", nav, "BOTTOMRIGHT", 0, -4)
	else banner:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -40, -250) end
end

-- the overview: the plan window on its Dungeons tab
function D.Overview()
	if ns.PlanShowTab then ns.PlanShowTab("dungeons") end
end

-- several dungeons at once: the banner names no single one - the journal pictures of the first three side by side, "N
-- Dungeons verfügbar" and how many are ready / have pre-quests / wait to be turned in; a click opens the overview its
-- picture: one picture over the whole banner, no dungeon's own. Candidates (path, "load" = a 4:3 loading screen
-- squeezed into a square, else the whole texture); /m4-saga bannerbild steps through them, the choice is kept for the
-- account.
D.MULTI_ART = {
	{ "Interface/Glues/LoadingScreens/LoadScreenKalimdor", "load" },
	{ "Interface/Glues/LoadingScreens/LoadScreenEasternKingdom", "load" },
	{ "Interface/EncounterJournal/UI-EJ-LOREBG-Default", "plain" },
	{ "Interface/EncounterJournal/UI-EJ-Classic", "plain" },
	{ "Interface/LFGFrame/UI-LFG-BACKGROUND-RandomDungeon", "plain" },
	{ "Interface/LFGFrame/UI-LFG-BACKGROUND-Dungeons", "plain" },
}
local function multiArt()
	local i = madefour_saga_db and tonumber(madefour_saga_db.multiArt) or 1
	if not D.MULTI_ART[i] then i = 1 end
	return i, D.MULTI_ART[i]
end
function D.NextMultiArt()
	madefour_saga_db = madefour_saga_db or {}
	local i = multiArt() % #D.MULTI_ART + 1
	madefour_saga_db.multiArt = i
	D.Banner()
	return i, #D.MULTI_ART, D.MULTI_ART[i][1]
end

local function bannerMulti(list, states, was)
	banner.d, banner.demo, banner.multi, banner.states = nil, false, list, states
	for _, tex in ipairs(banner.tiles or {}) do tex:Hide() end
	local folded = D.Folded()
	local h = folded and BH_FOLD or BH
	if math.floor(banner:GetHeight() + 0.5) ~= h then banner:SetHeight(h); was = false end
	local _, art = multiArt()
	banner.img:SetTexture(art[1])
	if art[2] == "load" then
		local f = (h / BW) * (4 / 3)
		banner.img:SetTexCoord(0, 1, 0.5 - f / 2, 0.5 + f / 2)
	else
		banner.img:SetTexCoord(0, 1, 0, 1)
	end
	banner.img:SetDesaturated(false)
	banner.img:SetVertexColor(1, 1, 1)
	banner.img:Show()
	local run, guide, ran = 0, 0, 0
	for _, x in ipairs(list) do
		local st = states[x].state
		if st == "run" then run = run + 1 elseif st == "ran" then ran = ran + 1 else guide = guide + 1 end
	end
	local parts = {}
	if run > 0 then parts[#parts + 1] = (L["|cff5ee07a%d ready|r"]):format(run) end
	if ran > 0 then parts[#parts + 1] = (L["|cffffd100%d to turn in|r"]):format(ran) end
	if guide > 0 then parts[#parts + 1] = (L["|cffffd100%d with pre-quests|r"]):format(guide) end
	local sub = table.concat(parts, " · ")
	banner.more:SetText("")
	banner.shade:SetHeight(folded and h or h * 0.7)
	banner.title:ClearAllPoints()
	if folded then
		banner.title:SetFontObject("GameFontNormal")
		banner.title:SetPoint("LEFT", 10, 0)
		banner.title:SetPoint("RIGHT", banner, "RIGHT", -28, 0)
		banner.title:SetText((L["%d dungeons available  |cffcccccc·|r  %s"]):format(#list, sub))
		banner.title:SetWordWrap(false)
		banner.sub:Hide(); banner.more:Hide()
		banner.fold:ClearAllPoints(); banner.fold:SetPoint("RIGHT", -6, 0)
	else
		banner.title:SetFontObject("GameFontNormalLarge")
		banner.title:SetPoint("BOTTOMLEFT", 10, 24)
		banner.title:SetPoint("RIGHT", banner, "RIGHT", -10, 0)
		banner.title:SetText((L["%d dungeons available"]):format(#list))
		banner.sub:SetText(sub .. L["  |cffcccccc· click: overview|r"])
		banner.sub:Show(); banner.more:Show()
		banner.fold:ClearAllPoints(); banner.fold:SetPoint("TOPRIGHT", -6, -6)
	end
	banner.fold.sign()
	banner:Show()
	if not was then place() end
end

function D.Banner()
	banner = banner or build()
	ns.DungeonBanner = banner
	-- the same banner, the picture greyed, a yellow line; "ready for the run" first
	local ready, guide, ran, states = {}, {}, {}, {}
	if D.demo then ready[1] = D.demo; states[D.demo] = { state = D.demo.state, missing = D.demo.missing } end
	local off = hidden()
	for _, d in ipairs(D.demo and {} or D.List()) do
		local st = D.State(d)
		-- after the run - the quests to turn in
		if st.ran and off[d.key] ~= "ran" then ran[#ran + 1] = d; states[d] = { state = "ran", missing = st.turnin }
		elseif st.run and off[d.key] ~= "run" then ready[#ready + 1] = d; states[d] = { state = "run" }
		elseif st.guide and not st.run and not off[d.key] then guide[#guide + 1] = d; states[d] = { state = "guide", missing = st.missing } end
	end
	for _, d in ipairs(ran) do ready[#ready + 1] = d end
	for _, d in ipairs(guide) do ready[#ready + 1] = d end
	local d = ready[1]
	local was = banner:IsShown()
	if IsInInstance and IsInInstance() and not D.demo then d = nil end   -- (inside: the live window shows the picture)
	if not d then
		banner.d, banner.multi = nil, nil
		banner:Hide()
		if was then place() end
		return
	end
	if #ready > 1 and not D.demo then return bannerMulti(ready, states, was) end
	banner.multi = nil
	for _, tex in ipairs(banner.tiles or {}) do tex:Hide() end
	banner.img:Show()
	banner.d, banner.demo = d, (d == D.demo)
	banner.state, banner.missing = states[d].state, states[d].missing
	local run = banner.state == "run"
	local after = banner.state == "ran"
	local v = run and 1 or (after and 0.8 or 0.75)
	D.SetPicture(banner.img, d, BW, BH)
	banner.img:SetDesaturated(not (run or after))
	banner.img:SetVertexColor(v, v, v)
	banner.title:SetText(d.name or d.key)
	local e = d.entrance
	local where = e and e.m and C_Map.GetMapInfo(e.m)
	if after then
		local n = #(banner.missing or {})
		banner.sub:SetText((L["|TInterface/GossipFrame/ActiveQuestIcon:12:12:0:-1|t |cffffd100Run done – turn in %d %s|r"]):format(
			n, n == 1 and L["quest"] or L["quests"]))
	elseif run then
		banner.sub:SetText((L["|cff5ee07aReady for the run|r · level %s–%s%s"]):format(tostring(d.minLevel or "?"),
			tostring(d.maxLevel or "?"), where and (" · " .. where.name) or ""))
	else
		local n = #(banner.missing or {})
		local all = type(d.prepare) == "table" and #d.prepare or 0
		if D.PlannedBy(d) then   -- (already in a guide: how far, not "can start")
			banner.sub:SetText((L["|cffffd100Pre-quests in the guide|r · %d/%d in the log · level %s–%s"]):format(all - n, all,
				tostring(d.minLevel or "?"), tostring(d.maxLevel or "?")))
		else
			banner.sub:SetText((L["|cffffd100Pre-quests can start|r%s · level %s–%s"]):format(
				n > 0 and (L[" · %d open"]):format(n) or "", tostring(d.minLevel or "?"), tostring(d.maxLevel or "?")))
		end
	end
	banner.more:SetText(#ready > 1 and (L["+%d more"]):format(#ready - 1) or (banner.demo and "|cff8a8a8aDemo|r" or ""))
	-- folded: a strip, the name and the state on one line
	local folded = D.Folded()
	local h = folded and BH_FOLD or BH
	if math.floor(banner:GetHeight() + 0.5) ~= h then banner:SetHeight(h); was = false end   -- (placed again: the list moves)
	D.SetPicture(banner.img, d, BW, h)
	banner.shade:SetHeight(folded and h or h * 0.7)
	banner.title:ClearAllPoints()
	if folded then
		banner.title:SetFontObject("GameFontNormal")
		banner.title:SetPoint("LEFT", 10, 0)
		banner.title:SetPoint("RIGHT", banner, "RIGHT", -28, 0)
		banner.title:SetText((d.name or d.key) .. "  |cffcccccc·|r  " .. (banner.sub:GetText() or ""):gsub(" · " .. L["level"] .. ".*$", ""))
		banner.title:SetWordWrap(false)
		banner.sub:Hide(); banner.more:Hide()
		banner.fold:ClearAllPoints(); banner.fold:SetPoint("RIGHT", -6, 0)
	else
		banner.title:SetFontObject("GameFontNormalLarge")
		banner.title:SetPoint("BOTTOMLEFT", 10, 24)
		banner.title:SetPoint("RIGHT", banner, "RIGHT", -10, 0)
		banner.sub:Show(); banner.more:Show()
		banner.fold:ClearAllPoints(); banner.fold:SetPoint("TOPRIGHT", -6, -6)
	end
	banner.fold.sign()
	banner:Show()
	if not was then place() end
end

-- hidden by a right click: the Dungeons tab and /m4-saga banner bring it back
function D.BannerHidden(key) return hidden()[key] ~= nil end
function D.ShowBanner(key)
	local t = hidden()
	if key then t[key] = nil else for k in pairs(t) do t[k] = nil end end
	D.Banner()
end

-- the demo: levels assumed, the rest from the plan /m4-saga dungeon: pre-quests can start -> ready for the run -> off
function D.Demo()
	if D.demo and D.demo.state == "run" then D.demo = nil
	elseif D.demo then D.demo.state, D.demo.missing = "run", nil
	else
		D.demo = { key = "demo-lordaeron", name = L["The Ruins of Lordaeron"], minLevel = 13, maxLevel = 18,
			entrance = { m = 1458, x = 0.735, y = 0.111 }, state = "guide", missing = { 356, 447 } }
	end
	D.Banner()
end

