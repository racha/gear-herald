-- Score.ForLink: the cached per-link verdict for tooltips and bag arrows: lua tests/forlink_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", { class = "ROGUE", level = 20 })
local Score = W.ns.Score
W.login()

-- Fake client items by link: equip location, class/subclass, required level, stats.
local LINKS = {
	["|Hitem:1|h"] = { 1, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_AGILITY_SHORT = 5 } },
	["|Hitem:2|h"] = { 2, "INVTYPE_CHEST", 4, 2, 18, { ITEM_MOD_AGILITY_SHORT = 10 } },
	["|Hitem:3|h"] = { 3, "INVTYPE_CHEST", 4, 2, 19, { ITEM_MOD_AGILITY_SHORT = 15 } },
	["|Hitem:4|h"] = { 4, "INVTYPE_CHEST", 4, 2, 24, { ITEM_MOD_AGILITY_SHORT = 30 } },
	["|Hitem:5|h"] = { 5, "INVTYPE_CHEST", 4, 4, 10, { ITEM_MOD_AGILITY_SHORT = 30 } },
	["|Hitem:6|h"] = { 6, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_AGILITY_SHORT = 2 } },
}
local statCalls, worn, bag = 0, { [5] = "|Hitem:1|h" }, { "|Hitem:3|h" }
C_Item = {
	GetItemInfoInstant = function(link)
		local f = LINKS[link]
		return f[1], "Armor", "Leather", f[2], 0, f[3], f[4]
	end,
	GetItemStats = function(link)
		statCalls = statCalls + 1
		return LINKS[link][6]
	end,
	GetItemInfo = function(link) return "name", link, 2, 20, LINKS[link][5] end,
}
function GetInventoryItemLink(_, slot) return worn[slot] end
C_Container = { GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end, GetContainerItemLink = function(_, i) return bag[i] end }

-- A plain upgrade, but the carried item 3 is better: not the best. Item 3 itself is the best.
local v = Score.ForLink("|Hitem:2|h")
local agiW = Score.WeightsFor("ROGUE", "combat", 20).agi
assert(v.canUse and v.slot == 5 and math.abs(v.gain - Score.Pct(5 * agiW, 5 * agiW, 20)) < 1e-9 and v.upgrade and v.best == false and v.reason == nil)
local v3 = Score.ForLink("|Hitem:3|h")
assert(v3.best == true and v3.gain > v.gain)
-- Worse than worn: no gain, not best. Not yet usable: fromLevel. Never usable: class.
local worse = Score.ForLink("|Hitem:6|h")
assert(worse.gain < 0 and worse.best == false)
local later = Score.ForLink("|Hitem:4|h")
assert(later.canUse == false and later.reason == "level" and later.fromLevel == 24 and later.best == false and later.upgrade and later.slot == 5, "gain as if wearable, never best")
assert(Score.ForLink("|Hitem:5|h").reason == "class")

-- Cached: the same table, no new stat reads.
local calls = statCalls
assert(Score.ForLink("|Hitem:2|h") == v and statCalls == calls)

-- Each invalidating event clears it.
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED", "COMBAT_RATING_UPDATE" }) do
	W.fire(event)
	assert(Score.ForLink("|Hitem:2|h") ~= v, event)
	v = Score.ForLink("|Hitem:2|h")
end
W.ns.Fire("EG_SPEC_CHANGED", "assa")
assert(Score.ForLink("|Hitem:2|h") ~= v)
v = Score.ForLink("|Hitem:2|h")
W.ns.Fire("EG_PREFS_CHANGED")
assert(Score.ForLink("|Hitem:2|h") ~= v, "EG_PREFS_CHANGED")
-- Ignoring the carried item 3: it is never the best, and it no longer keeps item 2 from being the best; restored, as before.
W.ns.Suggest.Ignore(3, true)
assert(Score.ForLink("|Hitem:3|h").best == false and Score.ForLink("|Hitem:2|h").best == true, "ignored")
W.ns.Suggest.Ignore(3, false)
assert(Score.ForLink("|Hitem:3|h").best == true and Score.ForLink("|Hitem:2|h").best == false, "restored")

