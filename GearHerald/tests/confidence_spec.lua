-- Data/Confidence.lua (tools/simval/confidence.lua): which spec and level brackets the combat sims checked.
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local path = here .. "/../Data/Confidence.lua"
local MAX_BYTES = 2048

local f = assert(io.open(path, "rb"), "missing " .. path)
local size = f:seek("end")
f:close()
assert(size < MAX_BYTES, "Confidence.lua is " .. size .. " bytes, limit " .. MAX_BYTES)

local ns = {}
assert(loadfile(path))("GearHerald", ns)
local Weights = dofile(here .. "/wow.lua")(here .. "/..", {}).ns.Weights
local LEVELS = { [30] = true, [40] = true, [50] = true, [60] = true }
for key, levels in pairs(assert(ns.SimChecked, "ns.SimChecked missing")) do
	local class, spec = key:match("^(%u+)/(%l+)$")
	local w = assert(class and (Weights[class] or {})[spec], "not a CLASS/spec key: " .. key)
	for L, v in pairs(levels) do assert(LEVELS[L] and v == true, key .. ": bad level " .. tostring(L)) end
	assert(not (levels[60] and (w.role == "tank" or w.role == "healer")), key .. ": a " .. w.role .. " is not simmed at 60")
end
