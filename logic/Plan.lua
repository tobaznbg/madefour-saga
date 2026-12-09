-- logic/Plan.lua: the character's guides from made four Data (plan, then plan.guides; one per kind, the newest), the one
-- to show, and the progress kept per guide (madefour_saga_db.guide: idx / delta / stepSpent of the one shown, prog[id]
-- of the others).
local _, ns = ...
local L = ns.L

local PL = {}
ns.Plan = PL
local ctx = ns.QuestState.ctx

-- "Stufe bis 60" / "Dungeon-Vorquests"
local function kindText(g)
	if g.kind == "dungeon" then
		if not g.dungeon then return L["Dungeon pre-quests"] end
		-- the plan names the dungeon by its key: the readiness list has its name
		local d = ns.Dungeons and ns.Dungeons.Match and ns.Dungeons.Match(g.dungeon)
		return L["Pre-quests "] .. tostring(d and d.name or g.dungeon)
	end
	if g.kind == "goal" then return L["Quest goal"] end
	return L["Level up to "] .. tostring(g.targetLevel or 60)
end

-- progress of a guide: the one shown lives in G.idx / G.delta / G.stepSpent, the others in G.prog[id]
local function guideStep(g)
	if ctx.G.planId == g.id then return ctx.G.idx or 1 end
	local p = ctx.G.prog and ctx.G.prog[g.id]
	return p and p.idx or 1
end

-- the guides of this character in the data addon: plan, then plan.guides (each a plan of its own)
local function collect(data)
	local out = {}
	if type(data) ~= "table" then return out end
	local me = UnitName("player")
	local function add(g)
		if type(g) ~= "table" or type(g.steps) ~= "table" or #g.steps == 0 or not g.id then return end
		-- the data addon holds the plans of every character played lately: only the logged-in one's count
		local pc = type(g.char) == "string" and g.char:match("([^-]+)$")
		if pc and me and pc ~= me then return end
		out[#out + 1] = g
	end
	local function addPlan(p)
		if type(p) ~= "table" then return end
		add(p)
		if type(p.guides) == "table" then for _, g in ipairs(p.guides) do add(g) end end
	end
	-- plan: the character the app saw last; plans: the others
	addPlan(data.plan)
	if type(data.plans) == "table" then
		for _, p in pairs(data.plans) do addPlan(p) end
	end
	return out
end

local GLYPH = { ["→"] = "-", ["⇒"] = "-", ["➜"] = "-", ["➔"] = "-", ["←"] = "<-", ["↔"] = "<->",
	["≈"] = "ca. ", ["≤"] = "<=", ["≥"] = ">=", ["✓"] = "ok", ["✔"] = "ok", ["✗"] = "x", ["…"] = "..." }
local function cleanText(t, seen)
	seen = seen or {}
	if seen[t] then return end
	seen[t] = true
	for k, v in pairs(t) do
		if type(v) == "string" and v:find("[\226-\244]") then
			for from, to in pairs(GLYPH) do v = v:gsub(from, to) end
			t[k] = v
		elseif type(v) == "table" then
			cleanText(v, seen)
		end
	end
end

local PROG_KEEP = 30
-- the progress of the guide shown so far is put away, g's own comes back (a guide never shown starts at step 1)
function PL.SwitchProgress(G, g)
	G.prog = G.prog or {}
	if G.planId and G.planId ~= g.id then
		G.prog[G.planId] = { idx = G.idx, delta = G.delta, spent = G.stepSpent, at = time() }
	end
	if G.planId ~= g.id then
		local p = G.prog[g.id]
		G.planId, G.idx, G.delta, G.stepSpent = g.id, p and p.idx or 1, p and p.delta or 0, p and p.spent or 0
		G.prog[g.id] = nil
		if not p then G.shown = true end
	end
	-- the progress of at most PROG_KEEP other guides is kept (oldest first out)
	local n, oldest = 0, nil
	for id, p in pairs(G.prog) do
		n = n + 1
		if not oldest or (p.at or 0) < (G.prog[oldest].at or 0) then oldest = id end
	end
	if n > PROG_KEEP and oldest then G.prog[oldest] = nil end
end

-- the guides to offer: of each kind only the newest (every plan made stays active, so several of
-- the same kind could pile up); the ones the player deleted left out; glyphs the game font lacks replaced
function PL.Guides(data, CS)
	local guides = collect(data)
	local newestOf, keep = {}, {}
	local function at(g) return tostring(g.createdAt or g.id) end
	local function kindKey(g) local k = g.kind or "level"; return k == "dungeon" and (k .. "|" .. tostring(g.dungeon or "")) or k end
	for _, g in ipairs(guides) do
		local k = kindKey(g)
		if not newestOf[k] or at(g) > at(newestOf[k]) then newestOf[k] = g end
	end
	for _, g in ipairs(guides) do if newestOf[kindKey(g)] == g then keep[#keep + 1] = g end end
	-- deleted by the player: this character's list leaves it out; a newer plan shows as usual
	guides = {}
	for _, g in ipairs(keep) do if not (CS.removed and CS.removed[g.id]) then guides[#guides + 1] = g end end
	cleanText(guides)
	return guides
end

-- the guide to show: the newest (the plan just made); one picked by hand holds until a newer one comes
function PL.Pick(guides, CS)
	local newest
	for _, g in ipairs(guides) do
		if not newest or tostring(g.createdAt or g.id) > tostring(newest.createdAt or newest.id) then newest = g end
	end
	for _, g in ipairs(guides) do
		if g.active == true and not (newest.active == true and tostring(newest.createdAt or newest.id) >= tostring(g.createdAt or g.id)) then newest = g end
	end
	local pick
	if CS.sel and newest and CS.selNewest == newest.id then
		for _, g in ipairs(guides) do if g.id == CS.sel then pick = g end end
	end
	if not pick then CS.sel, CS.selNewest = nil, nil end
	pick = pick or newest
	return pick
end

PL.KindText, PL.GuideStep, PL.Collect, PL.CleanText = kindText, guideStep, collect, cleanText
