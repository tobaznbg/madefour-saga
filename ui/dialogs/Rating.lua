-- ui/dialogs/Rating.lua: the small menu to rate a quest (logic in ui/hud/StepWindow.lua: rateQuest, ns.RateQuest).
--   ns.RatingMenu(anchor, q, questName, ratings) shows it above anchor, or hides it when it is open
local _, ns = ...
local L = ns.L
local rmenu
ns.RatingMenu = function(anchor, q, qn, RATINGS)
	if rmenu and rmenu:IsShown() then rmenu:Hide(); return end
	if not rmenu then
		rmenu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
		rmenu:SetBackdrop({ bgFile = "Interface/Tooltips/UI-Tooltip-Background", edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
			edgeSize = 14, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		rmenu:SetBackdropColor(0, 0, 0, 0.95)
		rmenu:SetFrameStrata("DIALOG")
		rmenu:EnableMouse(true)
		rmenu.title = rmenu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		rmenu.title:SetPoint("TOPLEFT", 12, -10); rmenu.title:SetWidth(236); rmenu.title:SetJustifyH("LEFT")
		rmenu.rows = {}
		for i, r in ipairs(RATINGS) do
			local b = CreateFrame("Button", nil, rmenu)
			b:SetSize(236, 20)
			b:SetPoint("TOPLEFT", 12, -32 - (i - 1) * 22)
			b:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight", "ADD")
			local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			t:SetPoint("LEFT", 4, 0); t:SetText(r[2])
			b.v = r[1]
			rmenu.rows[i] = b
		end
		rmenu:SetSize(260, 40 + #RATINGS * 22)
	end
	rmenu.title:SetText(qn or (L["Quest %d"]):format(q))
	for _, b in ipairs(rmenu.rows) do
		b:SetScript("OnClick", function()
			rmenu:Hide()
			ns.RateQuest(q, b.v, qn)
		end)
	end
	rmenu:ClearAllPoints()
	rmenu:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 6, 4)
	rmenu:Show()
end
