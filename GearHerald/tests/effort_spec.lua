-- Effort: base by source, each modifier, preferences, Never hides, max effort, only this zone: lua tests/effort_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local zones = {
	[1436] = { name = "Westfall", cont = 1415 }, [1429] = { name = "Elwynn", cont = 1415 }, [1411] = { name = "Durotar", cont = 1414 },
	[291] = { name = "Deadmines", cont = 1415, inst = true, ent = { 1436, 42, 71 } }, [292] = { name = "Odd legacy", cont = 1414, inst = true, ent = { 1436, 40, 70 } }, [232] = { name = "Molten Core", cont = 1415, inst = true, raid = true },
	[249] = { name = "Onyxia's Lair", cont = 1414, inst = true, raid = true },
}
local W = dofile(here .. "/wow.lua")(here .. "/..", { zones = zones })
local Effort = W.ns.Effort

local function prefs(src, extra)
	local p = { src = src or {}, maxEffort = 5, onlyZone = false }
	for k, v in pairs(extra or {}) do p[k] = v end
	return p
end
-- In Elwynn, same continent as Westfall, money 1g.
local ctx = { level = 20, zone = 1429, cont = 1415, money = 10000, prefs = prefs() }
local function of(src, c) return Effort.Of(src, c or ctx) end

-- Base: bag 0, AH 1, vendor 1, quest 2, world/object 3, rare 3, craft 3 (2 with the skill), dungeon 4, raid 5.
assert(of({ t = "bag" }) == 0 and of({ t = "ah" }) == 1 and of({ t = "vendor", zone = 1436 }) == 1)
assert(of({ t = "quest", zone = 1436 }) == 2 and of({ t = "world" }) == 3 and of({ t = "object", zone = 1436 }) == 3)
assert(of({ t = "drop", zone = 1436 }) == 3 and of({ t = "drop", zone = 1436, rare = true }) == 3)
assert(of({ t = "craft", prof = 164, skill = 100 }) == 3)
assert(of({ t = "craft", prof = 164, skill = 100 }, { level = 20, prefs = prefs(), skills = { [164] = 120 } }) == 2)
-- Bind on pickup (bop): hidden without the profession or its rank; a BoE craft stays (buy it or ask a crafter).
local heart = { t = "craft", prof = 333, skill = 285 }
assert(Effort.Of(heart, ctx, true) == nil and Effort.Of(heart, { level = 50, prefs = prefs(), skills = { [333] = 280 } }, true) == nil)
assert(Effort.Of(heart, { level = 50, prefs = prefs(), skills = { [333] = 285 } }, true) == 2 and Effort.Of(heart, ctx) == 3)
assert(Effort.Best({ heart }, ctx, "Alliance", true) == nil and Effort.Best({ heart }, ctx, "Alliance").t == "craft")
assert(of({ t = "drop", zone = 291, inst = true, boss = true }, { level = 20, zone = 1411, cont = 1414, prefs = prefs() }) == 5, "dungeon 4, other continent +1")
assert(of({ t = "drop", zone = 249, inst = true, boss = true }) == 5)
assert(Effort.Kind({ t = "drop", zone = 1436, boss = true }) == "raid", "a world boss")
-- Raids not open on Forever (Naxxramas 166, Molten Core 232 …) and world bosses: hidden whatever the preferences.
assert(of({ t = "drop", zone = 166, inst = true, boss = true }) == nil, "Naxxramas is closed")
assert(of({ t = "drop", zone = 232, inst = true }, { level = 60, prefs = prefs({ raid = "prefer" }) }) == nil, "Molten Core is closed")
assert(of({ t = "drop", zone = 1436, boss = true }) == nil, "a world boss")
assert(of({ t = "drop", zone = 291, inst = true, boss = true }) == 4, "a dungeon boss still shows")
-- A quest reward at item level 70 or more needs one of those raids (Naxxramas tier 3 through the Argent Dawn).
local dawn = { t = "quest", zone = 1436 }
assert(Effort.Of(dawn, ctx, nil, 77) == nil and Effort.Best({ dawn }, ctx, "Alliance", nil, 77) == nil, "an il 77 quest reward is hidden")
assert(Effort.Of(dawn, ctx, nil, 63) == 2 and Effort.Best({ dawn }, ctx, "Alliance", nil, 63).t == "quest","an il 63 quest reward shows")
-- A vendor the same (tier 3 at Light's Hope for Naxxramas tokens, Brood of Nozdormu rings); PvP vendors are open content.
local leonid, pvpVendor = { t = "vendor", id = 11036, zone = 1436 }, { t = "vendor", pvp = 0, zone = 1436 }
assert(Effort.Of(leonid, ctx, nil, 98) == nil and Effort.Of(leonid, ctx, nil, 63) == 1, "an il 98 vendor item is hidden, il 63 shows")
assert(Effort.Of(pvpVendor, { level = 60, prefs = prefs({ pvp = "normal" }) }, nil, 78) == 5, "an il 78 PvP vendor item shows")
-- Chests in a closed raid (Naxxramas 166, Molten Core 232) like its drops.
assert(of({ t = "object", zone = 166 }) == nil and of({ t = "object", zone = 232 }) == nil, "a closed raid's chest is hidden")

-- Zone: same −1 (an instance from its entrance zone too), same continent 0, other continent +1, unknown 0.
assert(of({ t = "quest", zone = 1429 }) == 1 and of({ t = "quest", zone = 1411 }) == 3 and of({ t = "quest", zone = 9999 }) == 2)
assert(of({ t = "drop", zone = 291, inst = true }, { level = 20, zone = 1436, cont = 1415, prefs = prefs() }) == 3)
-- An instance's continent comes from its entrance map, not its own legacy entry; a drop with no chance has no modifier.
assert(of({ t = "drop", zone = 292, inst = true }) == 4 and of({ t = "drop", zone = 292, inst = true }, { level = 20, zone = 1411, cont = 1414, prefs = prefs() }) == 5)
-- Quest: group +1, chain ≥ 3 +1, quest not open yet +1 (look-ahead only: a required level above ctx.level hides it).
assert(of({ t = "quest", zone = 1436, group = true }) == 3 and of({ t = "quest", zone = 1436, chain = 3 }) == 3 and of({ t = "quest", zone = 1436, chain = 2 }) == 2)
assert(of({ t = "quest", zone = 1436, lvl = 21 }) == nil and of({ t = "quest", zone = 1436, lvl = 20 }) == 2, "required level above the level: hidden")
assert(of({ t = "quest", zone = 1436, lvl = 21 }, { level = 21, playerLevel = 20, prefs = prefs() }) == 3)
assert(of({ t = "quest", zone = 1436, lvl = 22 }, { level = 25, playerLevel = 20, prefs = prefs() }) == 3, "look-ahead keeps the player's own level")
-- Chain's highest quest level (qlvl): above own + 2 +1, above own + 6 +2; it never hides a quest, only src.lvl does.
assert(of({ t = "quest", zone = 1436, lvl = 18, qlvl = 22 }) == 2 and of({ t = "quest", zone = 1436, lvl = 18, qlvl = 23 }) == 3)
assert(of({ t = "quest", zone = 1436, lvl = 18, qlvl = 24 }) == 3 and of({ t = "quest", zone = 1436, lvl = 18, qlvl = 27 }) == 4, "a high chain is shown")
assert(of({ t = "quest", zone = 1436, lvl = 24 }) == nil, "required level above the level: hidden")
assert(of({ t = "quest", id = 9, zone = 1436, lvl = 24 }, { level = 20, prefs = prefs(), onQuest = { [9] = true } }) == 2, "in the log: kept")
-- A class quest (src.cls) follows the same rule, with no extra effort.
assert(of({ t = "quest", zone = 1436, cls = 64, lvl = 18, qlvl = 24 }) == 3 and of({ t = "quest", zone = 1436, cls = 64, lvl = 21, qlvl = 24 }) == nil)
local storm = { t = "quest", id = 96016, fac = 1, cls = 64, lvl = 30, qlvl = 43, zone = 1436, chain = 6 }
assert(of(storm, { level = 29, prefs = prefs() }) == nil and of(storm, { level = 33, playerLevel = 33, prefs = prefs() }) == 5, "Rage of the Storm: from 30")
-- Enforcer Pauldrons (req 25, qlvl 40, chain 5): 5 from 25, 4 at 37.
local pauldrons = { t = "quest", id = 1488, lvl = 25, qlvl = 40, zone = 1436, chain = 5 }
assert(of(pauldrons, { level = 26, playerLevel = 26, prefs = prefs() }) == 5, "a level-40 chain at 26 is shown")
assert(of(pauldrons, { level = 26, playerLevel = 24, prefs = prefs() }) == 5 and of(pauldrons, { level = 24, playerLevel = 24, prefs = prefs() }) == nil)
assert(of(pauldrons, { level = 37, playerLevel = 37, prefs = prefs() }) == 4)
assert(of(pauldrons, { level = 37, playerLevel = 26, prefs = prefs() }) == 5, "look-ahead reaches it; effort keeps the own level")
assert(of({ t = "quest", zone = 1436, lvl = 18, qlvl = 29 }, { level = 26, playerLevel = 20, prefs = prefs() }) == 4, "look-ahead keeps the player's own level")
assert(of({ t = "quest", zone = 1436, lvl = 18, qlvl = 30 }, { level = 26, playerLevel = 20, prefs = prefs() }) == 4)
-- A chain that starts with an item from an instance (src.from): at least dungeon 4 / raid 5, then preferences and max effort.
-- A raid's item quest shows even while the raid is closed: the quest's own place decides.
assert(of({ t = "quest", zone = 1436, from = "dungeon" }) == 4 and of({ t = "quest", zone = 1436, from = "raid" }) == 5)
assert(of({ t = "quest", zone = 1411, chain = 3, group = true, from = "dungeon" }) == 5, "a harder quest stays harder")
assert(of({ t = "quest", zone = 1436, from = "dungeon" }, { level = 20, prefs = prefs({ quest = "prefer" }) }) == 3)
assert(of({ t = "quest", zone = 1436, from = "dungeon" }, { level = 20, prefs = prefs({ quest = "never" }) }) == nil)
assert(of({ t = "quest", zone = 1436, from = "dungeon" }, { level = 20, prefs = prefs(nil, { maxEffort = 3 }) }) == nil)
assert(of({ t = "quest", zone = 1436, from = "dungeon" }, { level = 20, prefs = prefs({ dungeon = "never" }) }) == 4, "a quest's pref, not the dungeon's")
-- Drop chance: < 5% +1, < 1% +2.
assert(of({ t = "drop", zone = 1436, chance = 4 }) == 4 and of({ t = "drop", zone = 1436, chance = 0.5 }) == 5 and of({ t = "drop", zone = 1436, chance = 20 }) == 3)
-- Cost over 10% of money +1.
assert(of({ t = "vendor", zone = 1436, cost = 1001 }) == 2 and of({ t = "ah", cost = 1000 }) == 1)
-- A token or currency price +1, unless you hold enough of every one (ctx.count items, ctx.currency currencies; both may be absent).
do
	local pix = { t = "vendor", zone = 1436, pay = { { c = 3469, n = 100 } } }
	local function holding(cur, items) return { level = 20, zone = 1429, cont = 1415, prefs = prefs(), currency = cur and function() return cur end, count = items and function() return items end } end
	assert(of(pix) == 2 and of(pix, holding(99)) == 2 and of(pix, holding(100)) == 1 and of(pix, holding(nil, 500)) == 2)
	local both = { t = "vendor", zone = 1436, pay = { { c = 3469, n = 30 }, { i = 226404 } } }
	assert(of(both, holding(30)) == 2 and of(both, holding(30, 1)) == 1 and of(both, holding(nil, 1)) == 2)
end
-- Clamped to 0..5.
assert(of({ t = "drop", zone = 249, inst = true, chance = 0.1 }, { level = 20, zone = 1411, cont = 1414, prefs = prefs() }) == 5)
assert(of({ t = "vendor", zone = 1429 }, { level = 20, zone = 1429, prefs = prefs({ vendor = "prefer" }) }) == 0)

-- Preferences: Prefer −1, Avoid +2, Never hides, unknown = normal.
assert(of({ t = "quest", zone = 1436 }, { level = 20, prefs = prefs({ quest = "prefer" }) }) == 1)
assert(of({ t = "quest", zone = 1436 }, { level = 20, prefs = prefs({ quest = "avoid" }) }) == 4)
assert(of({ t = "quest", zone = 1436 }, { level = 20, prefs = prefs({ quest = "never" }) }) == nil)
assert(of({ t = "drop", zone = 291, inst = true }, { level = 20, prefs = prefs({ dungeon = "never" }) }) == nil)
assert(of({ t = "quest", zone = 1436 }, { level = 20, prefs = prefs({ dungeon = "never" }) }) == 2)
-- Max effort hides what is harder; only-this-zone keeps bags and sources placed here (a dungeon from its entrance too).
assert(of({ t = "quest", zone = 1436 }, { level = 20, prefs = prefs(nil, { maxEffort = 1 }) }) == nil)
assert(of({ t = "ah" }, { level = 20, prefs = prefs(nil, { maxEffort = 1 }) }) == 1)
local here_ = { level = 20, zone = 1436, cont = 1415, prefs = prefs(nil, { onlyZone = true }) }
assert(of({ t = "quest", zone = 1436 }, here_) == 1 and of({ t = "quest", zone = 1429 }, here_) == nil and of({ t = "bag" }, here_) == 0)
assert(of({ t = "ah" }, here_) == nil and of({ t = "craft" }, here_) == nil and of({ t = "vendor" }, here_) == nil, "nothing without a place")
assert(of({ t = "drop", zone = 291, inst = true }, here_) ~= nil, "a dungeon counts in its entrance zone")
local inDungeon = { level = 20, zone = 291, cont = 1415, prefs = prefs(nil, { onlyZone = true }) }
assert(of({ t = "drop", zone = 291, inst = true }, inDungeon) ~= nil and of({ t = "quest", zone = 1436 }, inDungeon) == nil)

-- Best: easiest visible source, other faction skipped.
local src, n = Effort.Best({ { t = "quest", zone = 1436, fac = 2 }, { t = "drop", zone = 1436 }, { t = "vendor", zone = 1436, fac = 1 } }, ctx, "Alliance")
assert(src.t == "vendor" and n == 1)
src = Effort.Best({ { t = "quest", fac = 2 } }, ctx, "Alliance")
assert(src == nil)

-- Class mask: a Mage-only (128) quest is hidden for a paladin, shown for a mage, and kept when the class is unknown.
local mageQuest = { { t = "quest", zone = 1436, cls = 128 } }
local function as(class) return { level = 20, zone = 1436, cont = 1415, prefs = prefs(), class = class } end
assert(Effort.Best(mageQuest, as("PALADIN"), "Alliance") == nil)
assert(Effort.Best(mageQuest, as("MAGE"), "Alliance").t == "quest" and Effort.Best(mageQuest, ctx, "Alliance").t == "quest")
assert(Effort.Best({ { t = "quest", zone = 1436, cls = 130 } }, as("PALADIN"), "Alliance").t == "quest", "multi-class mask")

-- Locked kinds: a reputation vendor of the other faction; one class-locked quest per faction (Virtuous Robe).
local repVendor = { { t = "vendor", zone = 1436, fac = 2, rep = { f = 510, s = 5 } } }
assert(Effort.Best(repVendor, as("PRIEST"), "Alliance") == nil and Effort.Best(repVendor, as("PRIEST"), "Horde").t == "vendor")
local priestQuests = { { t = "quest", zone = 1436, fac = 1, cls = 16 }, { t = "quest", zone = 1411, fac = 2, cls = 16 } }
assert(Effort.Best(priestQuests, as("SHAMAN"), "Alliance") == nil and Effort.Best(priestQuests, as("SHAMAN"), "Horde") == nil)
assert(Effort.Best(priestQuests, as("PRIEST"), "Horde").zone == 1411, "the own faction's quest")

assert(Effort.Word(0) == "Easy" and Effort.Word(3) == "Moderate" and Effort.Word(5) == "Hard")
assert(Effort.Rank(20, 0) == 20 and math.abs(Effort.Rank(13, 2) - 10) < 1e-9, "K 0.15")
assert(select(3, Effort.Best({ { t = "drop", zone = 1436 }, { t = "quest", zone = 1436 }, { t = "vendor", zone = 1436 }, { t = "quest", zone = 1429 } }, ctx, "Alliance"))[3].t == "quest")

-- Reputation, PvP and unknown sources (E7); their defaults come from ns.DEFAULT_PREFS when prefs lack them.
local repSrc = { t = "vendor", zone = 1436, rep = { f = 72, s = 6 } }
assert(Effort.Kind(repSrc) == "rep" and of(repSrc) == 5, "rep 4 + avoid 2, capped")
assert(of(repSrc, { level = 20, prefs = prefs(nil, { maxEffort = 4 }) }) == nil, "hidden at max effort 4")
local honored = { level = 20, zone = 1429, cont = 1415, prefs = prefs(), standing = { [72] = 6 } }
assert(Effort.Kind(repSrc, honored) == "vendor" and of(repSrc, honored) == 1, "standing met: a plain vendor")
assert(Effort.Kind(repSrc, { standing = { [72] = 5 } }) == "rep")
assert(Effort.Kind({ t = "vendor", pvp = 0 }) == "pvp" and of({ t = "vendor", pvp = 3 }) == nil, "pvp: Never by default")
assert(of({ t = "vendor", pvp = 0 }, { level = 20, prefs = prefs({ pvp = "normal" }) }) == 5)
assert(Effort.Kind({ t = "unknown" }) == "unknown" and of({ t = "unknown" }) == 5, "unknown 3 + avoid 2")
assert(of({ t = "unknown" }, { level = 20, prefs = prefs({ unknown = "normal" }) }) == 3)

-- Quest state and instance level (E8): done hides, in the log one easier, a dungeon above the player one harder.
local quest = { t = "quest", id = 7, zone = 1436 }
assert(of(quest, { level = 20, prefs = prefs(), done = { [7] = true } }) == nil)
assert(of(quest, { level = 20, prefs = prefs(), onQuest = { [7] = true } }) == 1 and of(quest, { level = 20, prefs = prefs(), onQuest = { [8] = true } }) == 2)
local deadmines = { [291] = { name = "Deadmines", cont = 1415, inst = true, min = 17, ent = { 1436, 42, 71 } } }
local Z = dofile(here .. "/wow.lua")(here .. "/..", { zones = deadmines }).ns.Effort
local dm = { t = "drop", zone = 291, inst = true }
assert(Z.Of(dm, { level = 16, playerLevel = 16, prefs = prefs() }) == 5 and Z.Of(dm, { level = 17, playerLevel = 17, prefs = prefs() }) == 4)

-- Events: any evt source is the "event" kind, Never by default; allowed, base 3.
local fair = { t = "quest", zone = 1436, evt = true }
assert(Effort.Kind(fair) == "event" and Effort.Kind({ t = "drop", zone = 1436, evt = true }) == "event" and of(fair) == nil, "events hidden by default")
assert(of(fair, { level = 20, prefs = prefs({ event = "normal" }) }) == 3 and of(fair, { level = 20, prefs = prefs({ event = "avoid" }) }) == 5)
assert(Effort.Best({ fair, { t = "drop", zone = 1436 } }, ctx, "Alliance").t == "drop" and Effort.Best({ fair }, ctx, "Alliance") == nil)

-- Quest gates: a needed item one step harder; an unmet reputation is the "rep" kind like a rep vendor, met a quest;
-- an unmet profession hides the quest; repeatable changes nothing.
assert(of({ t = "quest", zone = 1436, need = 2318 }) == 3, "needs an item: +1")
local repQuest = { t = "quest", zone = 1436, rep = { f = 92, s = 5 } }
assert(Effort.Kind(repQuest) == "rep" and of(repQuest) == 5, "rep 4 + avoid 2, capped")
assert(Effort.Kind(repQuest, { standing = { [92] = 5 } }) == "quest" and of(repQuest, { level = 20, prefs = prefs(), standing = { [92] = 5 } }) == 2)
local profQuest = { t = "quest", zone = 1436, prof = 393, skill = 1 }
assert(of(profQuest) == nil and of(profQuest, { level = 20, prefs = prefs(), skills = { [393] = 0 } }) == nil, "no profession: hidden")
assert(of(profQuest, { level = 20, prefs = prefs(), skills = { [393] = 75 } }) == 2)
assert(of({ t = "quest", zone = 1436, rpt = true }) == 2)

io.stdout:write("effort_spec: all checks passed\n")
