-- SavedVariables repair, migrations, per-character store, debug ring and commands: lua tests/db_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local harness = dofile(here .. "/wow.lua")
local function new(db) return harness(here .. "/..", { db = db }) end

-- Each harness replaces the WoW globals (print among them), so one instance is checked fully before the next.

-- Fresh install: defaults, current version, no repair line.
local W = new(nil)
W.login()
local db = W.ns.db
assert(db.version == 4 and GearHeraldDB == db and not W.said("repaired"))
assert(db.prefs.slotBehind == false and W.ns.DEFAULT_PREFS.slotBehind == false, "level marks on Character slots: off")
assert(type(db.profiles) == "table" and next(db.profiles) == nil, "no custom profiles yet")
assert(db.prefs.src.quest == "normal" and db.prefs.src.raid == "normal" and db.prefs.maxEffort == 5 and db.prefs.behind == 8)
assert(db.prefs.src.rep == "avoid" and db.prefs.src.pvp == "never" and db.prefs.src.unknown == "avoid" and db.prefs.src.event == "never" and db.prefs.perSlot == 3 and db.prefs.tooltip == true)
assert(db.prefs.ahead == 0 and W.ns.DEFAULT_PREFS.ahead == 0 and db.prefs.ahAuto == false and W.ns.DEFAULT_PREFS.ahAuto == false)
assert(W.ns.DEFAULT_PREFS.perSlot == 3 and #W.ns.SOURCES == 13)
assert(db.prefs.onlyZone == false and db.prefs.alertZone == true and db.debug == false)
assert(W.ns.DEFAULT_PREFS.alertOutdated == nil and W.ns.DEFAULT_PREFS.alertBags == nil, "retired prefs gone from the defaults")
assert(db.prefs.solo == false and W.ns.DEFAULT_PREFS.solo == false and db.prefs.bestRoll == nil, "Extra survival: off")
assert(db.prefs.arrowCorner == "BOTTOMLEFT" and db.prefs.arrowSize == "normal", "upgrade arrows: bottom left, normal size")
assert(db.prefs.tips == "casual" and db.prefs.tipNow and db.prefs.tipDungeon and db.prefs.tipQuest and db.prefs.tipBuy, "Herald Tips: Casual, every kind on")
assert(db.prefs.tipOnLevel and db.prefs.tipOnZone and db.prefs.tipOnDeath and db.prefs.tipOnLeave and db.prefs.tipOutgrown and db.prefs.tipOnAH == nil, "every trigger on, no AH trigger")
local char = W.ns.Char()
assert(char.spec == "auto" and next(char.alerted) == nil and next(char.collapsed) == nil and db.chars["Ann-Realm"] == char)
assert(type(char.tracked) == "table" and #char.tracked == 0 and type(char.bank) == "table" and #char.bank == 0 and db.prefs.src.bank == "normal")
assert(db.guide == nil, "fresh db: no guide, so the welcome shows")
assert(char.offspec == "none" and char.offspecSet == "auto", "off-spec line: off, sets by name")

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
-- tipsIntro (UI/TipsIntro.lua): the same rules.
GearHeraldDB = { version = 2, tipsIntro = { done = true, extra = 1 } }
local intro, introFixes = W.ns.LoadDB()
assert(intro.tipsIntro.done == true and table.concat(introFixes, ",") == "tipsIntro.extra", table.concat(introFixes, ","))
GearHeraldDB = { version = 2, tipsIntro = { done = "x" } }
intro, introFixes = W.ns.LoadDB()
assert(intro.tipsIntro.done == nil and table.concat(introFixes, ",") == "tipsIntro.done", table.concat(introFixes, ","))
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
assert(W.said("WARRIOR level 20, spec arms, db version 4"))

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
for _, junk in ipairs({ "BOTTOMRIGHT", "topleft", 3 }) do
	GearHeraldDB = { version = 4, prefs = { arrowCorner = junk, arrowSize = "huge" } }
	local got, fixes = bad.ns.LoadDB()
	assert(got.prefs.arrowCorner == "BOTTOMLEFT" and got.prefs.arrowSize == "normal" and table.concat(fixes, ",") == "prefs.arrowCorner,prefs.arrowSize", tostring(junk))
end
GearHeraldDB = { version = 4, prefs = { arrowCorner = "TOPRIGHT", arrowSize = "small" } }
local arrowsKept, arrowFixes = bad.ns.LoadDB()
assert(arrowsKept.prefs.arrowCorner == "TOPRIGHT" and arrowsKept.prefs.arrowSize == "small" and #arrowFixes == 0, "good values kept")
-- Herald Tips: a bad mode is Casual again, a bad switch on; the per-character store keeps its three state words only.
GearHeraldDB = { version = 4, prefs = { tips = "x", tipQuest = false, tipOnZone = "no" } }
local tipsDB, tipFixes = bad.ns.LoadDB()
assert(tipsDB.prefs.tips == "casual" and tipsDB.prefs.tipQuest == false and tipsDB.prefs.tipOnZone == true and table.concat(tipFixes, ",") == "prefs.tips,prefs.tipOnZone", table.concat(tipFixes, ","))
GearHeraldDB = { version = 4, prefs = { tips = "detailed" }, chars = { ["Bo-Realm"] = { tips = { state = { ["quest:1"] = "told", ["now:2"] = "seen", ["buy:3"] = "gone", ["quest:4"] = "maybe", [5] = "told" }, last = -1, level = 70, deaths = { 1, "x", 3 }, deathAt = 9, extra = 1, collapsed = { now = true, ["dungeon:291"] = true, quest = "x", [3] = true } } } } }
local tipChar, charFixes = bad.ns.LoadDB()
local t = tipChar.chars["Bo-Realm"].tips
assert(tipChar.prefs.tips == "detailed" and t.state["quest:1"] == "told" and t.state["now:2"] == "seen" and t.state["buy:3"] == "gone")
assert(t.state["quest:4"] == nil and t.state[5] == nil and t.last == nil and t.level == nil and t.extra == nil and t.deathAt == 9)
assert(#t.deaths == 2 and t.deaths[1] == 1 and t.deaths[2] == 3, "deaths: numbers only, in order")
assert(t.collapsed.now == true and t.collapsed["dungeon:291"] == true and t.collapsed.quest == nil and t.collapsed[3] == nil, "collapsed tip groups: string ids = true kept")
for _, fix in ipairs({ "tips.extra", "tips.state.quest:4", "tips.state.5", "tips.last", "tips.level", "tips.deaths", "tips.collapsed.quest", "tips.collapsed.3" }) do assert(table.concat(charFixes, ","):find(fix, 1, true), fix) end
GearHeraldDB = { version = 4, chars = { ["Bo-Realm"] = { tips = "junk" } } }
local _, junkFixes = bad.ns.LoadDB()
assert(table.concat(junkFixes, ","):find("chars.Bo-Realm.tips", 1, true) and type(GearHeraldDB.chars["Bo-Realm"].tips.state) == "table", "a non-table store is rebuilt")
-- A store from before the collapsible groups gets them empty, which is no repair.
GearHeraldDB = { version = 4, chars = { ["Bo-Realm"] = { tips = { state = {} } } } }
local _, oldFixes = bad.ns.LoadDB()
assert(next(GearHeraldDB.chars["Bo-Realm"].tips.collapsed) == nil and not table.concat(oldFixes, ","):find("tips", 1, true), table.concat(oldFixes, ","))
GearHeraldDB = b
local ann = b.chars["Ann-Realm"]
assert(ann.spec == "auto" and ann.alerted[5] == 20 and ann.alerted[30] == nil and ann.alerted.x == nil and ann.old == nil)
assert(ann.collapsed[5] == true and ann.collapsed[16] == true and ann.collapsed[19] == nil and ann.collapsed[3] == nil and ann.collapsed.upgrades == nil, "collapsed: slot ids 1..18 = true kept")
assert(b.chars[3] == nil and b.chars["Bob-Realm"] == nil and bad.said("repaired %d+ damaged saved settings"))

-- Tracked items: a damaged list keeps only the valid entries (no cap, no duplicate id within a spec, no stray keys), never
-- errors; an entry without a spec keeps none on "auto": talents are not readable yet, so no spec is guessed.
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
assert(table.concat(ids, ",") == "1,4,8,9,10,11" and #list == 6, table.concat(ids, ","))
assert(list[2].junk == nil and list[2].gain == 24 and list[3].src == nil and list[3].gain == nil, "stray key dropped, optional fields stay optional")
assert(T.said("repaired %d+ damaged saved settings"))

local fine = tracked({ tracked = { e(1), e(2) } })
fine.login()
local kept = fine.ns.db.chars["Ann-Realm"]
assert(#kept.tracked == 2 and kept.tracked[1].id == 1 and kept.tracked[2].id == 2 and not fine.said("repaired"), "a good list is left alone")
assert(kept.tracked[1].spec == nil and kept.tracked[2].spec == nil, "pre-1.1.0 entries on auto: no guess")

-- Per spec: the same item may be tracked once per spec; a saved spec override fills spec-less entries; a bad spec goes.
local specs = tracked({ spec = "fury", tracked = { e(1), e(1, { spec = "prot" }), e(1, { spec = "fury" }), e(2, { spec = 5 }) } })
specs.login()
local sl = specs.ns.db.chars["Ann-Realm"].tracked
assert(#sl == 2 and sl[1].spec == "fury" and sl[2].spec == "prot" and specs.said("repaired"), #sl)
-- Another character's spec-less entry waits for its own login (its class is unknown here).
local other = new({ chars = { ["Bob-Realm"] = { tracked = { e(1) } } } })
other.login()
assert(other.ns.db.chars["Bob-Realm"].tracked[1].spec == nil and not other.said("repaired"), "other character: no spec yet")

for _, junk in ipairs({ "x", 5, true, { [1] = "a", [3] = e(1), name = "x", [2.5] = 1 }, { e(1), nil, e(2) } }) do
	local J = tracked({ tracked = junk })
	J.login()
	local got = J.ns.db.chars["Ann-Realm"].tracked
	assert(type(got) == "table" and #got <= 2, tostring(junk))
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

-- Weights store: a fresh character uses Default for every spec ({ use = {} }); missing, it is made without a repair
-- line; a good store is left alone; unknown keys, non-string specs and names no longer saved go.
assert(next(char.weights.use) == nil and char.weights.profile == nil and char.weights.mult == nil and W.ns.DEFAULT_WEIGHTS == "leveling")
local noWeights = tracked({ spec = "auto" })
noWeights.login()
assert(next(noWeights.ns.db.chars["Ann-Realm"].weights.use) == nil and not noWeights.said("repaired"), "made when missing")
local function store(weights, profiles) return new({ version = 3, profiles = profiles, chars = { ["Ann-Realm"] = { weights = weights } } }) end
local good = store({ use = { arms = "Mine", fury = "default" } }, { Mine = { stats = { str = 2, agi = 0 } } })
good.login()
local kept = good.ns.db.chars["Ann-Realm"].weights
assert(kept.use.arms == "Mine" and kept.use.fury == "default" and good.ns.db.profiles.Mine.stats.str == 2 and not good.said("repaired"), "a good store is left alone")
local junk = store({ use = { arms = "Gone", fury = 3, [4] = "Mine", prot = "Mine" }, extra = 1 }, { Mine = { stats = {} } })
junk.login()
local fixed = junk.ns.db.chars["Ann-Realm"].weights
assert(fixed.use.arms == nil and fixed.use.fury == nil and fixed.use[4] == nil and fixed.use.prot == "Mine" and fixed.extra == nil and junk.said("repaired"))
local notTable = tracked({ weights = "leveling" })
notTable.login()
assert(type(notTable.ns.db.chars["Ann-Realm"].weights.use) == "table" and notTable.said("repaired"), "not a table")

-- Off-spec (OffSpec.lua): offspec "none" or a spec key of the class, offspecSet "auto", "owned" or a set id >= 0. An old
-- save gets the defaults silently; damaged values are repaired; another character's unknown key waits for its own login.
local function offspec(char, who)
	local O = new({ chars = { [who or "Ann-Realm"] = char } })
	O.login()
	return O.ns.db.chars[who or "Ann-Realm"], O.said("repaired")
end
local oc, said = offspec({ spec = "auto" })
assert(oc.offspec == "none" and oc.offspecSet == "auto" and not said, "old save: defaults, no repair line")
for _, good in ipairs({ { "prot", 3 }, { "none", "owned" }, { "fury", 0 }, { "arms", "auto" } }) do
	oc, said = offspec({ offspec = good[1], offspecSet = good[2] })
	assert(oc.offspec == good[1] and oc.offspecSet == good[2] and not said, good[1])
end
for _, junk in ipairs({ { "resto", -1 }, { 5, 1.5 }, { true, "best" }, { "Prot", "3" } }) do
	oc, said = offspec({ offspec = junk[1], offspecSet = junk[2] })
	assert(oc.offspec == "none" and oc.offspecSet == "auto" and said, tostring(junk[1]))
end
oc, said = offspec({ offspec = "resto" }, "Bob-Realm")
assert(oc.offspec == "resto" and not said, "another character's key waits for its login")
oc, said = offspec({ offspec = 5 }, "Bob-Realm")
assert(oc.offspec == "none" and said, "not a string: repaired for anyone")

-- Profiles (account-wide): names 1-32 characters, trimmed; stats are numbers clamped to 0..20; anything else goes.
local long = string.rep("x", 33)
local P = new({ profiles = { Good = { stats = { str = 1.5, agi = 25, sta = -1, int = "x", spi = 0 / 0 }, extra = 1 }, [" Pad"] = { stats = {} }, [long] = { stats = {} }, [""] = { stats = {} }, Bad = "x", NoStats = {}, [7] = { stats = {} } } })
P.login()
local pr = P.ns.db.profiles
local names = {}
for name in pairs(pr) do names[#names + 1] = tostring(name) end
assert(table.concat(names, ",") == "Good" and P.said("repaired"), table.concat(names, ","))
local gs = pr.Good.stats
assert(gs.str == 1.5 and gs.agi == 20 and gs.sta == 0 and gs.int == nil and gs.spi == nil and pr.Good.extra == nil)
assert(W.ns.ProfileName("  My scale  ") == "My scale" and W.ns.ProfileName(long) == string.rep("x", 32) and W.ns.ProfileName("   ") == nil)
assert(W.ns.ProfileName(string.rep("\195\169", 40)) == string.rep("\195\169", 32), "32 characters, not bytes")

-- Migration to version 3: a 1.0.x custom store (profile = "custom", base, mult per spec) becomes "<Class> <Spec> custom",
-- Default's weights at this level times the multipliers, selected for that spec; a spec the class lacks is dropped; base,
-- profile and mult go; no repair line. A taken name gets " 2". A non-custom store just loses its old fields.
local M = new({ version = 2, profiles = { ["Warrior Arms custom"] = { stats = { str = 9 } } }, chars = { ["Ann-Realm"] = { weights = { profile = "custom", base = "easygear", mult = { arms = { str = 2, agi = 0 }, ret = { str = 3 } } } } } })
M.login()
local mw, mp = M.ns.db.chars["Ann-Realm"].weights, M.ns.db.profiles
local default = M.ns.Score.WeightsFor("WARRIOR", "arms", 20, M.ns.db.prefs.solo, {})
local made = mp["Warrior Arms custom 2"]
assert(M.ns.db.version == 4 and mw.use.arms == "Warrior Arms custom 2" and mw.use.ret == nil and mp["Warrior Arms custom"].stats.str == 9)
assert(mw.profile == nil and mw.base == nil and mw.mult == nil and not M.said("repaired"))
assert(math.abs(made.stats.str - 2 * default.str) < 0.006 and made.stats.agi == 0 and math.abs(made.stats.sta - default.sta) < 0.006, made.stats.str)
assert(M.ns.Score.WeightsFor("WARRIOR", "arms", 20, true) == made.stats, "the player's arms now scores with it")
for _, profile in ipairs({ "easygear", "leveling" }) do
	local plain = new({ version = 2, chars = { ["Ann-Realm"] = { weights = { profile = profile, base = "easygear", mult = { arms = { str = 2 } } } } } })
	plain.login()
	local pw = plain.ns.db.chars["Ann-Realm"].weights
	assert(pw.profile == nil and pw.mult == nil and next(pw.use) == nil and next(plain.ns.db.profiles) == nil and not plain.said("repaired"), profile)
end

-- Not a table, odd versions, a newer version.
for _, junk in ipairs({ "garbage", { version = 0 / 0 }, { version = -2 }, { version = 1.5, prefs = 4 } }) do
	local J = new(junk)
	J.login()
	assert(J.ns.db.version == 4 and type(J.ns.db.prefs.src) == "table", tostring(junk))
end
-- Version 1 → 2: the old section keys in collapsed go silently; everything else stays.
local old = new({ version = 1, prefs = { src = { quest = "prefer" }, maxEffort = 4 }, chars = { ["Ann-Realm"] = { spec = "auto", alerted = {}, collapsed = { upgrades = true, outdated = false } } } })
old.login()
local o = old.ns.db
assert(o.version == 4 and next(o.chars["Ann-Realm"].collapsed) == nil and o.prefs.src.quest == "prefer" and o.prefs.maxEffort == 4)
assert(o.prefs.src.rep == "avoid" and o.prefs.src.event == "never" and not old.said("repaired"), "new keys arrive as defaults, not repairs")
-- Version 3 → 4: the old default solo = true turns off once, without a repair line; a later true survives a reload.
local v3 = new({ version = 3, prefs = { solo = true, maxEffort = 4 } })
v3.login()
local p3 = v3.ns.db.prefs
assert(v3.ns.db.version == 4 and p3.solo == false and p3.maxEffort == 4 and not v3.said("repaired"), "solo turned off once")
p3.solo = true
GearHeraldDB = v3.ns.db
local reloaded = v3.ns.LoadDB()
assert(reloaded.version == 4 and reloaded.prefs.solo == true, "a later choice stays")

-- A whole 1.0.0 save (version 2, every key it wrote): tracked items stay without a spec, ignored items stay, the custom
-- multipliers become "Warrior Arms custom", solo turns off, the 1.1.0 prefs arrive as defaults, no repair line, version 4.
local SRC_1_0_0 = { quest = "prefer", vendor = "normal", ah = "normal", bank = "normal", world = "normal", rare = "normal", dungeon = "avoid", raid = "normal", craft = "normal", rep = "avoid", pvp = "never", event = "never", unknown = "avoid" }
local V1 = new({
	version = 2, debug = false, ah = { Realm = { scanned = 100 } }, lastTest = { "selftest" }, news = { seen = "1.0.0" }, guide = { done = true },
	prefs = { src = SRC_1_0_0, perSlot = 4, ahead = 2, tooltip = true, maxEffort = 4, behind = 10, onlyZone = false, alertZone = true, solo = true, alertOutdated = true, alertBags = true, ahAuto = true, arrows = true, rollAdvice = false },
	chars = { ["Ann-Realm"] = {
		spec = "auto", alerted = { [5] = 20 }, collapsed = { [5] = true }, ignored = { [202] = true, [303] = true }, bank = { "|Hitem:7|h" },
		tracked = { { id = 101, slot = 5, src = "quest:166", added = 100, gain = 24 }, { id = 102, slot = 1, added = 200 } },
		weights = { profile = "custom", base = "leveling", mult = { arms = { str = 2, agi = 0 } } },
	} },
})
V1.login()
local v1, c1 = V1.ns.db, V1.ns.db.chars["Ann-Realm"]
assert(v1.version == 4 and not V1.said("repaired"), "loads clean")
assert(#c1.tracked == 2 and c1.tracked[1].spec == nil and c1.tracked[2].spec == nil and c1.tracked[1].gain == 24, "tracked items kept")
assert(c1.ignored[202] == true and c1.ignored[303] == true and c1.alerted[5] == 20 and c1.collapsed[5] == true and c1.bank[1] == "|Hitem:7|h", "kept")
assert(c1.weights.use.arms == "Warrior Arms custom" and v1.profiles["Warrior Arms custom"].stats.agi == 0 and c1.weights.mult == nil and c1.weights.profile == nil, "custom weights become a profile")
local p1 = v1.prefs
assert(p1.solo == false and p1.alertOutdated == nil and p1.alertBags == nil, "solo off, retired prefs gone")
assert(p1.arrowCorner == "BOTTOMLEFT" and p1.arrowSize == "normal" and p1.slotBehind == false, "new prefs at their defaults")
assert(p1.perSlot == 4 and p1.ahead == 2 and p1.maxEffort == 4 and p1.behind == 10 and p1.ahAuto == true and p1.rollAdvice == false and p1.src.quest == "prefer" and p1.src.dungeon == "avoid", "choices kept")
assert(v1.news.seen == "1.0.0" and v1.guide.done == true and v1.ah.Realm.scanned == 100 and v1.lastTest[1] == "selftest")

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

-- Feral lead: bear-only ranks over cat-only ranks is a bear; cat over bear or unreadable talent spells stay cat;
-- another lead ignores them; the override still wins. talents[node] = { spellID, ranks } on the middle tree's nodes 3, 4.
local nodeInfo, talents = C_Traits.GetNodeInfo, {}
C_Traits.GetNodeInfo = function(config, id)
	local node, talent = nodeInfo(config, id), talents[id]
	if talent then node.ranksPurchased, node.activeEntry = talent[2], { entryID = id } end
	return node
end
C_Traits.GetEntryInfo = function(_, entry) return { definitionID = entry } end
C_Traits.GetDefinitionInfo = function(def) return { spellID = talents[def][1] } end
S.points, talents = { 2, 0, 1 }, { [3] = { 16929, 3 }, [4] = { 16947, 3 } }
assert(Spec.Points()[2] == 6 and Spec.Auto("DRUID") == "feralbear", "Thick Hide 3 + Feral Instinct 3: bear")
assert(Spec.Set("feralcat") and Spec.Current() == "feralcat", "override on a bear build")
assert(Spec.Set("auto") and Spec.Current() == "feralbear")
talents = { [3] = { 16958, 2 }, [4] = { 16929, 1 } }
assert(Spec.Auto("DRUID") == "feralcat", "Blood Frenzy 2 + Thick Hide 1: cat")
talents = { [3] = { 16929, 3 }, [4] = { 16947, 3 } }
C_Traits.GetEntryInfo = function() error("boom") end
assert(Spec.Points()[2] == 6 and Spec.Auto("DRUID") == "feralcat", "spells unreadable: cat")
C_Traits.GetEntryInfo = function(_, entry) return { definitionID = entry } end
S.points = { 10, 0, 1 }
assert(Spec.Auto("DRUID") == "balance", "Balance lead over bear talents")

C_Traits.GetTreeNodes = function() error("boom") end
assert(Spec.Points() == nil and Spec.Auto("MAGE") == "frost", "a failing call: class default")

-- ns.Ago: minutes (at least 1), hours under two days, then days.
local Ago = W.ns.Ago
assert(Ago(10) == "1 min ago" and Ago(59 * 60) == "59 min ago" and Ago(3 * 3600 + 5) == "3 h ago" and Ago(47 * 3600) == "47 h ago" and Ago(3 * 86400) == "3 days ago")

io.stdout:write("db_spec: all checks passed\n")
