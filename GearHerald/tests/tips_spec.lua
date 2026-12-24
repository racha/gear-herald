-- Herald Tips engine: kinds, pick (per slot, Casual filter, dungeons by zone, order), state (told, seen, gone, muted,
-- tracked), triggers (rate limit, blocked and pended, Casual level rule, bracket, zone fit and once per zone, ready,
-- deaths, leaving a dungeon, outgrown, switches off), how long an item lasts, chat text, Track.
-- lua tests/tips_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local clock, timers = 1000000, {}
local combat, instance, taxi, dead = false, false, false, false
function time() return clock end
function InCombatLockdown() return combat end
function IsInInstance() return instance end
function UnitOnTaxi() return taxi end
function UnitIsDeadOrGhost() return dead end
function GetMoneyString(c) return c .. "c" end
local item = {
	GetItemInfo = function(id) return "Item " .. id, "[Item " .. id .. "]", 3 end,
	RequestLoadItemDataByID = function() end, GetItemIconByID = function() return 1 end,
}
local zones = {
	[1436] = { name = "Westfall", cont = 1415, min = 10, max = 26 },
	[1431] = { name = "Duskwood", cont = 1415, min = 30, max = 40 },
	[1429] = { name = "Elwynn Forest", cont = 1415, min = 5, max = 12 },
	[291] = { name = "The Deadmines", cont = 1415, inst = true, min = 25, max = 30, ent = { 1436, 42, 71 } },
	[310] = { name = "Shadowfang Keep", cont = 1415, inst = true, min = 20, max = 28, ent = { 1421, 44, 67 } },
	[226] = { name = "Gnomeregan", cont = 1415, inst = true, min = 27, max = 38, ent = { 1426, 24, 39 } },
	[166] = { name = "Naxxramas", cont = 1415, inst = true, raid = true, min = 60, max = 60 },
}
local W = dofile(here .. "/wow.lua")(here .. "/..", {
	item = item, zones = zones, zone = 1436, level = 25,
	timer = { After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end },
})
local zoneNow = 1436
C_Map = { GetBestMapForUnit = function() return zoneNow end }
local ns = W.ns
ns.Quests = { [100] = { n = "The Defias Brotherhood" }, [101] = { n = "Red Silk Bandanas" } }
ns.Npcs = { [200] = { n = "Edwin VanCleef" }, [300] = { n = "Gina MacGregor" } }
for _, file in ipairs({ "Track.lua", "Tips.lua" }) do assert(loadfile(here .. "/../" .. file))("GearHerald", ns) end
W.login()
ns.db.guide, ns.db.tipsIntro = { done = true }, { done = true }
local Tips = ns.Tips
local SLOT_NAMES = { "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands", [16] = "Main Hand", [17] = "Off Hand" }
ns.CharPage = { SlotName = function(slot) return SLOT_NAMES[slot] or tostring(slot) end }

-- Runs every timer due by now (and those they add), earliest first.
local function tick()
	for _ = 1, 1000 do
		local at
		for i, t in ipairs(timers) do if t.at <= clock and (not at or t.at < timers[at].at) then at = i end end
		if not at then return end
		table.remove(timers, at).fn()
	end
	error("timer loop")
end
-- In half-second steps, so a timer set while waiting runs inside the wait.
local function wait(s)
	local stop = clock + s
	while clock < stop do
		clock = math.min(stop, clock + 0.5)
		tick()
	end
end

local function row(id, slot, gain, src, more)
	local r = { itemID = id, slot = slot, gain = gain, effort = 1, rl = 25, src = src }
	for k, v in pairs(more or {}) do r[k] = v end
	return r
end
local BAG, BANK = { t = "bag" }, { t = "bank" }
local function quest(id, zone, more)
	local s = { t = "quest", id = id or 100, zone = zone or 1436 }
	for k, v in pairs(more or {}) do s[k] = v end
	return s
end
local function drop(zone) return { t = "drop", id = 200, zone = zone or 291, inst = true, boss = true } end
local ctx = { playerLevel = 25, money = 1000, now = clock }

-- Kinds.
assert(Tips.Kind(row(1, 1, 5, BAG), ctx) == "now" and Tips.Kind(row(1, 1, 5, BANK), ctx) == "now")
assert(Tips.Kind(row(1, 1, 5, quest(), { effort = 3 }), ctx) == "quest" and Tips.Kind(row(1, 1, 5, quest(), { effort = 4 }), ctx) == nil, "quest: Easy or Moderate")
assert(Tips.Kind(row(1, 1, 5, { t = "vendor", id = 300, cost = 500 }), ctx) == "buy" and Tips.Kind(row(1, 1, 5, { t = "vendor", id = 300 }), ctx) == "buy")
assert(Tips.Kind(row(1, 1, 5, { t = "vendor", id = 300, cost = 2000 }), ctx) == nil, "vendor over money")
assert(Tips.Kind(row(1, 1, 5, { t = "ah", cost = 5, seen = clock - 100 }), ctx) == "buy")
assert(Tips.Kind(row(1, 1, 5, { t = "ah", cost = 5, seen = clock - 13 * 3600 }), ctx) == nil, "AH seen 13 h ago")
assert(Tips.Kind(row(1, 1, 5, drop(291)), ctx) == "dungeon", "level == min")
assert(Tips.Kind(row(1, 1, 5, drop(226)), ctx) == nil, "level < min")
assert(Tips.Kind(row(1, 1, 5, drop(166)), ctx) == nil, "raid")
assert(Tips.Kind(row(1, 1, 5, { t = "drop", id = 9, zone = 1436 }), ctx) == nil and Tips.Kind(row(1, 1, 5, { t = "craft", prof = 164 }), ctx) == nil, "world, craft")

-- Pick.
local prefs = { tips = "casual", tipNow = true, tipDungeon = true, tipQuest = true, tipBuy = true }
local function keys(list)
	local out = {}
	for i, t in ipairs(list) do out[i] = t.key end
	return table.concat(out, " ")
