-- Upgrade detail: CharDetail.Source wording per source kind (plan 1.4), with and without the Names tables.
-- lua tests/detail_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", {})
assert(loadfile(here .. "/../UI/CharPage.lua"))("GearHerald", W.ns)
assert(loadfile(here .. "/../UI/CharDetail.lua"))("GearHerald", W.ns)
W.login()
local ns = W.ns
local Source = ns.CharDetail.Source

ns.Zones = {
	[1436] = { name = "Westfall", cont = 1415 }, [1437] = { name = "Wetlands", cont = 1415 },
	[1519] = { name = "Stormwind City", cont = 1415 }, [1440] = { name = "Ashenvale", cont = 1414 },
	[36] = { name = "The Deadmines", cont = 1415, inst = true, min = 18, max = 23, ent = { 1436, 42.5, 71.7 } },
}

local NAMES = {
	quests = {
		[65] = { n = "The Defias Brotherhood", lvl = 14, by = { t = "npc", id = 234, zone = 1436, x = 56.3, y = 47.5 } },
		[132] = { n = "The Defias Brotherhood II", lvl = 14, by = { t = "object", id = 9, zone = 1436, x = 50, y = 50 } },
		[135] = { n = "The Defias Brotherhood III", lvl = 16, by = { t = "npc", id = 1000, zone = 1437, x = 10, y = 20 } },
		[166] = { n = "The Defias Brotherhood IV", lvl = 22, req = 24, obj = "Kill Edwin VanCleef.", pre = { 65, 132, 135 } },
	},
	npcs = {
		[234] = { n = "Gryan Stoutmantle" }, [167] = { n = "Smith Argus", sub = "Weapon Merchant" },
		[600] = { n = "Dragonmaw Centurion", lo = 28, hi = 29, elite = true }, [601] = { n = "Foreman Rigger", lo = 24 },
		[644] = { n = "Rhahk'Zor" }, [1000] = { n = "Wenna Silkbeard" }, [1001] = { n = "Defias Rogue Wizard" },
		[2000] = { n = "Illiyana Moonblaze", sub = "Silverwing Supply Officer" },
	},
	objects = { [9] = "Wanted Poster", [50] = "Battered Chest" },
	recipes = {
		[2312] = { item = 4293, n = "Pattern: Fine Leather Gloves", src = { { t = "vendor", id = 1000, zone = 1437, x = 25.7, y = 25.8, cost = 500 } } },
		[2313] = { item = 4294, n = "Pattern: Dark Gloves", src = { { t = "drop", id = 1001, zone = 1436 } } },
		[2314] = { trainer = true },
	},
}

-- env with the Names tables (names = true) or without; overrides per case.
local function env(names, o)
	o = o or {}
	local e = {
		level = o.level or 20, money = o.money or 10000, now = 100000, bind = o.bind, ctx = o.ctx,
		where = ns.CharPage.Where, target = ns.CharPage.Target, zones = ns.Zones,
		coins = function(c) return c .. "c" end,
		done = function(id) return (o.done or {})[id] == true end,
		onQuest = function(id) return (o.onQuest or {})[id] == true end,
		title = function(id) return (o.titles or {})[id] end,
		skill = function(prof) return o.skill end,
		standing = function(f) if o.standing then return o.standing[1], o.standing[2] end end,
	}
	if names then e.quests, e.npcs, e.objects, e.recipes = NAMES.quests, NAMES.npcs, NAMES.objects, NAMES.recipes end
	return e
end

-- "Label: text/color | text"
local function texts(out)
	local t = {}
	for i, line in ipairs(out.lines) do t[i] = (line.label and line.label .. ": " or "") .. line.text .. (line.color and "/" .. line.color or "") end
	return table.concat(t, " | ")
end

local function has(out, text, color, label)
	for _, line in ipairs(out.lines) do
		if line.text == text and line.color == color and line.label == label then return true end
	end
	error("missing line '" .. tostring(label) .. ": " .. text .. "' (" .. tostring(color) .. ") in: " .. texts(out), 2)
end

-- The headline and its badge ("Lv 18–23/green"), "" when there is none.
local function head(out)
	local badge = out.badge
	return (out.title or "") .. (badge and " [" .. badge.text .. "/" .. badge.color .. "]" or "")
end

local function heads(out, expected) assert(head(out) == expected, "headline\n  got:      " .. head(out) .. "\n  expected: " .. expected) end

