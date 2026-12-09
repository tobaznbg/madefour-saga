-- logic/Detours.lua: the way back to the step's continent or a faster way there (flight, zeppelin), and the line
-- about levels against the plan - texts for the step window.
local _, ns = ...
local L = ns.L
local ctx = ns.QuestState.ctx
local inLog = ns.QuestState.inLog
local vec = ns.Navigation.vec
local playerOn = ns.PlayerOn
local function plannedLevel(...) return ns.GuideProgress.plannedLevel(...) end
local function stepLine(s) return ns.StepText.Line(s) end
local DT = {}
ns.Detours = DT

-- detours -------------------------------------------------------------------------------------------------------
-- Off the plan's way: the way back to the current step - walk when it is near, else from the flight point nearest to
-- the player to the one nearest to the step (ns.TaxiNodes, Horde), or first back to the step's continent.
local CONT = { [1414] = "Kalimdor", [1415] = L["the Eastern Kingdoms"] }
local BACK_WALK_YD = 1500

-- point (x, y) of map m on continent map cm (nil when it lies elsewhere)
local function onCont(m, x, y, cm)
	if m == cm then return x, y end
	local cont, wx, wy = ns.WorldOf(m, x, y)
	local cx, cy = ns.ToMap(cont, wx, wy, cm)
	if cx and cx >= 0 and cx <= 1 and cy >= 0 and cy <= 1 then return cx, cy end
end

local function nearestFP(cm, x, y)
	local best, bd
	for id, n in pairs(ns.TaxiNodes or {}) do
		n.id = id   -- (fpName: the client's name by id)
		if n[1] == cm and not n[4]:find("^Generic") then
			local d = vec(cm, x, y, n[2], n[3])
			if d and (not bd or d < bd) then best, bd = n, d end
		end
	end
	return best
end

local function fpName(n) return ((ns.StepText.Fp(n.id) or n[4]):match("^([^,]+)")) end

local function wayBack_(s)
	local m = s and ((s.path and s.path[1]) or s.m)
	if not m then return nil end
	local x, y = s.x, s.y
	if s.path and s.path[2] then x, y = s.path[2], s.path[3] end
	if not x then return nil end
	for cm, contName in pairs(CONT) do
		local tx, ty = onCont(m, x, y, cm)
		if tx then
			local px, py = playerOn(cm)
			if not px then
				-- on the other continent: the Horde zeppelin at once - Orgrimmar <> Tirisfal / Grom'gol, the end nearest to the
				-- step (or to the player); a flight to Orgrimmar first when far from it. Second value: the window's head instead of
				-- the step's.
				local ZEP = { { "Tirisfal", 0.4450, 0.2550 }, { "Grom'gol", 0.4500, 0.8470 } }   -- (east end, continent map)
				local OG = { 0.5810, 0.4534 }
				if cm == 1415 then
					local best, bd
					for _, z in ipairs(ZEP) do
						local d_ = vec(1415, tx, ty, z[2], z[3])
						if d_ and (not bd or d_ < bd) then best, bd = z, d_ end
					end
					best = best or ZEP[1]
					local kx, ky = playerOn(1414)
					local pre = ""
					if kx then
						local dk = vec(1414, kx, ky, OG[1], OG[2])
						local a = nearestFP(1414, kx, ky)
						if dk and dk > BACK_WALK_YD and a and not fpName(a):find("^Orgrimmar") then pre = (L["Flight %s > Orgrimmar, "]):format(fpName(a)) end
					end
					return (L["%sZeppelin Orgrimmar > %s, then: %s"]):format(pre, best[1], stepLine(s)), L["Zeppelin to "] .. best[1]
				elseif cm == 1414 then
					local ex, ey = playerOn(1415)
					local best, bd
					for _, z in ipairs(ZEP) do
						local d_ = ex and vec(1415, ex, ey, z[2], z[3])
						if d_ and (not bd or d_ < bd) then best, bd = z, d_ end
					end
					best = best or ZEP[1]
					return (L["Zeppelin %s > Orgrimmar, then: %s"]):format(best[1], stepLine(s)), L["Zeppelin to Orgrimmar"]
				end
				return (L["Then back to %s, then: %s"]):format(contName, stepLine(s))
			end
			local d = vec(cm, px, py, tx, ty)
			-- in walking range nothing to say: distance and arrow show the way
			if d and d < BACK_WALK_YD then return nil end
			local a, b = nearestFP(cm, px, py), nearestFP(cm, tx, ty)
			if a and b and a ~= b then
				return (L["Then: flight %s > %s, then: %s"]):format(fpName(a), fpName(b), stepLine(s))
			end
			return nil
		end
	end
end

-- the level against the plan: only from 3 levels off, and only said, nothing else
local function levelHint_()
	local pl = plannedLevel(ctx.G.idx)
	if not pl then return nil end
	local d = UnitLevel("player") - pl
	if math.abs(d) < 3 then return nil end
	return (L["You are %d levels %s the plan – planning again is worth it"]):format(math.abs(d), d > 0 and L["above"] or L["below"])
end

DT.onCont = onCont
DT.nearestFP = nearestFP
DT.fpName = fpName
DT.wayBack = wayBack_
DT.levelHint = levelHint_
