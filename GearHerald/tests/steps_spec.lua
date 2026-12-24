-- Quest-style steps: CharDetail.Steps wording and state per source kind, with and without the Names tables.
-- lua tests/steps_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", {})
assert(loadfile(here .. "/../UI/CharPage.lua"))("GearHerald", W.ns)
assert(loadfile(here .. "/../UI/CharDetail.lua"))("GearHerald", W.ns)
W.login()
local ns = W.ns
local Steps = ns.CharDetail.Steps

ns.Zones = {
	[1436] = { name = "Westfall", cont = 1415 }, [1437] = { name = "Wetlands", cont = 1415 },
	[1519] = { name = "Stormwind City", cont = 1415 },
	[36] = { name = "The Deadmines", cont = 1415, inst = true, min = 18, max = 23, ent = { 1436, 42.5, 71.7 } },
}

local TO = { t = "npc", id = 235, zone = 1519, x = 40, y = 30 }
local ITEMS = { [270866] = "Titan Relic", [270867] = "Faded Map", [270868] = "Sealed Letter" }
local NAMES = {
	quests = {
		[65] = { n = "The Defias Brotherhood", lvl = 14, by = { t = "npc", id = 234, zone = 1436, x = 56.3, y = 47.5 }, obj = "Kill 5 Defias Rogues." },
		[132] = { n = "The Defias Brotherhood II", lvl = 14, by = { t = "object", id = 9, zone = 1436, x = 50, y = 50 } },
		[135] = { n = "The Defias Brotherhood III", lvl = 16, by = { t = "npc", id = 1000, zone = 1437, x = 10, y = 20 } },
		[166] = { n = "The Defias Brotherhood IV", lvl = 22, req = 24, obj = "Kill Edwin VanCleef.", pre = { 65, 132, 135 }, to = TO },
		[10] = { n = "Wanted", lvl = 10, by = { t = "npc", id = 234, zone = 1436, x = 1, y = 2 }, obj = "Kill the bandit.", to = TO },
		[11] = { n = "Lost Ledger", lvl = 10, by = { t = "npc", id = 999, zone = 1436, x = 1, y = 2 } },
		[12] = { n = "Posted", lvl = 10, by = { t = "object", id = 9, zone = 1436, x = 1, y = 2 } },
		[13] = { n = "Unlisted", lvl = 10, by = { t = "npc", id = 234 } },
		[14] = { n = "Nowhere", lvl = 10 },
		[15] = { n = "Chain Start", lvl = 10, pre = { 99 } },
	},
	npcs = {
		[234] = { n = "Gryan Stoutmantle" }, [235] = { n = "Duthorian Rall" }, [167] = { n = "Smith Argus", sub = "Weapon Merchant" },
		[600] = { n = "Dragonmaw Centurion", lo = 28, hi = 29, elite = true }, [601] = { n = "Foreman Rigger", lo = 24 },
		[644] = { n = "Rhahk'Zor" }, [1000] = { n = "Wenna Silkbeard" }, [1001] = { n = "Defias Rogue Wizard" },
	},
	objects = { [9] = "Wanted Poster", [50] = "Battered Chest" },
	recipes = {
		[2312] = { item = 4293, n = "Pattern: Fine Leather Gloves", src = { { t = "vendor", id = 1000, zone = 1437, x = 25.7, y = 25.8, cost = 500 } } },
		[2314] = { trainer = true },
	},
}

-- env with the Names tables (names = true) or without; o overrides the live lookups.
local function env(names, o)
	o = o or {}
	local e = {
		level = o.level or 20, money = o.money or 10000, now = 100000, bind = o.bind,
		where = ns.CharPage.Where, target = ns.CharPage.Target, zones = ns.Zones,
		coins = function(c) return c .. "c" end,
		done = function(id) return (o.done or {})[id] == true end,
		onQuest = function(id) return (o.onQuest or {})[id] == true end,
		title = function() end,
		skill = function() return o.skill end,
		standing = function() if o.standing then return o.standing[1], o.standing[2] end end,
		count = function(id) return (o.count or {})[id] or 0 end,
		equipped = function(id) return (o.equipped or {})[id] == true end,
		objectives = function(id) return (o.objectives or {})[id] or {} end,
		ready = function(id) return (o.ready or {})[id] == true end,
		knows = function() return o.knows end,
		atAH = o.atAH or false, faction = o.faction,
		itemName = function(id) return ITEMS[id] end,
		itemFrom = function(id) return (o.itemFrom or {})[id] end,
	}
	if names then e.quests, e.npcs, e.objects, e.recipes = NAMES.quests, NAMES.npcs, NAMES.objects, NAMES.recipes end
	return e
end

-- "text/state | text/state"
local function list(out)
	local t = {}
	for i, s in ipairs(out.steps) do t[i] = s.text .. "/" .. s.state end
	return table.concat(t, " | ")
end

