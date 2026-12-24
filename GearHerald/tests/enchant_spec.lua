-- Enchant suggestions (Enchant.lua): link parse, fit by slot and masks, the level cap, the current enchant: lua tests/enchant_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."

local W = dofile(here .. "/wow.lua")(here .. "/..", { class = "ROGUE", level = 23 })
local ns = W.ns
W.login()
ns.Enchants = {
	[247] = { stats = { agi = 3 }, ways = {
		{ n = "Enchant Bracer - Minor Agility", slots = { 9 }, cls = 4, sub = 31, skill = 115, spell = 7779 },
		{ n = "Enchant Boots - Minor Agility", slots = { 8 }, cls = 4, sub = 31, skill = 150, spell = 7867 },
	} },
	[248] = { stats = { str = 3 }, ways = { { n = "Enchant Bracer - Minor Strength", slots = { 9 }, cls = 4, sub = 31, skill = 115, spell = 7782 } } },
	[1887] = { stats = { agi = 7 }, ways = { { n = "Enchant Bracer - Greater Agility", slots = { 9 }, cls = 4, sub = 30, skill = 300, spell = 1248500 } } },
	[15] = { stats = { armor = 8, sta = 1 }, ways = { { n = "Light Armor Kit", slots = { 5, 7, 8, 10 }, cls = 4, sub = 30, item = 2304, rl = 0, src = { { t = "craft", prof = 165, skill = 30 } } } } },
	[2585] = { stats = { ap = 28, agi = 40 }, ways = { { n = "Warrior Only", slots = { 5 }, cls = 4, item = 19784, rl = 1, allow = 1, src = { { t = "world" } } } } },
	[255] = { stats = { agi = 3 }, ways = { { n = "Enchant Shield - Lesser Spirit", slots = { 17 }, cls = 4, inv = 2 ^ 14, skill = 100, spell = 13485 } } },
	[805] = { wdmg = 4, ways = { { n = "Enchant Weapon - Greater Striking", slots = { 16, 17 }, cls = 2, sub = 189939, skill = 100, spell = 13943 } } },
	[3001] = { stats = { hit = 10 }, ways = { { n = "Enchant Gloves - Test Hit", slots = { 10 }, cls = 4, sub = 31, skill = 100, spell = 3001 } } },
	[1900] = { proc = 20007, ways = { { n = "Enchant Weapon - Crusader", slots = { 16, 17 }, cls = 2, sub = 189939, skill = 100, spell = 20034 } } },
}
assert(loadfile(here .. "/../Enchant.lua"))("GearHerald", ns)
local Enchant, Score = ns.Enchant, ns.Score

-- Link parse: field 2 of the item string; 0, empty, missing and secret are none.
assert(Enchant.Of("item:6:247:0:0:0") == 247 and Enchant.Of("|cff1eff00|Hitem:6:1900::|h[Sword]|h|r") == 1900)
assert(Enchant.Of("item:6:0:0") == nil and Enchant.Of("item:6::0") == nil and Enchant.Of("item:6") == nil and Enchant.Of(nil) == nil)
issecretvalue = function() return true end
assert(Enchant.Of("item:6:247") == nil, "secret link")
issecretvalue = nil

local BRACER = { itemID = 1, slot = 9, cls = 4, sub = 2, stats = { agi = 2 } }
local function with(entry, link) local e = {} for k, v in pairs(entry) do e[k] = v end e.link = link return e end
-- One fresh answer: the cache clears on Suggest's events.
local function best(slot, level, worn)
	ns.Fire("EG_PREFS_CHANGED")
	local st = Score.Build({ class = "ROGUE", spec = "combat", level = level, equipped = { [slot] = worn }, totals = {} })
	return Enchant.Best(slot, { class = "ROGUE", level = 60, playerLevel = level }, st), st
end

-- Level cap: Enchanting 115 needs level 23 (5 per level); the boots way never lands on wrists. playerLevel wins over a
-- look-ahead level.
assert(best(9, 22, with(BRACER, "item:1:0")) == nil, "level 22: nothing within Enchanting 110")
local b, st = best(9, 23, with(BRACER, "item:1:0"))
assert(b and b.id == 247 and b.enchant.spell == 7779 and b.current == nil and b.effect == ns.Enchants[247], "level 23: Minor Agility")
assert(math.abs(b.gain - Score.Value({ stats = { agi = 3 } }, st, 9)) < 1e-9 and b.gain == b.value, "gain over no enchant")
-- 300 is the cap: level 59 reaches 295, level 60 reaches Greater Agility.
assert(best(9, 59, with(BRACER, "item:1:0")).id == 247 and best(9, 60, with(BRACER, "item:1:0")).id == 1887, "300 at level 60")