-- New gear after the event: worn item 3 makes item 2 a loss; an empty bag makes item 2's slot best again when it gains.
worn[5], bag = "|Hitem:3|h", {}
W.fire("PLAYER_EQUIPMENT_CHANGED")
assert(Score.ForLink("|Hitem:2|h").gain < 0)
worn[5] = nil
W.fire("PLAYER_EQUIPMENT_CHANGED")
v = Score.ForLink("|Hitem:2|h")
assert(math.abs(v.gain - Score.Pct(10 * agiW, 0, 20)) < 1e-9 and v.best == true, "empty slot, nothing better carried")

-- Out of reach: every source the other faction's or another class's quest is no upgrade (reason "source"); owned or on
-- the AH it is.
W.ns.Items = W.ns.Items or {}
LINKS["|Hitem:7|h"] = { 7, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_AGILITY_SHORT = 40 } }
LINKS["|Hitem:8|h"] = { 8, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_AGILITY_SHORT = 40 } }
W.ns.Items[7] = { src = { { t = "quest", id = 1, fac = 2, lvl = 10 }, { t = "quest", id = 2, cls = 16, lvl = 10 } } }
W.ns.Items[8] = { src = { { t = "quest", id = 3, fac = 1, lvl = 10 } } }
W.fire("PLAYER_EQUIPMENT_CHANGED")
v = Score.ForLink("|Hitem:7|h")
assert(v.canUse and v.gain > 0 and v.upgrade == false and v.reason == "source" and not v.best, "Horde or priest only")
assert(Score.ForLink("|Hitem:8|h").upgrade and Score.ForLink("|Hitem:8|h").reason == nil, "own faction")
LINKS["|Hitem:9|h"] = { 9, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_AGILITY_SHORT = 40 } }
W.ns.Items[9] = { src = { { t = "quest", id = 4, lvl = 50, qlvl = 60 } } }
assert(Score.ForLink("|Hitem:9|h").upgrade, "a quest chain above the level gate is out of reach for now, not locked")
W.ns.AHCache = { [7] = { price = 1, seen = 0 } }
W.fire("PLAYER_EQUIPMENT_CHANGED")
assert(Score.ForLink("|Hitem:7|h").upgrade, "on the AH")
W.ns.AHCache = nil
bag = { "|Hitem:7|h" }
W.fire("BAG_UPDATE_DELAYED")
assert(Score.ForLink("|Hitem:7|h").upgrade and Score.ForLink("|Hitem:7|h").best, "carried")
bag = {}
W.fire("BAG_UPDATE_DELAYED")

-- An AH scan clears the verdicts, both ways; the state stays.
local st = Score.Current()
assert(Score.ForLink("|Hitem:7|h").reason == "source")
W.ns.AHCache = { [7] = { price = 1, seen = 0 } }
W.ns.Fire("EG_AH_SCANNED", true)
assert(Score.ForLink("|Hitem:7|h").upgrade and Score.Current() == st, "listed now")
W.ns.AHCache = nil
W.ns.Fire("EG_AH_SCANNED", true)
assert(not Score.ForLink("|Hitem:7|h").upgrade, "sold")

-- Reputation Never: a reward is in reach once its standing is earned. UPDATE_FACTION clears only when a standing moved.
local reaction, skills = 4, C_SkillInfo
C_Reputation = { GetFactionDataByID = function(id) return id == 72 and { reaction = reaction } or nil end }
LINKS["|Hitem:13|h"] = { 13, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_AGILITY_SHORT = 40 } }
W.ns.Items[13] = { src = { { t = "vendor", id = 1, rep = { f = 72, s = 5 } } } }
local repWas = W.ns.db.prefs.src.rep
W.ns.db.prefs.src.rep = "never"
W.fire("UPDATE_FACTION")
v = Score.ForLink("|Hitem:13|h")
assert(v.reason == "source" and not v.upgrade, "Neutral")
W.fire("UPDATE_FACTION")
assert(Score.ForLink("|Hitem:13|h") == v, "a kill without a new standing keeps the verdicts")
local listWas = W.ns.Suggest.All()
reaction = 5
W.fire("UPDATE_FACTION")
assert(Score.ForLink("|Hitem:13|h").upgrade and W.ns.Suggest.All() ~= listWas, "Friendly: in reach")
v = Score.ForLink("|Hitem:13|h")
reaction = "secret"
issecretvalue = function(x) return x == "secret" end
W.fire("UPDATE_FACTION")
assert(Score.ForLink("|Hitem:13|h") == v, "an unreadable standing keeps the last one")
issecretvalue, reaction = nil, 5
W.ns.db.prefs.src.rep = repWas

