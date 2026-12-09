-- dev/StepDebug.lua (development only): the debug window under the step window - the step's times (quest time left,
-- planned against actual), the rest to the goal, XP/h, the plan's stamp and its raw step. /m4-saga dev timing
-- switches it on and off; ui/hud/StepWindow.lua fills the lines.
local _, ns = ...

ns.BuildStepDebug = function(win, G, WIN_W)
	-- the debug window (off unless /m4-saga dev timing): a window of its own, same ground, moved on its own (position kept in
	-- G.dbgPoint; first time under the guide window); shown only while the guide window is
	local dbg = CreateFrame("Frame", "madefour_saga_debugframe", UIParent, "BackdropTemplate")
	dbg:SetSize(WIN_W, 60)
	dbg:SetFrameStrata("MEDIUM")
	dbg:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" }); dbg:SetBackdropColor(0, 0, 0, 0.35)
	dbg:SetClampedToScreen(true)
	dbg:EnableMouse(true); dbg:SetMovable(true); dbg:RegisterForDrag("LeftButton")
	dbg:SetScript("OnDragStart", dbg.StartMoving)
	dbg:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		-- top left as well: its height changes with its lines
		local l, t = self:GetLeft(), self:GetTop()
		if l and t then
			self:ClearAllPoints(); self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
			G.dbgPoint = { "TOPLEFT", "BOTTOMLEFT", l, t }
		end
	end)
	local dp = G.dbgPoint
	if dp then dbg:SetPoint(dp[1], UIParent, dp[2], dp[3], dp[4])
	else dbg:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", win:GetLeft() or 400, (win:GetBottom() or 300) - 3) end
	dbg:Hide()
	win.dbg = dbg
	local function dfs(font)
		local t_ = dbg:CreateFontString(nil, "OVERLAY", font)
		t_:SetJustifyH("LEFT"); t_:SetWidth(WIN_W - 24)
		return t_
	end
	win.qdelta = dfs("GameFontNormalLarge")   -- (ns.QuestDelta)
	win.timing = dfs("GameFontHighlightSmall")
	win.rest = dfs("GameFontDisableSmall")
	win.xp = dfs("GameFontDisableSmall")
	win.stamp = dfs("GameFontDisableSmall")
	win.raw = dfs("GameFontDisableSmall")
end

ns.DevCommand("timing", "the step window's debug panel (times, rest, XP/h, the raw step) on / off", function()
	if madefour_saga_GuideCmd then madefour_saga_GuideCmd("debug") end
end)