end
assert(#Tips.Pick({ [1] = { row(1, 1, 50, BAG) } }, {}, ctx, { tips = "off" }, {}) == 0, "off: nothing")
local now = {
	[1] = { row(11, 1, 40, quest()), row(12, 1, 20, BAG) },
	[5] = { row(51, 5, 6, quest()), row(52, 5, 30, { t = "drop", id = 9, zone = 1436 }) },
	[7] = { row(71, 7, 0, quest(), { empty = true }) },
	[8] = { row(81, 8, 30, quest(), { future = 27 }), row(82, 8, 15, { t = "vendor", id = 300, cost = 100, zone = 1436 }) },
	[11] = { row(111, 12, 25, BAG) }, [12] = nil,
}
now[12] = now[11]
local list = Tips.Pick(now, {}, ctx, prefs, {})
assert(keys(list) == "now:111 now:12 quest:71 buy:82", keys(list))
assert(list[1].row.slot == 12, "a ring on slot 12 from the shared list")
list = Tips.Pick(now, {}, ctx, { tips = "detailed" }, {})
assert(keys(list) == "now:111 now:12 quest:71 quest:51 buy:82", "Detailed keeps the +6% quest: " .. keys(list))
local items = ns.Items
ns.Items = { [131] = { stats = {} }, [132] = { stats = { sta = 3 } } }
list = Tips.Pick({ [13] = { row(131, 13, 0, quest(), { empty = true }), row(132, 13, 0, quest(), { empty = true }) } }, {}, ctx, prefs, {})
assert(keys(list) == "quest:132", "a stat-less trinket (Satchel of Potions) is never tipped: " .. keys(list))
ns.Items = items
-- An owned upgrade is found under any number of others; the scan limit counts only what could be a tip.
do
	local many = {}
	for i = 1, 12 do many[i] = row(600 + i, 1, 90 - i, { t = "drop", id = 9, zone = 1436 }) end
	many[13] = row(650, 1, 40, quest())
	assert(keys(Tips.Pick({ [1] = many }, {}, ctx, prefs, {})) == "quest:650", "world drops do not use up the scan")
	for i = 1, 12 do many[13 + i] = row(660 + i, 1, 30, quest()) end
	many[#many + 1] = row(690, 1, 20, BAG)
	assert(keys(Tips.Pick({ [1] = many }, {}, ctx, prefs, {})) == "now:690", "the bag upgrade under them all")
end

-- Dungeons from the look-ahead rows, grouped by zone: Casual needs two, Detailed one; bracket first.
local ahead = {
	[1] = { row(13, 1, 30, drop(291)) }, [3] = { row(31, 3, 20, drop(291)) }, [9] = { row(91, 9, 12, drop(310)) },
	[10] = { row(101, 10, 40, drop(166)) }, [6] = { row(61, 6, 40, drop(226)) },
}
list = Tips.Pick({}, ahead, ctx, prefs, {})
assert(keys(list) == "dungeon:291", keys(list))
assert(list[1].bracket == true and #list[1].rows == 2 and list[1].rows[1].itemID == 13 and list[1].name == "The Deadmines")
list = Tips.Pick({}, ahead, ctx, { tips = "detailed" }, {})
assert(keys(list) == "dungeon:291 dungeon:310", keys(list))
assert(keys(Tips.Pick({}, ahead, ctx, { tips = "detailed" }, { ["dungeon:291"] = "gone" })) == "dungeon:310", "a dismissed dungeon stays gone")
list = Tips.Pick({}, ahead, ctx, prefs, { ["dungeon:291:31"] = "gone" })
assert(#list == 0, "a dismissed row leaves one: under Casual's two")
-- Order and state: muted kinds, gone keys; new / unseen / tracked.
list = Tips.Pick(now, ahead, ctx, prefs, { ["buy:82"] = "gone", ["now:111"] = "seen", ["quest:71"] = "told" })
assert(keys(list) == "now:111 now:12 dungeon:291 quest:71", keys(list))
assert(list[2].new and list[2].unseen and not list[1].new and not list[1].unseen and not list[4].new and list[4].unseen)
list = Tips.Pick(now, ahead, ctx, { tips = "casual", tipNow = false, tipDungeon = false }, {})
assert(keys(list) == "quest:71 quest:11 buy:82", "muted kinds: " .. keys(list))

-- One slot counts for every dungeon with an upgrade for it; an outgrown one only as the slot's best.
do
	local zones = ns.Zones
	ns.Zones = setmetatable({ [901] = { name = "A", inst = true, min = 20, max = 30 }, [902] = { name = "B", inst = true, min = 20, max = 30 }, [903] = { name = "Old", inst = true, min = 10, max = 18 } }, { __index = zones })
	local rows = { [16] = { row(1, 16, 30, drop(901)), row(2, 16, 22, drop(902)), row(3, 16, 21, drop(902)), row(4, 16, 18, drop(903)) }, [1] = { row(5, 1, 25, drop(901)), row(6, 1, 20, drop(902)) }, [5] = { row(7, 5, 40, drop(903)) } }
	local got = {}
	for _, t in ipairs(Tips.Pick({}, rows, ctx, { tips = "detailed" }, {})) do for _, r in ipairs(t.rows) do got[#got + 1] = t.name .. r.itemID end end
	table.sort(got)
	assert(table.concat(got, " ") == "A1 A5 B2 B6 Old7", table.concat(got, " "))
	ns.Zones = zones
end

-- The view's rows: a header per kind (one per dungeon) with its count, a card per row; Off and empty states.
local viewNs = { On = function() end }
assert(loadfile(here .. "/../UI/Tips.lua"))("GearHerald", viewNs)
local CharTips = viewNs.CharTips
local view = CharTips.Rows({ tips = Tips.Pick(now, ahead, ctx, prefs, {}), mode = "casual", ready = true })
local shape = {}
for i, v in ipairs(view) do shape[i] = v.kind == "group" and v.title .. " (" .. v.sub .. ")" or v.key end
assert(table.concat(shape, ", ") == "Now (2 tips), now:111, now:12, The Deadmines (Dungeon \194\183 Lv 25\226\128\14730 \194\183 2 upgrades), dungeon:291:13, dungeon:291:31, Quest chain (1 tip), quest:71, Vendor & Auction House (1 tip), buy:82", table.concat(shape, ", "))
local function emptyRow(mode, ready) return CharTips.Rows({ tips = {}, mode = mode, ready = ready })[1] end
assert(emptyRow("off", true).off and emptyRow("casual", false).loading and not emptyRow("casual", true).loading)

-- Collapsed groups: the cards go, the header's count and dismiss keys stay whole.
do
	local function rowsWith(collapsed) return CharTips.Rows({ tips = Tips.Pick(now, ahead, ctx, prefs, {}), mode = "casual", ready = true, collapsed = collapsed }) end
	local function ids(rows)
		local out = {}
		for i, e in ipairs(rows) do out[i] = e.kind == "group" and (e.collapsed and "+" or "-") .. e.id or e.key end
		return table.concat(out, " ")
	end
	local some = rowsWith({ now = true, ["dungeon:291"] = true })
	assert(ids(some) == "+now +dungeon:291 -quest quest:71 -buy buy:82", ids(some))
	assert(some[1].sub == "2 tips" and table.concat(some[1].keys, " ") == "now:111 now:12", "count and keys of the hidden cards")
	assert(some[2].sub:find("2 upgrades", 1, true) and table.concat(some[2].keys, " ") == "dungeon:291")
	local all = rowsWith({ now = true, ["dungeon:291"] = true, quest = true, buy = true })
	assert(ids(all) == "+now +dungeon:291 +quest +buy", ids(all))

	-- Which header is pinned: two groups of three cards, then all collapsed (26 px headers, 2 px apart, 6 px on top).
	local function pinned(heads, scroll)
		local e, push = CharTips.Sticky(heads, scroll)
		return (e or "none") .. " " .. push
	end
	local open = { { e = "a", top = 6 }, { e = "b", top = 160 } }
	assert(pinned(open, 0) == "none 0" and pinned(open, 6) == "none 0", "the real header is fully visible")
	assert(pinned(open, 6.0001) == "none 0", "a rounding error pins nothing")
	assert(pinned(open, 80) == "a 0" and pinned(open, 134) == "a 0", "mid-group")
	assert(pinned(open, 144) == "a 10" and pinned(open, 159) == "a 25", "the next header pushes it out")
	assert(pinned(open, 160) == "none 0" and pinned(open, 200) == "b 0", "then takes its place")
	local shut = { { e = "a", top = 6 }, { e = "b", top = 34 }, { e = "c", top = 62 } }
	assert(pinned(shut, 0) == "none 0" and pinned(shut, 18) == "a 10" and pinned(shut, 34) == "none 0" and pinned(shut, 40) == "b 4", "all collapsed")
	assert(pinned({}, 50) == "none 0", "no groups")
end

-- Until and Lasting.
local Score, Suggest = ns.Score, ns.Suggest
local saved = { FromLink = Score.FromLink, Equipped = Score.Equipped, For = Suggest.For, All = Suggest.All }
local tops = {}
Score.FromLink = function(link) return { itemID = tonumber(link:match("item:(%d+)")), slot = 1 } end
Score.Equipped = function() return {} end
Suggest.For = function(_, c) return tops[c.playerLevel] or {} end
-- The fixture's gains are set around a 10% bar; the default bar (15%) is checked after.
ns.db.prefs.tipReplace = 10
local r = row(7, 1, 20, quest(), { rl = 25 })
tops = { [27] = { { itemID = 7, gain = 50 } }, [29] = { { itemID = 8, gain = 9, rl = 29 } }, [31] = { { itemID = 9, gain = 12, rl = 31 } } }
assert(Tips.Until(r, { playerLevel = 25 }) == 31, "the first level with a 10% row, not the item itself")
-- An item wearable now that wins only from a later weight bracket is today's upgrade, not what replaces this one.
tops = { [30] = { { itemID = 8, gain = 15, rl = 22 } } }
assert(Tips.Until(r, { playerLevel = 25 }) == nil, "already wearable: not counted")
tops = { [30] = { { itemID = 8, gain = 15, rl = 25 }, { itemID = 9, gain = 11, rl = 30 } } }
assert(Tips.Until(r, { playerLevel = 25 }) == 30, "the newly unlocked row under it counts")
tops = { [30] = { { itemID = 8, gain = 15, rl = 22 }, { itemID = 9, gain = 9, rl = 30 } } }
assert(Tips.Until(r, { playerLevel = 25 }) == nil, "rows under REPLACE stop the scan")
tops = { [26] = { { itemID = 9, gain = 10, rl = 26 } } }
assert(Tips.Until(r, { playerLevel = 25 }) == 26, "one level apart: wear + 1")
tops = {}
assert(Tips.Until(r, { playerLevel = 25 }) == nil, "lasts past the horizon")
assert(Tips.Until(row(7, 1, 20, quest(), { rl = 58 }), { playerLevel = 25 }) == false, "58+: nothing to say")
-- A quest chain counts once its top quest is in reach (top - 2), not from its pickup level.
tops = { [26] = { { itemID = 9, gain = 30, rl = 26, src = { t = "quest", lvl = 26, qlvl = 34 } } }, [32] = { { itemID = 9, gain = 30, rl = 26, src = { t = "quest", lvl = 26, qlvl = 34 } } } }
assert(Tips.Until(r, { playerLevel = 25 }) == 32, "a level 34 chain picked up at 26 counts at 32")
tops = { [27] = { { itemID = 8, gain = 15, rl = 27 } }, [29] = { { itemID = 9, gain = 25, rl = 29 } } }
assert(Tips.Until(r, { playerLevel = 25 }) == 27, "10% bar: +15% ends it")
ns.db.prefs.tipReplace = 20
assert(Tips.Until(r, { playerLevel = 25 }) == 29, "20% bar: +15% does not, +25% does")
ns.db.prefs.tipReplace = nil
assert(Tips.Until(r, { playerLevel = 25 }) == 27 and Tips.REPLACE == 15 and ns.DEFAULT_PREFS.tipReplace == 15, "default bar 15%: +15% ends it")
local L = Tips.Lasting
assert(L(28, 25, "casual") == "a quick upgrade" and L(30, 25, "casual") == "a good upgrade for a few levels")
assert(L(34, 25, "casual") == "a decent upgrade that will last for quite a bit" and L(nil, 25, "casual") == L(34, 25, "casual") and L(false, 25, "casual") == "a quick upgrade")
assert(L(31, 25, "detailed") == "good until ~L31" and L(nil, 25, "detailed") == "good for 12+ levels" and L(false, 25, "detailed") == nil)
assert(L(31, 29, "detailed", 29, 25) == "from level 29")

-- The live list: Suggest stubbed with the rows above; the refresh runs one job per timer.
local NOW, AHEAD = {}, {}
Suggest.All = function() return NOW end
Suggest.For = function(slot) return AHEAD[slot] or {} end
local alerts = {}
ns.On("EG_TIPS_ALERT", function(n, reason) alerts[#alerts + 1] = reason .. ":" .. n end)
local function lines() return table.concat(W.lines, "\n") end
local function said(text) return lines():find(text, 1, true) ~= nil end
local function clear() W.lines, alerts = {}, {} end
local function refresh()
	Tips.Refresh()
	tick()
end

ns.db.prefs.tips = "casual"
NOW = { [1] = { row(11, 1, 40, quest(100, 1436, { chain = 3 })) }, [8] = { row(82, 8, 15, { t = "vendor", id = 300, cost = 100, zone = 1436 }) } }
refresh()
local total, new = Tips.Count()
assert(total == 2 and new == 2 and select(2, Tips.List()) == true)

-- Before the Herald Tips setup is done nothing is said or pended; the Tips view still lists them.
ns.db.tipsIntro = nil
Tips.Check("login")
W.fire("PLAYER_LEVEL_UP", 25)
wait(20)
assert(#alerts == 0 and #W.lines == 0 and #(Tips.List()) == 2, "setup not done: silent")
ns.db.tipsIntro = { done = true }
W.fire("PLAYER_REGEN_ENABLED")
wait(5)
assert(#alerts == 0, "nothing pended for after the setup")

-- Casual login: one line, the headline tip, its template exactly.
W.fire("PLAYER_ENTERING_WORLD")
wait(20)
assert(#alerts == 1 and alerts[1] == "login:2", table.concat(alerts, ","))
assert(W.lines[#W.lines]:find("Hey! There is an easy upgrade for your head ahead of you: start the quest chain The Defias Brotherhood in Westfall to get [Item 11], a decent upgrade that will last for quite a bit. |cffffd100|Haddon:GearHerald:track:11:1|h[Track]|h|r (+1 more, press C)", 1, true), W.lines[#W.lines])
assert(ns.Char().tips.state["quest:11"] == "told" and ns.Char().tips.level == 25 and ns.Char().tips.last == clock)
total, new = Tips.Count()
assert(total == 2 and new == 2, "told is not seen yet")
Tips.Seen()
total, new = Tips.Count()
assert(total == 2 and new == 0, "seen in the view")

-- Casual levels: 26, 27 silent (rule and nothing new), 28 announces a new tip; level 25->26 under 300 s pends.
clear()
NOW[5] = { row(51, 5, 20, BAG) }
refresh()
wait(400)
W.level = 26
W.fire("PLAYER_LEVEL_UP", 26)
wait(5)
assert(#alerts == 0, "one level since the last tip: silent")
W.level = 27
W.fire("PLAYER_LEVEL_UP", 27)
wait(5)
assert(#alerts == 0, "two levels: silent")
W.level = 28
W.fire("PLAYER_LEVEL_UP", 28)
wait(5)
assert(alerts[1] == "level:1" and said("[Item 51] in your bags is a +20% upgrade for your chest. Equip it! Press C for your tips."), lines())
assert(ns.Char().tips.level == 28)

-- A bracket dungeon announces despite the 3-level rule.
clear()
wait(400)
AHEAD = { [1] = { row(13, 1, 30, drop(291)) }, [3] = { row(31, 3, 20, drop(291)) } }
zones[291].min = 29
W.level = 29
W.fire("PLAYER_LEVEL_UP", 29)
wait(5)
assert(alerts[1] == "level:2" and said("You just levelled enough to give The Deadmines a shot; 2 items there can help you gear up, like [Item 13]."), lines())

-- Rate limit: a second trigger inside 300 s pends, then fires once the 300 s are up.
clear()
NOW[7] = { row(71, 7, 30, BAG) }
refresh()
wait(10)
W.level = 32
W.fire("PLAYER_LEVEL_UP", 32)
wait(5)
assert(#alerts == 0, "inside 300 s: pended")
wait(300)
assert(alerts[1] == "level:1", "after: " .. table.concat(alerts, ","))

-- Blocked: combat, instance, taxi, dead, the welcome not closed: pended, said on the retry events.
for n, case in ipairs({ "combat", "instance", "taxi", "dead", "guide" }) do
	clear()
	wait(400)
	NOW[9] = { row(900 + n, 9, 30, BAG) }
	refresh()
	if case == "combat" then combat = true elseif case == "instance" then instance = true elseif case == "taxi" then taxi = true elseif case == "dead" then dead = true else ns.db.guide.done = nil end
	W.level = W.level + 3
	W.fire("PLAYER_LEVEL_UP", W.level)
	wait(5)
	assert(#alerts == 0, case .. ": nothing")
	combat, instance, taxi, dead, ns.db.guide.done = false, false, false, false, true
	W.fire("PLAYER_REGEN_ENABLED")
	wait(3)
	assert(alerts[1] == "level:1", case .. ": said after it")
end

-- Tracked new tips are told silently; nothing new: nothing said.
clear()
wait(400)
NOW = { [2] = { row(21, 2, 30, quest(101)) } }
refresh()
ns.Track.Add(NOW[2][1])
refresh()
W.level = W.level + 3
W.fire("PLAYER_LEVEL_UP", W.level)
wait(5)
assert(#alerts == 0 and ns.Char().tips.state["quest:21"] == "told", "tracked: told silently")
ns.Track.Remove(21)

-- Dismiss hides tips for good: one card, or a group's cards at once.
NOW, AHEAD = { [2] = { row(22, 2, 30, quest(101)) }, [3] = { row(32, 3, 30, BAG) } }, {}
refresh()
assert(keys((Tips.List())) == "now:32 quest:22", keys((Tips.List())))
Tips.Dismiss("quest:22")
assert(keys((Tips.List())) == "now:32" and ns.Char().tips.state["quest:22"] == "gone")
Tips.Dismiss("now:32", "dungeon:291:13")
assert(keys((Tips.List())) == "" and ns.Char().tips.state["dungeon:291:13"] == "gone")
C_Item = C_Item or {}
local nameOf = C_Item.GetItemNameByID
C_Item.GetItemNameByID = function(id) return "Item " .. id end
Tips.Dismiss("dungeon:291")
assert(table.concat(Tips.Dismissed(), ",") == "The Deadmines,Item 13,Item 22,Item 32", table.concat(Tips.Dismissed(), ","))
Tips.Undismiss()
assert(#Tips.Dismissed() == 0 and keys((Tips.List())) == "now:32 quest:22", "Undismiss brings them back: " .. keys((Tips.List())))
C_Item.GetItemNameByID = nameOf
local rows = ns.CharTips and ns.CharTips.Rows({ mode = "casual", tips = { { kind = "dungeon", key = "dungeon:291", name = "Hall", min = 13, max = 18, rows = { row(13, 1, 30, BAG) } } } })
assert(not rows or rows[1].keys[1] == "dungeon:291" and #rows[1].keys == 1, "a dungeon header dismisses the dungeon itself")

-- Zone: Detailed and Casual; once per zone per level, only zones at the player's level; a zone above waits for the level.
ns.db.prefs.tips = "detailed"
W.level = 25
zones[291].min = 25
NOW = { [1] = { row(14, 1, 30, quest(100, 1436)) }, [5] = { row(54, 5, 25, quest(101, 1431, { lvl = 20 })) }, [6] = { row(64, 6, 20, quest(100, 1429)) } }
ns.Char().tips.state = {}
refresh()
clear()
wait(400)
zoneNow = 1431
W.fire("ZONE_CHANGED_NEW_AREA")
wait(5)
assert(#alerts == 0 and ns.Char().tips.state["zonelater:1431"] == "told", "Duskwood 30-40 at 25: later " .. table.concat(alerts, ",") .. tostring(ns.Char().tips.state["zonelater:1431"]))
wait(400)
zoneNow = 1429
W.fire("ZONE_CHANGED_NEW_AREA")
wait(5)
assert(#alerts == 0, "Elwynn 5-12 at 25: too low")
wait(400)
zoneNow = 1436
W.fire("ZONE_CHANGED_NEW_AREA")
wait(5)
assert(alerts[1] == "zone:1" and said("Westfall. 1 upgrade can be got here:"), lines())
assert(said("Head [Item 14] +30% \194\183 Quest: The Defias Brotherhood, Westfall \194\183 good for 12+ levels \194\183 |cffffd100|Haddon:GearHerald:track:14:1|h[Track]|h|r"), lines())
clear()
wait(400)
zoneNow = 1429
W.fire("ZONE_CHANGED_NEW_AREA")
wait(5)
zoneNow = 1436
W.fire("ZONE_CHANGED_NEW_AREA")
wait(5)
assert(#alerts == 0, "second visit: silent")
-- Casual too.
ns.db.prefs.tips = "casual"
ns.Char().tips.state["zoneseen:1436:25"], ns.Char().tips.state["zone:1436:14"] = nil, nil
wait(400)
zoneNow = 1429
W.fire("ZONE_CHANGED_NEW_AREA")
wait(5)
zoneNow = 1436
W.fire("ZONE_CHANGED_NEW_AREA")
wait(5)
assert(alerts[1] == "zone:1" and said("Westfall. 1 upgrade can be got here, like [Item 14]. Press C for your tips."), lines())
-- Ready: the level-up that reaches Duskwood's min.
clear()
wait(400)
ns.Char().tips.level = nil
W.level = 30
zoneNow = 1429
W.fire("PLAYER_LEVEL_UP", 30)
wait(5)
wait(400)
assert(alerts[#alerts] == "ready:1" and said("You're ready for Duskwood now: 1 upgrade there, like [Item 54]."), lines())
assert(ns.Char().tips.state["zonelater:1431"] == "seen")
-- A used marker is no dismissed tip, an old save's "gone" one neither; and it is not announced again.
assert(#Tips.Dismissed() == 0)
ns.Char().tips.state["zonelater:1431"] = "gone"
assert(#Tips.Dismissed() == 0)
Tips.Undismiss()
assert(ns.Char().tips.state["zonelater:1431"] == "gone", "not brought back")
clear()
wait(400)
Tips.Check("ready")
wait(5)
assert(#alerts == 0, "not said twice")
-- Zone switched off: silent.
clear()
ns.db.prefs.tipOnZone = false
ns.Char().tips.state = {}
wait(400)
zoneNow = 1436
W.fire("ZONE_CHANGED_NEW_AREA")
wait(5)
assert(#alerts == 0, "tipOnZone off")
ns.db.prefs.tipOnZone = true

-- Deaths: three outdoors within 30 min, then alive and out of combat; weakest slot first; cooldown 30 min; switch off.
W.level = 25
NOW = { [1] = { row(15, 1, 30, BAG) }, [2] = { row(25, 2, 60, quest(101)) } }
Score.Equipped = function() return { [2] = { rl = 24 } } end
refresh()
clear()
wait(400)
local function die()
	dead = true
	W.fire("PLAYER_DEAD")
	dead = false
	W.fire("PLAYER_UNGHOST")
	wait(3)
end
instance = true
for _ = 1, 3 do die() end
instance = false
assert(#alerts == 0, "deaths in an instance do not count")
die()
die()
assert(#alerts == 0, "two deaths")
wait(31 * 60)
die()
assert(#alerts == 0, "the first two fell out of the window")
die()
die()
assert(alerts[1] == "death:2" and said("Rough patch? 2 easy upgrades nearby would make you sturdier, like [Item 15], [Item 25]."), lines())
assert(#ns.Char().tips.deaths == 0)
NOW[3] = { row(35, 3, 30, BAG) }
refresh()
clear()
wait(400)
for _ = 1, 3 do die() end
assert(#alerts == 0, "cooldown: 30 min after the last death tip")
ns.db.prefs.tipOnDeath = false
wait(30 * 60)
for _ = 1, 3 do die() end
assert(#alerts == 0, "tipOnDeath off")
ns.db.prefs.tipOnDeath = true

-- Leaving a dungeon: only once outdoors, rows still listed there; switch off.
NOW = { [1] = { row(16, 1, 30, drop(291), { srcs = { quest(), drop(291) } }) }, [2] = { row(26, 2, 30, quest()) } }
refresh()
clear()
wait(400)
instance, zoneNow = true, 291
W.fire("PLAYER_ENTERING_WORLD")
wait(10)
assert(#alerts == 0, "inside: nothing")
instance, zoneNow = false, 1436
W.fire("PLAYER_ENTERING_WORLD")
wait(10)
assert(alerts[1] == "leave:1" and said("Still worth a rerun: 1 upgrade left in The Deadmines, like [Item 16]."), lines())
clear()
wait(400)
instance, zoneNow = true, 291
W.fire("PLAYER_ENTERING_WORLD")
instance, zoneNow = false, 1436
W.fire("PLAYER_ENTERING_WORLD")
wait(10)
assert(#alerts == 0, "the same rows: never twice")
ns.db.prefs.tipOnLeave = false
NOW[3] = { row(36, 3, 30, drop(291)) }
refresh()
instance, zoneNow = true, 291
W.fire("PLAYER_ENTERING_WORLD")
instance, zoneNow = false, 1436
W.fire("PLAYER_ENTERING_WORLD")
wait(10)
assert(#alerts == 0, "tipOnLeave off")
ns.db.prefs.tipOnLeave = true

-- Outgrown: a slot 10+ levels behind with easy rows, once per slot per 5 levels.
ns.db.prefs.tips = "detailed"
NOW = { [5] = { row(57, 5, 30, quest(), { effort = 2 }), row(58, 5, 20, { t = "drop", id = 9, zone = 1436 }, { effort = 3 }) } }
Score.Equipped = function() return { [5] = { rl = 20 } } end
ns.Char().tips.state = {}
refresh()
clear()
wait(400)
W.level = 31
W.fire("PLAYER_LEVEL_UP", 31)
wait(5)
assert(alerts[#alerts] == "level:1", "the level tip first")
wait(400)
assert(alerts[#alerts] == "outgrown:2" and said("Your chest is 11 levels behind: 2 easy fixes."), lines())
assert(ns.Char().tips.state["outgrown:5:30"] == "told")
clear()
wait(400)
W.level = 32
W.fire("PLAYER_LEVEL_UP", 32)
wait(5)
wait(400)
assert(#alerts == 0, "same 5-level bucket: silent")
wait(400)
W.level = 35
W.fire("PLAYER_LEVEL_UP", 35)
wait(5)
wait(400)
assert(alerts[#alerts] == "outgrown:2", "next bucket: again")
ns.db.prefs.tipOutgrown, ns.db.prefs.tipOnLevel = false, false
clear()
wait(400)
W.level = 40
W.fire("PLAYER_LEVEL_UP", 40)
wait(5)
wait(400)
assert(#alerts == 0, "switches off: silent")
ns.db.prefs.tipOutgrown, ns.db.prefs.tipOnLevel = true, true

-- Detailed block: 8 rows -> 6 lines and "and 2 more"; weapon DPS only with both numbers; vendor and AH places.
W.level = 25
Score.Equipped = function() return { [16] = { dps = 10 } } end
NOW = {}
for i, slot in ipairs({ 1, 2, 3, 5, 6, 7 }) do NOW[slot] = { row(200 + i, slot, 50 - i, BAG) } end
NOW[16] = { row(160, 16, 60, BAG) }
NOW[17] = { row(170, 17, 55, BAG) }
ns.Items = { [201] = { dps = 99 }, [160] = { dps = 14.25 }, [170] = { dps = 30 } }
local function detailed()
	ns.Char().tips.state, ns.Char().tips.level = {}, nil
	refresh()
	clear()
	wait(400)
	W.fire("PLAYER_LEVEL_UP", 25)
	wait(5)
end
detailed()
assert(W.lines[1]:find("Level 25. 8 upgrades you can go get:", 1, true), W.lines[1])
assert(#W.lines == 8 and W.lines[8] == "   and 2 more in Herald Tips (press C).", lines())
assert(W.lines[2] == "   Main Hand [Item 160] +60% (+4.2 DPS) \194\183 in your bags \194\183 good for 12+ levels", W.lines[2])
assert(W.lines[3] == "   Off Hand [Item 170] +55% \194\183 in your bags \194\183 good for 12+ levels", "no worn off-hand DPS: none shown")
assert(said("Head [Item 201] +49% \194\183 in your bags") and not said("[Item 201] +49% (+"), "DPS only on weapon slots")
NOW = { [16] = { row(161, 16, 60, { t = "vendor", id = 300, cost = 100, zone = 1436 }) }, [17] = { row(171, 17, 55, { t = "ah", cost = 70, seen = clock + 400 }) } }
detailed()
assert(said("Main Hand [Item 161] +60% \194\183 Gina MacGregor, Westfall, 100c \194\183 good for 12+ levels \194\183 |cffffd100|Haddon:GearHerald:track:161:16|h[Track]|h|r"), lines())
assert(said("Off Hand [Item 171] +55% \194\183 Auction House, 70c"), lines())
ns.Items = {}

-- Casual templates: bank, vendor, AH, single quest, other dungeon.
ns.db.prefs.tips = "casual"
local function casualLine(nowRows, aheadRows)
	NOW, AHEAD = nowRows, aheadRows or {}
	ns.Char().tips.state, ns.Char().tips.level = {}, nil
	refresh()
	clear()
	wait(400)
	W.fire("PLAYER_LEVEL_UP", 25)
	wait(5)
	return W.lines[1] or ""
end
assert(casualLine({ [1] = { row(1, 1, 30, BANK) } }):find("[Item 1] in your bank is a +30% upgrade for your head. Equip it! Press C for your tips.", 1, true))
assert(casualLine({ [1] = { row(2, 1, 30, { t = "vendor", id = 300, cost = 100, zone = 1436 }) } }):find("Gina MacGregor in Westfall sells [Item 2] for 100c: a decent upgrade that will last for quite a bit. |cffffd100|Haddon:GearHerald:track:2:1|h[Track]|h|r Press C for your tips.", 1, true))
assert(casualLine({ [1] = { row(3, 1, 30, { t = "ah", cost = 70, seen = clock + 400 }) } }):find("[Item 3] is on the Auction House for 70c: ", 1, true))
assert(casualLine({ [1] = { row(4, 1, 30, quest(101)) } }):find("ahead of you: do the quest Red Silk Bandanas in Westfall to get [Item 4], ", 1, true))
zones[291].min = 20
local d = casualLine({}, { [1] = { row(13, 1, 30, drop(291)) }, [3] = { row(31, 3, 20, drop(291)) } })
assert(d:find("2 upgrades are waiting in The Deadmines (level 20\226\128\14730), like [Item 13].", 1, true), d)

-- Track: from the tips, else Suggest's rows; tracked, owned, gone.
NOW = { [1] = { row(5, 1, 30, quest()) } }
refresh()
assert(Tips.Track(5, 1) == true and ns.Track.Has(5))
local ok, why = Tips.Track(5, 1)
assert(ok == false and why == "tracked")
ok, why = Tips.Track(6, 1)
assert(ok == false and why == "gone")
item.IsEquippedItem = function(id) return id == 7 end
NOW[2] = { row(7, 2, 30, quest()) }
ok, why = Tips.Track(7, 2)
assert(ok == false and why == "owned")
clear()
Tips.TrackClick(6, 1)
assert(said("[Item 6] is no longer an upgrade."))

-- The quest log refreshes the tips; money only when it crosses a listed vendor price, and what lasts stays known.
do
	AHEAD = {}
	NOW = { [1] = { row(8, 1, 30, { t = "vendor", id = 300, cost = 20000 }) }, [2] = { row(9, 2, 30, { t = "vendor", id = 300, cost = 100 }) } }
	refresh()
	assert(keys((Tips.List())) == "buy:9", keys((Tips.List())))
	for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED" }) do
		W.fire(event, 1)
		assert(select(2, Tips.List()) == false, event)
		wait(2)
	end
	local money, getMoney = 15000, GetMoney
	function GetMoney() return money end
	timers = {}
	W.fire("PLAYER_MONEY")
	assert(#timers == 0, "no price crossed")
	money = 20000
	W.fire("PLAYER_MONEY")
	assert(#timers == 1, "the 2g item is affordable")
	wait(2)
	assert(keys((Tips.List())) == "buy:8 buy:9", keys((Tips.List())))
	money = 50
	W.fire("PLAYER_MONEY")
	wait(2)
	assert(keys((Tips.List())) == "", "too poor for both")
	GetMoney = getMoney
end

-- Mode Off: no list, no alert, no timers from triggers.
ns.db.prefs.tips = "off"
ns.Fire("EG_PREFS_CHANGED")
assert(#(Tips.List()) == 0 and Tips.Count() == 0)
clear()
timers = {}
W.level = 26
W.fire("PLAYER_LEVEL_UP", 26)
W.fire("ZONE_CHANGED_NEW_AREA")
assert(#timers == 0 and #alerts == 0, "off: no timers")

-- Off still answers the tooltip's "good until", from the gear and level of now.
do
	local forWas, r = Suggest.For, row(5, 1, 30, quest(), { rl = 26 })
	Suggest.For = function(_, c) return c.playerLevel == 30 and { { itemID = 9, gain = 50, rl = 30 } } or {} end
	ns.Fire("EG_PREFS_CHANGED")
	assert(Tips.LastingOf(r, "detailed", true) == "good until ~L30")
	Suggest.For = function() return {} end
	assert(Tips.LastingOf(r, "detailed", true) == "good until ~L30", "cached")
	W.fire("PLAYER_EQUIPMENT_CHANGED")
	assert(Tips.LastingOf(r, "detailed", true) == "good for 12+ levels", "new gear: asked again")
	W.level = 31
	W.fire("PLAYER_LEVEL_UP", 31)
	assert(Tips.LastingOf(row(5, 1, 30, quest(), { rl = 30 }), "detailed") == nil, "the level of now, not the last refresh's")
	Suggest.For = forWas
end

-- The view on a fake list with the real row geometry: collapse, the pinned header, the pad nodes and their scroll.
do
	local names = {
		"CreateFrame", "GameTooltip", "ScrollBoxConstants", "BaseScrollBoxEvents", "CreateDataProvider", "SOUNDKIT", "PlaySound", "NineSliceUtil", "HIGHLIGHT_FONT_COLOR", "C_Item", "unpack",
	}
	local was = {}
	for _, name in ipairs(names) do was[name] = _G[name] end
	local MOCK = {}
	local function mock(parent)
		local m = { scripts = {}, parent = parent, shown = true }
		function m:SetScript(name, fn) self.scripts[name] = fn end
		function m:SetShown(on) self.shown = on end
		function m:Show() self.shown = true end
		function m:Hide() self.shown = false end
		function m:IsShown() return self.shown end
		function m:IsVisible() return self.shown end
		function m:IsMouseOver() return self.over or false end
		function m:GetParent() return self.parent end
		function m:SetText(text) self.text = text end
		function m:SetAtlas(atlas) self.atlas = atlas end
		function m:SetAlpha(alpha) self.alpha = alpha end
		function m:SetPoint(...) self.point = { ... } end
		return setmetatable(m, MOCK)
	end
	MOCK.__index = function(_, k)
		if not k:find("^%u") then return nil end
		if k:find("^Create") then return function(self) return mock(self) end end
		if k:find("^Get") then return function() return 0 end end
		return function() end
	end
	local made = {}
	CreateFrame = function(_, _, parent)
		made[#made + 1] = mock(parent)
		return made[#made]
	end
	GameTooltip = mock()
	function GameTooltip:IsOwned(owner) return self.owner == owner end
	function GameTooltip:SetOwner(owner) self.owner = owner end
	function GameTooltip:Hide() self.owner = nil end
	ScrollBoxConstants, BaseScrollBoxEvents = { AlignBegin = 0, AlignNearest = -1, NoScrollInterpolation = true, RetainScrollPosition = true }, { OnScroll = "OnScroll" }
	function CreateDataProvider(list) return list end
	SOUNDKIT, PlaySound, NineSliceUtil = {}, function() end, nil
	HIGHLIGHT_FONT_COLOR = { WrapTextInColorCode = function(_, text) return text end }
	C_Item, unpack = { GetItemIconByID = function() end }, unpack or table.unpack

	local tips, char = {}, { tips = { state = {} } }
	for z = 1, 3 do
		tips[z] = { kind = "dungeon", key = "dungeon:" .. z, name = "D" .. z, min = 10, max = 20, rows = {} }
		for n = 1, 4 do tips[z].rows[n] = { itemID = z * 10 + n, slot = 1, gain = 5, empty = true, src = { t = "bag" } } end
	end
	local VIEW, box, init, extent = 200, nil, nil, nil
	local dismissed
	local vns = { On = function() end, Fire = function() end, debug = function(_, _, err) error(err) end, db = { prefs = { tips = "casual" } }, Char = function() return char end, ItemClick = function() return false end }
	vns.Tips = { List = function() return tips, true end, LastingOf = function() end, Dismiss = function(...) dismissed = table.concat({ ... }, " ") end }
	vns.Track = { Has = function() return false end }
	vns.CharPage = { SetName = function() end, SlotName = function() return "" end }
	function vns.CharPage.ScrollList(_, height, factory)
		box, extent = mock(), height
		box.list, box.frames, box.offset = {}, {}, 0
		factory(function(_, fn) init = fn end)
		function box:GetExtentUntil(index)
			local y = 6
			for i = 1, index - 1 do y = y + extent(i, self.list[i]) + 2 end
			return y
		end
		function box:Range() return math.max(0, self:GetExtentUntil(#self.list + 1) - 2 + 6 - VIEW) end
		function box:GetDerivedScrollOffset() return self.offset end
		function box:ScrollToOffset(offset)
			self.offset, self.frames = math.max(0, math.min(offset, self:Range())), {}
			for i, e in ipairs(self.list) do
				local top = self:GetExtentUntil(i) - self.offset
				if top < VIEW and top + extent(i, e) > 0 then
					local frame = mock(self)
					init(frame, e)
					self.frames[#self.frames + 1] = frame
				end
			end
			if self.onScroll then self.onScroll() end
		end
		function box:SetDataProvider(list)
			self.list = list
			self:ScrollToOffset(self.offset)
		end
		function box:RegisterCallback(event, fn) if event == "OnScroll" then self.onScroll = fn end end
		function box:FindElementData(index) return self.list[index] end
		function box:FindElementDataIndex(e) for i, other in ipairs(self.list) do if other == e then return i end end end
		function box:ForEachFrame(fn) for _, frame in ipairs(self.frames) do fn(frame, frame.data) end end
		-- ScrollBoxListMixin:ScrollToElementDataIndex, the two alignments used.
		function box:ScrollToElementDataIndex(index, alignment, offset)
			local top, height = self:GetExtentUntil(index), extent(index, self.list[index])
			if alignment == 0 then return self:ScrollToOffset(top - (offset or 0)) end
			if top + height > self.offset + VIEW then return self:ScrollToOffset(top + height - VIEW) end
			if top < self.offset then self:ScrollToOffset(top) end
		end
		return box
	end
	assert(loadfile(here .. "/../UI/Tips.lua"))("GearHerald", vns)
	local host, opened = mock(), nil
	vns.CharTips.Build(host, { open = function(r) opened = r end })
	host.scripts.OnShow(host)
	local pinned
	for _, f in ipairs(made) do if f.band and f.parent == box and not f.icon then pinned = f end end
	local function frameOf(id) for _, f in ipairs(box.frames) do if f.data.id == id or f.data.key == id then return f end end end
	local function click(frame)
		frame.over = true
		frame.scripts.OnMouseUp(frame, "LeftButton")
		frame.over = nil
	end
	local function nodes()
		local out, seen = {}, {}
		for _, node in ipairs(vns.CharTips.PadNodes()) do
			assert(not seen[node.key], "one node per key: " .. node.key)
			assert(node.region ~= pinned and node.region ~= pinned.mute, "the pinned header is no node")
			seen[node.key], out[#out + 1] = node, node.key
		end
		return seen, table.concat(out, " ")
	end
	local SIZE = 26 + 2 + 4 * 42
	assert(#box.list == 15 and not pinned.shown and frameOf("dungeon:1").state.atlas == "common-button-list-minus")

	-- A click collapses and saves; the header stays where it is; another click opens it.
	click(frameOf("dungeon:1"))
	assert(char.tips.collapsed["dungeon:1"] == true and #box.list == 11 and box.offset == 0 and frameOf("dungeon:1").state.atlas == "common-button-list-plus")
	click(frameOf("dungeon:1"))
	assert(next(char.tips.collapsed) == nil and #box.list == 15)

	-- Mid-group the header is pinned, and a click on it leaves the real one at the top. A card under it takes no mouse.
	box:ScrollToOffset(100)
	assert(pinned.shown and pinned.title.text == "D1" and pinned.point[3] == 0)
	pinned.over = true
	local under = box.frames[1]
	click(under)
	assert(opened == nil and under.data.kind == "card", "no click through the pinned header")
	box:ScrollToOffset(100)
	pinned.over = nil
	box:ScrollToOffset(6 + SIZE + 50)
	assert(pinned.title.text == "D2")
	click(pinned)
	assert(char.tips.collapsed["dungeon:2"] and box.offset == 6 + SIZE and not pinned.shown and frameOf("dungeon:2"), "the real header ends at the top")
	click(frameOf("dungeon:2"))

	-- The next header pushes the pinned one out.
	box:ScrollToOffset(6 + SIZE - 10)
	assert(pinned.shown and pinned.title.text == "D1" and pinned.point[3] == 16, tostring(pinned.point[3]))

	-- The pinned X: the same tooltip, following the group, and the same confirm, whose keys outlive a scroll and a refresh.
	pinned.mute.scripts.OnEnter(pinned.mute)
	assert(GameTooltip.text:find("suggesting D1", 1, true))
	box:ScrollToOffset(6 + SIZE + 50)
	assert(GameTooltip.text:find("suggesting D2", 1, true))
	pinned.mute.scripts.OnClick(pinned.mute)
	local confirm
	for _, f in ipairs(made) do if f.keys and f.layer then confirm = f end end
	assert(confirm.shown and confirm.point[2] == host, "the box hangs on the view, not on a recycled header")
	box:ScrollToOffset(0)
	host.scripts.OnShow(host)
	confirm.layer.nodes()[1].region.scripts.OnClick()
	assert(dismissed == "dungeon:2" and not confirm.shown and GameTooltip.owner == nil)

	-- Pad: header and X are nodes, A toggles; a row the pinned header covers is none, and a card is scrolled clear of it.
	local list = nodes()
	assert(list["tips:group:dungeon:1"] and list["tips:mute:dungeon:1"] and list["tips:card:dungeon:1:11"])
	list["tips:group:dungeon:1"].select()
	assert(char.tips.collapsed["dungeon:1"])
	nodes()
	list["tips:group:dungeon:1"].select()
	box:ScrollToOffset(100)
	list = nodes()
	assert(not list["tips:card:dungeon:1:12"] and list["tips:card:dungeon:1:14"], "covered rows are skipped")
	for index = #box.list, 1, -1 do
		box.padScroll(box, index, -1, nil, true)
		local e = box.list[index]
		assert(nodes()[e.kind == "group" and "tips:group:" .. e.id or "tips:card:" .. e.key], "reached in full: " .. index)
		assert(box:GetExtentUntil(index) - box.offset >= (pinned.shown and 26 - pinned.point[3] or 0), "clear of the pinned header: " .. index)
	end

	-- All collapsed: shorter than the view, nothing pinned. One group; Off and no tips.
	box:ScrollToOffset(400)
	for z = 1, 3 do char.tips.collapsed["dungeon:" .. z] = true end
	host.scripts.OnShow(host)
	assert(#box.list == 3 and box.offset == 0 and not pinned.shown)
	-- /gh tips reset swaps the store; the view opens every group again.
	char.tips = { state = {} }
	tips, VIEW = { tips[1] }, 150
	host.scripts.OnShow(host)
	box:ScrollToOffset(20)
	assert(#box.list == 5 and pinned.shown and pinned.title.text == "D1", "one group")
	vns.db.prefs.tips = "off"
	host.scripts.OnShow(host)
	assert(#box.list == 1 and not pinned.shown, "Off")
	vns.db.prefs.tips, tips = "casual", {}
	host.scripts.OnShow(host)
	assert(#box.list == 1 and not pinned.shown, "no tips")
	for _, name in ipairs(names) do _G[name] = was[name] end
end

Score.FromLink, Score.Equipped, Suggest.For, Suggest.All = saved.FromLink, saved.Equipped, saved.For, saved.All
io.stdout:write("tips_spec: all checks passed\n")
