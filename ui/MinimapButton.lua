-- Minimap: round button at the minimap edge, draggable around it (as in m4-made four app's Minimap.lua).
-- Left click: the plan window (PlanView.lua); right click: the step window on / off. Position in
-- madefour_saga_db.minimap.angle. The icon: Saga's compass (media/saga_round.tga; the addon list: media/saga_icon.tga).
local ADDON, ns = ...
local L = ns.L

local RADIUS_PAD = 5
local button, db

local function place()
	local angle = math.rad(db.angle or 225)
	local r = (Minimap:GetWidth() / 2) + RADIUS_PAD
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function create()
	madefour_saga_db = madefour_saga_db or {}
	madefour_saga_db.minimap = madefour_saga_db.minimap or {}
	db = madefour_saga_db.minimap
	if db.hide or button then return end
	button = CreateFrame("Button", "madefour_saga_minimapbutton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local bg = button:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(20, 20)
	bg:SetPoint("CENTER")
	bg:SetColorTexture(0.08, 0.08, 0.09, 1)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(22, 22)
	icon:SetPoint("CENTER")
	icon:SetTexture("Interface\\AddOns\\madefour-saga\\media\\saga_round")
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	button:SetScript("OnClick", function(_, mouse)
		if IsShiftKeyDown() and ns.SettingsToggle then
			ns.SettingsToggle()
		elseif mouse == "RightButton" then
			if ns.GuideAPI then ns.GuideAPI.toggle() end
		elseif ns.PlanView then
			ns.PlanView.Toggle()
		end
	end)
	button:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local scale = Minimap:GetEffectiveScale()
			local cx, cy = GetCursorPosition()
			db.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
			place()
		end)
	end)
	button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine(L["made four Saga"])
		local steps, idx = nil, nil
		if ns.GuideState then steps, idx = ns.GuideState() end
		if steps then
			local rest = 0
			for j = idx or 1, #steps do rest = rest + (tonumber(steps[j].s) or 0) end
			GameTooltip:AddLine((L["Step %d / %d · %s left"]):format(idx or 1, #steps,
				ns.GuideAPI and ns.GuideAPI.fmtTime(rest) or ""), 0.8, 0.8, 0.8)
		else
			GameTooltip:AddLine(L["No plan loaded"], 0.8, 0.8, 0.8)
		end
		GameTooltip:AddLine(L["Left-click: plan  ·  right-click: step window"], 0.6, 0.6, 0.6)
		GameTooltip:AddLine(L["Shift-click: settings"], 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	place()
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function() pcall(create) end)
