-- Weights: relations the AI data test rulings fixed (tools/aitest, area weights): lua tests/weights_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", {})
local Score, Weights = W.ns.Score, W.ns.Weights

for key, s in pairs(Weights.HUNTER) do assert(s.max.ap == s.max.rap, "hunter " .. key .. " ap == rap") end
assert(Weights.DRUID.feralbear.max.ap > 0, "bear ap counts")
for class, specs in pairs(Weights) do
	for key, s in pairs(specs) do
		if s.role == "healer" then assert((s.max.sp or 0) >= s.max.heal, class .. " " .. key .. " sp >= heal") end
	end
end
assert(Weights.PALADIN.ret.max.sp < 0.5, "ret sp minor")
local prot = Weights.PALADIN.prot
assert(prot.max.int > 0 and prot.max.mp5 > 0, "prot paladin mana")

-- Leveling keeps the relations: k0526, 10 int + 4 mp5 + 10 sta beats 15 sta for a level 30 prot paladin.
local w = Score.Resolve(prot, 30)
assert(10 * w.int + 4 * w.mp5 + 10 * w.sta > 15 * w.sta)
local holy = Score.Resolve(Weights.PALADIN.holy, 30)
assert(holy.sp >= holy.heal, "leveling healer sp >= heal")

-- Profiles: easygear is ns.Weights; a bracket wins up to its level, max after it (at 60 too, unless a bracket reaches 60);
-- unknown profile or spec falls back to easygear.
local SW, ns = W.ns.StatWeights, W.ns
local ret = Weights.PALADIN.ret
assert(ns.WeightProfiles.easygear == Weights and SW.Get("PALADIN", "ret", 30, "easygear") == ret.max)
assert(SW.Get("PALADIN", "ret", 30, "nope") == ret.max and SW.Get("PALADIN", "nope", 30, "easygear") == nil)
local b20, b40 = { str = 2 }, { str = 3 }
ns.WeightProfiles.test = { PALADIN = { ret = { max = { str = 9 }, brackets = { { upTo = 20, stats = b20 }, { upTo = 40, stats = b40 } } } } }
assert(SW.Get("PALADIN", "ret", 20, "test") == b20 and SW.Get("PALADIN", "ret", 21, "test") == b40 and SW.Get("PALADIN", "ret", 45, "test").str == 9)
assert(SW.Get("PALADIN", "ret", 60, "test").str == 9 and SW.Get("WARRIOR", "arms", 30, "test") == Weights.WARRIOR.arms.max)
local b60 = { str = 4 }
ns.WeightProfiles.test.PALADIN.ret.brackets[3] = { upTo = 60, stats = b60 }
assert(SW.Get("PALADIN", "ret", 60, "test") == b60 and SW.Get("PALADIN", "ret", 40, "test") == b40, "an upTo = 60 bracket replaces max at 60")
ns.WeightProfiles.test = nil

-- For: custom scores with its base and that spec's multipliers; others ignore mult; nothing stored = the default (leveling).
local mult = { str = 2 }
local function pair(a, b) return tostring(a) .. "/" .. tostring(b) end
assert(pair(SW.For(nil, "ret")) == "leveling/nil" and pair(SW.For({ profile = "leveling", mult = { ret = mult } }, "ret")) == "leveling/nil")
assert(select(2, SW.For({ profile = "custom", base = "leveling", mult = { ret = mult } }, "ret")) == mult)
assert(SW.For({ profile = "custom", base = "leveling", mult = { ret = mult } }, "ret") == "leveling")
assert(pair(SW.For({ profile = "custom", base = "junk", mult = { holy = mult } }, "ret")) == "leveling/nil" and pair(SW.For({ profile = "junk" }, "ret")) == "leveling/nil")
assert(pair(SW.For({ profile = "easygear" }, "ret")) == "easygear/nil", "easygear stays a base for the tools")

