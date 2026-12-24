-- Item tooltip lines (UI/Tooltip.lua) and the AH "New" cell: lua tests/tooltip_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."

-- run.lua runs every spec in one Lua state: put back what this one replaces.
local NAMES = { "Enum", "TooltipDataProcessor", "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "C_Item", "GetInventoryItemLink", "CreateFrame",
	"issecretvalue", "MAINHANDSLOT", "SECONDARYHANDSLOT", "INVTYPE_CHEST", "INVTYPE_NECK", "INVTYPE_WEAPON", "INVTYPE_LEGS", "GREEN_FONT_COLOR", "RED_FONT_COLOR",
	"ORANGE_FONT_COLOR", "GRAY_FONT_COLOR", "DISABLED_FONT_COLOR", "time", "GetMoneyString", "InCombatLockdown" }
local saved = {}
for _, name in ipairs(NAMES) do saved[name] = _G[name] end

local items = {
	[2] = { slot = 5, cls = 4, sub = 2, q = 2, il = 20, rl = 18, stats = { agi = 10 }, src = { { t = "world" } } },
}
local W = dofile(here .. "/wow.lua")(here .. "/..", { items = items, class = "ROGUE", level = 20 })
local ns = W.ns
W.login()

---------------------------------------------------------------------------------------------------------------------
-- Lines: the table of the build plan, one case at a time, with a fake environment.

Enum = { TooltipDataType = { Item = 3 } }
local callback
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) assert(kind == 3) callback = fn end }
assert(loadfile(here .. "/../UI/Tooltip.lua"))("GearHerald", ns)
assert(loadfile(here .. "/../UI/Arrows.lua"))("GearHerald", ns)
MAINHANDSLOT, SECONDARYHANDSLOT, INVTYPE_CHEST, INVTYPE_NECK, INVTYPE_WEAPON = "Main Hand", "Off Hand", "Chest", "Neck", "One-Hand"

local worn, rows = {}, {}
local function env(v, o)
	o = o or {}
	return {
		verdict = function() return v end, top = function() return rows end, wornLink = function(slot) return worn[slot] end,
		level = 20, specLabel = "Combat",
		slotsFor = function() return o.slots or { 5 }, o.equipLoc or "INVTYPE_CHEST" end,
	}