-- Masks: the kit (cloth to plate, sub 30) fits a leather chest, not a misc one; a class-locked way (allow) is skipped.
local chest = { itemID = 2, slot = 5, cls = 4, sub = 2, stats = {} }
assert(best(5, 23, with(chest, "item:2")).id == 15, "kit on leather")
chest.sub = 0
assert(best(5, 23, with(chest, "item:2")) == nil, "no kit on misc")
-- Inventory type: the shield enchant takes a shield (14) in the off hand, not a held item (23).
assert(best(17, 23, with({ itemID = 3, slot = 14, cls = 4, sub = 6, stats = {} }, "item:3")).id == 255, "shield")
assert(best(17, 23, with({ itemID = 4, slot = 23, cls = 4, sub = 0, stats = {} }, "item:4")) == nil, "held off-hand")

-- Weapon damage counts as DPS over the worn speed; a proc is never a candidate.
local sword = { itemID = 5, slot = 13, cls = 2, sub = 7, spd = 2, dps = 10, stats = {} }
b, st = best(16, 23, with(sword, "item:5"))
assert(b and b.id == 805 and math.abs(b.value - Score.Value({ stats = {}, dps = 2, cls = 2, sub = 7 }, st, 16)) < 1e-9, "wdmg 4 at 2.0 s = 2 DPS")

-- The current enchant: the best already = nothing; a better one = the gain over it; unknown or a proc = no suggestion.
assert(best(9, 23, with(BRACER, "item:1:247")) == nil, "already Minor Agility")
b, st = best(9, 60, with(BRACER, "item:1:247"))
assert(b and b.id == 1887 and b.current == 247 and math.abs(b.gain - (b.value - Score.Value({ stats = { agi = 3 } }, st, 9))) < 1e-9, "over Minor Agility")
assert(best(9, 60, with(BRACER, "item:1:9999")) == nil, "unknown current enchant")
assert(best(16, 60, with(sword, "item:5:1900")) == nil, "Crusader: not valued, not replaced")

-- Capped stats count on top of the real totals: the worn gloves' own hit stays. At the cap a +10 hit enchant is worth nothing.
local gloves = with({ itemID = 6, slot = 10, cls = 4, sub = 2, stats = { hit = 20 } }, "item:6:0")
local function hands(totals)
	ns.Fire("EG_PREFS_CHANGED")
	local s = Score.Build({ class = "ROGUE", spec = "combat", level = 23, equipped = { [10] = gloves }, totals = totals })
	return Enchant.Best(10, { class = "ROGUE", playerLevel = 23 }, s), s
end
local _, s23 = hands({})
b = hands({ hit = s23.caps.hit[1][1] })
assert(b and b.id == 15, "at the cap: the armor kit, not the hit enchant")
b = hands({ hit = s23.caps.hit[1][1] - 20 })
assert(b and b.id == 3001 and b.value > 0, "under the cap: the hit counts")

-- The current hit enchant is part of the capped total: without it the hit counts again, so the kit is no improvement.
gloves.link = "item:6:3001"
local over, capState = hands({ hit = s23.caps.hit[1][1] })
assert(over == nil, "at the cap through the current enchant: keep it")
assert(capState.totals.hit == s23.caps.hit[1][1], "the shared totals are untouched")
b = hands({ hit = s23.caps.hit[1][1] + 10 })
assert(b and b.id == 15 and b.current == 3001 and b.gain == b.value, "past the cap without it: the kit")

-- Nothing worn: nil. Only the default call (the player's own ctx and state) is cached, until an event clears it.
assert(best(9, 60, nil) == nil)
C_Item = {
	GetItemInfoInstant = function() return 1, "Armor", "Leather", "INVTYPE_WRIST", 0, 4, 2 end,
	GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 2 } end,
	GetItemInfo = function() return "name", "item:1:0", 2, 20, 18 end,
}
function GetInventoryItemLink(_, slot) return slot == 9 and "item:1:0" or nil end
ns.Fire("PLAYER_EQUIPMENT_CHANGED")
local mine = Enchant.Best(9)
assert(mine and mine.id == 247 and Enchant.Best(9) == mine, "cached")
local st60 = Score.Build({ class = "ROGUE", spec = "combat", level = 60, equipped = { [9] = with(BRACER, "item:1:0") }, totals = {} })
assert(Enchant.Best(9, { class = "ROGUE", playerLevel = 60 }, st60).id == 1887, "another state is never answered from the cache")
assert(Enchant.Best(9) == mine)
ns.Fire("PLAYER_EQUIPMENT_CHANGED")
assert(Enchant.Best(9) ~= mine and Enchant.Best(9).id == 247, "cleared on gear change")
C_Item, GetInventoryItemLink = nil, nil

io.stdout:write("enchant_spec: all checks passed\n")
