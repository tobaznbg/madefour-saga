-- core/Locale.lua: the texts of made four Saga in the client's language. The code writes English (L["..."]);
-- locale/<code>.lua (only the client's own language loads) puts the translation next to it. A text without a
-- translation shows in English. Format strings keep their placeholders (%s, %d) in the same order.
local _, ns = ...
ns.L = setmetatable({}, { __index = function(_, key) return key end })
ns.LOCALE = GetLocale and GetLocale() or "enUS"
-- a locale file: ns.Translate("deDE", { ["English"] = "Deutsch", ... }) - applied only for the client's language
function ns.Translate(code, t)
	if code ~= ns.LOCALE and not (code == "esES" and ns.LOCALE == "esMX") then return end
	for k, v in pairs(t) do rawset(ns.L, k, v) end
end
