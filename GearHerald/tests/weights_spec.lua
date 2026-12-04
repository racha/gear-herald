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

-- Tank audit: avoidance at 60 holds at least the default profile's 55-59 weights; healers' spell power heals point for
-- point in every bracket; paladin and shaman healers' Spirit at most half their Int.
local function at(class, key, level) return Score.WeightsFor(class, key, level, false, { profile = "leveling" }) end
for _, t in ipairs({ { "WARRIOR", "prot", { "dodge", "parry", "def" } }, { "PALADIN", "prot", { "dodge", "parry", "def" } }, { "DRUID", "feralbear", { "dodge", "armor" } } }) do
	local w59, w60 = at(t[1], t[2], 59), at(t[1], t[2], 60)
	for _, k in ipairs(t[3]) do assert((w60[k] or 0) > 0 and (w60[k] or 0) >= (w59[k] or 0), t[1] .. " " .. t[2] .. " " .. k .. " at 60") end
end
assert((at("DRUID", "feralbear", 60).def or 0) > 0, "bear defense at 60")
for _, t in ipairs({ { "SHAMAN", "resto" }, { "PALADIN", "holy" }, { "DRUID", "resto" }, { "PRIEST", "holy" } }) do
	for level = 10, 60 do
		local hw = at(t[1], t[2], level)
		assert(hw.sp >= hw.heal, t[1] .. " " .. t[2] .. " sp >= heal at " .. level)
		if t[1] ~= "DRUID" and t[1] ~= "PRIEST" then assert(hw.spi <= hw.int / 2 + 1e-9, t[1] .. " spirit at most half of int at " .. level) end
	end
end
assert(at("PRIEST", "holy", 55).spi > at("PRIEST", "holy", 55).int / 2, "priests keep their Spirit")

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

-- For on a store passed by code: a 1.0.x custom store scores with its base and that spec's multipliers; others ignore mult;
-- nothing stored = the default (leveling).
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
-- At 60 a bear weighs dodge and defense (they fell to 0 past the 55-59 bracket).
assert(bear:find("def") and bear:find("dodge") and not bear:find("dps"), bear)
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