-- Keys: the stats a spec uses in either profile, in the editor's order; casters and healers get wand DPS, zero stats are
-- left out.
local retKeys = table.concat(SW.Keys("PALADIN", "ret"), ",")
local at = {}
for i, k in ipairs(SW.Keys("PALADIN", "ret")) do at[k] = i end
local order = { "str", "agi", "sta", "int", "sp", "hit", "crit", "haste", "expertise", "dps" }
for i = 2, #order do assert(at[order[i - 1]] < at[order[i]], retKeys) end
assert(retKeys:find("^str,") and retKeys:find("dps$"), retKeys)
local bear = table.concat(SW.Keys("DRUID", "feralbear"), ",")
assert(not bear:find("def") and not bear:find("dps"), bear)
assert(SW.Keys("MAGE", "frost")[#SW.Keys("MAGE", "frost")] == "wand")

-- The fitted Leveling profile (Data/WeightsLeveling.lua, tools/weightfit): brackets ascending to 59, or to 60 where fit --level 60 added one (else 60 is Gear Herald's),
-- no negative weight, the spec's main stat above 0, Get marks its brackets fitted; forms ignore weapon DPS. A spec the
-- fit's real-engine check rejected is absent and keeps Gear Herald's weights (tools/weightfit/out/fit.txt).
local fit, fitted = assert(ns.WeightsLeveling, "ns.WeightsLeveling"), 0
local function checkFit(class, key, s, f)
	local name = class .. " " .. key
	local main, top = nil, -1
	for _, k in ipairs({ "str", "agi", "sta", "int", "sp", "heal" }) do if (s.max[k] or 0) > top then main, top = k, s.max[k] or 0 end end
	local last = 0
	for _, b in ipairs(f.brackets) do
		assert(b.upTo > last, name .. " ascending")
		last = b.upTo
		for k, v in pairs(b.stats) do assert(type(v) == "number" and v >= 0, name .. " " .. k) end
		assert((b.stats[main] or 0) > 0, name .. " main stat " .. main)
		if key == "feralcat" or key == "feralbear" then assert(not b.stats.dps, name .. " dps") end
	end
	assert(last == 59 or last == 60, name .. " brackets to 59 or 60")
	assert(f.suffix == nil or f.suffix == "best", name .. " suffix rule")
	local stats, isFit = SW.Get(class, key, 30, "leveling")
	assert(isFit == true and stats == f.brackets[5].stats, name .. " bracket 30-34")
end
for class, specs in pairs(Weights) do
	for key, s in pairs(specs) do
		local f = fit[class] and fit[class][key]
		local b60 = f and f.brackets[#f.brackets].upTo == 60 and f.brackets[#f.brackets].stats
		assert(SW.Get(class, key, 60, "leveling") == (b60 or s.max) and select(2, SW.Get(class, key, 30, "easygear")) == false)
		if f then
			checkFit(class, key, s, f)
			fitted = fitted + 1
		else
			assert(select(2, SW.Get(class, key, 30, "leveling")) == false, class .. " " .. key)
		end
	end
end
assert(fitted >= 20, fitted .. " specs fitted")

-- Resolve: mult applies last, so it scales the weight in use, healer table and floors included.
local plain = Score.Resolve(Weights.PALADIN.holy, 30)
local x2 = Score.Resolve(Weights.PALADIN.holy, 30, false, nil, { int = 2, sta = 0 })
assert(x2.int == plain.int * 2 and x2.sta == 0 and x2.sp == plain.sp, "mult after the leveling table")

-- The player's store: Default (leveling) or Custom; changing a stat makes it custom on leveling; the score follows at once.
W.class = "PALADIN"
W.login()
local fired = {}
for _, msg in ipairs({ "EG_WEIGHTS_CHANGED", "EG_PREFS_CHANGED" }) do ns.On(msg, function() fired[#fired + 1] = msg end) end
local store = SW.Store()
assert(store.profile == "leveling" and store.base == "leveling" and next(store.mult) == nil, "new character: leveling")
assert(table.concat(SW.PROFILES, ",") == "leveling,custom", "the player's choices")
local sword = { slot = 13, cls = 2, sub = 7, stats = { str = 10 } }
local staff = { slot = 13, cls = 2, sub = 7, stats = { int = 10 } }
local function value(item) return Score.Value(item, Score.Build({ class = "PALADIN", spec = "ret", level = 30, equipped = {}, totals = {}, skills = {} }), 16) end
local strLev, intLev = value(sword), value(staff)
SW.SetMult("ret", "str", 2)
assert(table.concat(fired, ",") == "EG_WEIGHTS_CHANGED,EG_PREFS_CHANGED", table.concat(fired, ","))
assert(store.profile == "custom" and store.base == "leveling" and store.mult.ret.str == 2)
assert(math.abs(value(sword) - 2 * strLev) < 1e-9 and value(staff) == intLev, "Strength x2 doubles Strength only")
local st = Score.Build({ class = "PALADIN", spec = "ret", level = 30, equipped = {}, totals = {}, skills = {} })
assert(st.profile == "leveling")
-- An explicit store overrides the player's; profile = "easygear" still scores Gear Herald's table (tools, specs).
local other = Score.Build({ class = "PALADIN", spec = "ret", level = 30, weights = { profile = "easygear" }, equipped = {}, totals = {}, skills = {} })
assert(other.profile == "easygear" and other.w.str == Score.Resolve(Weights.PALADIN.ret, 30).str, "explicit easygear store")
-- Clamped and rounded; back to 1 removes the entry.
SW.SetMult("ret", "str", 7)
assert(store.mult.ret.str == 3)
SW.SetMult("ret", "str", 1.04)
assert(store.mult.ret == nil and store.profile == "custom")
SW.SetMult("ret", "int", 0)
assert(value(staff) < intLev and store.mult.ret.int == 0)
-- Cycling away keeps the multipliers; Custom again uses them; Reset clears them and returns to leveling.
SW.SetProfile("leveling")
assert(store.profile == "leveling" and store.mult.ret.int == 0 and value(staff) == intLev)
SW.SetProfile("custom")
assert(store.profile == "custom" and store.base == "leveling" and value(staff) < intLev)
SW.SetProfile("bogus")
assert(store.profile == "custom")
SW.Reset()
assert(store.profile == "leveling" and next(store.mult) == nil and value(staff) == intLev)
-- A tool may still put the store on easygear (tools/weightfit compare); a stat change then builds on it.
SW.SetProfile("easygear")
SW.SetMult("ret", "str", 2)
assert(store.profile == "custom" and store.base == "easygear")
SW.Reset()
assert(store.profile == "easygear")

io.stdout:write("weights_spec: all checks passed\n")
