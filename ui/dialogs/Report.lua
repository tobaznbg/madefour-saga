-- Bug report: a player tells us that a quest or a step of the guide is wrong - a dialog with an optional text of up to
-- MAX_TEXT characters over several lines (the backend keeps up to 4000); the report goes to made four Data as an event
-- of kind "bug"
--   { q = quest, i = step index, k = step kind, g = guide (plan id), n = step text, txt = what the
-- player wrote, src = "list" | "log", lvl, m = map, x, y }
-- and reaches the planner with the next upload, like the ratings. Two buttons open it: "Melden" on the step block of
-- the quest list (QuestList.lua, ns.ReportOpen) and one right of "Zurück" in the quest details of the map's quest log.

local _, ns = ...
local L = ns.L

local MAX_TEXT = 2000

local function where()
	local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local p = m and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(m, "player")
	if p and p.GetXY then
		local x, y = p:GetXY()
		if x and y then return m, math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10 end
	end
	return m
end

local function send(ctx, text)
	local steps, idx, pid
	if ns.GuideState then steps, idx, pid = ns.GuideState() end
	local s = steps and idx and steps[idx]
	text = text and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
	local m, x, y = where()
	local ev = {
		src = ctx.src, q = ctx.q or (s and s.q), i = idx, k = s and s.k, g = pid,
		n = s and s.n, txt = text ~= "" and text:sub(1, MAX_TEXT) or nil, lvl = UnitLevel("player"), m = m, x = x, y = y,
	}
	ns.Send("bug", ev)
	local what = ctx.title or (ev.q and (C_QuestLog.GetTitleForQuestID(ev.q) or ("Quest " .. ev.q))) or (L["Step "] .. tostring(idx or "?"))
	print((L["|cff34c759made four Saga|r: Problem with “%s” reported – goes to the planner with the next upload. Thanks!"]):format(what))
end

