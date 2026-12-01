-- Golden set: the locked known-correct cases of tests/golden/cases.lua (built by tools/simval/golden.lua: sim truth
-- plus 4+ agreeing sources). Each expected item must be in our top 3 for a fresh character at that level, as the
-- Suggest list shows it. Fails when the pass rate drops below the file's min; GOLDEN_STRICT=1 also fails on any case
-- that is not a known failure. Runs on the shipped data and default weights: lua GearHerald/tests/golden_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local repo = here .. "/.."
local G = dofile(here .. "/golden/cases.lua")
local SLOT = { Head = 1, Neck = 2, Shoulder = 3, Chest = 5, Waist = 6, Legs = 7, Feet = 8, Wrist = 9, Hands = 10, Finger = 11, Trinket = 13, Back = 15, MainHand = 16, SecondaryHand = 17, Ranged = 18 }
local PREFS = { src = {}, maxEffort = 5, onlyZone = false }

local function data(file)
	local t = {}
	assert(loadfile(repo .. "/Data/" .. file .. ".lua"))("GearHerald", t)
	return t
end
local items, zones = data("Items").Items, data("Zones").Zones

local engines = {}
local function engine(class)
	if engines[class] then return engines[class] end
	local W = dofile(here .. "/wow.lua")(repo, { items = items, zones = zones, class = class, level = 20, effects = true })
	W.login()
	engines[class] = W.ns
	return W.ns
end

local pass, fixed, broken = 0, {}, {}
local tiers = { high = { 0, 0 }, medium = { 0, 0 }, low = { 0, 0 } }
for _, c in ipairs(G.cases) do
	local class, spec, L, slot, id = c[1], c[2], c[3], c[4], c[5]
	local ctx = { class = class, spec = spec, level = L, playerLevel = L, faction = "Alliance", money = 1e9, prefs = PREFS, solo = false, equipped = {}, bags = {}, bank = {}, totals = {} }
	local rows = engine(class).Suggest.For(SLOT[slot], ctx)
	local ok = false
	for i = 1, math.min(3, #rows) do if rows[i].itemID == id then ok = true end end
	local t = tiers[c.trust or "high"]
	t[2] = t[2] + 1
	local label = ("%s/%s L%d %s %d"):format(class, spec, L, slot, id)
	if ok then
		pass, t[1] = pass + 1, t[1] + 1
		if c.known then fixed[#fixed + 1] = label end
	elseif not c.known then broken[#broken + 1] = label .. (rows[1] and (" (our #1 %d)"):format(rows[1].itemID) or " (no rows)") end
end

local n = #G.cases
local rate = n > 0 and pass / n or 0
io.write(("     golden: %d/%d in our top 3 (%.1f%%, min %.0f%%); by sim trust high %d/%d, medium %d/%d, low %d/%d; %d known failures now pass, %d new failures\n"):format(
	pass, n, 100 * rate, 100 * G.min, tiers.high[1], tiers.high[2], tiers.medium[1], tiers.medium[2], tiers.low[1], tiers.low[2], #fixed, #broken))
for i = 1, math.min(15, #broken) do io.write("       new failure: ", broken[i], "\n") end
if #broken > 15 then io.write(("       ... and %d more\n"):format(#broken - 15)) end
for i = 1, math.min(10, #fixed) do io.write("       now passes: ", fixed[i], " (rebuild the golden set to lock it)\n") end
assert(rate >= G.min, ("golden pass rate %.1f%% is below the minimum %.0f%%"):format(100 * rate, 100 * G.min))
assert(os.getenv("GOLDEN_STRICT") ~= "1" or #broken == 0, #broken .. " golden cases fail that are not known failures")