local function hasNo(out, pattern)
	for _, line in ipairs(out.lines) do assert(not line.text:find(pattern), "unexpected '" .. pattern .. "' in: " .. texts(out)) end
end

local row = { itemID = 1, rl = 23, effort = 2 }

-- Quest: name as the headline with its level badge (red above you), in log green, available at level red, chain 2 of 4
-- done, next step and its giver, objective grey; the waypoint goes to the next step's giver.
local q = { t = "quest", id = 166, zone = 1436, x = 56.3, y = 47.5 }
local out = Source(q, { itemID = 1, src = q, effort = 2 }, env(true, { done = { [65] = true, [132] = true }, onQuest = { [166] = true } }))
assert(out.kind == "quest" and out.label == "Quest" and out.effort == "Moderate", out.label)
heads(out, "The Defias Brotherhood IV [Lv 22/red]")
has(out, "In your quest log", "green")
has(out, "Available at level 24", "red")
has(out, "2 of 4 quests done", nil, "Quest chain")
has(out, "The Defias Brotherhood III", nil, "Next")
has(out, "Wenna Silkbeard, Wetlands 10.0, 20.0", nil, "Starts at")
has(out, "Kill Edwin VanCleef.", "grey")
hasNo(out, "Defias Brotherhood IV")
assert(out.target.map == 1437 and out.target.x == 10, "waypoint to the next step's giver")
-- First step not done: next is quest 65 and its NPC giver.
out = Source(q, row, env(true, { level = 30 }))
heads(out, "The Defias Brotherhood IV [Lv 22/grey]")
has(out, "0 of 4 quests done", nil, "Quest chain")
has(out, "The Defias Brotherhood", nil, "Next")
has(out, "Gryan Stoutmantle, Westfall 56.3, 47.5", nil, "Starts at")
hasNo(out, "Available at")
hasNo(out, "quest log")
-- Object giver.
out = Source(q, row, env(true, { done = { [65] = true } }))
has(out, "a Wanted Poster, Westfall 50.0, 50.0", nil, "Starts at")
-- Without Names: the client's title, else "Quest #id", no badge; the data's own place as the start.
out = Source(q, row, env(false, { titles = { [166] = "Live Title" } }))
heads(out, "Live Title")
has(out, "Westfall 56.3, 47.5", nil, "Starts at")
assert(out.target.map == 1436)
out = Source(q, row, env(false))
heads(out, "Quest #166")
assert(#out.lines == 1, texts(out))
-- A quest whose chain reaches past level + 3, class quest or not, says "Chain reaches level N"; at level + 3, no line.
local cq = { t = "quest", id = 166, zone = 1436, x = 56.3, y = 47.5, cls = 64, qlvl = 43 }
has(Source(cq, row, env(true, { level = 30 })), "Chain reaches level 43")
hasNo(Source(cq, row, env(true, { level = 40 })), "Chain reaches")
has(Source({ t = "quest", id = 166, zone = 1436, x = 56.3, y = 47.5, qlvl = 43 }, row, env(true, { level = 30 })), "Chain reaches level 43")

-- Vendor: name as the headline, its title grey, place, cost (red over your money).
local v = { t = "vendor", id = 167, zone = 1519, x = 56, y = 17, cost = 2877 }
out = Source(v, row, env(true))
assert(out.label == "Vendor")
heads(out, "Smith Argus")
assert(texts(out) == "<Weapon Merchant>/grey | Where: Stormwind City 56.0, 17.0 | Costs 2877c", texts(out))
out = Source(v, row, env(true, { money = 100 }))
has(out, "Costs 2877c", "red")
out = Source(v, row, env(false))
heads(out, "")
assert(#out.lines == 2 and out.lines[1].text == "Stormwind City 56.0, 17.0", texts(out))

-- Reputation vendor: requirement with the faction, your standing red when short; met standing = plain vendor.
local r = { t = "vendor", id = 2000, zone = 1440, x = 61.7, y = 83.8, cost = 17900, rep = { f = 890, s = 6 } }
out = Source(r, row, env(true, { standing = { "Silverwing Sentinels", 5 } }))
assert(out.kind == "rep" and out.label == "Reputation vendor", out.kind)
has(out, "Requires Honored with Silverwing Sentinels")
has(out, "You are Friendly", "red")
out = Source(r, row, env(true, {}))
has(out, "Requires Honored reputation")
out = Source(r, row, env(true, { standing = { "Silverwing Sentinels", 7 }, ctx = { standing = { [890] = 7 } } }))
assert(out.kind == "vendor" and out.label == "Vendor", out.kind)
hasNo(out, "Requires")

-- PvP vendor: no cost; rank red, or honor.
out = Source({ t = "vendor", id = 167, zone = 1519, x = 1, y = 1, cost = 5, pvp = 3 }, row, env(true))
assert(out.kind == "pvp" and out.label == "PvP vendor")
has(out, "Requires PvP rank 3", "red")
hasNo(out, "Costs %d")
out = Source({ t = "vendor", id = 167, pvp = 0 }, row, env(true))
has(out, "Costs honor")

-- Drop: mob as the headline (", elite") with its level badge (red above you), place, chance only when known; rare
-- ends (rare).
out = Source({ t = "drop", id = 600, zone = 1437, x = 60, y = 40, chance = 4.81 }, row, env(true))
assert(out.kind == "world" and out.label == "Drop")
heads(out, "Dragonmaw Centurion, elite [Lv 28–29/red]")
assert(texts(out) == "Where: Wetlands 60.0, 40.0 | Drop chance: 4.8%", texts(out))
out = Source({ t = "drop", id = 601, zone = 1437, x = 60, y = 40 }, row, env(true, { level = 24 }))
heads(out, "Foreman Rigger [Lv 24/grey]")
hasNo(out, "%%")
out = Source({ t = "drop", id = 601, zone = 1437, x = 60, y = 40, rare = true, chance = 25 }, row, env(true))
assert(out.kind == "rare" and out.label == "Rare drop")
heads(out, "Foreman Rigger (rare) [Lv 24/red]")
has(out, "25%", nil, "Drop chance")
out = Source({ t = "drop", id = 600, zone = 1437, x = 60, y = 40 }, row, env(false))
heads(out, "")
assert(#out.lines == 1, texts(out))

-- Dungeon: the instance as the headline, its level badge red under, green in, grey past the range; boss, entrance,
-- chance; waypoint at the entrance. A non-boss mob reads "Drops from" with ", elite".
local d = { t = "drop", id = 644, zone = 36, boss = true, inst = true, chance = 12 }
out = Source(d, row, env(true, { level = 16 }))
assert(out.kind == "dungeon" and out.label == "Dungeon")
heads(out, "The Deadmines [Lv 18–23/red]")
assert(texts(out) == "Boss: Rhahk'Zor | Entrance: Westfall 42.5, 71.7 | Drop chance: 12%", texts(out))
assert(out.target.map == 1436 and out.target.x == 42.5)
heads(Source(d, row, env(true, { level = 20 })), "The Deadmines [Lv 18–23/green]")
heads(Source(d, row, env(true, { level = 23 })), "The Deadmines [Lv 18–23/green]")
heads(Source(d, row, env(true, { level = 30 })), "The Deadmines [Lv 18–23/grey]")
out = Source({ t = "drop", id = 600, zone = 36, inst = true }, row, env(true))
assert(texts(out) == "Drops from: Dragonmaw Centurion, elite | Entrance: Westfall 42.5, 71.7", texts(out))
out = Source(d, row, env(false, { level = 20 }))
heads(out, "The Deadmines [Lv 18–23/green]")
assert(texts(out) == "Entrance: Westfall 42.5, 71.7 | Drop chance: 12%", texts(out))

-- Chest or object; world drop with the AH hint for bind on equip.
out = Source({ t = "object", id = 50, zone = 1436, x = 30, y = 70 }, row, env(true))
assert(out.label == "Chest or object")
heads(out, "Battered Chest")
assert(texts(out) == "Where: Westfall 30.0, 70.0", texts(out))
out = Source({ t = "object", id = 50, zone = 1436, x = 30, y = 70 }, row, env(false))
heads(out, "")
assert(#out.lines == 1, texts(out))
out = Source({ t = "world" }, row, env(true, { bind = 2 }))
assert(out.label == "World drop" and out.target == nil and out.title == nil and out.badge == nil)
has(out, "Random drop from creatures around level 23–31")
has(out, "Often on the Auction House.")
out = Source({ t = "world" }, row, env(false))
hasNo(out, "Auction")

-- Craft: skill have / short / none / unknown; recipe vendor, drop, trainer; AH line for bind on equip.
local cr = { t = "craft", prof = 165, skill = 95 }
out = Source(cr, { itemID = 2312, rl = 20 }, env(true, { skill = 120, bind = 2 }))
assert(out.label == "Crafted")
heads(out, "Leatherworking (95)")
has(out, "120", "green", "Your skill")
has(out, "Pattern: Fine Leather Gloves", nil, "Recipe")
has(out, "Sold by Wenna Silkbeard, Wetlands 25.7, 25.8 · 500c")
has(out, "Crafters sell it on the Auction House.")
assert(out.target.map == 1437, "waypoint to the recipe")
out = Source(cr, { itemID = 2313 }, env(true, { skill = 60 }))
has(out, "60", "red", "Your skill")
has(out, "Drops from Defias Rogue Wizard, Westfall")
out = Source(cr, { itemID = 2314 }, env(true, { skill = false }))
has(out, "You don't have Leatherworking", "red")
has(out, "Taught by Leatherworking trainers")
out = Source({ t = "craft", prof = 999 }, { itemID = 2312 }, env(false))
heads(out, "Profession")
assert(#out.lines == 0, texts(out))

-- Auction House, bag, unknown.
out = Source({ t = "ah", cost = 124000, seen = 100000 - 3 * 3600 }, row, env(true, { money = 1000 }))
assert(out.label == "Auction House" and out.target == nil)
has(out, "Cheapest seen: 124000c", "red")
has(out, "Seen 3 h ago", "grey")
has(out, "Open the Auction House, Upgrades tab, then Search.")
out = Source({ t = "bag" }, row, env(false))
assert(out.label == "In your bags" and out.title == nil and out.badge == nil)
has(out, "You already carry it. Right-click it in your bags to equip.")
out = Source({ t = "bank" }, row, env(false))
assert(out.kind == "bank" and out.label == "In your bank")
has(out, "It is in your bank. Take it out, then right-click it in your bags to equip.")
out = Source({ t = "unknown" }, row, env(false, { bind = 2 }))
assert(out.kind == "unknown" and out.label == "Source not known" and out.title == nil and out.badge == nil)
has(out, "Gear Herald has no source for this item yet.")
has(out, "Check the Auction House.")

-- Check block: bind on equip without a cached offer; never scanned, scanned, offer, bag, bind on pickup, AH set to Never.
local Check = ns.CharDetail.Check
local boe = { itemID = 1, src = { t = "drop" }, srcs = { { t = "drop" }, { t = "quest" } } }
out = Check(boe, env(false, { bind = 2 }))
assert(out.label == "Auction House" and out.effort == "Check" and out.target == nil and out.kind == "ah")
assert(texts(out) == "Not seen on the Auction House yet. | Scan on the AH Upgrades tab to see its price.", texts(out))
local scannedEnv = env(false, { bind = 2 })
scannedEnv.lastScan = 100000 - 3 * 3600
assert(texts(Check(boe, scannedEnv)) == "Last scan didn't find it (3 h ago). | Scan on the AH Upgrades tab to see its price.", texts(Check(boe, scannedEnv)))
assert(Check({ itemID = 1, src = { t = "drop" }, srcs = { { t = "drop" }, { t = "ah", cost = 5 } } }, env(false, { bind = 2 })) == nil, "offer: the AH block is a source")
assert(Check({ itemID = 1, src = { t = "bag" } }, env(false, { bind = 2 })) == nil, "in bags")
assert(Check(boe, env(false, { bind = 1 })) == nil and Check(boe, env(false)) == nil, "bind on pickup or unknown")
local hidden = env(false, { bind = 2 })
hidden.ahHidden = true
assert(Check(boe, hidden) == nil, "AH sources set to Never")

-- Quest gates: Needs: <item> (red until it is in the bags), reputation and profession lines (red when short), Seasonal event.
local gated = { t = "quest", id = 166, need = 4000, rep = { f = 890, s = 6 }, prof = 165, skill = 95 }
local genv = env(true, { standing = { "Silverwing Sentinels", 5 }, skill = 60 })
genv.itemName = function(id) return id == 4000 and "Defias Tome" or nil end
out = Source(gated, row, genv)
has(out, "Defias Tome", "red", "Needs")
has(out, "Honored with Silverwing Sentinels", "red", "Requires")
has(out, "Leatherworking (95)", "red", "Requires")
genv.count = function(id) return id == 4000 and 1 or 0 end
genv.standing = function() return "Silverwing Sentinels", 6 end
genv.skill = function() return 100 end
out = Source(gated, row, genv)
has(out, "Defias Tome", nil, "Needs")
has(out, "Honored with Silverwing Sentinels", nil, "Requires")
has(out, "Leatherworking (95)", nil, "Requires")
out = Source({ t = "quest", id = 166, need = 4001 }, row, env(true))
has(out, "item #4001", "red", "Needs")
out = Source({ t = "quest", id = 166, evt = true }, row, env(true))
has(out, "Seasonal event", "grey")
assert(out.lines[2].text == "Seasonal event", texts(out))
out = Source({ t = "drop", id = 600, zone = 1437, evt = true }, row, env(true))
has(out, "Seasonal event", "grey")
out = Source(q, row, env(true))
for _, l in ipairs(out.lines) do assert(l.label ~= "Needs", texts(out)) end
hasNo(out, "Seasonal")

-- Furs of the Earthen Ring: a chain that starts with Titan Relic (Relic Guardian, Excavation Site: Wetlands) reads
-- "Starts: with an item from <instance>" and aims at the instance's entrance; without a place "a dungeon" / "a raid".
ns.Zones[1638] = { name = "Thunder Bluff", cont = 1414 }
ns.Zones[16732] = { name = "Excavation Site: Wetlands", cont = 1415, inst = true, min = 26, max = 29, ent = { 1437, 47.79, 56.16 } }
NAMES.npcs[260326], NAMES.npcs[9087] = { n = "Relic Guardian" }, { n = "Bashana Runetotem" }
local RELIC = { t = "drop", id = 260326, zone = 16732, inst = true, boss = true }
local BASHANA = { t = "npc", id = 9087, zone = 1638, x = 71, y = 34 }
NAMES.quests[95664] = { n = "Elder Knowledge", lvl = 27, by = { t = "item", id = 270866, from = RELIC }, to = BASHANA }
NAMES.quests[98823] = { n = "Return to Bashana", lvl = 28, pre = { 95664 }, by = BASHANA, to = BASHANA }
local furs = { t = "quest", id = 98823, from = "dungeon" }
out = Source(furs, row, env(true, { level = 27 }))
has(out, "with an item from Excavation Site: Wetlands", nil, "Starts")
has(out, "Elder Knowledge", nil, "Next")
assert(out.target.map == 1437 and out.target.x == 47.79, "waypoint at the entrance of the item's instance")
NAMES.quests[95664].by.from = nil
out = Source(furs, row, env(true, { level = 27 }))
has(out, "with an item from a dungeon", nil, "Starts")
assert(out.target == nil, "no place for the item, no waypoint")
has(Source({ t = "quest", id = 98823, from = "raid" }, row, env(true)), "with an item from a raid", nil, "Starts")
NAMES.quests[95664].by.from = RELIC
-- A needed item's place: from ItemFrom, red until it is in the bags, the waypoint at its place; the instance for "Starts".
local nenv = env(true)
nenv.itemName = function(id) return id == 270866 and "Titan Relic" or nil end
nenv.itemFrom = function(id) return id == 270866 and RELIC or nil end
out = Source({ t = "quest", id = 65, need = 270866, from = "dungeon" }, row, nenv)
has(out, "Titan Relic from Relic Guardian, Excavation Site: Wetlands", "red", "Needs")
has(out, "with an item from Excavation Site: Wetlands", nil, "Starts")
assert(out.target.map == 1437, "needed item's waypoint")
nenv.count = function() return 1 end
has(Source({ t = "quest", id = 65, need = 270866 }, row, nenv), "Titan Relic from Relic Guardian, Excavation Site: Wetlands", nil, "Needs")
-- Per faction: the giver of yours (byA / byH), else by.
NAMES.quests[96000] = { n = "Both Sides", lvl = 20, by = NAMES.quests[65].by, byH = BASHANA }
local fenv = env(true)
fenv.faction = "Horde"
has(Source({ t = "quest", id = 96000 }, row, fenv), "Bashana Runetotem, Thunder Bluff 71.0, 34.0", nil, "Starts at")
fenv.faction = "Alliance"
has(Source({ t = "quest", id = 96000 }, row, fenv), "Gryan Stoutmantle, Westfall 56.3, 47.5", nil, "Starts at")

-- Steps: the quest's gates come before its first step; a quest without them is unchanged.
local sEnv = env(true, { standing = { "Silverwing Sentinels", 5 }, skill = 60, level = 30 })
sEnv.itemName, sEnv.count, sEnv.equipped = genv.itemName, function() return 0 end, function() return false end
sEnv.objectives, sEnv.ready, sEnv.knows = function() return {} end, function() return false end, function() return false end
local steps = ns.CharDetail.Steps({ t = "quest", id = 65, need = 4000, rep = { f = 890, s = 6 }, prof = 165, skill = 95 }, { itemID = 1 }, sEnv).steps
assert(steps[1].text == "Get Defias Tome" and not steps[1].done and steps[1].state == "current", steps[1].text)
assert(steps[2].text == "Reach Honored with Silverwing Sentinels (you are Friendly)", steps[2].text)
assert(steps[3].text == "Reach Leatherworking 95 (you have 60)", steps[3].text)
assert(steps[4].text:find("^Get The Defias Brotherhood") or steps[4].text:find("^Pick up"), steps[4].text)
steps = ns.CharDetail.Steps({ t = "quest", id = 65 }, { itemID = 1 }, sEnv).steps
assert(not steps[1].text:find("^Get Defias") and not steps[1].text:find("^Reach"), steps[1].text)

-- Effect rows of "Why it's better": one case per unit, the cond suffix, est., a lost effect, the hover lines, the notes.
local Fx = ns.CharDetail
assert(Fx.FxAmount({ unit = "dps", amount = 0.84, value = 4.6 }) == "≈ +0.8 DPS")
assert(Fx.FxAmount({ unit = "hps", amount = 1.23, value = 3 }) == "≈ +1.2 healing per second")
assert(Fx.FxAmount({ unit = "stat", stat = "str", amount = 35.6, value = 9 }) == "≈ +36 str on average")
assert(Fx.FxAmount({ unit = "ep", value = 2.9 }) == "small bonus" and Fx.FxAmount({ unit = "ep", value = 3 }) == "bonus")
local line = Fx.FxLine({ label = "Blazewind Blast", unit = "dps", amount = 0.8, value = 4.6 })
assert(line.text == "Blazewind Blast: ≈ +0.8 DPS" and line.color == nil, line.text)
line = Fx.FxLine({ label = "Holystorm proc", unit = "dps", amount = 9, value = 5, cond = "undead", est = true })
assert(line.text == "Holystorm proc: ≈ +9.0 DPS (Undead only) est.", line.text)
line = Fx.FxLine({ label = "Set (3 of 5): Humanoid Slaying 15", unit = "stat", stat = "ap", amount = 15, value = 1 })
assert(line.text == "Set (3 of 5): Humanoid Slaying 15: ≈ +15 ap on average", line.text)
line = Fx.FxLine({ label = "Blazewind Blast", unit = "dps", amount = -0.8, value = -4.6 })
assert(line.text == "Loses Blazewind Blast: ≈ -0.8 DPS" and line.color == "red", line.text)
local function tipOf(r, o) return table.concat(Fx.FxTip(r, o or { spec = "Retribution", level = 31 }), "|") end
assert(tipOf({ label = "Blast", value = 4.6 }) == "Blast|Counted as +4.6 for Retribution at level 31.")
assert(tipOf({ label = "Blast", value = 4.6, c = 0.5 }) == "Blast|Counted as +4.6 for Retribution at level 31.|Assumes 1 proc per minute: the game data has no rate.|Confidence: 50%.")
assert(tipOf({ label = "Blast", value = 4.6, est = true, c = 0.7, note = "Procs on hit." }) == "Blast|Counted as +4.6 for Retribution at level 31.|Procs on hit.|Estimated offline by AI from the item text; not measured in game.|Confidence: 70%.")
assert(tipOf({ label = "Blast", value = -4.6 }) :find("Counted as %-4.6"))
assert(tipOf({ label = "Blast", value = 4.6 }, { spec = "Retribution", level = 31, capped = true }):find("Capped: effects count at most 60%% of the item's stats%.$"))
local function notesOf(row, why) return table.concat(Fx.FxNotes(row, why), " ") end
assert(notesOf({}, nil) == "" and notesOf({}, { notes = {}, fx = {} }) == "", "no fx rows, no flag: identical to today")
assert(notesOf({}, { notes = { effects = true }, fx = {} }) == "Procs and on-use effects are not counted.")
assert(notesOf({ reason = "effects" }, nil) == "Procs and on-use effects are not counted.")
assert(notesOf({}, { notes = { effects = true }, fx = { { value = 4 } } }) == "One effect is not counted.")
assert(notesOf({}, { notes = {}, fx = { { value = 4, est = true } } }) == "est. = estimated, not measured.")
assert(notesOf({}, { notes = { effects = true }, fx = { { value = 4, est = true }, { value = 2, est = true } } }) == "One effect is not counted. est. = estimated, not measured.")

-- Vendor token costs (src.pay): a currency by its name, with copper "1g + N", red with a grey "You have N" while short;
-- ctx.currency first, else env.currency, else 0; an item token by ctx.count / env.count; an unknown count names the token.
local TUR, NAMES_C = 3469, { [3469] = "Tarnished Undermine Real" }
local function tokenEnv(o, have)
	local e = env(true, o)
	e.currencyName = function(id) return NAMES_C[id] end
	e.currency = function(id) return (have or {})[id] or 0 end
	e.itemName = function(id) return id == 777 and "Gold Token" or nil end
	e.count = function(id) return (have or {})[id] or 0 end
	return e
end
local pix = { t = "vendor", id = 167, zone = 1519, x = 56, y = 17, pay = { { c = TUR, n = 30 } } }
out = Source(pix, row, tokenEnv({ ctx = { currency = function() return 30 end } }))
assert(texts(out) == "<Weapon Merchant>/grey | Where: Stormwind City 56.0, 17.0 | Costs 30 Tarnished Undermine Real", texts(out))
out = Source(pix, row, tokenEnv(nil, { [TUR] = 12 }))
has(out, "Costs 30 Tarnished Undermine Real", "red")
has(out, "You have 12", "grey")
out = Source(pix, row, tokenEnv({ ctx = { currency = function() return 5 end } }, { [TUR] = 40 }))
has(out, "You have 5", "grey")
pix.cost = 15000
out = Source(pix, row, tokenEnv({ money = 100000 }, { [TUR] = 30 }))
has(out, "Costs 15000c + 30 Tarnished Undermine Real")
hasNo(out, "You have")
out = Source(pix, row, tokenEnv({ money = 100 }, { [TUR] = 30 }))
has(out, "Costs 15000c + 30 Tarnished Undermine Real", "red")
pix.cost = nil
local e = tokenEnv()
e.currencyName, e.currency = nil, nil
out = Source(pix, row, e)
has(out, "Costs 30 currency", "red")
has(out, "You have 0", "grey")
out = Source({ t = "vendor", id = 167, zone = 1519, x = 56, y = 17, pay = { { c = TUR } } }, row, tokenEnv())
has(out, "Costs Tarnished Undermine Real")
hasNo(out, "You have")
out = Source({ t = "vendor", id = 167, zone = 1519, x = 56, y = 17, pay = { { i = 777, n = 2 } } }, row, tokenEnv({ ctx = { count = function() return 1 end } }, { [777] = 5 }))
has(out, "Costs 2 Gold Token", "red")
has(out, "You have 1", "grey")
out = Source({ t = "vendor", id = 167, zone = 1519, x = 56, y = 17, pay = { { c = TUR, n = 30 }, { i = 777, n = 2 } } }, row, tokenEnv(nil, { [TUR] = 30 }))
has(out, "Costs 30 Tarnished Undermine Real + 2 Gold Token", "red")
has(out, "You have 0 Gold Token", "grey")

-- Trust label: Sim-checked needs the spec's bracket in ns.SimChecked, Default weights and AI effects under a tenth of
-- the value; else Estimated with its reason; a custom profile reads "Your weights". Bracket = max(level, rl) floored.
local Trust = ns.CharDetail.Trust
ns.SimChecked = { ["WARRIOR/arms"] = { [30] = true, [60] = true } }
local function trust(r, o)
	local base = { key = "WARRIOR/arms", spec = "Arms", role = "melee", level = 35, value = 100 }
	for k, v in pairs(o or {}) do base[k] = v end
	local t = Trust(r or { rl = 30 }, base)
	return t.label .. "|" .. table.concat(t.lines, "|")
end
local function trusts(got, expected) assert(got == expected, "trust\n  got:      " .. got .. "\n  expected: " .. expected) end
trusts(trust(), "Sim-checked|Stat weights for Arms at levels 30–39 were checked against wowsims combat sims.")
trusts(trust({ rl = 60 }, { level = 52 }), "Sim-checked|Stat weights for Arms at level 60 were checked against wowsims combat sims.")
trusts(trust(nil, { level = 45 }), "Estimated|Stat weights for Arms at levels 40–49 aren't confirmed by wowsims combat sims yet.")
trusts(trust({ rl = 20 }, { level = 22 }), "Estimated|Levels under 30 aren't simulated.")
trusts(trust({ rl = 41 }, { level = 35 }), "Estimated|Stat weights for Arms at levels 40–49 aren't confirmed by wowsims combat sims yet.")
trusts(trust(nil, { key = "WARRIOR/prot", spec = "Protection", role = "tank" }), "Estimated|Tank and healer gear isn't simulated; weights come from guides and gear lists.")
trusts(trust(nil, { key = "PRIEST/holy", spec = "Holy", role = "healer" }), "Estimated|Tank and healer gear isn't simulated; weights come from guides and gear lists.")
trusts(trust(nil, { fx = { { label = "Holy Strike", value = 12, est = true } } }),
	"Estimated|Stat weights for Arms at levels 30–39 were checked against wowsims combat sims.|Includes Holy Strike, valued by AI from the item text, not measured.")
trusts(trust(nil, { fx = { { label = "Holy Strike", value = 9, est = true }, { label = "Measured", value = 40 } } }),
	"Sim-checked|Stat weights for Arms at levels 30–39 were checked against wowsims combat sims.")
trusts(trust(nil, { custom = "Warrior Arms custom" }), "Your weights|Scored with your own stat weights (Warrior Arms custom), not Gear Herald's checked ones.")
ns.SimChecked = nil
trusts(trust(), "Estimated|Stat weights for Arms at levels 30–39 aren't confirmed by wowsims combat sims yet.")
assert(ns.CharDetail.GAIN_HELP:find("^Gain %% is how much more") and ns.CharDetail.GAIN_HELP:find("not Pawn's number%.$"))

-- The gain line: an unrolled random suffix whose rolls round apart says its number is an average, with the range under it.
local savedGreen, savedForLink = GREEN_FONT_COLOR, ns.Score.ForLink
GREEN_FONT_COLOR = { WrapTextInColorCode = function(_, t) return t end }
assert(loadfile(here .. "/../UI/Tooltip.lua"))("GearHerald", ns)
local asked, rolls
ns.Score.ForLink = function(link)
	asked = link
	return rolls
end
local wornNeck = { [2] = { link = "|Hitem:9|h[Old Chain]|h" } }
local function gainLine(o)
	local r = { itemID = 77, slot = 2, gain = 12 }
	for k, v in pairs(o or {}) do r[k] = v end
	return ns.CharDetail.GainLine(r, nil, wornNeck)
end
assert(gainLine() == "+12% over Old Chain" and asked == "item:77", gainLine())
rolls = { gain = 12, lo = -7.6, hi = 30.6 }
assert(gainLine() == "+12% on average over Old Chain\n-8% to +31% by roll", gainLine())
assert(gainLine({ link = "item:77:x" }) and asked == "item:77:x", "the row's own link")
assert(gainLine({ empty = true }):find("^New: your ") and not gainLine({ empty = true }):find("by roll"), "an empty slot stays New")
rolls = { gain = 12, lo = 11.6, hi = 12.4 }
assert(gainLine() == "+12% over Old Chain", "rolls that round alike")
GREEN_FONT_COLOR, ns.Score.ForLink = savedGreen, savedForLink

-- Settings: one check row for the seasonal and event source, off by default (src.event Never), and no second cycle row for it.
ns.SOURCES = { "quest", "event" }
assert(loadfile(here .. "/../UI/CharSettings.lua"))("GearHerald", ns)
local events, cycles = 0, 0
for _, r in ipairs(ns.CharSettings.ROWS) do
	if r.source == "event" then
		events = events + 1
		assert(r.kind == "check" and r.label == "Show seasonal and event items", r.label)
	end
	if r.kind == "cycle" then cycles = cycles + 1 end
end
assert(events == 1 and cycles == 1, "event row once, no cycle row for it")

-- Not built: no pad nodes and no confirm box.
assert(next(ns.CharDetail.PadNodes()) == nil and ns.CharDetail.Confirm() == nil, "detail not built")

io.stdout:write("detail_spec: all checks passed\n")