local ROW = { itemID = 1, slot = 1, rl = 18 }
local cases = {}
local function check(name, src, row, e, expected)
	local out = Steps(src, row or ROW, e)
	assert(list(out) == expected, name .. "\n  got:      " .. list(out) .. "\n  expected: " .. expected)
	cases[#cases + 1] = { src = src, row = row or ROW, o = e.o }
	return out
end
local function quest(id, zone) return { t = "quest", id = id, zone = zone } end

-- A step's Guide lines: "+" marks a ticked line, "~colour" a coloured one; "title: line ; line".
local function guide(step)
	local t = {}
	for i, l in ipairs(step.lines) do t[i] = (l.done and "+" or "") .. l.text .. (l.color and "~" .. l.color or "") end
	return step.title .. ": " .. table.concat(t, " ; ")
end
local function lines(name, step, expected) assert(guide(step) == expected, name .. " lines\n  got:      " .. guide(step) .. "\n  expected: " .. expected) end

-- Quest, no prequests, not on it: one step, its short text the pick-up; the Guide lines say who, where, what, to whom.
local out = check("quest start", quest(10), nil, env(true), "Pick up Wanted from Gryan Stoutmantle in Westfall/current | Equip it/pending")
assert(out.kind == "quest" and out.label == "Quest" and not out.owned and not out.equipped)
assert(out.steps[1].target.map == 1436 and out.steps[1].target.x == 1 and out.steps[1].quest == 10, "giver waypoint, quest id")
lines("quest start", out.steps[1], "Wanted: Pick up from Gryan Stoutmantle ; Westfall 1.0, 2.0~grey ; Kill the bandit.~grey ; Turn in to Duthorian Rall and take this item ; Stormwind City 40.0, 30.0~grey ; Quest level 10~grey")
assert(out.steps[2].title == "Equip it" and #out.steps[2].lines == 0, "tail: title is the text, no lines")
-- On it: the first open objective is the short text, the live ones with their counts are lines; the waypoint is the turn-in.
out = check("quest on it", quest(10), nil, env(true, { onQuest = { [10] = true }, objectives = { [10] = { { text = "Bandits slain: 2/5", finished = false }, { text = "Ledger found: 1/1", finished = true } } } }),
	"Bandits slain: 2/5/current | Equip it/pending")
assert(out.steps[1].target.map == 1519 and out.steps[1].target.x == 40, "turn-in waypoint")
lines("quest on it", out.steps[1], "Wanted: +Pick up from Gryan Stoutmantle ; Westfall 1.0, 2.0~grey ; Bandits slain: 2/5 ; +Ledger found: 1/1 ; Turn in to Duthorian Rall and take this item ; Stormwind City 40.0, 30.0~grey ; Quest level 10~grey")
check("quest on it, no objectives", quest(10), nil, env(true, { onQuest = { [10] = true } }), "Kill the bandit./current | Equip it/pending")
out = check("quest ready", quest(10), nil, env(true, { onQuest = { [10] = true }, ready = { [10] = true } }), "Turn in Wanted to Duthorian Rall in Stormwind City and take this item/current | Equip it/pending")
assert(out.steps[1].lines[3].text == "Kill the bandit." and out.steps[1].lines[3].done, "objective ticked when ready")
-- Giver wording: object, name unknown, no place name, no giver at all, the data's own source.
check("object giver", quest(12), nil, env(true), "Pick up Posted from a Wanted Poster in Westfall/current | Equip it/pending")
out = check("giver without name", quest(11), nil, env(true), "Pick up Lost Ledger in Westfall/current | Equip it/pending")
assert(out.steps[1].lines[1].text == "Pick up the quest" and out.steps[1].lines[3].text == "Do the objectives of Lost Ledger", "nameless giver lines")
check("giver without zone", quest(13), nil, env(true), "Pick up Unlisted from Gryan Stoutmantle/current | Equip it/pending")
out = check("no giver", quest(14), nil, env(true), "Pick up Nowhere/current | Equip it/pending")
assert(out.steps[1].target == nil, "no place, no waypoint")
check("src is the place", quest(14, 1436), nil, env(true), "Pick up Nowhere in Westfall/current | Equip it/pending")
-- No Names tables at all: the id stands in for the name.
check("quest without names", quest(166), nil, env(false), "Pick up Quest #166/current | Equip it/pending")
-- Level gate on the quest; a quest above you reads its level in red.
out = check("req above level", quest(166), nil, env(true, { done = { [65] = true, [132] = true, [135] = true } }),
	"The Defias Brotherhood/done | The Defias Brotherhood II/done | The Defias Brotherhood III/done | Reach level 24/current | Pick up The Defias Brotherhood IV/pending | Equip it/pending")
local last = out.steps[5].lines
assert(last[#last].text == "Recommended level 22" and last[#last].color == "red", "recommended level in red")

-- Chain of 3 + the reward quest: every quest is its own step, by its own name; the current one is first not done.
check("chain, none done", quest(166), nil, env(true, { level = 30 }),
	"Pick up The Defias Brotherhood from Gryan Stoutmantle in Westfall/current | The Defias Brotherhood II/pending | The Defias Brotherhood III/pending | The Defias Brotherhood IV/pending | Equip it/pending")
out = check("chain, one done", quest(166), nil, env(true, { level = 30, done = { [65] = true } }),
	"The Defias Brotherhood/done | Pick up The Defias Brotherhood II from a Wanted Poster in Westfall/current | The Defias Brotherhood III/pending | The Defias Brotherhood IV/pending | Equip it/pending")
-- The detail's "Quest chain: 1 of 4 quests done" counts the quest steps; the Guide's "n / 5 steps" adds Equip it.
local source = ns.CharDetail.Source(quest(166), { itemID = 1, src = quest(166) }, env(true, { level = 30, done = { [65] = true } }))
local chainLine, questSteps, doneSteps = nil, 0, 0
for _, l in ipairs(source.lines) do if l.label == "Quest chain" then chainLine = chainLine or l.text end end
for _, st in ipairs(out.steps) do
	if st.quest then questSteps = questSteps + 1 end
	if st.done then doneSteps = doneSteps + 1 end
end
assert(chainLine == string.format("%d of %d quests done", doneSteps, questSteps) and #out.steps == questSteps + 1, tostring(chainLine))
lines("upcoming chain quest", out.steps[3], "The Defias Brotherhood III: Pick up from Wenna Silkbeard ; Wetlands 10.0, 20.0~grey ; Do the objectives of The Defias Brotherhood III~grey ; Turn in ; Quest level 16~grey")
check("chain, on the second", quest(166), nil, env(true, { level = 30, done = { [65] = true }, onQuest = { [132] = true }, objectives = { [132] = { { text = "Poster read: 0/1", finished = false } } } }),
	"The Defias Brotherhood/done | Poster read: 0/1/current | The Defias Brotherhood III/pending | The Defias Brotherhood IV/pending | Equip it/pending")
check("chain, all pre done", quest(166), nil, env(true, { level = 30, done = { [65] = true, [132] = true, [135] = true } }),
	"The Defias Brotherhood/done | The Defias Brotherhood II/done | The Defias Brotherhood III/done | Pick up The Defias Brotherhood IV/current | Equip it/pending")
-- A chain quest the tables don't know: the client's title, else it says what it is.
check("chain quest unknown", quest(15), nil, env(true), "Pick up Earlier quest in the chain (#99)/current | Chain Start/pending | Equip it/pending")

-- A chain whose quests share one name: each gets its part, its own giver and taker; no title repeats.
local corrupter = { t = "npc", id = 4498, zone = 1443, x = 52.3, y = 53.4 }
local takata = { t = "npc", id = 5641, zone = 1443, x = 52.6, y = 54.4 }
ns.Zones[1443] = { name = "Desolace", cont = 1414 }
NAMES.npcs[4498], NAMES.npcs[5641] = { n = "Maurin Bonesplitter", sub = "Warlock Trainer" }, { n = "Takata Steelblade" }
NAMES.quests[1480] = { n = "The Corrupter", lvl = 33, req = 25, obj = "Bring the Flayed Demon Skin to Maurin Bonesplitter in Desolace.", to = corrupter }
NAMES.quests[1481] = { n = "The Corrupter", lvl = 33, req = 25, obj = "Bring a Shadowstalker Scalp to Maurin Bonesplitter in Desolace.", pre = { 1480 }, by = corrupter, to = corrupter }
NAMES.quests[1484] = { n = "The Corrupter", lvl = 35, req = 25, obj = "Speak to Takata Steelblade in Desolace.", pre = { 1480, 1481 }, by = corrupter, to = takata }
NAMES.quests[1488] = { n = "The Corrupter", lvl = 40, req = 25, obj = "Slay Lord Azrethoc and Jugkar Grim'rod.", pre = { 1480, 1481, 1484 }, by = takata, to = takata }
out = check("same-name chain", quest(1488), nil, env(true, { level = 34, done = { [1480] = true } }),
	"The Corrupter (part 1)/done | Pick up The Corrupter (part 2) from Maurin Bonesplitter in Desolace/current | The Corrupter (part 3)/pending | The Corrupter (part 4)/pending | Equip it/pending")
local titles = {}
for _, s in ipairs(out.steps) do
	assert(not titles[s.title], "title repeats: " .. s.title)
	titles[s.title] = true
end
lines("part 2", out.steps[2], "The Corrupter (part 2): Pick up from Maurin Bonesplitter ; <Warlock Trainer>~grey ; Desolace 52.3, 53.4~grey ; Bring a Shadowstalker Scalp to Maurin Bonesplitter in Desolace.~grey ; Turn in to Maurin Bonesplitter ; <Warlock Trainer>~grey ; Desolace 52.3, 53.4~grey ; Quest level 33~grey")
lines("part 3", out.steps[3], "The Corrupter (part 3): Pick up from Maurin Bonesplitter ; <Warlock Trainer>~grey ; Desolace 52.3, 53.4~grey ; Speak to Takata Steelblade in Desolace.~grey ; Turn in to Takata Steelblade ; Desolace 52.6, 54.4~grey ; Recommended level 35~red")
assert(out.steps[4].lines[1].text == "Pick up from Takata Steelblade" and out.steps[4].lines[4].text == "Turn in to Takata Steelblade and take this item", "part 4 giver and taker")

-- More than 6 quests: the finished ones fold into one step.
for i = 30, 37 do NAMES.quests[i] = { n = "Q" .. (i - 29), lvl = 10 } end
NAMES.quests[37].pre = { 30, 31, 32, 33, 34, 35, 36 }
check("long chain", quest(37), nil, env(true, { done = { [30] = true, [31] = true, [32] = true, [33] = true, [34] = true } }),
	"5 earlier quests done/done | Pick up Q6/current | Q7/pending | Q8/pending | Equip it/pending")
check("long chain, one done", quest(37), nil, env(true, { done = { [30] = true } }), "Q1/done | Pick up Q2/current | Q3/pending | Q4/pending | Q5/pending | Q6/pending | Q7/pending | Q8/pending | Equip it/pending")

-- Furs of the Earthen Ring (271719): the chain starts with Titan Relic, a boss drop in Excavation Site: Wetlands. Step 1
-- gets the item at the instance's entrance (Levels red under it, green in it), then the quest it starts is turned in.
ns.Zones[1638] = { name = "Thunder Bluff", cont = 1414 }
ns.Zones[16732] = { name = "Excavation Site: Wetlands", cont = 1415, inst = true, min = 26, max = 29, ent = { 1437, 47.79, 56.16 } }
NAMES.npcs[260326], NAMES.npcs[9087] = { n = "Relic Guardian" }, { n = "Bashana Runetotem" }
local RELIC = { t = "drop", id = 260326, zone = 16732, inst = true, boss = true }
local BASHANA = { t = "npc", id = 9087, zone = 1638, x = 71, y = 34 }
NAMES.quests[95664] = { n = "Elder Knowledge", lvl = 27, by = { t = "item", id = 270866, from = RELIC }, obj = "Bring the Titan Relic to Bashana Runetotem.", to = BASHANA }
NAMES.quests[98823] = { n = "Return to Bashana", lvl = 28, pre = { 95664 }, by = BASHANA, to = BASHANA }
out = check("item-started chain", quest(98823), nil, env(true, { level = 27 }),
	"Get Titan Relic/current | Use Titan Relic to start Elder Knowledge/pending | Return to Bashana/pending | Equip it/pending")
assert(out.steps[1].target.map == 1437 and out.steps[1].target.x == 47.79 and out.steps[1].quest == nil, "item step aims at the entrance")
lines("item step", out.steps[1], "Get Titan Relic: Excavation Site: Wetlands ; Boss Relic Guardian ; Entrance Wetlands 47.8, 56.2~grey ; Levels 26–29~green ; Use it to start Elder Knowledge")
lines("item-started quest", out.steps[2], "Elder Knowledge: Use Titan Relic to start it ; Bring the Titan Relic to Bashana Runetotem.~grey ; Turn in to Bashana Runetotem ; Thunder Bluff 71.0, 34.0~grey ; Quest level 27~grey")
out = Steps(quest(98823), ROW, env(true, { level = 20 }))
assert(out.steps[1].lines[4].text == "Levels 26–29" and out.steps[1].lines[4].color == "red", "under the instance: red")
out = check("item owned", quest(98823), nil, env(true, { level = 27, count = { [270866] = 1 } }),
	"Get Titan Relic/done | Use Titan Relic to start Elder Knowledge/current | Return to Bashana/pending | Equip it/pending")
assert(out.steps[2].target.map == 1638, "owned: the turn-in is next")
check("item quest ready", quest(98823), nil, env(true, { level = 27, onQuest = { [95664] = true }, ready = { [95664] = true } }),
	"Get Titan Relic/done | Turn in Elder Knowledge to Bashana Runetotem in Thunder Bluff/current | Return to Bashana/pending | Equip it/pending")
check("item quest done", quest(98823), nil, env(true, { level = 27, done = { [95664] = true } }), "Elder Knowledge/done | Pick up Return to Bashana from Bashana Runetotem in Thunder Bluff/current | Equip it/pending")
-- No place known for the item; an object, a vendor or a quest reward as its place.
NAMES.quests[95665] = { n = "Lost Knowledge", lvl = 27, by = { t = "item", id = 270867 } }
out = check("item, no place", quest(95665), nil, env(true), "Get Faded Map/current | Use Faded Map to start Lost Knowledge/pending | Equip it/pending")
assert(out.steps[1].target == nil, "no place, no waypoint")
lines("item, no place", out.steps[1], "Get Faded Map: Where it drops is not known~grey ; Use it to start Lost Knowledge")
NAMES.quests[95665].by.from = { t = "object", id = 50, zone = 1436, x = 30, y = 70 }
lines("item from an object", Steps(quest(95665), ROW, env(true)).steps[1], "Get Faded Map: Open Battered Chest ; Westfall 30.0, 70.0~grey ; Use it to start Lost Knowledge")
NAMES.quests[95665].by.from = { t = "vendor", id = 167, zone = 1519, x = 56, y = 17 }
lines("item from a vendor", Steps(quest(95665), ROW, env(true)).steps[1], "Get Faded Map: Sold by Smith Argus ; Stormwind City 56.0, 17.0~grey ; Use it to start Lost Knowledge")
NAMES.quests[95665].by.from = { t = "quest", id = 10 }
lines("item from a quest", Steps(quest(95665), ROW, env(true)).steps[1], "Get Faded Map: Reward from Wanted ; Use it to start Lost Knowledge")
-- A quest open to both factions: the giver and taker of yours (byA / byH, toA / toH), else by / to.
NAMES.quests[96000] = { n = "Both Sides", lvl = 20, by = NAMES.quests[10].by, byA = NAMES.quests[10].by, byH = BASHANA, to = TO, toH = BASHANA }
check("faction, Horde", quest(96000), nil, env(true, { faction = "Horde" }), "Pick up Both Sides from Bashana Runetotem in Thunder Bluff/current | Equip it/pending")
check("faction, Alliance", quest(96000), nil, env(true, { faction = "Alliance" }), "Pick up Both Sides from Gryan Stoutmantle in Westfall/current | Equip it/pending")
check("faction unknown", quest(96000), nil, env(true), "Pick up Both Sides from Gryan Stoutmantle in Westfall/current | Equip it/pending")
out = check("faction taker", quest(96000), nil, env(true, { faction = "Horde", onQuest = { [96000] = true }, ready = { [96000] = true } }),
	"Turn in Both Sides to Bashana Runetotem in Thunder Bluff and take this item/current | Equip it/pending")
assert(out.steps[1].target.map == 1638, "Horde turn-in waypoint")
-- A needed item with a known place: its place in the step and a waypoint.
out = check("need with a place", { t = "quest", id = 10, need = 270866 }, nil, env(true, { itemFrom = { [270866] = RELIC } }),
	"Get Titan Relic from Relic Guardian, Excavation Site: Wetlands/current | Pick up Wanted from Gryan Stoutmantle in Westfall/pending | Equip it/pending")
assert(out.steps[1].target.map == 1437 and out.steps[1].target.x == 47.79, "need waypoint at the entrance")
check("need without a place", { t = "quest", id = 10, need = 270866 }, nil, env(true), "Get Titan Relic/current | Pick up Wanted from Gryan Stoutmantle in Westfall/pending | Equip it/pending")

-- World drop: mob with levels, place, chance; no name; rare; chest and object; random world drop.
out = check("drop", { t = "drop", id = 600, zone = 1437, x = 60, y = 40, chance = 4.81 }, nil, env(true), "Kill Dragonmaw Centurion (level 28–29) (elite) in Wetlands 60.0, 40.0 · 4.8% drop/current | Equip it/pending")
assert(out.kind == "world" and out.label == "Drop" and out.steps[1].target.map == 1437 and out.steps[1].target.x == 60)
lines("drop", out.steps[1], "Kill Dragonmaw Centurion: Level 28–29 · Elite~grey ; Wetlands 60.0, 40.0~grey ; Drop chance 4.8%~grey")
check("drop, whole chance", { t = "drop", id = 601, zone = 1437, x = 60, y = 40, chance = 25 }, nil, env(true), "Kill Foreman Rigger (level 24) in Wetlands 60.0, 40.0 · 25% drop/current | Equip it/pending")
check("drop, no name", { t = "drop", id = 600, zone = 1437, x = 60, y = 40 }, nil, env(false), "Kill creatures in Wetlands 60.0, 40.0/current | Equip it/pending")
check("drop, no place", { t = "drop", id = 601 }, nil, env(true), "Kill Foreman Rigger (level 24)/current | Equip it/pending")
out = check("rare", { t = "drop", id = 601, zone = 1437, x = 60, y = 40, rare = true, chance = 12.5 }, nil, env(true), "Find and kill Foreman Rigger (level 24) (rare) in Wetlands 60.0, 40.0 · 12.5% drop/current | Equip it/pending")
assert(out.kind == "rare" and out.label == "Rare drop")
check("rare, no name", { t = "drop", id = 600, zone = 1437, x = 60, y = 40, rare = true }, nil, env(false), "Find and kill a rare creature in Wetlands 60.0, 40.0/current | Equip it/pending")
out = check("object", { t = "object", id = 50, zone = 1436, x = 30, y = 70 }, nil, env(true), "Open Battered Chest in Westfall 30.0, 70.0/current | Equip it/pending")
assert(out.label == "Chest or object" and out.steps[1].target.map == 1436)
check("object, no name", { t = "object", id = 50, zone = 1436, x = 30, y = 70 }, nil, env(false), "Open a chest in Westfall 30.0, 70.0/current | Equip it/pending")
out = check("world drop", { t = "world" }, ROW, env(true), "Random drop from creatures around level 18–26/current | Equip it/pending")
assert(out.label == "World drop" and out.steps[1].target == nil)
check("world drop, bind on equip", { t = "world" }, ROW, env(true, { bind = 2 }), "Random drop from creatures around level 18–26/current | Or check the Auction House/pending | Equip it/pending")

-- Dungeon and raid: level gate under the zone's minimum, then the kill at the entrance.
out = check("dungeon", { t = "drop", id = 644, zone = 36, boss = true, inst = true, chance = 30 }, nil, env(true, { level = 20 }), "Kill Rhahk'Zor in The Deadmines (Westfall 42.5, 71.7) · 30% drop/current | Equip it/pending")
assert(out.kind == "dungeon" and out.label == "Dungeon" and out.steps[1].target.map == 1436 and out.steps[1].target.x == 42.5)
lines("dungeon", out.steps[1], "Kill Rhahk'Zor: The Deadmines ; Entrance Westfall 42.5, 71.7~grey ; Levels 18–23~green ; Drop chance 30%~grey")
out = check("dungeon under the minimum", { t = "drop", id = 644, zone = 36, boss = true, inst = true }, { itemID = 1, rl = 10 }, env(true, { level = 16 }),
	"Reach level 18 for The Deadmines/current | Kill Rhahk'Zor in The Deadmines (Westfall 42.5, 71.7)/pending | Equip it/pending")
lines("dungeon under the minimum", out.steps[2], "Kill Rhahk'Zor: The Deadmines ; Entrance Westfall 42.5, 71.7~grey ; Levels 18–23~red")
out = Steps({ t = "drop", id = 644, zone = 36, boss = true, inst = true }, ROW, env(true, { level = 30 }))
lines("dungeon past the range", out.steps[1], "Kill Rhahk'Zor: The Deadmines ; Entrance Westfall 42.5, 71.7~grey ; Levels 18–23~grey")
check("dungeon, no name", { t = "drop", id = 644, zone = 36, inst = true }, nil, env(false, { level = 20 }), "Loot it in The Deadmines (Westfall 42.5, 71.7)/current | Equip it/pending")
ns.Zones[37] = { name = "Molten Core", cont = 1415, inst = true, raid = true, min = 60, max = 60, ent = { 1436, 10, 20 } }
out = check("raid", { t = "drop", id = 644, zone = 37, boss = true, inst = true }, nil, env(true, { level = 60 }), "Kill Rhahk'Zor in Molten Core (Westfall 10.0, 20.0)/current | Equip it/pending")
assert(out.kind == "raid" and out.label == "Raid")
lines("raid", out.steps[1], "Kill Rhahk'Zor: Molten Core ; Entrance Westfall 10.0, 20.0~grey ; Levels 60~green")

-- Vendor: affordable, short of money, no cost, no name.
local v = { t = "vendor", id = 167, zone = 1519, x = 56, y = 17, cost = 2877 }
out = check("vendor", v, nil, env(true), "Buy from Smith Argus in Stormwind City 56.0, 17.0 · 2877c/current | Equip it/pending")
assert(out.kind == "vendor" and out.label == "Vendor" and out.steps[1].target.map == 1519)
lines("vendor", out.steps[1], "Buy from Smith Argus: <Weapon Merchant>~grey ; Stormwind City 56.0, 17.0~grey ; Costs 2877c~grey")
out = Steps(v, ROW, env(true, { money = 100 }))
assert(out.steps[2].lines[3].text == "Costs 2877c" and out.steps[2].lines[3].color == "red", "price red while short")
check("vendor, short", v, nil, env(true, { money = 100 }), "Save up 2877c/current | Buy from Smith Argus in Stormwind City 56.0, 17.0 · 2877c/pending | Equip it/pending")
check("vendor, no cost", { t = "vendor", id = 167, zone = 1519, x = 56, y = 17 }, nil, env(true), "Buy from Smith Argus in Stormwind City 56.0, 17.0/current | Equip it/pending")
check("vendor, no name", v, nil, env(false), "Buy from a vendor in Stormwind City 56.0, 17.0 · 2877c/current | Equip it/pending")

-- Vendor token costs (src.pay): collect the currency first "(12/30)", done once you have it all (ctx.currency first),
-- then buy with the price; copper keeps its "Save up"; an item token says where it drops; an unknown count has no "(n/m)".
local function tokens(o, cur, ctx)
	local e = env(true, o)
	e.ctx = ctx
	e.currencyName = function(id) return id == 3469 and "Tarnished Undermine Real" or nil end
	e.currency = function(id) return (cur or {})[id] or 0 end
	return e
end
local pix = { t = "vendor", id = 167, zone = 1519, x = 56, y = 17, pay = { { c = 3469, n = 30 } } }
out = check("vendor, currency short", pix, nil, tokens(nil, { [3469] = 12 }),
	"Collect 30 Tarnished Undermine Real (12/30)/current | Buy from Smith Argus in Stormwind City 56.0, 17.0 · 30 Tarnished Undermine Real/pending | Equip it/pending")
lines("vendor, currency short", out.steps[2], "Buy from Smith Argus: <Weapon Merchant>~grey ; Stormwind City 56.0, 17.0~grey ; Costs 30 Tarnished Undermine Real~red")
lines("collect currency", out.steps[1], "Collect Tarnished Undermine Real: ")
check("vendor, currency from ctx", pix, nil, tokens(nil, { [3469] = 0 }, { currency = function() return 30 end }),
	"Collect 30 Tarnished Undermine Real (30/30)/done | Buy from Smith Argus in Stormwind City 56.0, 17.0 · 30 Tarnished Undermine Real/current | Equip it/pending")
pix.cost = 15000
check("vendor, copper and currency", pix, nil, tokens({ money = 100 }, { [3469] = 30 }),
	"Save up 15000c/current | Collect 30 Tarnished Undermine Real (30/30)/done | Buy from Smith Argus in Stormwind City 56.0, 17.0 · 15000c + 30 Tarnished Undermine Real/pending | Equip it/pending")
pix.cost = nil
check("vendor, currency count unknown", { t = "vendor", id = 167, zone = 1519, x = 56, y = 17, pay = { { c = 3469 } } }, nil, tokens(),
	"Collect Tarnished Undermine Real/current | Buy from Smith Argus in Stormwind City 56.0, 17.0 · Tarnished Undermine Real/pending | Equip it/pending")
local relic = { t = "vendor", id = 167, zone = 1519, x = 56, y = 17, pay = { { i = 270866, n = 2 } } }
out = check("vendor, item token", relic, nil, tokens({ count = { [270866] = 1 }, itemFrom = { [270866] = { t = "drop", id = 1001, zone = 1436, x = 30, y = 40 } } }),
	"Collect 2 Titan Relic (1/2)/current | Buy from Smith Argus in Stormwind City 56.0, 17.0 · 2 Titan Relic/pending | Equip it/pending")
assert(out.steps[1].target.map == 1436, "collect aims at where the token drops")
lines("item token", out.steps[1], "Collect Titan Relic: Drops from Defias Rogue Wizard ; Westfall 30.0, 40.0~grey")

-- Reputation vendor: standing short (with yours), met, faction name unknown.
local r = { t = "vendor", id = 167, zone = 1519, x = 56, y = 17, cost = 100, rep = { f = 890, s = 6 } }
out = check("rep short", r, nil, env(true, { standing = { "Silverwing Sentinels", 5 } }),
	"Reach Honored with Silverwing Sentinels (you are Friendly)/current | Buy from Smith Argus in Stormwind City 56.0, 17.0 · 100c/pending | Equip it/pending")
assert(out.kind == "rep" and out.label == "Reputation vendor")
check("rep met", r, nil, env(true, { standing = { "Silverwing Sentinels", 7 } }),
	"Reach Honored with Silverwing Sentinels/done | Buy from Smith Argus in Stormwind City 56.0, 17.0 · 100c/current | Equip it/pending")
check("rep, faction unknown", r, nil, env(true), "Reach Honored reputation/current | Buy from Smith Argus in Stormwind City 56.0, 17.0 · 100c/pending | Equip it/pending")

-- PvP vendor: a rank, or honor.
out = check("pvp rank", { t = "vendor", id = 167, zone = 1519, x = 56, y = 17, pvp = 3 }, nil, env(true), "Reach PvP rank 3/current | Buy from Smith Argus in Stormwind City 56.0, 17.0/pending | Equip it/pending")
assert(out.kind == "pvp" and out.label == "PvP vendor")
check("pvp honor", { t = "vendor", id = 167, zone = 1519, x = 56, y = 17, pvp = 0 }, nil, env(true), "Earn honor/current | Buy from Smith Argus in Stormwind City 56.0, 17.0/pending | Equip it/pending")

-- Craft: no profession, low skill, enough skill; recipe from a vendor (unknown, in the bags, known), trainer, none.
local cr = { t = "craft", prof = 165, skill = 95 }
local gloves = { itemID = 2312, slot = 10, rl = 18 }
out = check("craft, no profession", cr, gloves, env(true, { skill = false }),
	"Learn Leatherworking/current | Learn Pattern: Fine Leather Gloves: sold by Wenna Silkbeard, Wetlands 25.7, 25.8 · 500c/pending | Reach Leatherworking 95/pending | Craft it/pending | Equip it/pending")
assert(out.kind == "craft" and out.label == "Crafted" and out.steps[2].target.map == 1437)
lines("craft recipe", out.steps[2], "Learn Pattern: Fine Leather Gloves: Sold by Wenna Silkbeard, Wetlands 25.7, 25.8 · 500c~grey")
out = Steps(cr, gloves, env(true, { skill = 60, knows = true }))
lines("craft skill", out.steps[2], "Reach Leatherworking 95: Your skill: 60~red")
check("craft, low skill", cr, gloves, env(true, { skill = 60, knows = true }),
	"Learn Pattern: Fine Leather Gloves: sold by Wenna Silkbeard, Wetlands 25.7, 25.8 · 500c/done | Reach Leatherworking 95 (you have 60)/current | Craft it/pending | Equip it/pending")
check("craft, skill enough, recipe unknown", cr, gloves, env(true, { skill = 120 }),
	"Learn Pattern: Fine Leather Gloves: sold by Wenna Silkbeard, Wetlands 25.7, 25.8 · 500c/current | Reach Leatherworking 95/done | Craft it/pending | Equip it/pending")
check("craft, recipe in the bags", cr, gloves, env(true, { skill = 120, count = { [4293] = 1 } }),
	"Learn Pattern: Fine Leather Gloves (in your bags)/current | Reach Leatherworking 95/done | Craft it/pending | Equip it/pending")
check("craft, recipe known", cr, gloves, env(true, { skill = 120, knows = true }),
	"Learn Pattern: Fine Leather Gloves: sold by Wenna Silkbeard, Wetlands 25.7, 25.8 · 500c/done | Reach Leatherworking 95/done | Craft it/current | Equip it/pending")
check("craft, trainer recipe", cr, { itemID = 2314, rl = 18 }, env(true, { skill = 60 }),
	"Learn the recipe from a Leatherworking trainer/current | Reach Leatherworking 95 (you have 60)/pending | Craft it/pending | Equip it/pending")
check("craft, trainer recipe at skill", cr, { itemID = 2314, rl = 18 }, env(true, { skill = 100 }),
	"Learn the recipe from a Leatherworking trainer/done | Reach Leatherworking 95/done | Craft it/current | Equip it/pending")
check("craft, no recipe entry, no skill", { t = "craft", prof = 999 }, { itemID = 5, rl = 18 }, env(true, { skill = 10 }), "Craft it/current | Equip it/pending")
check("craft, bind on equip", cr, { itemID = 5, rl = 18 }, env(true, { skill = 120, bind = 2 }), "Reach Leatherworking 95/done | Craft it, or buy it from a crafter/current | Equip it/pending")

-- Auction House: affordable, short, open.
local ah = { t = "ah", cost = 124000, seen = 1 }
out = check("ah", ah, nil, env(true, { money = 999999 }), "Go to the Auction House/current | Buy it on the Upgrades tab · 124000c/pending | Equip it/pending")
assert(out.kind == "ah" and out.label == "Auction House")
lines("ah", out.steps[2], "Buy it on the Upgrades tab: Cheapest seen: 124000c~grey ; Seen 27 h ago~grey")
check("ah, short", ah, nil, env(true, { money = 1000 }), "Save up 124000c/current | Go to the Auction House/pending | Buy it on the Upgrades tab · 124000c/pending | Equip it/pending")
check("ah, open", ah, nil, env(true, { money = 999999, atAH = true }), "Go to the Auction House/done | Buy it on the Upgrades tab · 124000c/current | Equip it/pending")

-- Bag and unknown.
check("bank", { t = "bank" }, ROW, env(true, {}), "Take it out of your bank/current | Equip it/pending")
check("bank, taken out", { t = "bank" }, ROW, env(true, { count = { [1] = 1 } }), "Take it out of your bank/done | Equip it (in your bags)/current")
check("bag", { t = "bag" }, ROW, env(true, { count = { [1] = 1 } }), "Equip it (in your bags)/current")
check("unknown", { t = "unknown" }, nil, env(true), "No source known yet/current | Equip it/pending")
check("unknown, bind on equip", { t = "unknown" }, nil, env(true, { bind = 2 }), "No source known yet/current | Check the Auction House/pending | Equip it/pending")

-- Owned: everything before the tail is done; a level above yours keeps the tail waiting. Equipped: all done.
out = check("owned", v, nil, env(true, { count = { [1] = 1 } }), "Buy from Smith Argus in Stormwind City 56.0, 17.0 · 2877c/done | Equip it (in your bags)/current")
assert(out.owned and not out.equipped)
check("owned, level above", quest(10), { itemID = 1, rl = 24 }, env(true, { count = { [1] = 1 } }),
	"Pick up Wanted from Gryan Stoutmantle in Westfall/done | Reach level 24 to equip it/current | Equip it (in your bags)/pending")
out = check("equipped", v, nil, env(true, { count = { [1] = 1 }, equipped = { [1] = true } }), "Buy from Smith Argus in Stormwind City 56.0, 17.0 · 2877c/done | Equip it (in your bags)/done")
assert(out.owned and out.equipped)

-- Finalize: exactly one current unless equipped, nothing pending before it; no token prints nil or a double space.
for _, names in ipairs({ true, false }) do
	for _, c in ipairs(cases) do
		local out = Steps(c.src, c.row, env(names))
		local current, seenCurrent = 0, false
		for _, step in ipairs(out.steps) do
			for _, text in ipairs({ step.text, guide(step) }) do assert(not text:find("nil") and not text:find("  "), "bad text: " .. text) end
			if step.state == "current" then current = current + 1 end
			if current == 0 then assert(step.state == "done", "pending before current: " .. list(out)) end
		end
		assert(current == 1, "one current step: " .. list(out))
	end
end


-- Get Item button (plan 2.2): hidden without ns.Track; Get Item / Tracking / Untrack on hover; never disabled (no cap).
-- Every frame is a loose fake: unknown methods do nothing, the ones the button uses are recorded.
local function fake(kind)
	local f = { kind = kind, shown = true, enabled = true, scripts = {} }
	local methods = {
		SetSize = function(self, w, h) rawset(self, "width", w) end,
		SetText = function(self, t) self.text = t end, SetShown = function(self, v) self.shown = not not v end,
		Show = function(self) self.shown = true end, Hide = function(self) self.shown = false end,
		IsShown = function(self) return self.shown end, SetEnabled = function(self, v) self.enabled = not not v end,
		SetScript = function(self, name, fn) self.scripts[name] = fn end, GetScript = function(self, name) return self.scripts[name] end,
		GetStringHeight = function() return 12 end, GetSpacing = function() return 0 end, GetFont = function() return "f", 12 end,
		GetHeight = function() return 10 end, GetNumLines = function() return 0 end, NumLines = function() return 0 end,
		IsOwned = function() return false end,
		SetFrameStrata = function(self, v) self.strata = v end, GetFrameStrata = function(self) return rawget(self, "strata") or "HIGH" end,
		SetFrameLevel = function(self, v) self.level = v end, GetFrameLevel = function(self) return rawget(self, "level") or 3 end,
	}
	return setmetatable(f, { __index = function(_, k) return methods[k] or function(self) return self end end })
end
local made = {}
function CreateFrame(kind, _, _, template)
	local f = fake(kind)
	f.template = template
	made[#made + 1] = f
	return f
end
GameTooltip = fake("tooltip")
local color = { WrapTextInColorCode = function(_, t) return t end, GetRGB = function() return 1, 1, 1 end }
for _, name in ipairs({ "GREEN_FONT_COLOR", "RED_FONT_COLOR", "ORANGE_FONT_COLOR", "YELLOW_FONT_COLOR", "NORMAL_FONT_COLOR", "GRAY_FONT_COLOR" }) do _G[name] = color end
SOUNDKIT = setmetatable({}, { __index = function(_, k) return k end })
local sounds = {}
function PlaySound(id) sounds[#sounds + 1] = id end
time, GetMoneyString = os.time, tostring
C_Item.GetItemIconByID = function() return 1 end
C_Item.GetItemInfoInstant = function() end
C_Item.GetItemCount = function() return 0 end
C_Item.IsEquippedItem = function() return false end
ns.CharPage.SetName = function() end
ns.CharPage.GainText = function() return "+5%" end
ns.Suggest.Context = function() return { playerLevel = 20, level = 20 } end
ns.Score.State = function() return nil end
ns.Score.FromLink = function() return nil end
ns.CharPage.Bind = function() return nil end

local ignoredAfter
ns.CharDetail.Build({}, function() end, function(id) ignoredAfter = id end)
local button, ignore, confirmHide, confirmBox
for _, f in ipairs(made) do
	if f.template == "NineSlicePanelTemplate" then confirmBox = f end
	if f.template == "UIPanelButtonTemplate" and rawget(f, "width") == 180 then button = f end
	if f.kind == "Button" and not rawget(f, "template") and rawget(f, "width") == 20 then ignore = f end
	if f.template == "UIPanelButtonTemplate" and f.text == "Hide" then confirmHide = f end
end
assert(button, "Get Item button is built")
assert(ignore, "Ignore button is built")

local row = { itemID = 42, slot = 5, gain = 9, src = { t = "vendor" } }
row.srcs = { row.src }
ns.Track = nil
ns.CharDetail.Show(row)
assert(not button.shown, "hidden without ns.Track")

local tracked, adds, removes, removedSpec = {}, {}, {}, nil
ns.Track = {
	Has = function(id) return tracked[id] == true end,
	Add = function(r)
		adds[#adds + 1], tracked[r.itemID] = r.itemID, true
		return true
	end,
	Remove = function(id, spec)
		removes[#removes + 1], tracked[id], removedSpec = id, nil, spec
		return true
	end,
}
ns.CharDetail.Show(row)
assert(button.shown and button.enabled and button.text == "Get Item", "Get Item: " .. tostring(button.text))
button.scripts.OnClick(button)
assert(adds[1] == 42 and sounds[#sounds] == "IG_MAINMENU_OPTION_CHECKBOX_ON", "click adds")
assert(button.text:find("Tracking") and button.enabled, "tracked: " .. button.text)
button.scripts.OnEnter(button)
assert(button.text == "Untrack", "hover reads Untrack: " .. button.text)
button.scripts.OnLeave(button)
assert(button.text:find("Tracking"), "leaves back to Tracking")
button.scripts.OnClick(button)
assert(removes[1] == 42 and sounds[#sounds] == "IG_MAINMENU_OPTION_CHECKBOX_OFF" and button.text == "Get Item", "click removes")
assert(removedSpec == ns.Spec.Current(), "only the shown spec's entry is untracked")

for id = 101, 150 do tracked[id] = true end
ns.CharDetail.Show(row)
assert(button.text == "Get Item" and button.enabled, "fifty tracked: Get Item still works")
GameTooltip.text = nil
button.scripts.OnEnter(button)
assert(not tostring(GameTooltip.text):find("Untrack one first"), "no cap tip")
button.scripts.OnLeave(button)
button.scripts.OnClick(button)
assert(#adds == 2 and tracked[42], "the click adds")
tracked[42] = nil
ns.Fire("EG_TRACK_CHANGED")
assert(button.text == "Get Item", "EG_TRACK_CHANGED refreshes the button")

-- An item in the bags or bank has nothing to get: no button, unless it is tracked; Untrack takes the button away and the
-- layout runs again.
for _, t in ipairs({ "bag", "bank" }) do
	local owned = { itemID = 43, slot = 5, gain = 9, src = { t = t } }
	ns.CharDetail.Show(owned)
	assert(not button.shown, t .. ": no Get Item")
	tracked[43] = true
	ns.Fire("EG_TRACK_CHANGED")
	assert(button.shown and button.text:find("Tracking"), t .. ", tracked: Untrack stays")
	local shows, Show = 0, ns.CharDetail.Show
	ns.CharDetail.Show = function(r)
		shows = shows + 1
		return Show(r)
	end
	button.scripts.OnClick(button)
	ns.CharDetail.Show = Show
	assert(not tracked[43] and not button.shown and shows == 1, t .. ", untracked: gone, laid out again")
end

-- Ignore: hides the item (untracked too), says how to undo, and hands the page the id to move the selection on.
tracked[42] = true
ns.CharDetail.Show(row)
-- The page's layer() sets HIGH on every show and it carries down to the box: the box goes one strata above the page and
-- 20 levels above the detail's content as it opens.
confirmBox.strata = "HIGH"
ignore.scripts.OnClick(ignore)
assert(not ns.Suggest.Ignored()[42], "ignore asks to confirm first")
assert(confirmBox.shown and confirmBox.strata == "DIALOG" and confirmBox.level == 23, tostring(confirmBox.strata) .. " " .. tostring(confirmBox.level))
assert(confirmHide, "confirm box has a Hide button")
confirmHide.scripts.OnClick(confirmHide)
assert(ns.Suggest.Ignored()[42] == true and removes[#removes] == 42 and ignoredAfter == 42, "ignore click")
assert(W.said("hidden item 42%. Undo in settings%."), "ignore chat line")
ns.Suggest.Ignore(42, false)

io.stdout:write("steps_spec: all checks passed\n")