end
local function lines(v, o) return ns.Tooltip.Lines("item:1", env(v, o)) end
local function only(t, left, right, color)
	assert(#t == 1, "one line, got " .. #t)
	assert(t[1].left == left, t[1].left)
	assert(t[1].right == right and t[1].color == color, tostring(t[1].right) .. " " .. tostring(t[1].color))
end

-- 1: no verdict.
assert(#ns.Tooltip.Lines("item:1", { verdict = function() end }) == 0)

-- 2: worn, upgrade rows: one line, and no "levels behind" line however far behind (the page badge says it).
worn[5], rows = "item:1", { { gain = 23.6 } }
local t = lines({ canUse = true, gain = 0 }, { rl = 8 })
assert(#t == 1 and t[1].left == "Upgrades available: best +24%" and t[1].right == "Combat" and t[1].color == "GREEN_FONT_COLOR")

-- 3: worn, no rows: nothing, even 12 levels behind.
rows = {}
assert(#lines({ canUse = true, gain = 0 }, { rl = 8 }) == 0, "no behind line")
assert(#lines({ canUse = true, gain = 0 }, { rl = 14 }) == 0)
-- A ring worn in the second slot counts; the top rows are asked for that slot.
local asked
local e = env({ canUse = true, gain = 0 }, { slots = { 11, 12 }, equipLoc = "INVTYPE_FINGER" })
e.inventory = true
e.top = function(slot) asked = slot return { { gain = 5 } } end
worn[5], worn[12] = nil, "item:1"
assert(ns.Tooltip.Lines("item:1", e)[1].left == "Upgrades available: best +5%" and asked == 12)
-- The same ring hovered in the bags, on the AH or in chat is another copy: scored. A single slot reads as worn either way.
e = env({ canUse = true, gain = 9, slot = 11 }, { slots = { 11, 12 }, equipLoc = "INVTYPE_FINGER" })
worn[11] = "item:other"
only(ns.Tooltip.Lines("item:1", e), "+9% upgrade", "Combat", "GREEN_FONT_COLOR")
worn[11] = nil
worn[12] = nil

-- 4: never usable (class): nothing.
assert(#lines({ canUse = false, reason = "class" }) == 0)
-- Missing profession: one grey line in place of the upgrade line.
only(lines({ canUse = false, reason = "skill", skill = { 202, 140 } }), "Needs Engineering 140", nil, "GRAY_FONT_COLOR")
assert(#lines({ canUse = false, reason = "class", gain = 1, slot = 5 }) == 0)

-- 5 and 6: level-gated upgrade within 10 levels (orange), further away: nothing; no upgrade: grey downgrade or "About the same".
only(lines({ canUse = false, reason = "level", fromLevel = 24, upgrade = true, gain = 12.4, slot = 7 }, { equipLoc = "INVTYPE_LEGS" }), "+12% upgrade at level 24", "Combat", "ORANGE_FONT_COLOR")
INVTYPE_LEGS = "Legs"
only(lines({ canUse = false, reason = "level", fromLevel = 30, upgrade = true, gain = 12.4, slot = 7 }, { equipLoc = "INVTYPE_LEGS" }), "+12% upgrade at level 30 · Legs", "Combat", "ORANGE_FONT_COLOR")
assert(#lines({ canUse = false, reason = "level", fromLevel = 31, upgrade = true, gain = 12.4, slot = 7 }) == 0, "11 levels away")
only(lines({ canUse = false, reason = "level", fromLevel = 24, upgrade = false, gain = 1, slot = 7 }, { equipLoc = "INVTYPE_LEGS" }), "About the same as equipped from level 24 · Legs", "Combat", "GRAY_FONT_COLOR")
only(lines({ canUse = false, reason = "level", fromLevel = 27, upgrade = false, gain = -11.6, slot = 7 }, { equipLoc = "INVTYPE_LEGS" }), "-12% vs equipped from level 27 · Legs", "Combat", "GRAY_FONT_COLOR")
only(lines({ canUse = false, reason = "level", fromLevel = 27, upgrade = false, gain = -2.9, slot = 7 }, { equipLoc = "INVTYPE_LEGS" }), "About the same as equipped from level 27 · Legs", "Combat", "GRAY_FONT_COLOR")
assert(#lines({ canUse = false, reason = "level", fromLevel = 31, upgrade = false, gain = -11.6, slot = 7 }) == 0, "downgrade 11 levels away")
assert(#lines({ canUse = false, reason = "level", fromLevel = 24 }) == 0, "level verdict without a gain")
-- Every source on Never: the same lines, wearable now or at a level.
only(lines({ canUse = false, reason = "source", fromLevel = 24, upgrade = false, gain = 12.4, slot = 7 }, { equipLoc = "INVTYPE_LEGS" }), "+12% upgrade at level 24 · Legs", "Combat", "ORANGE_FONT_COLOR")
assert(#lines({ canUse = false, reason = "source", fromLevel = 31, upgrade = false, gain = 12.4, slot = 7 }) == 0, "source Never, 11 levels away")
worn[5] = "item:other"
only(lines({ canUse = true, reason = "source", upgrade = false, gain = 11.5, slot = 5 }), "+12% upgrade · Chest", "Combat", "GREEN_FONT_COLOR")
worn[5] = nil
-- ahead replaces the 10-level window when above 0 (player level 20).
local function levelLine(from, ahead)
	local e = env({ canUse = false, reason = "level", fromLevel = from, upgrade = true, gain = 12.4, slot = 7 })
	e.ahead = ahead
	return #ns.Tooltip.Lines("item:1", e)
end
assert(levelLine(30, 0) == 1 and levelLine(30, nil) == 1 and levelLine(31, 0) == 0, "ahead 0 keeps 10")
assert(levelLine(23, 3) == 1 and levelLine(24, 3) == 0 and levelLine(24, 4) == 1, "ahead 3 reaches 23")

-- 7: usable but no slot (shield for Arms).
assert(#lines({ canUse = true, reason = "spec" }) == 0 and #lines({ canUse = true, reason = "slot" }) == 0)

-- 8: empty slot, from the flag and from the unworn slot when the verdict has no flag.
only(lines({ canUse = true, gain = 40, slot = 2, empty = true }, { equipLoc = "INVTYPE_NECK" }), "New: fills your empty Neck slot", "Combat", "GREEN_FONT_COLOR")
only(lines({ canUse = true, gain = 40, slot = 2 }, { equipLoc = "INVTYPE_NECK" }), "New: fills your empty Neck slot", "Combat", "GREEN_FONT_COLOR")
only(lines({ canUse = true, gain = 1, slot = 2, empty = false }, { equipLoc = "INVTYPE_NECK" }), "About the same as equipped · Neck", "Combat", "GRAY_FONT_COLOR")
worn[2] = "item:other"
only(lines({ canUse = true, gain = 1, slot = 2 }, { equipLoc = "INVTYPE_NECK" }), "About the same as equipped · Neck", "Combat", "GRAY_FONT_COLOR")
worn[2] = nil
-- A statless shirt or tabard in an empty slot gains nothing: no line, from the flag or the unworn slot, now or at a level.
assert(#lines({ canUse = true, gain = 0, slot = 4, empty = true }) == 0 and #lines({ canUse = true, gain = 0, slot = 4 }) == 0, "gain 0, empty slot")
assert(#lines({ canUse = false, reason = "level", fromLevel = 24, upgrade = false, gain = 0, slot = 4, empty = true }) == 0, "gain 0, empty slot, level-gated")
-- Main and off hand use Blizzard's slot words.
only(lines({ canUse = true, gain = 40, slot = 17, empty = true }, { equipLoc = "INVTYPE_WEAPON" }), "New: fills your empty Off Hand slot", "Combat", "GREEN_FONT_COLOR")

-- 9, 10, 11: upgrade at 3 and up (rounded), downgrade at -3 and down, between "About the same".
worn[5] = "item:other"
only(lines({ canUse = true, gain = 11.5, slot = 5 }), "+12% upgrade · Chest", "Combat", "GREEN_FONT_COLOR")
only(lines({ canUse = true, gain = 3, slot = 5 }), "+3% upgrade · Chest", "Combat", "GREEN_FONT_COLOR")
only(lines({ canUse = true, gain = -6.4, slot = 5 }), "-6% vs equipped · Chest", "Combat", "GRAY_FONT_COLOR")
only(lines({ canUse = true, gain = -3, slot = 5 }), "-3% vs equipped · Chest", "Combat", "GRAY_FONT_COLOR")
only(lines({ canUse = true, gain = 2.9, slot = 5 }), "About the same as equipped · Chest", "Combat", "GRAY_FONT_COLOR")
only(lines({ canUse = true, gain = -2.9, slot = 5 }), "About the same as equipped · Chest", "Combat", "GRAY_FONT_COLOR")
worn[16] = "item:other"
only(lines({ canUse = true, gain = 11.5, slot = 16 }, { equipLoc = "INVTYPE_WEAPON" }), "+12% upgrade · Main Hand", "Combat", "GREEN_FONT_COLOR")

-- An unrolled random suffix (lo, hi): its worst to best roll; green with the offer when the best roll is an upgrade,
-- else grey; the old text when both round alike; an empty slot stays "New".
worn[2] = "item:other"
only(lines({ canUse = true, gain = 14, lo = -7.6, hi = 30.6, slot = 2, empty = false }, { equipLoc = "INVTYPE_NECK" }), "-8% to +31% by roll · Neck", "Combat", "GREEN_FONT_COLOR")
only(lines({ canUse = true, gain = 1, lo = -8, hi = 2.4, slot = 2, empty = false }, { equipLoc = "INVTYPE_NECK" }), "-8% to +2% by roll · Neck", "Combat", "GRAY_FONT_COLOR")
only(lines({ canUse = true, gain = 11.5, lo = 11.6, hi = 12.4, slot = 2, empty = false }, { equipLoc = "INVTYPE_NECK" }), "+12% upgrade · Neck", "Combat", "GREEN_FONT_COLOR")
worn[2] = nil
only(lines({ canUse = true, gain = 40, lo = 20, hi = 60, slot = 2, empty = true }, { equipLoc = "INVTYPE_NECK" }), "New: fills your empty Neck slot", "Combat", "GREEN_FONT_COLOR")
only(lines({ canUse = false, reason = "level", fromLevel = 24, upgrade = false, gain = 1, lo = -5, hi = 9, slot = 7 }, { equipLoc = "INVTYPE_LEGS" }), "-5% to +9% by roll at level 24 · Legs", "Combat", "ORANGE_FONT_COLOR")
only(lines({ canUse = false, reason = "level", fromLevel = 24, upgrade = false, gain = 1, lo = -5, hi = 2, slot = 7 }, { equipLoc = "INVTYPE_LEGS" }), "-5% to +2% by roll at level 24 · Legs", "Combat", "GRAY_FONT_COLOR")
assert(#lines({ canUse = false, reason = "level", fromLevel = 31, gain = 1, lo = -5, hi = 9, slot = 7 }) == 0, "ranged, 11 levels away")

-- No spec label: no right side.
e = env({ canUse = true, gain = 11.5, slot = 5 })
e.specLabel = nil
assert(ns.Tooltip.Lines("item:1", e)[1].right == nil)

-- A cached AH offer: a white line under an upgrade or New line, never under the others.
local function offered(v, o)
	local x = env(v, o)
	x.offer, x.now, x.coins = function() return { price = 124000, seen = 100000 - 3 * 3600 } end, 100000, function(c) return c .. "c" end
	return ns.Tooltip.Lines("item:1", x)
end
t = offered({ canUse = true, gain = 11.5, slot = 5 })
assert(#t == 2 and t[2].left == "On the AH: 124000c · 3 h ago" and t[2].color == "HIGHLIGHT_FONT_COLOR" and t[2].right == nil, tostring(t[2] and t[2].left))
t = offered({ canUse = true, gain = 40, slot = 2, empty = true }, { equipLoc = "INVTYPE_NECK" })
assert(#t == 2 and t[1].left == "New: fills your empty Neck slot" and t[2].left:find("^On the AH"))
assert(#offered({ canUse = true, gain = -6.4, slot = 5 }) == 1, "downgrade: no AH line")
assert(#offered({ canUse = false, reason = "level", fromLevel = 24, upgrade = true, gain = 12.4, slot = 7 }) == 1, "level-gated: no AH line")
assert(#offered({ canUse = true, gain = 2, slot = 5 }) == 1, "between: no AH line")

-- Effect line under cases 5, 8, 9, 10 when the largest effect is at least 10% of the item's value; never under case 2, never
-- over an AH offer line, no line for a smaller effect or an item without effects.
local function fxEnv(v, o, row, total)
	local x = env(v, o)
	x.fx, x.fxText = function() return row, total end, function(r) return "≈ +" .. r.amount .. " DPS" end
	return x
end
local blast = { label = "Blazewind Blast", value = 1, amount = 0.8 }
t = ns.Tooltip.Lines("item:1", fxEnv({ canUse = true, gain = 11.5, slot = 5 }, nil, blast, 10))
assert(#t == 2 and t[2].left == "Includes Blazewind Blast (≈ +0.8 DPS)" and t[2].color == "GRAY_FONT_COLOR" and t[2].right == nil, tostring(t[2] and t[2].left))
t = ns.Tooltip.Lines("item:1", fxEnv({ canUse = true, gain = 11.5, slot = 5 }, nil, blast, 10.5))
assert(#t == 1, "0.95 of 10 share: no line")
t = ns.Tooltip.Lines("item:1", fxEnv({ canUse = true, gain = 11.5, slot = 5 }, nil, blast, 9.5))
assert(#t == 2, "above a tenth: line")
t = ns.Tooltip.Lines("item:1", fxEnv({ canUse = true, gain = 11.5, slot = 5 }, nil, { label = "Blast", value = 2, amount = 4, est = true }, 20))
assert(t[2].left == "Includes Blast (≈ +4 DPS) est.", t[2].left)
t = ns.Tooltip.Lines("item:1", fxEnv({ canUse = true, gain = 11.5, slot = 5 }, nil, nil, 20))
assert(#t == 1, "no effect rows: nothing")
assert(#ns.Tooltip.Lines("item:1", env({ canUse = true, gain = 11.5, slot = 5 })) == 1, "no fx in the env: as before")
t = ns.Tooltip.Lines("item:1", fxEnv({ canUse = true, gain = 40, slot = 2, empty = true }, { equipLoc = "INVTYPE_NECK" }, blast, 5))
assert(#t == 2 and t[1].left == "New: fills your empty Neck slot" and t[2].left:find("^Includes "))
t = ns.Tooltip.Lines("item:1", fxEnv({ canUse = true, gain = -6.4, slot = 5 }, nil, blast, 5))
assert(#t == 2 and t[1].left:find("vs equipped") and t[2].left:find("^Includes "))
t = ns.Tooltip.Lines("item:1", fxEnv({ canUse = false, reason = "level", fromLevel = 24, upgrade = true, gain = 12.4, slot = 7 }, nil, blast, 5))
assert(#t == 2 and t[1].left:find("upgrade at level 24") and t[2].left:find("^Includes "))
local x = fxEnv({ canUse = true, gain = 11.5, slot = 5 }, nil, blast, 5)
x.offer, x.now, x.coins = function() return { price = 5, seen = 100000 } end, 100000, function(c) return c .. "c" end
t = ns.Tooltip.Lines("item:1", x)
assert(#t == 2 and t[2].left:find("^On the AH"), "the offer line keeps line 2")
worn[5], rows = "item:1", { { gain = 23.6 } }
t = ns.Tooltip.Lines("item:1", fxEnv({ canUse = true, gain = 0 }, { rl = 8 }, blast, 5))
assert(#t == 1 and t[1].left:find("^Upgrades available"), "a worn item gets no effect line")
worn[5], rows = nil, {}

-- Two worn items compared (verdict other): a named line each, best slot first; the lines of today follow both.
local FINGER = { slots = { 11, 12 }, equipLoc = "INVTYPE_FINGER" }
worn[11], worn[12] = "|cff0070dd|Hitem:11::::|h[Seal of Sylvanas]|h|r", "|cff0070dd|Hitem:12::::|h[Demon Band]|h|r"
local function pair(gain, otherGain) return { canUse = true, gain = gain, slot = 12, empty = false, other = { slot = 11, gain = otherGain } } end
local function both(gain, otherGain, left, color, otherLeft, otherColor)
	local out = lines(pair(gain, otherGain), FINGER)
	assert(#out == 2 and out[1].left == left and out[1].color == color and out[1].right == "Combat", out[1].left)
	assert(out[2].left == otherLeft and out[2].color == otherColor and out[2].right == nil, out[2].left)
end
both(12.4, 3, "+12% vs Demon Band", "GREEN_FONT_COLOR", "+3% vs Seal of Sylvanas", "GREEN_FONT_COLOR")
both(11.5, -8.2, "+12% vs Demon Band", "GREEN_FONT_COLOR", "-8% vs Seal of Sylvanas", "GRAY_FONT_COLOR")
both(-3, -22.6, "-3% vs Demon Band", "GRAY_FONT_COLOR", "-23% vs Seal of Sylvanas", "GRAY_FONT_COLOR")
both(2.9, -2.9, "About the same as Demon Band", "GRAY_FONT_COLOR", "About the same as Seal of Sylvanas", "GRAY_FONT_COLOR")

local function follow(v, offer)
	local e = fxEnv(v, FINGER, blast, 5)
	if offer then e.offer, e.now, e.coins = function() return { price = 5, seen = 100000 } end, 100000, function(c) return c .. "c" end end
	e.lasting = function() return "good until ~L33" end
	e.off = function() return { canUse = true, gain = 9, upgrade = true, slot = 12, label = "vs Resto", specLabel = "Resto" } end
	local out = {}
	for i, line in ipairs(ns.Tooltip.Lines("item:1", e)) do out[i] = line.left:match("^%S+ %S+ %S+") end
	return table.concat(out, " | ")
end
local got = follow(pair(12, -8), true)
assert(got == "+12% vs Demon | -8% vs Seal | On the AH: | Good until ~L33 | +9% upgrade ·", got)
got = follow(pair(12, -8))
assert(got == "+12% vs Demon | -8% vs Seal | Includes Blazewind Blast | Good until ~L33 | +9% upgrade ·", got)
got = follow(pair(-5, -8), true)
assert(got == "-5% vs Demon | -8% vs Seal | Includes Blazewind Blast | +9% upgrade ·", got)

-- A range, a level-gated verdict or a worn name that is missing or empty: the single line.
local rolls = pair(14, 5)
rolls.lo, rolls.hi = -8, 31
assert(#lines(rolls, FINGER) == 1 and lines(rolls, FINGER)[1].left:find("^%-8%% to %+31%% by roll"))
local soon = pair(12, 5)
soon.canUse, soon.reason, soon.fromLevel, soon.upgrade = false, "level", 24, true
assert(#lines(soon, FINGER) == 1 and lines(soon, FINGER)[1].left:find("^%+12%% upgrade at level 24"))
for _, link in ipairs({ "item:11", "|Hitem:11::::|h[]|h" }) do
	worn[11] = link
	only(lines(pair(12, -8), FINGER), "+12% upgrade", "Combat", "GREEN_FONT_COLOR")
end
worn[11], worn[12] = worn[12], nil
only(lines({ canUse = true, gain = -5, slot = 12, empty = false, other = { slot = 11, gain = -8 } }, FINGER), "-5% vs equipped", "Combat", "GRAY_FONT_COLOR")
worn[11] = nil

-- Enchant lines on a worn item: the suggestion in green, then how to get it in grey; nothing without one, never on a bag item.
local agility = { stats = { agi = 3 } }
local function enchanted(best, o)
	local x = env({ canUse = true, gain = 0 }, o)
	x.enchant, x.npcs, x.quests = function(slot) return slot == 5 and best or nil end, { [100] = { n = "Tamar" } }, { [200] = { n = "Seeking Strength" } }
	x.knows = function(spell) return spell == 1 end
	return ns.Tooltip.Lines("item:1", x)
end
worn[5], rows = "item:1", {}
t = enchanted({ id = 247, effect = agility, enchant = { n = "Enchant Bracer - Minor Agility", skill = 115, spell = 7779 } })
assert(#t == 2 and t[1].left == "Enchant: Minor Agility (+3 Agility)" and t[1].color == "GREEN_FONT_COLOR" and t[1].right == nil, tostring(t[1] and t[1].left))
assert(t[2].left == "Enchanting 115 · ask an enchanter" and t[2].color == "GRAY_FONT_COLOR", t[2].left)
t = enchanted({ id = 1, effect = agility, enchant = { n = "Enchant Off-Hand - Wisdom", skill = 300, spell = 1 } })
assert(t[1].left == "Enchant: Wisdom (+3 Agility)" and t[2].left == "You know it", t[1].left .. " / " .. t[2].left)
local kit = { n = "Light Armor Kit", item = 2304, rl = 0, src = { { t = "vendor", id = 100 } } }
t = enchanted({ id = 15, effect = { stats = { armor = 8, sta = 1 } }, enchant = kit })
assert(t[1].left == "Enchant: Light Armor Kit (+1 Stamina, +8 Armor)" and t[2].left == "Light Armor Kit · sold by Tamar", t[1].left .. " / " .. t[2].left)
kit.src = { { t = "quest", id = 200 } }
assert(enchanted({ id = 15, effect = agility, enchant = kit })[2].left == "Light Armor Kit · quest reward: Seeking Strength")
kit.src = { { t = "craft", prof = 165, skill = 30 } }
assert(enchanted({ id = 15, effect = agility, enchant = kit })[2].left == "Light Armor Kit · crafted by Leatherworking 30")
t = enchanted({ id = 805, effect = { wdmg = 4 }, enchant = { n = "Enchant Weapon - Greater Striking", skill = 265, spell = 13943 } })
assert(t[1].left == "Enchant: Greater Striking (+4 Weapon Damage)", t[1].left)
-- Under the upgrade and level lines; nothing when the current enchant is already the best (Enchant.Best gives nil).
rows = { { gain = 23.6 } }
t = enchanted({ id = 247, effect = agility, enchant = { n = "Enchant Bracer - Minor Agility", skill = 115, spell = 7779 } }, { rl = 8 })
assert(#t == 3 and t[1].left:find("^Upgrades available") and t[2].left:find("^Enchant: ") and t[3].left:find("^Enchanting"))
assert(#enchanted(nil, { rl = 8 }) == 1, "no enchant: the upgrade line alone")
worn[5], rows = nil, {}
t = enchanted({ id = 247, effect = agility, enchant = { n = "x", skill = 1 } })
assert(#t == 1 and t[1].left == "About the same as equipped · Chest", "a bag item gets no enchant line")

-- Off-spec line (env.off): after the main lines of a usable item, an off-spec upgrade or New in green with the off-spec's
-- label on the right; nothing for a worse or same off-spec verdict, without env.off, on a worn item or a level-gated one.
local function offLines(v, o, off)
	local x = env(v, o)
	x.off = function(link) assert(link == "item:1") return off end
	return ns.Tooltip.Lines("item:1", x)
end
local resto = { canUse = true, gain = 14.6, slot = 5, upgrade = true, empty = false, label = "vs Resto", specLabel = "Restoration" }
worn[5] = "item:other"
t = offLines({ canUse = true, gain = -6.4, slot = 5 }, nil, resto)
assert(#t == 2 and t[1].left == "-6% vs equipped · Chest" and t[2].left == "+15% upgrade · Chest · vs Resto", tostring(t[2] and t[2].left))
assert(t[2].right == "Restoration" and t[2].color == "GREEN_FONT_COLOR")
t = offLines({ canUse = true, gain = 1, slot = 2, empty = false }, { equipLoc = "INVTYPE_NECK" }, { canUse = true, gain = 40, slot = 2, upgrade = true, empty = true, label = "vs best you own", specLabel = "Restoration" })
assert(#t == 2 and t[2].left == "New: fills your empty Neck slot · vs best you own" and t[2].right == "Restoration", tostring(t[2] and t[2].left))
assert(#offLines({ canUse = true, gain = 0, slot = 4, empty = true }, nil, { canUse = true, gain = 0, slot = 4, upgrade = false, empty = true, label = "vs Resto" }) == 0, "gain 0 for the off-spec's empty slot too")
t = offLines({ canUse = true, reason = "spec" }, nil, resto)
assert(#t == 1 and t[1].left == "+15% upgrade · Chest · vs Resto", "no main line (no slot for this spec): the off line alone")
t = offLines({ canUse = true, gain = 11.5, slot = 5 }, nil, resto)
assert(#t == 2 and t[1].left == "+12% upgrade · Chest" and t[2].left == "+15% upgrade · Chest · vs Resto")
for _, off in ipairs({ { canUse = true, gain = 2, slot = 5, upgrade = false, empty = false, label = "vs Resto" }, { canUse = true, gain = -9, slot = 5, upgrade = false, empty = false, label = "vs Resto" }, { canUse = false, reason = "class" }, { canUse = true, reason = "slot" } }) do
	assert(#offLines({ canUse = true, gain = 11.5, slot = 5 }, nil, off) == 1, "not an off-spec upgrade: no line")
end
assert(#offLines({ canUse = true, gain = 11.5, slot = 5 }, nil, nil) == 1, "off-spec off: no line")
assert(#lines({ canUse = true, gain = 11.5, slot = 5 }) == 1, "no env.off: as before")
assert(#offLines({ canUse = false, reason = "level", fromLevel = 24, upgrade = true, gain = 12.4, slot = 7 }, nil, resto) == 1, "level-gated: no off line")
-- An unrolled random-suffix off-spec verdict: the range when its best roll is an upgrade, even with no mean upgrade.
t = offLines({ canUse = true, gain = -6.4, slot = 5 }, nil, { canUse = true, gain = 1, lo = -8, hi = 31, slot = 5, upgrade = false, empty = false, label = "vs Resto", specLabel = "Restoration" })
assert(#t == 2 and t[2].left == "-8% to +31% by roll · Chest · vs Resto" and t[2].color == "GREEN_FONT_COLOR", tostring(t[2] and t[2].left))
assert(#offLines({ canUse = true, gain = 11.5, slot = 5 }, nil, { canUse = true, gain = 1, lo = -8, hi = 2.4, slot = 5, upgrade = false, empty = false, label = "vs Resto" }) == 1, "best roll no upgrade: no off line")
worn[5], rows = "item:1", { { gain = 23.6 } }
t = offLines({ canUse = true, gain = 0 }, nil, resto)
assert(#t == 1 and t[1].left:find("^Upgrades available"), "a worn item gets no off line")
worn[5], rows = nil, {}

-- Lasting line (env.lasting): grey, capitalised, under a green upgrade, New or green roll-range line (after the AH offer),
-- before the off-spec line; nothing for the other lines, a worn item, or when lasting gives nil.
local function lasted(v, o, text, extra)
	local x = env(v, o)
	x.lasting = function(link, verdict) assert(link == "item:1" and verdict == v) return text end
	for k, f in pairs(extra or {}) do x[k] = f end
	return ns.Tooltip.Lines("item:1", x)
end
worn[5], worn[2] = "item:other", "item:other"
t = lasted({ canUse = true, gain = 11.5, slot = 5 }, nil, "good until ~L33")
assert(#t == 2 and t[2].left == "Good until ~L33" and t[2].color == "GRAY_FONT_COLOR" and t[2].right == nil, tostring(t[2] and t[2].left))
t = lasted({ canUse = true, gain = 14, lo = -7.6, hi = 30.6, slot = 2, empty = false }, { equipLoc = "INVTYPE_NECK" }, "good for 12+ levels")
assert(#t == 2 and t[1].left == "-8% to +31% by roll · Neck" and t[2].left == "Good for 12+ levels", tostring(t[2] and t[2].left))
worn[2] = nil
t = lasted({ canUse = true, gain = 40, slot = 2, empty = true }, { equipLoc = "INVTYPE_NECK" }, "good until ~L27")
assert(#t == 2 and t[1].left == "New: fills your empty Neck slot" and t[2].left == "Good until ~L27")
local offer = { offer = function() return { price = 5, seen = 100000 } end, now = 100000, coins = function(c) return c .. "c" end, off = function() return resto end }
t = lasted({ canUse = true, gain = 11.5, slot = 5 }, nil, "good until ~L33", offer)
assert(#t == 4 and t[2].left:find("^On the AH") and t[3].left == "Good until ~L33" and t[4].left == "+15% upgrade · Chest · vs Resto", "offer, lasting, then the off-spec line last")
assert(#lasted({ canUse = true, gain = 11.5, slot = 5 }, nil, nil) == 1, "lasting nil (58+): no line")
for _, v in ipairs({ { canUse = true, gain = -6.4, slot = 5 }, { canUse = true, gain = 2, slot = 5 }, { canUse = true, gain = 1, lo = -8, hi = 2.4, slot = 5, empty = false },
	{ canUse = false, reason = "level", fromLevel = 24, upgrade = true, gain = 12.4, slot = 7 }, { canUse = false, reason = "class" } }) do
	assert(#lasted(v, nil, "good until ~L33") <= 1, "grey, worse, same, level-gated or unusable: no lasting line")
end
worn[5], rows = "item:1", { { gain = 23.6 } }
t = lasted({ canUse = true, gain = 0 }, nil, "good until ~L33")
assert(#t == 1 and t[1].left:find("^Upgrades available"), "a worn item gets no lasting line")
worn[5], rows = nil, {}

-- Ignored (env.ignored): one grey line in place of every other one; a worn item keeps its own.
local function hidden(v, o)
	local x = env(v, o)
	x.ignored = function(link) return link == "item:1" end
	x.off, x.lasting, x.offer = function() return resto end, function() return "good until ~L33" end, function() return { price = 5, seen = 0 } end
	x.now, x.coins = 60, tostring
	return ns.Tooltip.Lines("item:1", x)
end
for _, v in ipairs({ { canUse = true, gain = 11.5, slot = 5 }, { canUse = true, gain = 40, slot = 5, empty = true }, { canUse = true, gain = 14, lo = -8, hi = 31, slot = 5 },
	{ canUse = false, reason = "level", fromLevel = 24, upgrade = true, gain = 12, slot = 5 } }) do
	only(hidden(v), "Hidden in Gear Herald", nil, "GRAY_FONT_COLOR")
end
worn[5], rows = "item:1", { { gain = 23.6 } }
only(hidden({ canUse = true, gain = 0 }), "Upgrades available: best +24%", "Combat", "GREEN_FONT_COLOR")
worn[5], rows = nil, {}

---------------------------------------------------------------------------------------------------------------------
-- The hook, on the real engine: a rogue at level 20 with a worn chest and a few client items.

local function color(r, g, b) return { GetRGB = function() return r, g, b end } end
GREEN_FONT_COLOR, RED_FONT_COLOR, ORANGE_FONT_COLOR, GRAY_FONT_COLOR, DISABLED_FONT_COLOR = color(0, 1, 0), color(1, 0, 0), color(1, 0.5, 0), color(0.5, 0.5, 0.5), color(0.4, 0.4, 0.4)

local LINKS = {
	["item:1"] = { 1, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_AGILITY_SHORT = 5 } },
	["item:2"] = { 2, "INVTYPE_CHEST", 4, 2, 18, { ITEM_MOD_AGILITY_SHORT = 10 } },
	["item:3"] = { 3, "INVTYPE_CHEST", 4, 2, 10, { ITEM_MOD_AGILITY_SHORT = 2 } },
	["item:4"] = { 4, "INVTYPE_CHEST", 4, 4, 10, { ITEM_MOD_AGILITY_SHORT = 30 } },
	["item:6"] = { 6, "INVTYPE_FINGER", 4, 0, 10, { ITEM_MOD_AGILITY_SHORT = 6 } },
	["item:7"] = { 7, "INVTYPE_FINGER", 4, 0, 10, { ITEM_MOD_AGILITY_SHORT = 1 } },
	["item:5"] = { 5, "INVTYPE_NECK", 4, 0, 10, { ITEM_MOD_AGILITY_SHORT = 6 } },
}
local equipped = { [5] = "item:1" }
C_Item = {
	GetItemInfoInstant = function(link)
		local f = LINKS[link]
		return f[1], "Armor", "Leather", f[2], 0, f[3], f[4]
	end,
	GetItemStats = function(link) return LINKS[link][6] end,
	GetItemInfo = function(link) return "name", link, 2, 20, LINKS[link][5] end,
}
function GetInventoryItemLink(_, slot) return equipped[slot] end

local function tip()
	local t = { out = {} }
	function t:AddLine(text, r, g, b) self.out[#self.out + 1] = { text, nil, r, g, b } end
	function t:AddDoubleLine(left, right, r, g, b, rr, rg, rb) self.out[#self.out + 1] = { left, right, r, g, b, rr, rg, rb } end
	function t:HookScript(script, fn) assert(script == "OnTooltipCleared" and not self.cleared, "hooked once") self.cleared = fn end
	return t
end
GameTooltip, ItemRefTooltip, ShoppingTooltip1 = tip(), tip(), tip()
function time() return 5000 end
function GetMoneyString(c) return c .. "c" end
local fighting = false
function InCombatLockdown() return fighting end
-- Every Set* call clears the tooltip before the post call.
local function hover(tooltip, link, data)
	tooltip.out = {}
	if tooltip.cleared then tooltip.cleared() end
	callback(tooltip, data or { hyperlink = link })
	-- Our lines come under one "Gear Herald" header; the checks below read the lines after it.
	local out = tooltip.out
	if out[1] then
		assert(out[1][1] == " " and out[2][1] == "Gear Herald" and out[#out][1] == " ", "blank, header first, blank last: " .. tostring(out[2] and out[2][1]))
		table.remove(out, 1)
		table.remove(out, 1)
		table.remove(out)
	end
	return out
end

assert(callback, "post call registered")
ns.db.prefs.behind = 8
-- Worn chest: "Upgrades available" with the best row's gain (chest 2 over chest 1), right side in the spec label's colour.
local out = hover(GameTooltip, "item:1")
local label = ns.Weights.ROGUE[ns.Spec.Current()].label
assert(#out == 1 and out[1][1]:find("^Upgrades available: best %+%d+%%$") and out[1][2] == label and out[1][3] == 0 and out[1][4] == 1, out[1][1])
assert(out[1][6] == 0.4, "no behind line though 10 levels behind")
-- A bag item: upgrade and downgrade lines, one line each, in the colours of the table.
equipped[5] = "item:3"
W.fire("PLAYER_EQUIPMENT_CHANGED")
out = hover(GameTooltip, "item:2")
assert(#out == 1 and out[1][1]:find("^%+%d+%% upgrade · Chest$") and out[1][2] == label and out[1][4] == 1)
-- The same item seen on the AH a minute ago: the offer line in white, the price through GetMoneyString.
ns.AHCache = { [2] = { price = 500, seen = 4940 } }
out = hover(GameTooltip, "item:2")
assert(#out == 2 and out[2][1] == "On the AH: 500c · 1 min ago" and out[2][3] == 1 and out[2][4] == 1 and out[2][5] == 1, tostring(out[2] and out[2][1]))
ns.AHCache = {}
equipped[5] = "item:2"
W.fire("PLAYER_EQUIPMENT_CHANGED")
out = hover(GameTooltip, "item:3")
assert(#out == 1 and out[1][1]:find("^%-%d+%% vs equipped · Chest$") and out[1][3] == 0.5, out[1] and out[1][1])
-- Empty neck slot; plate for a rogue: nothing; an id-only payload builds item:<id>.
out = hover(GameTooltip, "item:5")
assert(#out == 1 and out[1][1] == "New: fills your empty Neck slot", out[1] and out[1][1])
assert(#hover(GameTooltip, "item:4") == 0)
assert(#hover(GameTooltip, nil, { id = 5 }) == 1)
-- Hiding an item shows on the next hover, and restoring it too.
ns.Suggest.Ignore(5, true)
out = hover(GameTooltip, "item:5")
assert(#out == 1 and out[1][1] == "Hidden in Gear Herald" and out[1][3] == 0.5, out[1] and out[1][1])
ns.Suggest.Ignore(5, false)
assert(hover(GameTooltip, "item:5")[1][1] == "New: fills your empty Neck slot", "restored")
-- A worn ring: its slot's tooltip (no hyperlink, the link from GetItem) reads as worn, a second copy is scored.
equipped[11], equipped[12] = "item:6", "item:7"
W.fire("PLAYER_EQUIPMENT_CHANGED")
function GameTooltip:GetItem() return "name", "item:6" end
assert(#hover(GameTooltip, nil, { id = 6 }) == 0, "worn, nothing better: no line")
GameTooltip.GetItem = nil
out = hover(GameTooltip, "item:6")
assert(#out == 1 and out[1][1]:find("^%+%d+%% upgrade"), "a second copy over the weaker ring: " .. tostring(out[1] and out[1][1]))
-- With a guid the piece itself decides, hyperlink or not: a bag copy is never the worn one, single slots included, and two
-- identical rings each resolve to their own slot (Enchant.Best is asked for it). A secret guid counts as none.
local guids, askedSlot = { [5] = "worn-chest", [11] = "ring-a", [12] = "ring-b" }, nil
ItemLocation = { CreateFromEquipmentSlot = function(_, slot) return slot end }
C_Item.DoesItemExist = function(slot) return equipped[slot] ~= nil end
C_Item.GetItemGUID = function(slot) return guids[slot] end
ns.Enchant = { Best = function(slot) askedSlot = slot end }
local own
function GameTooltip:GetItem() return "name", own end
local function byGuid(link, guid, hyperlink)
	own, askedSlot = link, nil
	return hover(GameTooltip, nil, { guid = guid, hyperlink = hyperlink })
end
out = byGuid("item:6", "bag-ring")
assert(askedSlot == nil and #out == 1 and out[1][1]:find("^%+%d+%% upgrade"), "bag copy of a worn ring, no hyperlink: scored")
out = byGuid("item:2", "bag-chest")
assert(askedSlot == nil and #out == 1 and out[1][1] == "About the same as equipped · Chest", "bag copy of the worn chest: scored")
assert(#byGuid("item:2", "worn-chest", "item:2") == 0 and askedSlot == 5, "the worn chest")
equipped[12] = "item:6"
W.fire("PLAYER_EQUIPMENT_CHANGED")
byGuid("item:6", "ring-b")
assert(askedSlot == 12, "the second of two identical rings: " .. tostring(askedSlot))
byGuid("item:6", "ring-a")
assert(askedSlot == 11, "the first")
issecretvalue = function(x) return x == "bag-ring" end
byGuid("item:6", "bag-ring")
assert(askedSlot == 11, "secret guid, no hyperlink: the links decide")
byGuid("item:6", "bag-ring", "item:6")
assert(askedSlot == nil, "secret guid with a hyperlink: another copy")
issecretvalue = function(x) return x == "ring-a" or x == "ring-b" end
byGuid("item:6", "bag-ring")
assert(askedSlot == 11, "worn guids unreadable: the links decide")
issecretvalue = nil
byGuid("item:6", nil)
assert(askedSlot == 11, "no guid, no hyperlink: worn")
byGuid("item:6", nil, "item:6")
assert(askedSlot == nil, "no guid, a hyperlink: another copy")
ItemLocation, ns.Enchant, GameTooltip.GetItem = nil, nil, nil
equipped[11], equipped[12] = nil, nil
W.fire("PLAYER_EQUIPMENT_CHANGED")
-- ItemRefTooltip gets lines; any other tooltip, a missing or secret payload gets none.
assert(#hover(ItemRefTooltip, "item:5") == 1)
assert(#hover(ShoppingTooltip1, "item:5") == 0)
assert(#hover(GameTooltip, nil, {}) == 0 and #hover(GameTooltip, nil, { hyperlink = 12 }) == 0)
issecretvalue = function(x) return x == "item:5" end
assert(#hover(GameTooltip, "item:5") == 0 and #hover(GameTooltip, nil, { id = "item:5" }) == 0)
issecretvalue = nil
-- ns.tipSkip and the preference silence it; an error in a callback never escapes.
ns.tipSkip = true
assert(#hover(GameTooltip, "item:5") == 0)
ns.tipSkip = false
assert(#hover(GameTooltip, "item:5") == 1)
ns.db.prefs.tooltip = false
assert(#hover(GameTooltip, "item:5") == 0)
ns.db.prefs.tooltip = true
-- The enchant lines come from Enchant.Best on the worn chest (the best one: no upgrade line), and go with the tooltip preference.
ns.Enchant = { Best = function(slot) return slot == 5 and { id = 247, effect = { stats = { agi = 3 } }, enchant = { n = "Enchant Chest - Minor Agility", skill = 115 } } or nil end }
out = hover(GameTooltip, "item:2")
assert(#out == 2 and out[1][1] == "Enchant: Minor Agility (+3 Agility)" and out[1][4] == 1 and out[2][1]:find("^Enchanting 115") and out[2][3] == 0.5, tostring(out[1] and out[1][1]))
ns.db.prefs.tooltip = false
assert(#hover(GameTooltip, "item:2") == 0, "tooltip pref off: no enchant line")
ns.db.prefs.tooltip, ns.Enchant = true, nil
-- In combat: no lines at all. Out of it, the environment and the player's state are built once, not per tooltip.
fighting = true
assert(#hover(GameTooltip, "item:5") == 0 and #hover(GameTooltip, "item:3") == 0, "combat: nothing added")
fighting = false
local states, State = 0, ns.Score.State
ns.Score.State = function(...) states = states + 1 return State(...) end
ns.CharDetail = { FxAmount = function() return "x" end }
W.fire("PLAYER_EQUIPMENT_CHANGED")
assert(#hover(GameTooltip, "item:3") == 1 and #hover(GameTooltip, "item:5") == 1 and states == 1, "Score.State calls: " .. states)
ns.Score.State, ns.CharDetail = State, nil
W.fire("PLAYER_EQUIPMENT_CHANGED")
-- A second post call for the same link with no clear in between adds nothing; after a clear, or for another link, it adds again.
local again = GameTooltip
again.out = {}
again.cleared()
callback(again, { hyperlink = "item:5" })
callback(again, { hyperlink = "item:5" })
assert(#again.out == 4, "two post calls, one block of four: " .. #again.out)
again.cleared()
callback(again, { hyperlink = "item:5" })
assert(#again.out == 8, "added again after a clear")
callback(again, { hyperlink = "item:3" })
assert(#again.out == 12, "another link is added")
GameTooltip.AddLine = function() error("boom") end
assert(pcall(callback, GameTooltip, { hyperlink = "item:5" }))

---------------------------------------------------------------------------------------------------------------------
-- AH tab: "New" for an empty slot, the percentage otherwise.

local function proxy() return setmetatable({}, { __index = function(self) return function() return self end end }) end
CreateFrame = proxy
assert(loadfile(here .. "/../UI/AHTab.lua"))("GearHerald", ns)
assert(ns.AHGainText({ empty = true, gain = 900 }) == "New")
assert(ns.AHGainText({ gain = 18.4 }) == "+18%" and ns.AHGainText({ gain = 18.5, empty = false }) == "+19%")
assert(ns.AHGainText({ gain = 14, lo = -7.6, hi = 30.6 }) == "≤31%" and ns.AHGainText({ gain = 12, lo = 11.6, hi = 12.4 }) == "+12%", "a random suffix: its best roll")
assert(ns.AHGainText({ empty = true, gain = 40, lo = 20, hi = 60 }) == "New")

for _, name in ipairs(NAMES) do _G[name] = saved[name] end
io.stdout:write("tooltip_spec: all checks passed\n")