-- A bind-on-pickup craft only its maker can wear; bind on equip can be bought.
for id, bind in pairs({ [14] = 1, [15] = 2 }) do
	LINKS["|Hitem:" .. id .. "|h"] = { id, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_AGILITY_SHORT = 40 } }
	W.ns.Items[id] = { bind = bind, src = { { t = "craft", prof = 165, skill = 100 } } }
end
assert(Score.ForLink("|Hitem:14|h").reason == "source" and Score.ForLink("|Hitem:15|h").upgrade, "no Leatherworking")
C_SkillInfo = { GetSkillLineInfoByID = function(id) return id == 165 and { rank = 100 } or nil end }
W.fire("SKILL_LINES_CHANGED")
assert(Score.ForLink("|Hitem:14|h").upgrade, "Leatherworking 100")
C_SkillInfo = skills
W.fire("SKILL_LINES_CHANGED")

-- UnitLevel still the old level while PLAYER_LEVEL_UP runs: what was cached then goes on the next frame; not otherwise.
local after, realTimer = {}, C_Timer
C_Timer = { After = function(_, fn) after[#after + 1] = fn end }
W.fire("PLAYER_LEVEL_UP", 21)
assert(Score.Current().level == 20 and #W.ns.Suggest.All() > 0 and #after == 1)
W.level = 21
after[1]()
assert(Score.Current().level == 21, "the stale level is gone a frame later")
W.fire("PLAYER_LEVEL_UP", 21)
assert(#after == 1, "UnitLevel agrees: nothing more to clear")
C_Timer, W.level = realTimer, 20
W.fire("PLAYER_LEVEL_UP", 20)

-- One scoring level: the list and the tooltip judge an item at the level it is worn at, max(own level, rl). Combat's
-- Leveling weights change at 25 (agi 1 -> 1.3, sta .262 -> .162), and the list looks ahead to 26.
W.ns.Char().spec = "combat"
LINKS["|Hitem:10|h"] = { 10, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_STAMINA_SHORT = 10 } }
LINKS["|Hitem:11|h"] = { 11, "INVTYPE_CHEST", 4, 2, 20, { ITEM_MOD_AGILITY_SHORT = 12 } }
LINKS["|Hitem:12|h"] = { 12, "INVTYPE_CHEST", 4, 2, 25, { ITEM_MOD_AGILITY_SHORT = 14 } }
worn[5] = "|Hitem:10|h"
W.fire("PLAYER_EQUIPMENT_CHANGED")
local now, gated = Score.FromLink("|Hitem:11|h"), Score.FromLink("|Hitem:12|h")
local rows = W.ns.Suggest.For(5, { class = "ROGUE", spec = "combat", level = 26, playerLevel = 20, faction = "Alliance", money = 0, solo = W.ns.db.prefs.solo, prefs = { src = {}, maxEffort = 5 }, bags = { now, gated }, bank = {} })
local row = {}
for _, r in ipairs(rows) do row[r.itemID] = r end
local at20, at25, at26 = Score.State(20), Score.State(25), Score.State(26)
local function near(a, b) return math.abs(a - b) < 1e-9 end
local own, ahead = Score.ForLink("|Hitem:11|h"), Score.ForLink("|Hitem:12|h")
assert(not near(Score.Judge(now, at20).gain, Score.Judge(now, at26).gain), "the weights differ between 20 and 26")
assert(near(row[11].gain, own.gain) and near(own.gain, Score.Judge(now, at20).gain), "own-level row: the list scores at 20, not 26")
assert(ahead.canUse == false and ahead.reason == "level" and ahead.fromLevel == 25 and ahead.upgrade and ahead.best == false)
assert(near(ahead.gain, Score.Judge(gated, at25).gain) and not near(ahead.gain, Score.Judge(gated, at20).gain), "tooltip at its fromLevel")
assert(near(row[12].gain, ahead.gain) and row[12].future == 25, "look-ahead row: the list scores at 25, as the tooltip")
worn[5] = nil
W.ns.Char().spec = nil
W.fire("PLAYER_EQUIPMENT_CHANGED")

-- Junk in: nil, never an error.
issecretvalue = function(x) return x == "|Hitem:secret|h" end
assert(Score.ForLink("|Hitem:secret|h") == nil and Score.ForLink(nil) == nil and Score.ForLink(42) == nil)
issecretvalue = nil

io.stdout:write("forlink_spec: all checks passed\n")
