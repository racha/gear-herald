-- SavedVariables repair, migrations, per-character store, debug ring and commands: lua tests/db_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local harness = dofile(here .. "/wow.lua")
local function new(db) return harness(here .. "/..", { db = db }) end

-- Each harness replaces the WoW globals (print among them), so one instance is checked fully before the next.

-- Fresh install: defaults, current version, no repair line.
local W = new(nil)
W.login()
local db = W.ns.db
assert(db.version == 2 and GearHeraldDB == db and not W.said("repaired"))
assert(db.prefs.src.quest == "normal" and db.prefs.src.raid == "normal" and db.prefs.maxEffort == 5 and db.prefs.behind == 8)
assert(db.prefs.src.rep == "avoid" and db.prefs.src.pvp == "never" and db.prefs.src.unknown == "avoid" and db.prefs.src.event == "never" and db.prefs.perSlot == 3 and db.prefs.tooltip == true)
assert(db.prefs.ahead == 0 and W.ns.DEFAULT_PREFS.ahead == 0 and db.prefs.ahAuto == false and W.ns.DEFAULT_PREFS.ahAuto == false)
assert(W.ns.DEFAULT_PREFS.perSlot == 3 and #W.ns.SOURCES == 13)
assert(db.prefs.onlyZone == false and db.prefs.alertZone == true and db.debug == false)
assert(W.ns.DEFAULT_PREFS.alertOutdated == nil and W.ns.DEFAULT_PREFS.alertBags == nil, "retired prefs gone from the defaults")
assert(db.prefs.solo == true and db.prefs.bestRoll == nil)
local char = W.ns.Char()
assert(char.spec == "auto" and next(char.alerted) == nil and next(char.collapsed) == nil and db.chars["Ann-Realm"] == char)
assert(type(char.tracked) == "table" and #char.tracked == 0 and type(char.bank) == "table" and #char.bank == 0 and db.prefs.src.bank == "normal")
assert(db.guide == nil, "fresh db: no guide, so the welcome shows")

-- guide (UI/Guide.lua): { done = true } kept; any other done, unknown keys or a non-table dropped, each a counted fix.
local function guideFixes(guide)
	GearHeraldDB = { version = 2, guide = guide }
	local got, fixes = W.ns.LoadDB()
	return got.guide, table.concat(fixes, ",")
end
local g, fixed = guideFixes({ done = true })
assert(g.done == true and fixed == "", "guide kept")
g, fixed = guideFixes({ done = "x" })
assert(g.done == nil and fixed == "guide.done", fixed)
g, fixed = guideFixes({ done = true, extra = 1 })
assert(g.done == true and g.extra == nil and fixed == "guide.extra", fixed)
g, fixed = guideFixes("junk")
assert(type(g) == "table" and g.done == nil and fixed == "guide", fixed)
-- Retired prefs (1.0.1): an upgrading player's alertOutdated/alertBags go without a fix or a repair line.
GearHeraldDB = { version = 2, prefs = { alertOutdated = false, alertBags = true } }
local retired, retiredFixes = W.ns.LoadDB()
assert(retired.prefs.alertOutdated == nil and retired.prefs.alertBags == nil and #retiredFixes == 0, table.concat(retiredFixes, ","))
GearHeraldDB = db

-- Debug ring: nothing kept while off; on, saved at logout; off again, dropped.
W.ns.debug("ignored %d", 1)
W.slash("debug on")
assert(db.debug == true)
for i = 1, 502 do W.ns.debug("line %d", i) end
W.fire("PLAYER_LOGOUT")
assert(#db.debugLog == 500 and db.debugLog[1]:find("line 3$") and db.debugLog[500]:find("line 502$"), "ring in order, newest kept")
W.slash("debug off")
W.fire("PLAYER_LOGOUT")
assert(db.debugLog == nil)

-- Commands: /gh alone and the compartment toggle the window; help; selftest names class, level, spec, db version.
local toggles = 0
W.ns.On("EG_TOGGLE_WINDOW", function() toggles = toggles + 1 end)
W.slash("")
W.compartment()
assert(toggles == 2)
W.slash("help")
assert(W.said("selftest") and W.said("debug on|off") and W.said("tour %(the Gear Herald tour%)"))
W.slash("selftest")
assert(W.said("WARRIOR level 20, spec arms, db version 2"))

-- Combat start fires synchronously; a failing listener is reported once and the others still run.
local order = {}
W.ns.On("EG_COMBAT_START", function() error("boom") end)
W.ns.On("EG_COMBAT_START", function() order[#order + 1] = "closed" end)
W.fire("PLAYER_REGEN_DISABLED")
W.fire("PLAYER_REGEN_DISABLED")
assert(#order == 2 and W.said("an error in EG_COMBAT_START was skipped"))

-- Blocked actions: one chat line for ours, none for others.
W.fire("ADDON_ACTION_BLOCKED", "OtherAddon", "CastSpell")
assert(not W.said("Blizzard blocked"))
W.fire("ADDON_ACTION_FORBIDDEN", "GearHerald", "UseAction")
W.fire("ADDON_ACTION_BLOCKED", "GearHerald", "UseAction")
local n = 0
for _, line in ipairs(W.lines) do if line:find("Blizzard blocked") then n = n + 1 end end
assert(n == 1)

-- Damaged: wrong types fixed, unknown keys dropped, good values kept, never errors.
local bad = new({
	version = 2, junk = 5, debug = "yes", ah = { realm = {} },
	prefs = { src = { quest = "prefer", vendor = "sometimes", bogus = "never", pvp = "maybe", event = "often" }, maxEffort = 9, behind = 3, onlyZone = "no", extra = 1, perSlot = 11, tooltip = "no", ahead = 9, ahAuto = "yes" },
	chars = { ["Ann-Realm"] = { spec = 7, alerted = { [5] = 20, [30] = 1, x = 2 }, collapsed = { [5] = true, [16] = true, [19] = true, [3] = false, upgrades = true }, old = true }, [3] = {}, ["Bob-Realm"] = "x" },
})
bad.login()
local b = bad.ns.db
assert(b.junk == nil and b.debug == false and b.ah.realm, "unknown top key dropped, ah kept")
assert(b.prefs.src.quest == "prefer" and b.prefs.src.vendor == "normal" and b.prefs.src.bogus == nil and b.prefs.src.raid == "normal")
assert(b.prefs.maxEffort == 5 and b.prefs.behind == 3 and b.prefs.onlyZone == false and b.prefs.extra == nil)
assert(b.prefs.perSlot == 3 and b.prefs.tooltip == true and b.prefs.src.pvp == "never" and b.prefs.src.event == "never" and b.prefs.src.rep == "avoid", "new keys repaired to their defaults")
assert(b.prefs.ahead == 0, "ahead out of 0..5 repaired")
assert(b.prefs.ahAuto == false, "ahAuto not a bool: repaired to off")
local ann = b.chars["Ann-Realm"]
assert(ann.spec == "auto" and ann.alerted[5] == 20 and ann.alerted[30] == nil and ann.alerted.x == nil and ann.old == nil)
assert(ann.collapsed[5] == true and ann.collapsed[16] == true and ann.collapsed[19] == nil and ann.collapsed[3] == nil and ann.collapsed.upgrades == nil, "collapsed: slot ids 1..18 = true kept")
assert(b.chars[3] == nil and b.chars["Bob-Realm"] == nil and bad.said("repaired %d+ damaged saved settings"))

-- Tracked items: a damaged list keeps only the valid entries (at most 5, no duplicate id, no stray keys), never errors.
local function e(id, extra)
	local t = { id = id, slot = 1, src = "quest:166", added = 100, gain = 24 }
	for k, v in pairs(extra or {}) do t[k] = v end
	return t
end
local function tracked(char) return new({ chars = { ["Ann-Realm"] = char } }) end
local T = tracked({ tracked = { e(1), e(2, { gain = "x" }), e(3, { slot = 19 }), e(1), e(4, { junk = true }), "x", e(0), e(5, { src = 7 }), e(6, { added = "now" }), e(7, { src = false }), { id = 8, slot = 2, added = 1 }, e(9), e(10), e(11) } })
T.login()
local list = T.ns.db.chars["Ann-Realm"].tracked
local ids = {}
for i, t in ipairs(list) do ids[i] = t.id end
assert(table.concat(ids, ",") == "1,4,8,9,10" and #list == 5, table.concat(ids, ","))
assert(list[2].junk == nil and list[2].gain == 24 and list[3].src == nil and list[3].gain == nil, "stray key dropped, optional fields stay optional")
assert(T.said("repaired %d+ damaged saved settings"))

local fine = tracked({ tracked = { e(1), e(2) } })
fine.login()
local kept = fine.ns.db.chars["Ann-Realm"]
assert(#kept.tracked == 2 and kept.tracked[1].id == 1 and kept.tracked[2].id == 2 and not fine.said("repaired"), "a good list is left alone")

for _, junk in ipairs({ "x", 5, true, { [1] = "a", [3] = e(1), name = "x", [2.5] = 1 }, { e(1), nil, e(2) } }) do
	local J = tracked({ tracked = junk })
	J.login()
	local got = J.ns.db.chars["Ann-Realm"].tracked
	assert(type(got) == "table" and #got <= 5, tostring(junk))
end
local missing = tracked({})
missing.login()
assert(type(missing.ns.db.chars["Ann-Realm"].tracked) == "table" and #missing.ns.db.chars["Ann-Realm"].tracked == 0)
assert(type(missing.ns.db.chars["Ann-Realm"].ignored) == "table", "ignored made when missing")

-- Ignored items: integer item ids mapped to true; anything else goes.
local I = tracked({ ignored = { [101] = true, [102] = false, [0] = true, [1.5] = true, x = true, [103] = "yes", [104] = true } })
I.login()
local ign = I.ns.db.chars["Ann-Realm"].ignored
local keys = {}
for id in pairs(ign) do keys[#keys + 1] = tostring(id) end
table.sort(keys)
assert(table.concat(keys, ",") == "101,104" and ign[101] == true and I.said("repaired"), table.concat(keys, ","))
local bad = tracked({ ignored = "x" })
bad.login()
assert(type(bad.ns.db.chars["Ann-Realm"].ignored) == "table" and next(bad.ns.db.chars["Ann-Realm"].ignored) == nil, "not a table")

-- Bank links: an array of strings, at most 200; anything else goes.
local links = {}
for i = 1, 205 do links[i] = "|Hitem:" .. i .. "|h" end
links[3] = 7
local B = tracked({ bank = links })
B.login()
local bank = B.ns.db.chars["Ann-Realm"].bank
assert(#bank == 200 and bank[2] == "|Hitem:2|h" and bank[3] == "|Hitem:4|h" and B.said("repaired"), #bank)
local goodBank = tracked({ bank = { "|Hitem:1|h", "|Hitem:2|h" } })
goodBank.login()
assert(#goodBank.ns.db.chars["Ann-Realm"].bank == 2 and not goodBank.said("repaired"), "a good list is left alone")
for _, junk in ipairs({ "x", 5, { [1] = "a", [3] = "b", name = "x" }, { {}, true } }) do
	local J = tracked({ bank = junk })
	J.login()
	local got = J.ns.db.chars["Ann-Realm"].bank
	assert(type(got) == "table" and #got <= 1, tostring(junk))
	for _, link in ipairs(got) do assert(type(link) == "string") end
end

-- Weights store: a fresh character is leveling; missing, it is made without a repair line; unknown keys, bad profiles
-- and bases, non-table specs and non-number multipliers go, multipliers are clamped to 0..3.
assert(char.weights.profile == "leveling" and char.weights.base == "leveling" and next(char.weights.mult) == nil and W.ns.DEFAULT_WEIGHTS == "leveling")
local noWeights = tracked({ spec = "auto" })
noWeights.login()
local made = noWeights.ns.db.chars["Ann-Realm"].weights
assert(made.profile == "leveling" and made.base == "leveling" and next(made.mult) == nil and not noWeights.said("repaired"), "made when missing")
local good = tracked({ weights = { profile = "custom", base = "leveling", mult = { ret = { str = 2, int = 0 } } } })
good.login()
local kept = good.ns.db.chars["Ann-Realm"].weights
assert(kept.profile == "custom" and kept.base == "leveling" and kept.mult.ret.str == 2 and kept.mult.ret.int == 0 and not good.said("repaired"), "a good store is left alone")
-- Gear Herald's table is no longer a choice: a saved easygear profile or base reads as leveling, multipliers kept, no repair line.
for _, profile in ipairs({ "easygear", "custom" }) do
	local old = tracked({ weights = { profile = profile, base = "easygear", mult = { ret = { str = 2 } } } })
	old.login()
	local moved = old.ns.db.chars["Ann-Realm"].weights
	assert(moved.profile == (profile == "custom" and "custom" or "leveling") and moved.base == "leveling" and moved.mult.ret.str == 2, profile)
	assert(not old.said("repaired"), profile .. ": no repair line")
end
local junk = tracked({ weights = { profile = "best", base = "custom", extra = 1, mult = { ret = { str = 9, agi = -1, int = "x", sta = 0 / 0 }, holy = 3, [4] = {} } } })
junk.login()
local fixed = junk.ns.db.chars["Ann-Realm"].weights
assert(fixed.profile == "leveling" and fixed.base == "leveling" and fixed.extra == nil and junk.said("repaired"))
assert(fixed.mult.ret.str == 3 and fixed.mult.ret.agi == 0 and fixed.mult.ret.int == nil and fixed.mult.ret.sta == nil and fixed.mult.holy == nil and fixed.mult[4] == nil)
local notTable = tracked({ weights = "leveling" })
notTable.login()
assert(notTable.ns.db.chars["Ann-Realm"].weights.profile == "leveling" and notTable.said("repaired"), "not a table")

-- Not a table, odd versions, a newer version.
for _, junk in ipairs({ "garbage", { version = 0 / 0 }, { version = -2 }, { version = 1.5, prefs = 4 } }) do
	local J = new(junk)
	J.login()
	assert(J.ns.db.version == 2 and type(J.ns.db.prefs.src) == "table", tostring(junk))
end
-- Version 1 → 2: the old section keys in collapsed go silently; everything else stays.
local old = new({ version = 1, prefs = { src = { quest = "prefer" }, maxEffort = 4 }, chars = { ["Ann-Realm"] = { spec = "auto", alerted = {}, collapsed = { upgrades = true, outdated = false } } } })
old.login()
local o = old.ns.db
assert(o.version == 2 and next(o.chars["Ann-Realm"].collapsed) == nil and o.prefs.src.quest == "prefer" and o.prefs.maxEffort == 4)
assert(o.prefs.src.rep == "avoid" and o.prefs.src.event == "never" and not old.said("repaired"), "new keys arrive as defaults, not repairs")

local newer = new({ version = 9 })
newer.login()
assert(newer.ns.db.version == 9 and newer.said("newer version of Gear Herald"))

-- Spec: auto by the C_Traits third with the most ranks, class default without ranks or API, override, EG_SPEC_CHANGED.
local S = harness(here .. "/..", { class = "DRUID", level = 30, points = { 5, 20, 3 } })
S.login()
local Spec, changes = S.ns.Spec, {}
S.ns.On("EG_SPEC_CHANGED", function(key) changes[#changes + 1] = key end)
local p = Spec.Points()
assert(p[1] == 5 and p[2] == 20 and p[3] == 3, "ranks per posX third")
assert(Spec.Current() == "feralcat" and Spec.Auto("MAGE") == "fire")
assert(Spec.Set("feralbear") and Spec.Current() == "feralbear" and changes[1] == "feralbear")
assert(not Spec.Set("arms") and Spec.Set("auto") and Spec.Current() == "feralcat" and changes[2] == "feralcat")
S.points[3] = 40
S.fire("TRAIT_CONFIG_UPDATED")
assert(Spec.Current() == "resto" and changes[3] == "resto")
S.points = { 0, 0, 16 }
assert(Spec.Auto("PALADIN") == "ret", "level 25 Ret: all ranks in the third tree")
S.points = { 0, 0, 0 }
assert(Spec.Auto("DRUID") == "feralcat" and Spec.Auto("WARLOCK") == "affl", "no ranks: class default")
S.points, S.traits = { 30, 0, 0 }, false
assert(Spec.Points() == nil and Spec.Auto("MAGE") == "frost", "no talent API: class default")
S.traits = true
C_Traits.GetTreeNodes = function() error("boom") end
assert(Spec.Points() == nil and Spec.Auto("MAGE") == "frost", "a failing call: class default")

-- ns.Ago: minutes (at least 1), hours under two days, then days.
local Ago = W.ns.Ago
assert(Ago(10) == "1 min ago" and Ago(59 * 60) == "59 min ago" and Ago(3 * 3600 + 5) == "3 h ago" and Ago(47 * 3600) == "47 h ago" and Ago(3 * 86400) == "3 days ago")

io.stdout:write("db_spec: all checks passed\n")
