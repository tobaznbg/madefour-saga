-- PlanView: the whole plan in the game, in the made four app's ledger look (NativeWindow.lua, copied from m4-made four app).
--   tab "Schritte":  left all steps, grouped by zone (a header where the zone changes), done ones grey, the current
--                    one green; right the step's card (kind, NPC, quest, objectives, planned time and level, how
--                    long until there) with "Zu diesem Schritt" (go there by hand, like > / <)
--   tab "Übersicht": the plan's figures (made when, target, steps, rest, quests)
--   tab "Rekorder":  the recorder's events for debugging (see below)
-- Opened with the minimap button (Minimap.lua) or /m4-saga plan. Refreshed on each step change (ns.On "step"/"guide").
local ADDON, ns = ...
local L = ns.L

local PV = {}
ns.PlanView = PV
local win, split, figures, overview
local openKey -- the list's section held open (the current step's)

local ICON = {
	accept = "Interface\\GossipFrame\\AvailableQuestIcon", turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
	travel = "Interface\\Icons\\INV_Misc_Map_01", fly = "Interface\\Icons\\Ability_Mount_Wyvern_01",
	hearth = "Interface\\Icons\\INV_Misc_Rune_01", objective = "Interface\\Icons\\INV_Misc_Bag_10",
	grind = "Interface\\Icons\\Ability_DualWield", learn = "Interface\\Icons\\INV_Misc_Book_09",
	abandon = "Interface\\Icons\\Ability_Rogue_FeignDeath",
}
local GREY, GREEN = { 0.55, 0.55, 0.57 }, { 0.20, 0.80, 0.35 }

local function api() return ns.GuideAPI end
local function state()
	local steps, idx = nil, nil
	if ns.GuideState then steps, idx = ns.GuideState() end
	return steps, idx or 1, ns.CurrentPlan and ns.CurrentPlan()
end

local zoneCache = {}
local function zoneOf(s)
	local m = (s.path and s.path[1]) or s.m
	if not m then return nil end
	if zoneCache[m] == nil then
		local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
		zoneCache[m] = info and info.name or false
	end
	return zoneCache[m] or nil
end

local function fmt(sec) return api() and api().fmtTime(sec or 0) or tostring(math.floor((sec or 0) / 60)) .. " min" end