-- the dialog: the question, a hint, a text field over several lines with a counter, and three buttons
local dlg
local function build()
	local ok, f = pcall(CreateFrame, "Frame", "madefour_saga_report", UIParent, "ButtonFrameTemplate")
	if not ok then f = CreateFrame("Frame", "madefour_saga_report", UIParent, "BasicFrameTemplateWithInset") end
	f:SetSize(460, 300)
	f:SetPoint("CENTER", 0, 80)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true); f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
	tinsert(UISpecialFrames, "madefour_saga_report")
	if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, f) end
	if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
	if f.portrait then f.portrait:Hide() end
	if f.SetTitle then f:SetTitle(L["Report a problem"]) elseif f.TitleText then f.TitleText:SetText(L["Report a problem"]) end

	f.question = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.question:SetPoint("TOPLEFT", 22, -36); f.question:SetPoint("RIGHT", f, "RIGHT", -22, 0)
	f.question:SetJustifyH("LEFT")
	f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.hint:SetPoint("TOPLEFT", f.question, "BOTTOMLEFT", 0, -4); f.hint:SetPoint("RIGHT", f, "RIGHT", -22, 0)
	f.hint:SetJustifyH("LEFT")
	f.hint:SetText(L["Optional, e.g. “NPC not there”, “does not drop”, “wrong place” – details welcome."])

	-- the text field: a box with a border, scrolling when the text is longer than it
	local box = CreateFrame("Frame", nil, f, "BackdropTemplate")
	box:SetPoint("TOPLEFT", f.hint, "BOTTOMLEFT", -4, -10)
	box:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 64)
	if box.SetBackdrop then
		box:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
			edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		box:SetBackdropColor(0, 0, 0, 0.5)
		box:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.8)
	end
	local sc = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
	sc:SetPoint("TOPLEFT", 8, -8); sc:SetPoint("BOTTOMRIGHT", -28, 8)
	local eb = CreateFrame("EditBox", nil, sc)
	eb:SetMultiLine(true); eb:SetAutoFocus(false); eb:SetMaxLetters(MAX_TEXT)
	eb:SetFontObject("ChatFontNormal")
	eb:SetWidth(380)
	eb:SetScript("OnEscapePressed", function() f:Hide() end)
	eb:SetScript("OnTextChanged", function(self)
		f.count:SetText(("%d / %d"):format(#self:GetText(), MAX_TEXT))
		if ScrollingEdit_OnTextChanged then pcall(ScrollingEdit_OnTextChanged, self, sc) end
	end)
	eb:SetScript("OnCursorChanged", function(self, x, y, w, h)
		if ScrollingEdit_OnCursorChanged then pcall(ScrollingEdit_OnCursorChanged, self, x, y, w, h) end
	end)
	sc:SetScrollChild(eb)
	box:EnableMouse(true)
	box:SetScript("OnMouseDown", function() eb:SetFocus() end)   -- (a click anywhere in the box writes)
	f.edit = eb
	f.count = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.count:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", -4, -4)

	local function button(text, fn)
		local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		b:SetText(text)
		local fs = b:GetFontString()
		b:SetSize(math.max(120, (fs and fs:GetStringWidth() or 0) + 30), 26)
		b:SetScript("OnClick", fn)
		return b
	end
	local report = button(L["Report"], function() f:Hide(); send(f.ctx or {}, f.edit:GetText()) end)
	-- rated "gruppe" like in the rating menu (the guide passes it over), the text goes along as a report
	local solo = button(L["Not doable solo"], function()
		f:Hide()
		local ctx = f.ctx or {}
		local q = ctx.q
		if not q and ns.GuideState then
			local steps, idx = ns.GuideState()
			local s = steps and idx and steps[idx]
			q = s and s.q
		end
		local txt = f.edit:GetText() or ""
		if txt:match("%S") then send(ctx, "[solo nicht machbar] " .. txt) end
		if q and ns.RateQuest then ns.RateQuest(q, "gruppe")
		else print(L["|cff34c759made four Saga|r: no quest for this step – not rated."]) end
	end)
	local cancel = button(CANCEL or L["Cancel"], function() f:Hide() end)
	local GAP = 10
	local total = report:GetWidth() + solo:GetWidth() + cancel:GetWidth() + 2 * GAP
	report:SetPoint("BOTTOMLEFT", f, "BOTTOM", -total / 2, 20)
	solo:SetPoint("LEFT", report, "RIGHT", GAP, 0)
	cancel:SetPoint("LEFT", solo, "RIGHT", GAP, 0)
	return f
end

local function open(title, ctx)
	dlg = dlg or build()
	dlg.ctx = ctx
	dlg.question:SetText((L["What is wrong with “%s”?"]):format(title))
	dlg.edit:SetText("")
	dlg:Show()
	dlg.edit:SetFocus()
end

-- q: the quest (nil: the guide's current step); src: where the button was
ns.ReportOpen = function(q, src)
	local title
	if q then title = C_QuestLog.GetTitleForQuestID(q) or ("Quest " .. q) end
	if not title then
		local steps, idx
		if ns.GuideState then steps, idx = ns.GuideState() end
		local s = steps and idx and steps[idx]
		title = s and ((s.q and C_QuestLog.GetTitleForQuestID(s.q)) or s.n) or L["this step"]
		title = title:gsub("%s*%(.*$", "")
	end
	open(title, { q = q, src = src, title = title })
end

-- the quest details of the map's quest log: a button right of "Zurück"
local function detailQuest()
	local q = QuestMapFrame_GetDetailQuestID and QuestMapFrame_GetDetailQuestID()
	if (not q or q == 0) and QuestMapFrame and QuestMapFrame.DetailsFrame then q = QuestMapFrame.DetailsFrame.questID end
	if (not q or q == 0) and C_QuestLog.GetSelectedQuest then q = C_QuestLog.GetSelectedQuest() end
	if q and q ~= 0 then return q end
end
local hooked
local function hookDetails()
	if hooked then return true end
	local df = QuestMapFrame and QuestMapFrame.DetailsFrame
	local back = df and (df.BackButton or (df.BackFrame and df.BackFrame.BackButton))
	if not back then return false end
	hooked = true
	local b = CreateFrame("Button", nil, back:GetParent(), "UIPanelButtonTemplate")
	b:SetText(L["Report a problem"])
	b:SetSize(math.max(100, (b:GetFontString() and b:GetFontString():GetStringWidth() or 80) + 24), back:GetHeight() > 0 and back:GetHeight() or 22)
	b:SetPoint("LEFT", back, "RIGHT", 4, 0)
	b:SetFrameLevel(back:GetFrameLevel())
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(L["Report a problem"], 1, 1, 1)
		GameTooltip:AddLine(L["Quest or guide step broken? Goes to the planner."], 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function() ns.ReportOpen(detailQuest(), "log") end)
	return true
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self)
	if hookDetails() then self:UnregisterAllEvents() end
end)