-- The player's store: each spec uses Default or a saved profile; a custom profile scores as written (no level modifiers,
-- floors or solo), Default as before; every change fires EG_WEIGHTS_CHANGED then EG_PREFS_CHANGED.
W.class = "PALADIN"
W.login()
local fired = {}
for _, msg in ipairs({ "EG_WEIGHTS_CHANGED", "EG_PREFS_CHANGED" }) do ns.On(msg, function() fired[#fired + 1] = msg end) end
local store = SW.Store()
assert(next(store.use) == nil and SW.Using("ret") == "default" and table.concat(SW.Choices(), ",") == "default", "new character: Default")
local sword = { slot = 13, cls = 2, sub = 7, stats = { str = 10 } }
local staff = { slot = 13, cls = 2, sub = 7, stats = { int = 10 } }
local function build(level, solo) return Score.Build({ class = "PALADIN", spec = "ret", level = level or 30, solo = solo, equipped = {}, totals = {}, skills = {} }) end
local function value(item, level) return Score.Value(item, build(level), 16) end
local strLev, intLev = value(sword), value(staff)
assert(build().profile == "leveling")

local name = SW.Create(SW.NewName("PALADIN", "ret"), { str = 2, int = 0.333, agi = 25, sta = -1, junk = "x" }, "ret")
assert(name == "Paladin Retribution custom" and store.use.ret == name, name)
assert(table.concat(fired, ",") == "EG_WEIGHTS_CHANGED,EG_PREFS_CHANGED", table.concat(fired, ","))
local stats = ns.db.profiles[name].stats
assert(stats.str == 2 and stats.int == 0.33 and stats.agi == 20 and stats.sta == 0 and stats.junk == nil, "copied, rounded to hundredths, 0..20")
local custom = build()
assert(custom.profile == "custom" and custom.w == stats, "scored as written")
assert(value(sword) == 20 and math.abs(value(staff) - 3.3) < 1e-9, "no level modifiers: 10 str x 2")
assert(build(30, true).w == stats and build(60).w == stats, "no solo mods, same at every level")
assert(SW.Using("holy") == "default", "other specs keep Default")

-- SetStat writes the saved profile; scores follow at once.
SW.SetStat(name, "str", 3.456)
assert(stats.str == 3.46 and value(sword) == 34.6)
SW.SetStat(name, "str", 99)
assert(stats.str == 20)
SW.SetStat("nope", "str", 1)
SW.SetStat(name, "str", "x")
assert(stats.str == 20 and ns.db.profiles.nope == nil)

-- Use: back to Default and again; an unknown name does nothing.
SW.Use("ret", "default")
assert(store.use.ret == nil and value(sword) == strLev and value(staff) == intLev)
SW.Use("ret", "bogus")
assert(SW.Using("ret") == "default")
SW.Use("ret", name)
assert(SW.Using("ret") == name)

-- Names: trimmed, made free with " 2" (cut to keep 32 characters); Choices sorted after Default.
assert(SW.Create("  " .. name .. "  ", stats) == name .. " 2")
local long = string.rep("y", 32)
assert(SW.Create(long, {}) == long and SW.Create(long, {}) == string.rep("y", 30) .. " 2")
assert(SW.Create("   ", {}) == nil, "empty name")
assert(table.concat(SW.Choices(), ",") == "default," .. name .. "," .. name .. " 2," .. string.rep("y", 30) .. " 2," .. long)

-- Delete: gone for the account; every character's spec that used it goes back to Default.
ns.db.chars["Bob-Realm"] = { weights = { use = { ret = name, holy = name .. " 2" } } }
SW.Delete(name)
assert(ns.db.profiles[name] == nil and store.use.ret == nil and ns.db.chars["Bob-Realm"].weights.use.ret == nil and ns.db.chars["Bob-Realm"].weights.use.holy == name .. " 2")
assert(value(sword) == strLev, "Default again")

-- Shown: Default's resolved weights at the level, or the profile; Bracket: Default's bracket for the level.
local shownName, shown = SW.Shown("PALADIN", "ret", 30, false)
assert(shownName == "default" and shown == Score.WeightsFor("PALADIN", "ret", 30, false, {}))
SW.Use("ret", name .. " 2")
shownName, shown = SW.Shown("PALADIN", "ret", 30, false)
assert(shownName == name .. " 2" and shown == ns.db.profiles[name .. " 2"].stats)
local lo, hi = SW.Bracket("PALADIN", "ret", 30)
local lo60, hi60 = SW.Bracket("PALADIN", "ret", 60)
assert(lo == 30 and hi == 34 and lo60 == 60 and hi60 == 60 and SW.Bracket("PALADIN", "holy", 60) == nil, tostring(lo) .. "-" .. tostring(hi) .. " " .. tostring(lo60) .. "-" .. tostring(hi60))
-- Keys takes the shown stats too (Default's floors, a profile's extras): non-zero ones join, after ORDER's.
local withExtra = SW.Keys("PALADIN", "ret", { zzz = 1, yyy = 0 })
assert(withExtra[#withExtra] == "zzz" and #withExtra == #SW.Keys("PALADIN", "ret") + 1)

-- An explicit store overrides the player's; profile = "easygear" still scores Gear Herald's table (tools, specs).
local other = Score.Build({ class = "PALADIN", spec = "ret", level = 30, weights = { profile = "easygear" }, equipped = {}, totals = {}, skills = {} })
assert(other.profile == "easygear" and other.w.str == Score.Resolve(Weights.PALADIN.ret, 30).str, "explicit easygear store")
-- The tools' SetProfile switches Default's base (tools/weightfit compares easygear and leveling).
SW.Use("ret", "default")
SW.SetProfile("easygear")
assert(build().profile == "easygear" and ns.DEFAULT_WEIGHTS == "easygear")
SW.SetProfile("bogus")
assert(ns.DEFAULT_WEIGHTS == "easygear")
SW.SetProfile("leveling")
assert(build().profile == "leveling")

io.stdout:write("weights_spec: all checks passed\n")
