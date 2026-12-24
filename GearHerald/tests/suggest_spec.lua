-- Suggest: ordering, faction skip, look-ahead, hands rules, bags and AH: lua tests/suggest_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local zones = { [1436] = { name = "Westfall", cont = 1415 }, [1411] = { name = "Durotar", cont = 1414 }, [291] = { name = "Deadmines", cont = 1415, inst = true, ent = { 1436, 42, 71 } } }
local items = {
	-- Chest (slot 5): leather quest (easy, big), leather drop in the Deadmines (hard, 20% bigger), a Horde-only quest.
	[100] = { slot = 5, cls = 4, sub = 2, q = 2, il = 20, rl = 18, stats = { agi = 10 }, src = { { t = "quest", id = 1, zone = 1436, lvl = 18 } } },
	[101] = { slot = 5, cls = 4, sub = 2, q = 3, il = 24, rl = 19, stats = { agi = 11 }, src = { { t = "drop", id = 2, zone = 291, inst = true, boss = true }, { t = "vendor", id = 6, zone = 1436, rep = { f = 72, s = 6 } } } },
	[102] = { slot = 5, cls = 4, sub = 2, q = 2, il = 20, rl = 18, stats = { agi = 30 }, src = { { t = "quest", id = 3, zone = 1411, fac = 2 } } },
	-- Look-ahead: required level 22.
	[103] = { slot = 5, cls = 4, sub = 2, q = 2, il = 26, rl = 22, stats = { agi = 40 }, src = { { t = "vendor", id = 4, zone = 1436, cost = 100 } } },
	-- Plate: never for a rogue.
	[104] = { slot = 5, cls = 4, sub = 4, q = 2, il = 40, rl = 10, stats = { agi = 99 }, src = { { t = "vendor", id = 5, zone = 1436 } } },
	-- Weapons: a 2H mace (rogues can't), a one-hand sword, a dagger.
	[110] = { slot = 17, cls = 2, sub = 5, rl = 10, stats = { agi = 50 }, dps = 20, src = { { t = "world" } } },
	[111] = { slot = 13, cls = 2, sub = 7, rl = 10, stats = { agi = 5 }, dps = 10, src = { { t = "vendor", zone = 1436 } } },
	-- Rings.
	[120] = { slot = 11, cls = 4, sub = 0, rl = 15, stats = { agi = 8 }, src = { { t = "quest", zone = 1436 } } },
	-- Data error: stats is not a table. Scored under pcall, skipped with one line.
	[130] = { slot = 7, cls = 4, sub = 2, rl = 10, stats = "broken", src = { { t = "quest", zone = 1436 } } },
	-- Live stats, best roll, hit cap, off hand (checked at the end).
	[140] = { slot = 10, cls = 4, sub = 2, rl = 10, era = true, stats = { agi = 1 }, src = { { t = "quest", zone = 1436 } } },
	[141] = { slot = 9, cls = 4, sub = 2, rl = 10, rs = true, stats = { sta = 1 }, rsMean = { agi = 20 }, src = { { t = "quest", zone = 1436 } } },
	[150] = { slot = 3, cls = 4, sub = 2, rl = 10, stats = { hit = 30 }, src = { { t = "quest", zone = 1436 } } },
	[151] = { slot = 3, cls = 4, sub = 2, rl = 10, stats = { agi = 12 }, src = { { t = "quest", zone = 1436 } } },
	-- A Mage-only quest reward (class mask 128) for the neck.
	[170] = { slot = 2, cls = 4, sub = 0, rl = 10, stats = { int = 20, sp = 20 }, src = { { t = "quest", id = 9, zone = 1436, cls = 128 } } },
	-- Locked sources: a Horde reputation vendor's cloak; boots from two priest-only quests, one per faction.
	[180] = { slot = 16, cls = 4, sub = 1, rl = 10, stats = { agi = 10 }, src = { { t = "vendor", id = 7, zone = 1436, fac = 2, rep = { f = 510, s = 5 } } } },
	[181] = { slot = 8, cls = 4, sub = 2, rl = 10, stats = { agi = 10 }, src = { { t = "quest", id = 10, zone = 1436, fac = 1, cls = 16 }, { t = "quest", id = 11, zone = 1411, fac = 2, cls = 16 } } },
	[160] = { slot = 14, cls = 4, sub = 6, rl = 10, stats = { sta = 10 }, src = { { t = "vendor", zone = 1436 } } },
	-- Waist: a bind-on-pickup leatherworking craft (bigger) and a bind-on-equip one. Head: a quest whose chain is level 24.
	[190] = { slot = 6, cls = 4, sub = 2, rl = 10, bind = 1, stats = { agi = 20 }, src = { { t = "craft", prof = 165, skill = 100 } } },
	[191] = { slot = 6, cls = 4, sub = 2, rl = 10, bind = 2, stats = { agi = 10 }, src = { { t = "craft", prof = 165, skill = 100 } } },
	[192] = { slot = 1, cls = 4, sub = 2, rl = 10, stats = { agi = 10 }, src = { { t = "quest", id = 12, zone = 1436, lvl = 18, qlvl = 24 } } },
	-- Shirt: the same gain from a quest and a vendor; effort only breaks the tie.
	[195] = { slot = 4, cls = 4, sub = 0, rl = 10, stats = { agi = 10 }, src = { { t = "quest", id = 13, zone = 1436 } } },
	[196] = { slot = 4, cls = 4, sub = 0, rl = 10, stats = { agi = 10 }, src = { { t = "vendor", id = 14, zone = 1436 } } },
}
local W = dofile(here .. "/wow.lua")(here .. "/..", { items = items, zones = zones, class = "ROGUE", level = 20 })
local Suggest = W.ns.Suggest
W.login()

local worn = {
	[5] = { slot = 5, stats = { agi = 5 } }, [7] = { slot = 7, stats = { agi = 1 } },
	[11] = { slot = 11, stats = { agi = 10 } }, [12] = { slot = 11, stats = { agi = 2 } },
	[16] = { slot = 13, stats = { agi = 2 }, dps = 5 }, [17] = { slot = 13, stats = {}, dps = 4 },
}
local prefs = { src = {}, maxEffort = 5, onlyZone = false }
local function ctx(extra)
	local c = { class = "ROGUE", spec = "combat", level = 20, playerLevel = 20, faction = "Alliance", zone = 1436, cont = 1415, money = 10000, prefs = prefs, equipped = worn, bags = {} }
	for k, v in pairs(extra or {}) do c[k] = v end
	return c
end
local function ids(rows)
	local out = {}
	for i, r in ipairs(rows) do out[i] = r.itemID end
	return table.concat(out, ",")
end

-- Ordering: upgrade % first; the 20% bigger dungeon drop beats the easy quest although its rank (gain / (1 + effort·0.15))
-- is lower; Horde quest, look-ahead vendor item and plate are out.
local chest = Suggest.For(5, ctx())
assert(ids(chest) == "101,100", ids(chest))
assert(chest[2].effort == 1 and chest[2].slot == 5 and chest[2].src.t == "quest" and chest[2].rank > chest[1].rank and chest[1].gain > chest[2].gain)
-- srcs: every visible source easiest first, copies with their effort; the rep vendor (avoid by default) after the drop.
local srcs = chest[1].srcs
assert(#srcs == 2 and srcs[1].t == "drop" and srcs[1].effort == 3 and srcs[2].t == "vendor" and srcs[2].effort == 5 and chest[1].src == srcs[1])
assert(srcs[1] ~= items[101].src[1] and items[101].src[1].effort == nil, "copies, data untouched")
assert(chest[2].empty == false and #chest[2].srcs == 1)
local agiW = W.ns.Score.WeightsFor("ROGUE", "combat", 20).agi
assert(math.abs(chest[2].gain - W.ns.Score.Pct(5 * agiW, 5 * agiW, 20)) < 1e-9 and chest[1].effort == 3)
-- Equal gain: the easier source first; Avoid on vendors flips the tie, but never lifts a smaller gain over a bigger one.
assert(ids(Suggest.For(4, ctx())) == "196,195", ids(Suggest.For(4, ctx())))
assert(ids(Suggest.For(4, ctx({ prefs = { src = { vendor = "avoid" }, maxEffort = 5 } }))) == "195,196")
assert(ids(Suggest.For(5, ctx({ prefs = { src = { quest = "prefer" }, maxEffort = 5 } }))) == "101,100")
-- Faction: the Horde quest shows for a Horde player.
assert(ids(Suggest.For(5, ctx({ faction = "Horde" }))):find("^102"))
-- Look-ahead: level 22 shows the vendor item; quest level stays measured against the player.
local ahead = Suggest.For(5, ctx({ level = 22 }))
assert(ahead[1].itemID == 103 and ahead[1].rl == 22)
-- future marks only rows above the player's own level (20), with the required level.
for _, row in ipairs(ahead) do assert(row.future == (row.rl > 20 and row.rl or nil), row.itemID) end
assert(ahead[1].future == 22 and chest[1].future == nil)
-- The pref widens the player's list: Suggest.All() shows the level 22 item only with ahead >= 2, marked future.
local function listed(id) for _, row in ipairs(Suggest.All()[5] or {}) do if row.itemID == id then return row end end end
assert(not listed(103), "ahead 0: not listed")
W.ns.db.prefs.ahead = 2
W.ns.Fire("EG_PREFS_CHANGED")
assert(listed(103) and listed(103).future == 22 and not listed(100).future, "ahead 2: listed and marked")
W.ns.db.prefs.ahead = 1
W.ns.Fire("EG_PREFS_CHANGED")
assert(not listed(103), "ahead 1: still out of reach")
W.ns.db.prefs.ahead = 0
W.ns.Fire("EG_PREFS_CHANGED")
-- Preferences flow through: Never dungeon and reputation drops the drop.
assert(ids(Suggest.For(5, ctx({ prefs = { src = { dungeon = "never", rep = "never" }, maxEffort = 5 } }))) == "100")

-- Class mask: the mage-only quest neck is hidden for the rogue and offered to a mage.
assert(ids(Suggest.For(2, ctx())) == "")
assert(ids(Suggest.For(2, ctx({ class = "MAGE", spec = "fire" }))) == "170")
-- No visible source, no row: the other faction's reputation vendor; quests only another class may take, either faction.
assert(ids(Suggest.For(15, ctx())) == "" and ids(Suggest.For(15, ctx({ faction = "Horde" }))) == "180")
assert(ids(Suggest.For(8, ctx())) == "" and ids(Suggest.For(8, ctx({ faction = "Horde" }))) == "")

-- Rings: against the weaker one. Weapons: no 2H mace for a rogue; one-hander in the weaker hand.
local ring = Suggest.For(11, ctx())
assert(#ring == 1 and ring[1].slot == 12)
assert(#Suggest.For(12, ctx()) == 1)
local hands = Suggest.For(17, ctx())
assert(#hands == 1 and hands[1].itemID == 111)
-- Tank hides 2H: a protection warrior never sees the 2H mace; arms sees it.
local warrior = ctx({ class = "WARRIOR", spec = "prot", equipped = { [16] = { slot = 13, stats = {}, dps = 1 } } })
for _, r in ipairs(Suggest.For(16, warrior)) do assert(r.itemID ~= 110) end
warrior.spec = "arms"
assert(Suggest.For(16, warrior)[1].itemID == 110)

-- Bags: effort 0 and the bag row replaces the DB row of the same item.
local bagged = Suggest.For(5, ctx({ bags = { { itemID = 101, link = "|Hitem:101|h", slot = 5, cls = 4, sub = 2, rl = 19, stats = { agi = 16 } } } }))
assert(bagged[1].itemID == 101 and bagged[1].effort == 0 and bagged[1].src.t == "bag" and bagged[1].link and #bagged == 2)
-- AH cache: an extra source, easier than the drop.
W.ns.AHCache = { [101] = { price = 500, seen = 1 } }
local ah = Suggest.For(5, ctx())
assert(ah[1].itemID == 101 and ah[1].src.t == "ah" and ah[1].src.cost == 500)
W.ns.AHCache = nil

-- Bank: a row per bank item at effort 1 with src bank; an item in both the bags and the bank is the bag row, once.
local stored = { itemID = 101, link = "|Hitem:101|h", slot = 5, cls = 4, sub = 2, rl = 19, stats = { agi = 16 } }
local banked = Suggest.For(5, ctx({ bank = { stored } }))
assert(ids(banked) == "101,100" and banked[1].effort == 1 and banked[1].src.t == "bank" and banked[1].link, ids(banked))
local both = Suggest.For(5, ctx({ bags = { stored }, bank = { stored } }))
assert(ids(both) == "101,100" and both[1].src.t == "bag" and both[1].effort == 0, "bag wins, shown once")
Suggest.Ignored()[101] = true
assert(ids(Suggest.For(5, ctx({ bank = { stored } }))) == "100", "ignored bank row gone")
Suggest.Ignored()[101] = nil
local avoided = ctx({ bank = { stored } })
avoided.prefs = { src = { bank = "never" }, maxEffort = 5 }
assert(ids(Suggest.For(5, avoided)) == "100", "bank = never hides the bank row, and its data row: you own it")

-- The snapshot: written while the bank is open, from the character bank tabs only (container 6..14), kept when the
-- bank reports no slots, capped at 200, and EG_BANK_CHANGED only when the list changed.
local realContainer, realFromLink = C_Container, W.ns.Score.FromLink
local tabs = { [6] = { "|Hitem:101|h", false, "|Hitem:100|h" }, [15] = { "|Hitem:104|h" } }
C_Container = {
	GetContainerNumSlots = function(bag) return tabs[bag] and #tabs[bag] or 0 end,
	GetContainerItemLink = function(bag, i) return tabs[bag] and tabs[bag][i] or nil end,
}
W.ns.Score.FromLink = function(link) return link == "|Hitem:101|h" and stored or nil end
local bankChanges = 0
W.ns.On("EG_BANK_CHANGED", function() bankChanges = bankChanges + 1 end)
W.fire("BAG_UPDATE_DELAYED")
assert(#W.ns.Char().bank == 0 and bankChanges == 0, "nothing saved while the bank is closed")
W.fire("BANKFRAME_OPENED")
local saved = W.ns.Char().bank
assert(#saved == 2 and saved[1] == "|Hitem:101|h" and saved[2] == "|Hitem:100|h" and bankChanges == 1, "character tab only, empty slot skipped")
assert(#Suggest.Bank() == 1 and Suggest.Bank()[1] == stored and Suggest.InBank(101) and Suggest.InBank(100) and not Suggest.InBank(104))
assert(Suggest.For(5, ctx())[1].src.t == "bank", "the default bank is the snapshot")
W.fire("PLAYERBANKSLOTS_CHANGED")
assert(bankChanges == 1, "same list, no message")
tabs[6] = { "|Hitem:100|h" }
W.fire("PLAYERBANKSLOTS_CHANGED")
assert(bankChanges == 2 and #W.ns.Char().bank == 1 and not Suggest.InBank(101), "a change is saved and the id set follows")
tabs = {}
W.fire("BAG_UPDATE_DELAYED")
assert(#W.ns.Char().bank == 1 and bankChanges == 2, "no slots reported: the list is kept")
tabs[6] = {}
for i = 1, 250 do tabs[6][i] = "|Hitem:100|h" end
W.fire("BAG_UPDATE_DELAYED")
assert(#W.ns.Char().bank == 200, "capped")
W.fire("BANKFRAME_CLOSED")
tabs[6] = { "|Hitem:101|h" }
W.fire("BAG_UPDATE_DELAYED")
assert(#W.ns.Char().bank == 200, "closed bank: nothing saved")
W.ns.Char().bank = {}
W.ns.Fire("EG_BANK_CHANGED")
C_Container, W.ns.Score.FromLink = realContainer, realFromLink
assert(not Suggest.InBank(101) and #Suggest.Bank() == 0)

-- Ignored items: never a row (data, bags, AH); hiding one untracks it; restoring brings it back. Each change fires
-- EG_PREFS_CHANGED, which clears the caches.
local changes, removed = 0, {}
W.ns.On("EG_PREFS_CHANGED", function() changes = changes + 1 end)
W.ns.Track = { Remove = function(id) removed[#removed + 1] = id end }
assert(type(W.ns.Char().ignored) == "table" and Suggest.Ignored() == W.ns.Char().ignored, "per character")
Suggest.Ignore(101, true)
assert(Suggest.Ignored()[101] == true and removed[1] == 101 and changes == 1, "ignore stores, untracks, fires")
assert(ids(Suggest.For(5, ctx())) == "100", "ignored data row gone")
assert(ids(Suggest.For(5, ctx({ bags = { { itemID = 101, link = "|Hitem:101|h", slot = 5, cls = 4, sub = 2, rl = 19, stats = { agi = 16 } } } }))) == "100", "ignored bag row gone")
W.ns.AHCache = { [101] = { price = 500, seen = 1 } }
assert(ids(Suggest.For(5, ctx())) == "100", "ignored AH row gone")
W.ns.AHCache = nil
Suggest.Ignore(101, false)
assert(Suggest.Ignored()[101] == nil and #removed == 1 and changes == 2, "restore clears, untracks nothing")
assert(ids(Suggest.For(5, ctx())) == "101,100", "restored")
W.ns.Track = nil

-- A bind-on-pickup craft needs the profession at its rank; the bind-on-equip one shows without it.
assert(ids(Suggest.For(6, ctx())) == "191" and ids(Suggest.For(6, ctx({ skills = { [165] = 99 } }))) == "191")
assert(ids(Suggest.For(6, ctx({ skills = { [165] = 100 } }))) == "190,191")
-- A quest shows from its chain's required level (18) whatever its quest level (24) reaches; below 18 it is hidden.
assert(ids(Suggest.For(1, ctx())) == "192" and ids(Suggest.For(1, ctx({ level = 17, playerLevel = 17 }))) == "")

-- All slots: the best row per slot, sorted; the broken item is skipped with one chat line.
local all = Suggest.For("all", ctx())
local per = {}
for _, r in ipairs(all) do
	assert(not per[r.slot], "one row per slot")
	per[r.slot] = r
end
assert(per[5].itemID == 101 and per[12] and per[17] and not per[7])
for i = 2, #all do assert(all[i - 1].gain >= all[i].gain) end
Suggest.For("all", ctx())
local n = 0
for _, line in ipairs(W.lines) do if line:find("could not be scored") then n = n + 1 end end
assert(n == 1)

-- Era/effect items use live stats once cached; unrolled suffix items the pool mean (rsMean) when known.
C_Item = { GetItemStats = function(link) if link == "item:140" then return { ITEM_MOD_AGILITY_SHORT = 25 } end end }
W.ns.Fire("EG_ITEMS_LOADED")
local glove = Suggest.For(10, ctx({ equipped = { [10] = { slot = 10, stats = { agi = 5 } } } }))
assert(glove[1].itemID == 140 and math.abs(glove[1].gain - W.ns.Score.Pct(20 * agiW, 5 * agiW, 20)) < 1e-9, "live stats")
C_Item = nil
local wrist = { [9] = { slot = 9, stats = { agi = 5 } } }
local rolled = Suggest.For(9, ctx({ equipped = wrist }))
assert(rolled[1].itemID == 141 and rolled[1].reason == nil, "unrolled suffix: the pool mean")

-- Hit past the cap (5% plus the DW white-hit share to 24% while leveling) counts nothing: the agility item wins.
local shoulder = { [3] = { slot = 3, stats = { agi = 1 } } }
assert(Suggest.For(3, ctx({ equipped = shoulder, totals = {} }))[1].itemID == 150, "uncapped: hit wins")
local capped = Suggest.For(3, ctx({ equipped = shoulder, totals = { hit = 240 } }))
assert(capped[1].itemID == 151 and #capped == 1)

-- Off hand: a protection warrior sees shields there, not one-handers; fury the reverse.
local function offhand(spec)
	local out = {}
	for _, r in ipairs(Suggest.For(17, ctx({ class = "WARRIOR", spec = spec, equipped = {} }))) do out[r.itemID] = true end
	return out
end
local p, f = offhand("prot"), offhand("fury")
assert(p[160] and not p[111] and f[111] and not f[160])

-- An unknown spec gives nothing rather than an error.
assert(#Suggest.For(5, ctx({ spec = "nope" })) == 0)

-- empty: a slot with nothing worn.
assert(Suggest.For(5, ctx({ equipped = {} }))[1].empty == true)

-- Live required level: the client's level above ours drops the row; 0 or 1 does not replace the quest's gate.
local clientLevel = {}
C_Item = { GetItemInfo = function(id) if clientLevel[id] then return "n", "l", 2, 20, clientLevel[id] end end }
clientLevel[100] = 1
W.ns.Fire("EG_ITEMS_LOADED")
local row = Suggest.For(5, ctx())[2]
assert(row.itemID == 100 and row.rl == 18)
clientLevel[103] = 20
W.ns.Fire("EG_ITEMS_LOADED")
assert(Suggest.For(5, ctx())[1].itemID == 103 and Suggest.For(5, ctx())[1].rl == 20, "client says 20: shown at 20")
local W2 = dofile(here .. "/wow.lua")(here .. "/..", { items = items, zones = zones, class = "ROGUE", level = 20, item = { GetItemInfo = function(id) if id == 100 then return "n", "l", 2, 20, 21 end end } })
W2.login()
for _, r in ipairs(W2.ns.Suggest.For(5, ctx())) do assert(r.itemID ~= 100, "client level 21 above 20: dropped") end

-- Stubs: no stats in the data; skipped until the client has stats and info, then scored (below green needs a quest).
local stubs = {
	[300] = { slot = 6, cls = 4, sub = 2, stub = true, lv = 18, src = { { t = "drop", zone = 1436 } } },
	[301] = { slot = 6, cls = 4, sub = 2, stub = true, lv = 19, src = { { t = "drop", zone = 1436 } } },
	[302] = { slot = 9, cls = 4, sub = 2, era = true, rl = 15, stats = {}, src = { { t = "quest", zone = 1436 } } },
	[303] = { slot = 9, cls = 4, sub = 2, era = true, rl = 2, stats = {}, src = { { t = "quest", zone = 1436 } } },
}
for id = 1, 95 do stubs[400 + id] = { slot = 7, cls = 4, sub = 2, stub = true, lv = 12 + id % 9, src = { { t = "drop", zone = 1436 } } } end
local loaded, requests, ticks, fired = {}, {}, {}, 0
local S = dofile(here .. "/wow.lua")(here .. "/..", {
	items = stubs, zones = zones, class = "ROGUE", level = 20,
	item = {
		GetItemStats = function(link) local id = tonumber(link:match("%d+")) if loaded[id] then return { ITEM_MOD_AGILITY_SHORT = 20 } end end,
		GetItemInfo = function(id) if loaded[id] then return "n", "l", loaded[id], 20, 15 end end,
		RequestLoadItemDataByID = function(id) requests[#requests + 1] = id end,
	},
	timer = { After = function(_, fn) ticks[#ticks + 1] = fn end },
})
S.login()
S.ns.On("EG_ITEMS_LOADED", function() fired = fired + 1 end)
local SS = S.ns.Suggest
local waist = { [6] = { slot = 6, stats = { agi = 2 } } }
assert(#SS.For(6, ctx({ equipped = waist })) == 0, "stub skipped before the client has it")
loaded[300], loaded[301] = 2, 1
S.ns.Fire("EG_ITEMS_LOADED")
fired = 0
local got = SS.For(6, ctx({ equipped = waist }))
assert(#got == 1 and got[1].itemID == 300 and got[1].rl == 15, "scored from live data; 301 is grey without a quest")

-- Warm: the level window (10 below to the player's level) of era/fx/stub items without live stats, 40 per tick.
SS.Warm()
assert(#requests == 40 and SS.Warming() and #ticks == 1, "first batch at once, the rest on the timer")
SS.Warm()
assert(#requests == 40, "no-op while running")
table.remove(ticks, 1)()
assert(#requests == 80)
table.remove(ticks, 1)()
assert(#requests == 96 and not SS.Warming() and #ticks == 0, "95 stub legs and item 302; 303 below the window, 300 and 301 loaded")
S.fire("ITEM_DATA_LOAD_RESULT", requests[1], true)
S.fire("ITEM_DATA_LOAD_RESULT", requests[2], true)
assert(#ticks == 1 and fired == 0, "one flush per tick")
table.remove(ticks, 1)()
assert(fired == 1)
S.fire("ITEM_DATA_LOAD_RESULT", 999999, true)
assert(#ticks == 0, "items we did not ask for are ignored")
SS.Load(777)
S.fire("ITEM_DATA_LOAD_RESULT", 777, false)
table.remove(ticks, 1)()
local askedFor = #requests
SS.Load(777)
assert(#requests == askedFor, "an item the client has no data for is not asked for again")

-- All: one cached table per generation, rows per slot; Top filters to the slot; prefs, items and quests clear it.
local all = SS.All()
assert(SS.All() == all and type(all[6]) == "table" and all[12] == all[11])
assert(#SS.Top(6, 5) == 1 and SS.Top(6, 5)[1].itemID == 300 and #SS.Top(6, 0) == 0 and #SS.Top(2, 3) == 0)
for _, event in ipairs({ "EG_PREFS_CHANGED", "EG_ITEMS_LOADED", "QUEST_TURNED_IN", "EG_BAGS_CHANGED", "EG_AH_SCANNED", "PLAYER_EQUIPMENT_CHANGED" }) do
	S.ns.Fire(event)
	assert(SS.All() ~= all, event)
	all = SS.All()
end

-- Zone: a new area under the same zone key keeps the list; another zone key clears it.
local zoneMap = C_Map
S.fire("ZONE_CHANGED_NEW_AREA")
assert(SS.All() == all, "same zone key: kept")
C_Map = { GetBestMapForUnit = function() return 1411 end }
S.fire("ZONE_CHANGED_NEW_AREA")
assert(SS.All() ~= all, "another zone key clears")
C_Map = zoneMap
S.fire("ZONE_CHANGED_NEW_AREA")
all = SS.All()

-- Bags: a burst of BAG_UPDATE_DELAYED is one look on the next frame; without a gear change it keeps the list.
local bagChanges = 0
S.ns.On("EG_BAGS_CHANGED", function() bagChanges = bagChanges + 1 end)
for _ = 1, 3 do S.fire("BAG_UPDATE_DELAYED") end
assert(#ticks == 1, "one look per frame")
table.remove(ticks, 1)()
all = SS.All()
bagChanges = 0
S.fire("BAG_UPDATE_DELAYED")
table.remove(ticks, 1)()
assert(SS.All() == all and bagChanges == 0, "no gear change: kept")

-- Ratings: COMBAT_RATING_UPDATE clears only when the hit, expertise or defense totals change; in combat it waits for
-- PLAYER_REGEN_ENABLED.
local hit = 10
GetCombatRating = function(index) return index == 6 and hit or 0 end
S.fire("PLAYER_EQUIPMENT_CHANGED")
all = SS.All()
S.fire("COMBAT_RATING_UPDATE")
assert(SS.All() == all, "same totals: kept")
hit = 20
InCombatLockdown = function() return true end
S.fire("COMBAT_RATING_UPDATE")
assert(SS.All() == all, "in combat: kept")
InCombatLockdown = nil
S.fire("PLAYER_REGEN_ENABLED")
assert(SS.All() ~= all, "out of combat: the changed hit clears")
all = SS.All()
S.fire("PLAYER_REGEN_ENABLED")
assert(SS.All() == all, "nothing pending: kept")
hit = 30
S.fire("COMBAT_RATING_UPDATE")
assert(SS.All() ~= all, "changed hit clears")
GetCombatRating = nil

-- Misses are remembered: two rebuilds ask the client about an unloaded id once; EG_ITEMS_LOADED asks again.
local lookups, realInfo = 0, C_Item.GetItemInfo
C_Item.GetItemInfo = function(id)
	if id == 405 then lookups = lookups + 1 end
	return realInfo(id)
end
S.ns.Fire("EG_ITEMS_LOADED")
SS.All()
S.fire("PLAYER_EQUIPMENT_CHANGED")
SS.All()
assert(lookups == 1, lookups)
S.ns.Fire("EG_ITEMS_LOADED")
SS.All()
assert(lookups == 2, lookups)
C_Item.GetItemInfo = realInfo

-- Context: skills from the client, lazy standing / done / onQuest; failing or secret calls count as false.
local Q = dofile(here .. "/wow.lua")(here .. "/..", {
	skillInfo = { GetSkillLineInfoByID = function(id) if id == 165 then return { skillID = 165, rank = 95 } end end },
	reputation = { GetFactionDataByID = function(id) if id == 72 then return { reaction = 6 } end end },
	questLog = { IsQuestFlaggedCompleted = function(id) return id == 7 end, IsOnQuest = function() return "secret" end },
})
Q.login()
issecretvalue = function(v) return v == "secret" end
local qc = Q.ns.Suggest.Context()
assert(qc.skills[165] == 95 and qc.skills[164] == false and qc.standing[72] == 6 and qc.standing[47] == false and qc.done[7] == true and qc.done[8] == false and qc.onQuest[7] == false)
-- count (bags and bank) and currency read 0 when the call fails, is missing or answers a secret.
C_Item.GetItemCount = function(id, bank) return bank and (id == 5 and 3 or id == 6 and "secret") or 0 end
C_CurrencyInfo = { GetCurrencyInfo = function(id) return id == 3469 and { quantity = 30 } or nil end }
qc = Q.ns.Suggest.Context()
assert(qc.count(5) == 3 and qc.count(6) == 0 and qc.count(7) == 0 and qc.currency(3469) == 30 and qc.currency(1) == 0)
C_CurrencyInfo = nil
assert(Q.ns.Suggest.Context().currency(3469) == 0, "no currency API")
issecretvalue = nil

-- Context level: own level plus prefs.ahead, at most 60; an explicit level wins; playerLevel stays.
assert(qc.level == 20 and qc.playerLevel == 20, "ahead 0")
Q.ns.db.prefs.ahead = 3
qc = Q.ns.Suggest.Context()
assert(qc.level == 23 and qc.playerLevel == 20 and Q.ns.Suggest.Context(25).level == 25, "ahead 3")
Q.level = 59
Q.ns.db.prefs.ahead = 5
qc = Q.ns.Suggest.Context()
assert(qc.level == 60 and qc.playerLevel == 59, "59 + 5 stops at 60")
Q.level = 60
assert(Q.ns.Suggest.Context().level == 60, "level 60: look-ahead does nothing")

-- Context zone: a dungeon's lower floor counts as its listed floor, a cave as its listed parent; unknown maps stay.
local map = C_Map
Q.ns.Zones = { [291] = { name = "Deadmines", cont = 1415, inst = true }, [1436] = { name = "Westfall", cont = 1415 } }
local function at(id) C_Map = { GetBestMapForUnit = function() return id end, GetMapGroupID = function(m) return (m == 291 or m == 292) and 7 or nil end,
	GetMapGroupMembersInfo = function() return { { mapID = 291 }, { mapID = 292 } } end, GetMapInfo = function(m) return { parentMapID = m == 1500 and 1436 or 0 } end } end
at(292)
assert(Q.ns.Suggest.Context().zone == 291 and Q.ns.Suggest.Context().cont == 1415, "Deadmines floor 2")
at(1500)
assert(Q.ns.Suggest.Context().zone == 1436, "a cave in Westfall")
at(9999)
assert(Q.ns.Suggest.Context().zone == 9999 and Q.ns.Suggest.Context().cont == nil, "unknown map")
C_Map = map

-- Effects, events, copies: the view carries itemID so Score.Fx finds the entry (ns.Items stays as it is); an event-only
-- item is hidden until events are allowed; a dupOf copy ranks right behind its sourced twin.
local fxItems = {
	[400] = { slot = 2, cls = 4, sub = 0, rl = 10, stats = { agi = 4 }, src = { { t = "quest", zone = 1436 } } },
	[401] = { slot = 2, cls = 4, sub = 0, rl = 10, stats = { agi = 6 }, src = { { t = "quest", zone = 1436 } } },
	[402] = { slot = 2, cls = 4, sub = 0, rl = 10, stats = { agi = 30 }, src = { { t = "drop", zone = 1436, evt = true } } },
	[403] = { slot = 2, cls = 4, sub = 0, rl = 10, stats = { agi = 9 }, dupOf = 404, src = { { t = "world" } } },
	[404] = { slot = 2, cls = 4, sub = 0, rl = 10, stats = { agi = 8 }, src = { { t = "drop", zone = 1436 } } },
}
local X = dofile(here .. "/wow.lua")(here .. "/..", { items = fxItems, zones = zones, class = "ROGUE", level = 20 })
X.login()
X.ns.Effects, X.ns.FxLeft = { [400] = { { k = "stat", s = "agi", v = 5, up = 1, n = "Quick" } } }, {}
local neck = X.ns.Suggest.For(2, ctx())
assert(ids(neck) == "400,404,403,401", ids(neck))
assert(fxItems[400].itemID == nil and math.abs(neck[1].gain - X.ns.Score.Pct(9 * agiW, 0, 20)) < 1e-9, "4 agi + 5 from the effect")
neck = X.ns.Suggest.For(2, ctx({ prefs = { src = { event = "normal" }, maxEffort = 5, onlyZone = false } }))
assert(neck[1].itemID == 402 and neck[1].src.t == "drop", "events allowed")

-- The full data: Suggest.All() for a level 30 Ret paladin with nothing worn.
local full = {}
assert(loadfile(here .. "/../Data/Items.lua"))("GearHerald", full)
local zonesFull = {}
assert(loadfile(here .. "/../Data/Zones.lua"))("GearHerald", zonesFull)
local F = dofile(here .. "/wow.lua")(here .. "/..", { items = full.Items, zones = zonesFull.Zones, class = "PALADIN", level = 30, points = { 0, 0, 20 } })
F.login()
local t0 = os.clock()
F.ns.Suggest.All()
local cold = (os.clock() - t0) * 1000
F.fire("PLAYER_EQUIPMENT_CHANGED")
t0 = os.clock()
local rows = F.ns.Suggest.All()
local ms = (os.clock() - t0) * 1000
io.stdout:write(string.format("suggest_spec: Suggest.All() on the full Items.lua: %.0f ms (first call with the class index %.0f ms)\n", ms, cold))
assert(#rows[5] > 0 and ms < 500, ms)

-- Paired slots: a ring worn in one finger slot is never offered for the other.
local M = dofile(here .. "/wow.lua")(here .. "/..", { items = full.Items, zones = zonesFull.Zones, class = "MAGE", level = 30 })
M.login()
local rings = { [11] = { itemID = 6750, slot = 11, stats = { int = 5, sp = 6 } }, [12] = { itemID = 1, slot = 11, stats = { int = 1 } } }
local mage = ctx({ class = "MAGE", spec = "fire", level = 30, playerLevel = 30, equipped = rings })
for _, s in ipairs({ 11, 12 }) do
	for _, r in ipairs(M.ns.Suggest.For(s, mage)) do assert(r.itemID ~= 6750, "worn ring offered for slot " .. s) end
end
rings[11] = nil
local offered
for _, r in ipairs(M.ns.Suggest.For(12, mage)) do offered = offered or r.itemID == 6750 end
assert(offered, "not worn: offered")

-- Class-quest chain: Rage of the Storm (280604, level 30, chain to 43) is listed for an Enhancement shaman at 32.
local SH = dofile(here .. "/wow.lua")(here .. "/..", { items = full.Items, zones = zonesFull.Zones, class = "SHAMAN", level = 32 })
SH.login()
local weak = { [16] = { slot = 17, cls = 2, sub = 5, stats = {}, dps = 5, spd = 3.5 } }
local storm
for _, r in ipairs(SH.ns.Suggest.For(16, ctx({ class = "SHAMAN", spec = "enh", level = 32, playerLevel = 32, zone = nil, cont = nil, equipped = weak }))) do storm = storm or r.itemID == 280604 and r end
assert(storm and storm.src.id == 96016, "Rage of the Storm listed from the Alliance quest")

-- Hunters at 20, 30 and 40 with nothing worn: the ranged list holds bows, guns and crossbows only; the top 5 main-hand
-- rows all carry stats (a statless 2H axe ranked #2 at 30 on its Rend proc).
local HU = dofile(here .. "/wow.lua")(here .. "/..", { items = full.Items, zones = zonesFull.Zones, class = "HUNTER", level = 40, effects = true })
HU.login()
for _, L in ipairs({ 20, 30, 40 }) do
	local hc = ctx({ class = "HUNTER", spec = "bm", level = L, playerLevel = L, zone = nil, cont = nil, equipped = {} })
	for _, r in ipairs(HU.ns.Suggest.For(18, hc)) do
		local it = full.Items[r.itemID]
		assert(it.slot ~= 25 and (it.sub == 2 or it.sub == 3 or it.sub == 18), "hunter ranged L" .. L .. ": " .. r.itemID)
	end
	for i, r in ipairs(HU.ns.Suggest.For(16, hc)) do
		if i > 5 then break end
		local stats = full.Items[r.itemID].stats or {}
		assert(next(stats) or full.Items[r.itemID].rs, "hunter main hand L" .. L .. ": statless " .. r.itemID)
	end
end

-- Fury with the sim kits' one-hand pairs worn (tools/simval L30-L60 baselines): a 2H gains more than a one-hander only
-- when it beats that one-hander plus the worn off hand by Gear Herald's own values. At 40 and 50 the sim scores
-- Fiery War Axe (870) and Taran Icebreaker (2915) below that pair and Bloodrazor (809) +17 DPS: a one-hander leads.
-- With nothing worn each hand is scored against an empty slot and a 2H leads, as a fresh character's lists show.
local WA = dofile(here .. "/wow.lua")(here .. "/..", { items = full.Items, zones = zonesFull.Zones, class = "WARRIOR", level = 40, effects = true })
WA.login()
local function entry(id)
	local e = { itemID = id }
	for k, v in pairs(full.Items[id]) do e[k] = v end
	return e
end
local FURY_PAIRS = { [30] = { 6220, 4446 }, [40] = { 282550, 11856 }, [50] = { 282010, 17738 }, [60] = { 287045, 12797 } }
for L, pair in pairs(FURY_PAIRS) do
	local equipped = { [16] = entry(pair[1]), [17] = entry(pair[2]) }
	local st = WA.ns.Score.Build({ class = "WARRIOR", spec = "fury", level = L, equipped = equipped, totals = {} })
	local list = WA.ns.Suggest.For(16, ctx({ class = "WARRIOR", spec = "fury", level = L, playerLevel = L, zone = nil, cont = nil, equipped = equipped, totals = {} }))
	local oh = st.wornValue[17]
	for _, two in ipairs(list) do
		if full.Items[two.itemID].slot == 17 then
			local v2 = WA.ns.Score.Value(entry(two.itemID), st, 16)
			for _, one in ipairs(list) do
				local v1 = full.Items[one.itemID].slot ~= 17 and WA.ns.Score.Value(entry(one.itemID), st, 16)
				assert(not v1 or two.gain <= one.gain or v2 > v1 + oh, ("fury L%d: 2H %d over %d + worn off hand"):format(L, two.itemID, one.itemID))
			end
		end
	end
	if L == 40 or L == 50 then assert(full.Items[list[1].itemID].slot ~= 17, ("fury L%d: #1 main hand %d is a 2H"):format(L, list[1].itemID)) end
	if L == 50 then assert(list[2].itemID == 809 or list[1].itemID == 809 or list[3].itemID == 809, "fury L50: Bloodrazor in the top 3") end
end

-- Physical specs at 30-60 with nothing worn: the #1 main hand is never a caster weapon
-- (spell power or Intellect, no Strength, Agility, attack power, crit or hit: Fist of Cenarius 21188, sp and crit on a 3.5 s
-- mace, sims +50 for arms at 60). Kindling Stave (11750) led the feral cat list at 50 on
-- Ignition, a spell-cast proc a cat never fires; the sim scores it -0.5 DPS and Taran Icebreaker (2915) +16.8.
local DR = dofile(here .. "/wow.lua")(here .. "/..", { items = full.Items, zones = zonesFull.Zones, class = "DRUID", level = 50, effects = true })
DR.login()
local PHYSICAL = { WARRIOR = { WA, { "arms", "fury" } }, DRUID = { DR, { "feralcat", "feralbear" } } }
for class, kit in pairs(PHYSICAL) do
	local E, keys = kit[1], kit[2]
	for _, key in ipairs(keys) do
		for _, L in ipairs({ 30, 40, 50, 60 }) do
			local top = E.ns.Suggest.For(16, ctx({ class = class, spec = key, level = L, playerLevel = L, zone = nil, cont = nil, equipped = {}, totals = {} }))[1]
			local s = full.Items[top.itemID].stats or {}
			assert(s.str or s.agi or s.ap or s.crit or s.hit or not (s.sp or s.int), ("%s/%s L%d: caster weapon %d is the #1 main hand"):format(class, key, L, top.itemID))
		end
	end
end
local cat = ctx({ class = "DRUID", spec = "feralcat", level = 50, playerLevel = 50, zone = nil, cont = nil, equipped = {}, totals = {} })
for i, r in ipairs(DR.ns.Suggest.For(16, cat)) do if i <= 3 then assert(r.itemID ~= 11750, "feral cat L50: Kindling Stave in the top 3") end end

-- Copies of one item: every carried and banked roll is judged, the best is the row; a data row beside them only for a
-- random-suffix item whose owned rolls are no upgrade. 600 ring and 602 chest roll; 601 ring and 603 chest do not.
local WORLD = { { t = "world" } }
local C = dofile(here .. "/wow.lua")(here .. "/..", { class = "ROGUE", level = 20, zones = zones, items = {
	[600] = { slot = 11, cls = 4, sub = 0, rl = 10, rs = true, stats = {}, rsMean = { agi = 6 }, src = WORLD },
	[601] = { slot = 11, cls = 4, sub = 0, rl = 10, stats = { agi = 6 }, src = WORLD },
	[602] = { slot = 5, cls = 4, sub = 2, rl = 10, rs = true, stats = {}, rsMean = { agi = 9 }, src = WORLD },
	[603] = { slot = 5, cls = 4, sub = 2, rl = 10, stats = { agi = 9 }, src = WORLD },
} })
C.login()
local function roll(id, agi) return { itemID = id, link = id .. ":" .. agi, slot = id < 602 and 11 or 5, cls = 4, sub = id < 602 and 0 or 2, rl = 10, stats = { agi = agi } } end
local function shown(slot, equipped, bags, bank, p)
	local out = {}
	for i, r in ipairs(C.ns.Suggest.For(slot, ctx({ equipped = equipped, bags = bags, bank = bank or {}, prefs = p }))) do out[i] = r.src.t .. " " .. (r.link or r.itemID) .. " @" .. r.slot end
	return table.concat(out, ", ")
end
local plain = { [5] = { slot = 5, stats = { agi = 5 } }, [11] = { slot = 11, stats = { agi = 30 } }, [12] = { slot = 11, stats = { agi = 2 } } }
local function hasRow(list, text) return (", " .. list .. ","):find(", " .. text .. ",", 1, true) ~= nil end
for _, bags in ipairs({ { roll(602, 1), roll(602, 20) }, { roll(602, 20), roll(602, 1) } }) do
	assert(shown(5, plain, bags) == "bag 602:20 @5, world 603 @5", "the better roll in either order: " .. shown(5, plain, bags))
end
assert(shown(5, plain, { roll(602, 12) }, { roll(602, 20) }) == "bank 602:20 @5, world 603 @5", "the better roll is banked")
assert(shown(5, plain, { roll(602, 20) }, { roll(602, 20) }) == "bag 602:20 @5, world 603 @5", "a tie: the bags")
assert(hasRow(shown(5, plain, { roll(602, 1) }), "world 602 @5"), "only a bad roll owned: another roll may be better")
assert(shown(5, plain, { roll(603, 1) }) == "world 602 @5", "no random suffix: owned, so no data row")
assert(not shown(5, plain, {}, { roll(602, 20) }, { src = { bank = "never" }, maxEffort = 5 }):find("602"), "an owned upgrade hidden by the settings gets no data row")
local ringed = { [11] = { itemID = 600, slot = 11, stats = { agi = 2 } }, [12] = { slot = 11, stats = { agi = 30 } } }
assert(hasRow(shown(11, ringed, { roll(600, 20) }), "bag 600:20 @11"), "a better roll of the worn ring")
assert(not shown(11, ringed, { roll(600, 2) }):find("bag"), "the same roll as the worn ring")
local good = { [11] = { itemID = 600, slot = 11, stats = { agi = 20 } }, [12] = { slot = 11, stats = { agi = 1 } } }
assert(not shown(11, good, { roll(600, 20) }):find("bag"), "an identical second copy is never offered, also for the weak slot")
good[11] = { itemID = 601, slot = 11, stats = { agi = 6 } }
assert(not shown(11, good, {}):find("601"), "a worn ring without a random suffix: no data row")
good[11] = { itemID = 600, slot = 11, stats = { agi = 6 }, rsMean = { agi = 6 } }
assert(not shown(11, good, {}):find("600"), "a worn link without a roll is the data row")

-- Plate before 40: a look-ahead row carries the level it is worn from, not its own required level.
local PL = dofile(here .. "/wow.lua")(here .. "/..", { class = "WARRIOR", level = 38, items = { [610] = { slot = 8, cls = 4, sub = 4, rl = 30, stats = { str = 20 }, src = WORLD } } })
PL.login()
local plate = PL.ns.Suggest.For(8, ctx({ class = "WARRIOR", spec = "arms", level = 40, playerLevel = 38, equipped = {}, bags = { { itemID = 610, slot = 8, cls = 4, sub = 4, rl = 30, stats = { str = 20 } } } }))[1]
assert(plate.src.t == "bag" and plate.rl == 40 and plate.future == 40, "plate is worn from 40")

-- Bank cap: only gear counts, so 250 stacks of junk hide nothing.
local bankGear, wasContainer, wasItem = { [6] = {} }, C_Container, C_Item
for i = 1, 250 do bankGear[6][i] = "junk" end
bankGear[6][251] = "gear"
C_Container = { GetContainerNumSlots = function(bag) return bankGear[bag] and #bankGear[bag] or 0 end, GetContainerItemLink = function(bag, i) return bankGear[bag][i] end }
C_Item = { GetItemInfoInstant = function(link) return 1, "", "", link == "gear" and "INVTYPE_CHEST" or "" end }
C.fire("BANKFRAME_OPENED")
assert(#C.ns.Char().bank == 1 and C.ns.Char().bank[1] == "gear", "junk is not saved")
C.fire("BANKFRAME_CLOSED")
C_Container, C_Item = wasContainer, wasItem

-- The quest log clears the list: taking a quest makes it easier, dropping it the reverse.
for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED" }) do
	local was = C.ns.Suggest.All()
	assert(C.ns.Suggest.All() == was)
	C.fire(event, 1)
	assert(C.ns.Suggest.All() ~= was, event)
end

io.stdout:write("suggest_spec: all checks passed\n")