-- the list: a header where the zone changes (steps without a place stay under the last one), with the section's
-- planned levels and time right in it ("Hyjal        St. 57–58 · 1 h 20 min")
local function entries()
	local steps, idx = state()
	local out = {}
	if not steps then return out end
	local zone, n, head, secs, active = nil, 0, nil, 0, nil
	local lvlOf = function(i) local l = api() and api().plannedLevel(i); return l and math.floor(tonumber(l) or 0) or nil end
	local fromLvl, last
	local function close()
		if not head then return end
		local from = fromLvl
		local lv = (from and last and from ~= last and (from .. "–" .. last)) or (from and tostring(from)) or nil
		local bits = {}
		if lv then bits[#bits + 1] = "St. " .. lv end
		if secs >= 60 then bits[#bits + 1] = fmt(secs) end
		head.meta = table.concat(bits, "  ·  ")
	end
	-- a walk ("Laufen: zu...") is one row with the step it leads to: the row says what is done there, its time includes
	-- the way; keyOf[step] = the row
	local keyOf, row = {}, 0
	local i = 1
	while i <= #steps do
		local from, t = i, i
		while steps[t].k == "travel" and steps[t + 1] and steps[t + 1].k ~= "fly" and steps[t + 1].k ~= "hearth" do t = t + 1 end
		local s = steps[t]
		local z = zoneOf(s) or zone or L["On the way"]
		if z ~= zone then
			close()
			n = n + 1
			zone = z
			head, secs = { header = z, key = "h" .. n }, 0
			fromLvl = lvlOf(from)
			out[#out + 1] = head
		end
		local sec, walk = 0, 0
		for j = from, t do
			sec = sec + (tonumber(steps[j].s) or 0)
			if j < t then walk = walk + (tonumber(steps[j].s) or 0) end
			keyOf[j] = from
		end
		secs = secs + sec
		if idx >= from and idx <= t then active = head.key end
		last = lvlOf(t)
		row = row + 1
		out[#out + 1] = {
			key = from, i = t, from = from, walk = walk, s = s,
			name = ("%d. %s"):format(row, api() and api().stepLine(s) or (s.n or s.k))
				.. ((s.cls and ns.ClassIcon) and ("  " .. ns.ClassIcon(13)) or ""),   -- a class quest
			value = sec >= 60 and fmt(sec) or "",
			color = (t < idx and GREY) or ((idx >= from and idx <= t) and GREEN) or nil,
		}
		i = t + 1
	end
	close()
	return out, active, keyOf
end

-- the card of one step
local card
local function buildCard(layer)
	card = ns.NativeWindow.CardHead(layer)
	card.Head:SetText(L["Step:"])
	card.fig = ns.NativeWindow.Figures(layer, card.Head, { L["Kind"], "NPC", L["quest"], "Zone", L["Planned time"],
		L["Level by the plan"], L["So far"] })
	card.fig.SetWidth(300)
	card.objHead = layer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	card.objHead:SetPoint("TOPLEFT", card.fig.labels[#card.fig.labels], "BOTTOMLEFT", 0, -18)
	card.objHead:SetText(L["Objectives & details:"])
	card.obj = layer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	card.obj:SetPoint("TOPLEFT", card.objHead, "BOTTOMLEFT", 0, -6)
	card.obj:SetWidth(300)
	card.obj:SetJustifyH("LEFT")
	card.go = CreateFrame("Button", nil, layer, "UIPanelButtonTemplate")
	card.go:SetSize(150, 24)
	card.go:SetPoint("BOTTOMRIGHT", -20, 18)
	card.go:SetText(L["About this step"])
end

local KINDNAME = { grind = L["Kill mobs"], accept = L["Accept"], objective = L["Do the objectives"], turnin = L["Turn in"],
	travel = L["Walk"], fly = L["Fly"], hearth = L["Hearthstone"], learn = L["Learn flight point"], abandon = L["Abandon quest"] }

-- the plan's extra in a step name: "Geheime Nachrichten (ca. 30 Kills: 10× Text (34 %))" -> name, "ca. 30 Kills: …"
local function splitName(n)
	if type(n) ~= "string" then return n, nil end
	local a = n:find(" %(ca%. ") or n:find(" %(unterwegs")
	if not a then return n, nil end
	local rest = n:sub(a + 2)
	if rest:sub(-1) == ")" then rest = rest:sub(1, -2) end
	return n:sub(1, a - 1), rest
end

-- the quest's mobs from the plan (mobs2 = { npc, quest, kind, item, ... }; drops = { npc, quest, percent, corpses })
local MOBKIND = { [1] = L["kill"], [2] = L["loot"], [3] = L["use"] }
local MOB_MAX, TILE = 5, 64
local function mobList(q)
	local plan = ns.CurrentPlan and ns.CurrentPlan()
	local m2, d = plan and plan.mobs2, plan and plan.drops
	if not (q and type(m2) == "table") then return {} end
	local pct = {}
	if type(d) == "table" then
		for i = 1, #d - 3, 4 do if d[i + 1] == q then pct[d[i]] = d[i + 2] end end
	end
	local list, seen = {}, {}
	for i = 1, #m2 - 3, 4 do
		local npc, kind = m2[i], m2[i + 2]
		if m2[i + 1] == q and not seen[npc .. ":" .. kind] then
			seen[npc .. ":" .. kind] = true
			list[#list + 1] = { npc = npc, kind = kind, pct = kind == 2 and pct[npc] or nil }
		end
	end
	-- best drop chance first, then kill mobs, then the rest
	table.sort(list, function(a, b)
		if (a.pct or -1) ~= (b.pct or -1) then return (a.pct or -1) > (b.pct or -1) end
		if a.kind ~= b.kind then return a.kind < b.kind end
		return a.npc < b.npc
	end)
	return list
end

-- a mob tile: the creature's model (like the guide's portrait, StepWindow.lua showPortrait), its name and what to do
local function mobTile(layer, k)
	card.tiles = card.tiles or {}
	local t = card.tiles[k]
	if t then return t end
	t = CreateFrame("Frame", nil, layer)
	t:SetSize(TILE + 8, TILE + 34)
	local bg = t:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", 4, 0)
	bg:SetSize(TILE, TILE)
	bg:SetColorTexture(0, 0, 0, 0.45)
	t.model = CreateFrame("PlayerModel", nil, t)
	t.model:SetAllPoints(bg)
	t.name = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	t.name:SetPoint("TOP", bg, "BOTTOM", 0, -3)
	t.name:SetWidth(TILE + 8)
	t.name:SetHeight(22)
	t.name:SetJustifyV("TOP")
	t.name:SetMaxLines(2)
	t.sub = t:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	t.sub:SetPoint("TOP", t.name, "BOTTOM", 0, -1)
	t.sub:SetWidth(TILE + 8)
	if k == 1 then
		t:SetPoint("TOPLEFT", card.obj, "BOTTOMLEFT", -4, -8)
	else
		t:SetPoint("TOPLEFT", card.tiles[k - 1], "TOPRIGHT", 4, 0)
	end
	card.tiles[k] = t
	return t
end

-- fills the tiles; true when a name or model is still missing (the server has not answered yet)
local function showMobs(layer, list)
	local missing = false
	for k = 1, MOB_MAX do
		local e = list[k]
		local t = (e or (card.tiles and card.tiles[k])) and mobTile(layer, k)
		if t then
			t:SetShown(e and true or false)
			if e then
				local name = ns.NpcName and ns.NpcName(e.npc)
				if not name then missing = true end
				t.name:SetText(name or ("NPC " .. e.npc))
				local more = (k == MOB_MAX and #list > MOB_MAX) and (" +" .. (#list - MOB_MAX)) or ""
				t.sub:SetText((MOBKIND[e.kind] or "?") .. (e.pct and (" " .. e.pct .. " %") or "") .. more)
				local m = t.model
				local empty = not (m.GetModelFileID and m:GetModelFileID())
				if t.npc ~= e.npc or empty then
					t.npc = e.npc
					if m.ClearModel then m:ClearModel() end
					pcall(m.SetCreature, m, e.npc)
					if m.SetPortraitZoom then m:SetPortraitZoom(0.4) end
					if m.SetCamDistanceScale then m:SetCamDistanceScale(1.1) end
					if not (m.GetModelFileID and m:GetModelFileID()) then missing = true end
				end
			end
		end
	end
	return missing
end

local showStep
showStep = function(data, layer)
	if not card then buildCard(layer) end
	local show = data and data.s
	for _, r in ipairs({ card.Icon, card.Ring, card.Name, card.Sub, card.Head, card.objHead, card.obj, card.go }) do r:SetShown(show and true or false) end
	for i = 1, #card.fig.values do card.fig.labels[i]:SetShown(show and true or false); card.fig.values[i]:SetShown(show and true or false) end
	if card.fig.line then card.fig.line:SetShown(show and true or false) end
	if not show then
		if card.tiles then for _, t in ipairs(card.tiles) do t:Hide() end end
		split.empty:SetText(data and data.header and data.header or L["No plan loaded"])
		split.empty:Show()
		return
	end
	split.empty:Hide()
	local s, i = data.s, data.i
	local steps, idx = state()
	card.Icon:SetTexture(ICON[s.k] or "Interface\\Icons\\INV_Misc_QuestionMark")
	local _, extra = splitName(s.n)
	card.Name:SetText(ns.StepText.Line(s))
	card.Sub:SetText((L["Step %d / %d%s"]):format(i, steps and #steps or 0,
		(i < idx and L[" · done"]) or (i == idx and L[" · current"]) or ""))
	local until_ = 0
	if steps and i > idx then for j = idx, i - 1 do until_ = until_ + (tonumber(steps[j].s) or 0) end end
	local pl = api() and api().plannedLevel(i)
	local v = card.fig.values
	v[1]:SetText(KINDNAME[s.k] or s.k or "")
	v[2]:SetText(s.npc or "–")
	v[3]:SetText(s.q and (((C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(s.q)) or s.qn or "") .. " (" .. s.q .. ")") or "–")
	v[4]:SetText(zoneOf(s) or "–")
	v[5]:SetText(fmt(tonumber(s.s) or 0) .. (((data.walk or 0) >= 30) and (" (+ " .. fmt(data.walk) .. L[" way)"]) or ""))
	v[6]:SetText(pl and tostring(pl) or "–")
	v[7]:SetText((i > idx and ("ca. " .. fmt(until_))) or (i == idx and "jetzt") or L["done"])
	local lines = api() and api().objectiveLines(s) or {}
	if extra then
		if #lines > 0 then lines[#lines + 1] = " " end
		lines[#lines + 1] = "|cffffd100Plan:|r " .. extra
	end
	if s.cls and ns.ClassTag then lines[#lines + 1] = ns.ClassTag() .. L[" |cff8a8a8a– required by the plan (ability / totem / poison), do not skip|r"] end
	if s.kills and not (extra and extra:find("Kills")) then lines[#lines + 1] = (L["|cffffd100Kills by the plan:|r about %d"]):format(s.kills) end
	if s.xp then lines[#lines + 1] = ("|cffffd100XP:|r %d"):format(s.xp) end
	local mobs = (s.k == "objective" or s.k == "grind") and mobList(s.q) or {}
	if #mobs > 0 then
		lines[#lines + 1] = " "
		lines[#lines + 1] = "|cffffd100Mobs:|r"
	end
	-- names and models the client does not know yet: shown again a few times while the step stays selected
	if showMobs(layer, mobs) then
		data.tries = (data.tries or 0) + 1
		if data.tries <= 5 then
			C_Timer.After(1, function() if split.selected == data then ns.Safe(showStep, data, layer) end end)
		end
	end
	card.objHead:SetShown(#lines > 0)
	card.obj:SetText(table.concat(lines, "\n"))
	local from = data.from or i
	card.go:SetEnabled(not (idx >= from and idx <= i))
	card.go:SetScript("OnClick", function() if api() then api().jump(from) end end)
end

local function fillOverview()
	if not overview then return end
	local steps, idx, plan = state()
	local v = overview.values
	if overview.del then overview.del:SetEnabled(plan ~= nil) end
	if overview.pending then overview.pending:SetText(ns.Replan and ns.Replan.Text() or "") end
	if not (steps and plan) then for _, x in ipairs(v) do x:SetText("–") end return end
	local rest, total, quests = 0, 0, 0
	for j, s in ipairs(steps) do
		total = total + (tonumber(s.s) or 0)
		if j >= idx then rest = rest + (tonumber(s.s) or 0) end
		if s.k == "accept" then quests = quests + 1 end
	end
	v[1]:SetText(tostring(plan.createdAt or plan.id or "–"))
	v[2]:SetText(plan.targetLevel and (L["Level "] .. plan.targetLevel) or (plan.dungeon and (L["Entrance "] .. plan.dungeon)) or (plan.name or "–"))
	v[3]:SetText(("%d / %d"):format(math.min(idx, #steps), #steps))
	v[4]:SetText(tostring(quests))
	v[5]:SetText(fmt(total))
	v[6]:SetText(fmt(rest))
end

-- tab "Dungeons" (Dungeons.lua): every dungeon from the made four app with its state - ready, level missing, quests
-- missing, done; the card lists the quests to take before the run (in the log / done / missing) and those inside,
-- and sets the entrance as the map's waypoint
local DG = {}
do
	-- grouped - now (ready, pre-quests can start, run and to turn in), later (level not reached), done - the card with the
	-- journal's picture of the dungeon
	function DG.entries()
		local D = ns.Dungeons
		local groups = { now = {}, later = {}, done = {} }
		for _, d in ipairs(D and D.List() or {}) do
			local st = D.State(d)
			local txt, col = D.Status(d, st)
			local e = { key = d.key, d = d, name = d.name or d.key, value = txt, color = col }
			local g = (st.ran or st.run or st.guide) and "now" or (st.done and "done") or "later"
			table.insert(groups[g], e)
		end
		local out = {}
		for _, g in ipairs({ { "now", L["Available now"] }, { "later", L["Later"] }, { "done", L["Done"] } }) do
			local list = groups[g[1]]
			if #list > 0 then
				out[#out + 1] = { header = g[2], key = "h:" .. g[1], meta = tostring(#list) }
				for _, e in ipairs(list) do out[#out + 1] = e end
			end
		end
		return out
	end

	function DG.show(data, card)
		local c = DG.card
		if not c then
			c = {}
			DG.card = c
			-- the journal's picture over the card, its name on it (as the journal's instance page)
			c.art = card:CreateTexture(nil, "ARTWORK")
			c.art:SetPoint("TOPLEFT", 20, -18)
			c.art:SetPoint("RIGHT", card, "RIGHT", -20, 0)
			c.art:SetHeight(130)
			c.shade = card:CreateTexture(nil, "ARTWORK", nil, 2)
			c.shade:SetTexture("Interface/Buttons/WHITE8X8")
			c.shade:SetPoint("BOTTOMLEFT", c.art, "BOTTOMLEFT")
			c.shade:SetPoint("BOTTOMRIGHT", c.art, "BOTTOMRIGHT")
			c.shade:SetHeight(70)
			if c.shade.SetGradient and CreateColor then
				pcall(c.shade.SetGradient, c.shade, "VERTICAL", CreateColor(0, 0, 0, 0.85), CreateColor(0, 0, 0, 0))
			end
			c.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
			c.title:SetPoint("TOPLEFT", 20, -18)
			c.title:SetPoint("RIGHT", card, "RIGHT", -20, 0)
			c.title:SetJustifyH("LEFT")
			c.title:SetShadowOffset(1, -1)
			c.sub = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
			c.sub:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -4)
			c.body = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			c.body:SetPoint("TOPLEFT", c.sub, "BOTTOMLEFT", 0, -14)
			c.body:SetPoint("RIGHT", card, "RIGHT", -20, 0)
			c.body:SetJustifyH("LEFT")
			c.body:SetJustifyV("TOP")
			c.body:SetSpacing(4)
			c.way = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
			c.way:SetSize(180, 24)
			c.way:SetPoint("BOTTOMLEFT", 20, 16)
			c.way:SetText(L["Entrance as waypoint"])
			-- the banner hidden by a right click: back with this button
			c.unhide = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
			c.unhide:SetSize(180, 24)
			c.unhide:SetPoint("LEFT", c.way, "RIGHT", 8, 0)
			c.unhide:SetText(L["Show the banner again"])
			-- this dungeon's pre-quest guide from the cloud (logic/Replan.lua)
			c.plan = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
			c.plan:SetSize(180, 24)
			c.plan:SetPoint("BOTTOMLEFT", c.way, "TOPLEFT", 0, 8)
			c.plan:SetText(L["Plan the pre-quests"])
		end
		if DG.split and DG.split.empty then DG.split.empty:Hide() end
		local D = ns.Dungeons
		local d = data and data.d
		local G_, OK, NO, GR = "|cffffd100", "|cff34c759", "|cffff5a4a", "|cff8a8a8a"
		local function layout(withArt)
			c.art:SetShown(withArt); c.shade:SetShown(withArt)
			c.title:ClearAllPoints()
			c.title:SetPoint("RIGHT", card, "RIGHT", -30, 0)
			if withArt then c.title:SetPoint("BOTTOMLEFT", c.art, "BOTTOMLEFT", 10, 26)
			else c.title:SetPoint("TOPLEFT", 20, -18) end
			c.sub:ClearAllPoints()
			if withArt then c.sub:SetPoint("BOTTOMLEFT", c.art, "BOTTOMLEFT", 10, 9)
			else c.sub:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -4) end
			c.body:ClearAllPoints()
			c.body:SetPoint("TOPLEFT", withArt and c.art or c.sub, "BOTTOMLEFT", 0, -14)
			c.body:SetPoint("RIGHT", card, "RIGHT", -20, 0)
		end
		if not (d and D) then
			layout(false)
			c.title:SetText("Dungeons")
			c.sub:SetText(UnitName("player") or "")
			local n = D and #D.List() or 0
			c.body:SetText(n > 0 and L["Pick a dungeon on the left."] or
				L["No dungeon data yet. It comes with the next plan."])
			c.way:Hide()
			c.unhide:Hide()
			return
		end
		local st = D.State(d)
		local txt = D.Status(d, st)
		layout(true)
		local aw = math.max(200, (card:GetWidth() or 480) - 40)
		D.SetPicture(c.art, d, aw, 130)
		c.art:SetDesaturated(st.done and not st.ran)
		c.title:SetText(d.name or d.key)
		c.sub:SetText((L["Level %s–%s%s"]):format(tostring(d.minLevel or "?"), tostring(d.maxLevel or "?"),
			d.hours and (" · ca. %s h"):format(("%.1f"):format(d.hours):gsub("%.", ",")) or ""))
		local lines = { G_ .. "Status:|r " .. (st.run and OK or "") .. txt .. "|r" }
		local lvl = UnitLevel("player") or 0
		lines[#lines + 1] = G_ .. L["Pre-quest guide:|r "] .. (st.done and (GR .. "–|r") or (st.guide and (OK .. L["can start|r"]))
			or (NO .. (L["from level %d (you are %d)|r"]):format(d.readyLevel or d.minLevel or 0, lvl)))
		lines[#lines + 1] = G_ .. L["Run:|r "] .. (st.done and (GR .. "erledigt|r") or (st.run and (OK .. "bereit|r"))
			or (lvl < (d.minLevel or 0) and (NO .. (L["from level %d|r"]):format(d.minLevel)) or (NO .. (L["%d pre-quests not in the log|r"]):format(#st.missing))))
		if type(d.prepare) == "table" and #d.prepare > 0 then
			lines[#lines + 1] = ""
			lines[#lines + 1] = G_ .. L["Take before:|r"]
			for _, q in ipairs(d.prepare) do
				local where = C_QuestLog.GetLogIndexForQuestID(q) and (OK .. L["in the log|r"])   -- (done = no longer in the log: the run is past)
					or ((C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q)) and (GR .. "erledigt|r"))
					or (NO .. "fehlt|r")
				lines[#lines + 1] = "  " .. D.QuestName(q) .. "  " .. where
			end
		end
		if type(d.inside) == "table" and #d.inside > 0 then
			lines[#lines + 1] = ""
			lines[#lines + 1] = G_ .. L["In the dungeon:|r"]
			for _, q in ipairs(d.inside) do lines[#lines + 1] = "  " .. D.QuestName(q) end
		end
		local e = d.entrance
		if e and e.m then
			local info = C_Map.GetMapInfo(e.m)
			lines[#lines + 1] = ""
			lines[#lines + 1] = G_ .. L["Entrance:|r "] .. (info and info.name or (L["Map "] .. e.m))
				.. (e.x and ("  %.1f, %.1f"):format(e.x * 100, e.y * 100) or "")
		end
		local j = D.Journal and D.Journal(d)
		if j and type(j.desc) == "string" and j.desc ~= "" then
			local desc = j.desc
			if #desc > 320 then desc = desc:sub(1, 320):gsub("%s+%S*$", "") .. " …" end
			lines[#lines + 1] = ""
			lines[#lines + 1] = "|cff8a8a8a" .. desc .. "|r"
		end
		c.body:SetText(table.concat(lines, "\n"))
		c.way:SetShown(e ~= nil)
		c.unhide:SetShown(D.BannerHidden and D.BannerHidden(d.key) or false)
		c.unhide:SetScript("OnClick", function()
			D.ShowBanner(d.key)
			c.unhide:Hide()
		end)
		c.plan:SetScript("OnClick", function() if ns.Replan then ns.Replan.Request(d.key or d.name) end end)
		c.way:SetScript("OnClick", function()
			if D.Waypoint(d) then print(L["|cff34c759made four Saga|r: Waypoint to the entrance of "] .. (d.name or d.key) .. L[" set."])
			else print(L["|cff34c759made four Saga|r: Waypoint did not work."]) end
		end)
	end

	function DG.refresh()
		if DG.split then DG.split.SetEntries(DG.entries()) end
	end
	-- (Dungeons.lua calls this on each check: quest log, level)
	if ns.Dungeons then
		ns.Dungeons.onChange = function() if DG.split and DG.split.list and DG.split.list:IsVisible() then DG.refresh() end end
	end
end

local function build()
	win = ns.NativeWindow.New({ name = "madefour_saga_planframe", title = L["Your plan"], icon = "Interface\\Icons\\INV_Misc_Map_01",
		width = 760, height = 560 })
	win:AddTab({ key = "steps", title = L["Steps"], icon = "Interface\\Icons\\INV_Misc_Map_01", build = function(page)
		split = ns.NativeWindow.Split(page, { listWidth = 340, onSelect = showStep, folded = true,
			cardAtlas = "Profession-background-card-leatherworking" })
	end, onShow = function() PV.Refresh(true) end })
	win:AddTab({ key = "overview", title = L["Overview"], icon = "Interface\\Icons\\INV_Misc_Note_01", build = function(page)
		local p = ns.NativeWindow.Panel(page, "Plan")
		p:SetPoint("TOPLEFT", 0, -4)
		p:SetPoint("BOTTOMRIGHT", 0, 0)
		overview = ns.NativeWindow.Figures(p, p.Title, { L["Plan of"], L["Goal"], L["Step"], L["quests"], L["Total"], L["Left"] })
		overview.SetWidth(320)
		-- delete the plan, after a question
		StaticPopupDialogs["MADEFOUR_SAGA_REMOVE_PLAN"] = {
			text = L["Delete this plan?\n\nThe guide shows no plan until a new one arrives."],
			button1 = L["Delete"], button2 = L["Cancel"],
			OnAccept = function()
				if api() and api().removePlan then api().removePlan() end
				fillOverview()
				PV.Refresh(true)
			end,
			timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
		}
		local del = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
		del:SetSize(140, 24)
		del:SetPoint("BOTTOMLEFT", 20, 16)
		del:SetText(L["Delete plan"])
		del:SetScript("OnClick", function()
			local _, _, plan = state()
			if plan then StaticPopup_Show("MADEFOUR_SAGA_REMOVE_PLAN") end
		end)
		overview.del = del
		-- a new plan from the cloud, asked for here (logic/Replan.lua: reloads the game so the app gets the request)
		local again = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
		again:SetSize(140, 24)
		again:SetPoint("LEFT", del, "RIGHT", 8, 0)
		again:SetText(L["Plan anew"])
		again:SetScript("OnClick", function() if ns.Replan then ns.Replan.Request(nil) end end)
		overview.pending = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		overview.pending:SetPoint("BOTTOMLEFT", del, "TOPLEFT", 0, 10)
		overview.pending:SetPoint("RIGHT", p, "RIGHT", -20, 0)
		overview.pending:SetJustifyH("LEFT")
	end, onShow = fillOverview })
	win:AddTab({ key = "dungeons", title = "Dungeons", icon = "Interface\\Icons\\INV_Misc_Key_14", build = function(page)
		DG.split = ns.NativeWindow.Split(page, { listWidth = 340, onSelect = DG.show,
			cardAtlas = "Profession-background-card-leatherworking" })
	end, onShow = DG.refresh })
end

-- jump: select the current step in the list (opening, or the step changed)
function PV.Refresh(toCurrent)
	if not (win and win.frame:IsShown()) then return end
	if split then
		local list, active, keyOf = entries()
		-- all sections start folded, the current step's section open (again on opening and each step change);
		-- when it moves on, the old one folds back
		if active ~= openKey and openKey then split.collapsed[openKey] = nil end
		if active and (toCurrent or active ~= openKey) then split.collapsed[active] = false end
		openKey = active
		split.SetEntries(list)
		if toCurrent then
			local _, idx = state()
			idx = (keyOf and keyOf[idx]) or idx
			split.Select(idx)
			-- and scrolled to it (in the middle)
			local box = rawget(split.list, "ScrollBox")
			if type(box) == "table" and box.ScrollToElementDataByPredicate then
				pcall(box.ScrollToElementDataByPredicate, box, function(d) return d.key == idx end,
					ScrollBoxConstants and ScrollBoxConstants.AlignCenter)
			end
		end
	end
	fillOverview()
end

-- the window on one tab: the dungeon banner's click opens the overview
function PV.ShowTab(key)
	if not win then build() end
	win:Show()
	win:SelectTab(key)
end
ns.PlanShowTab = PV.ShowTab

function PV.Toggle()
	if not win then build() end
	win:Toggle()
	if win.frame:IsShown() then PV.Refresh(true) end
end
madefour_saga_PlanToggle = PV.Toggle   -- /m4-saga plan (Names.lua)

if ns.On then
	ns.On("step", function() PV.Refresh(true) end)
	ns.On("guide", function() PV.Refresh(true) end)
end
