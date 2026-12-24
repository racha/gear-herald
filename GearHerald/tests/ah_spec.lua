-- AH scan and cache: stale load, result merge, scan flow, cancel, rows: lua tests/ah_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local now = 1000000
-- 100..102 mail at the warrior's level; out of the scan's reach: 103 cloth, 104 above the level, 105 below prefs.behind.
local items = {
	[100] = { slot = 5, cls = 4, sub = 3, rl = 10 }, [101] = { slot = 5, cls = 4, sub = 3, rl = 12 }, [102] = { slot = 7, cls = 4, sub = 3, rl = 12 },
	[103] = { slot = 5, cls = 4, sub = 1, rl = 15 }, [104] = { slot = 5, cls = 4, sub = 3, rl = 25 }, [105] = { slot = 5, cls = 4, sub = 3, rl = 5 },
}
local other = { at = 1, items = { [100] = { price = 1, seen = now } } }
local db = { ah = { Realm = { at = now - 60, items = {
	[100] = { price = 50, seen = now - 100 }, [101] = { price = 70, seen = now - 90000 }, [999] = { price = 1, seen = now }, [102] = "junk",
	[103] = { price = 5, seen = now }, [104] = { price = 5, seen = now }, [105] = { price = 5, seen = now },
} }, Other = other } }
local W = dofile(here .. "/wow.lua")(here .. "/..", { db = db, items = items, class = "WARRIOR", level = 20 })

function time() return now end
function GetRealmName() return "Realm" end
Enum = { AuctionHouseSortOrder = { Price = 0 } }
local timers = {}
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end }
local function runTimers()
	local due = timers
	timers = {}
	for _, t in ipairs(due) do t.fn() end
	return due
end
local sent, ready, results, full = {}, true, {}, true
C_AuctionHouse = {
	IsThrottledMessageSystemReady = function() return ready end,
	SendBrowseQuery = function(q) sent[#sent + 1] = q end,
	RequestMoreBrowseResults = function() sent[#sent + 1] = "more" end,
	GetBrowseResults = function() return results end,
	HasFullBrowseResults = function() return full end,
}
assert(loadfile(here .. "/../AH.lua"))("GearHerald", W.ns)
local AH = W.ns.AH
local progress, scanned = {}, {}
W.ns.On("EG_AH_PROGRESS", function(n, total, name) progress[#progress + 1] = n .. "/" .. total .. " " .. name end)
W.ns.On("EG_AH_SCANNED", function(complete) scanned[#scanned + 1] = complete end)
W.login()

-- Load: stale (over a day), unknown and broken entries dropped; the saved table is the live cache; other realms kept.
-- The old realm-only entry moves to the realm-faction key.
local cache = W.ns.AHCache
assert(cache[100].price == 50 and not cache[101] and not cache[999] and not cache[102], "stale and unknown dropped")
assert(W.ns.db.ah["Realm-Alliance"].items == cache and W.ns.db.ah.Realm == nil, "migrated")
assert(W.ns.db.ah.Other == other and AH.LastScan() == now - 60)

-- Merge: cheapest per itemID, ids the data lacks dropped, secret values skipped.
issecretvalue = function(v) return v == "SECRET" end
local found = {}
AH.Merge({
	{ itemKey = { itemID = 101 }, minPrice = 300 }, { itemKey = { itemID = 101 }, minPrice = 200 }, { itemKey = { itemID = 101 }, minPrice = 250 },
	{ itemKey = { itemID = 555 }, minPrice = 1 }, { itemKey = { itemID = 102 }, minPrice = "SECRET" },
	{ itemKey = { itemID = "SECRET" }, minPrice = 5 }, { itemKey = "SECRET", minPrice = 5 },
}, found)
issecretvalue = nil
assert(found[101].price == 200 and found[101].seen == now and cache[101] == found[101], "min price")
assert(not found[555] and not cache[555] and not found[102] and not cache[102], "unknown and secret skipped")

-- Scan needs the AH open.
AH.Scan()
assert(#sent == 0 and W.said("open the Auction House first") and not AH.Scanning())
-- ahAuto is off by default: opening the AH sends nothing.
W.fire("AUCTION_HOUSE_SHOW")
runTimers()
assert(#sent == 0 and not AH.Scanning(), "no auto scan while ahAuto is off")

-- Throttled: waits 0.3 s, then the first group goes out at the player's level, cheapest first.
ready = false
AH.Scan()
assert(#sent == 0 and #timers == 1 and timers[1].delay == 0.3 and AH.Scanning())
ready = true
runTimers()
local q = sent[1]
assert(q.minLevel == 12 and q.maxLevel == 20 and q.sorts[1].sortOrder == 0 and q.itemClassFilters[1].classID == 4 and q.itemClassFilters[1].subClassID == 3 and q.itemClassFilters[1].inventoryType == 1)
assert(progress[1] == "1/14 Head")

-- Partial results ask for another page; the full set moves on to the next group.
results, full = { { itemKey = { itemID = 100 }, minPrice = 40 } }, false
W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
assert(sent[2] == "more" and cache[100].price == 40)
results, full = { { itemKey = { itemID = 100 }, minPrice = 40 }, { itemKey = { itemID = 101 }, minPrice = 90 } }, true
W.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
assert(#sent == 3 and sent[3].itemClassFilters[1].inventoryType == 2 and progress[2] == "2/14 Neck")
assert(cache[101].price == 90, "a new scan replaces the old price")

-- Timeouts: the answered queries' timers do nothing, the unanswered Neck query moves on after 10 s.
local due = runTimers()
assert(#due == 3 and due[3].delay == 10 and #sent == 4 and progress[3] == "3/14 Shoulder")

-- Cancel: late results and timers of the stopped scan are ignored.
AH.Cancel()
assert(scanned[1] == false and not AH.Scanning())
results = { { itemKey = { itemID = 102 }, minPrice = 10 } }
W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
runTimers()
assert(not cache[102] and #sent == 4, "late results ignored")

-- A complete scan: every group answered; what it did not see within its query (class, subclass, slot, level range) is
-- dropped, the rest kept; the scan time saved.
now = now + 30
AH.Scan()
for i = 1, 14 do
	results = i == 1 and { { itemKey = { itemID = 100 }, minPrice = 30 } } or {}
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end
assert(scanned[2] == true and not AH.Scanning() and #sent == 4 + 14)
assert(cache[100].price == 30 and not cache[101] and AH.LastScan() == now and W.ns.db.ah["Realm-Alliance"].items == cache)
assert(cache[103] and cache[104] and cache[105], "outside the queries: kept")
runTimers()
assert(#sent == 18, "old timers stay quiet")

-- Page cap: a group still partial after 5 pages keeps its cached ids. The query spans prefs.behind below to prefs.ahead
-- above the player's level, from 1.
W.ns.db.prefs.behind, W.ns.db.prefs.ahead = 30, 2
cache[101] = { price = 60, seen = now }
local first, answers = #sent + 1, 0
AH.Scan()
assert(sent[first].minLevel == 1 and sent[first].maxLevel == 22)
results = {}
while AH.Scanning() and answers < 50 do
	full = not progress[#progress]:find(" Chest$")
	answers = answers + 1
	W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end
assert(answers == 13 + 5 and scanned[#scanned] == true and cache[101], "capped Chest group not pruned")
full = true
W.ns.db.prefs.behind, W.ns.db.prefs.ahead = 8, 0
runTimers()

-- The AH closing stops a scan.
AH.Scan()
W.fire("AUCTION_HOUSE_CLOSED")
assert(scanned[#scanned] == false and not AH.Scanning())

-- Rows: only AH and bag rows, the best 5 per slot (Suggest order), cheapest first, bags at 0; ring pair deduped;
-- slots outside the groups (shirt) dropped.
local function r(id, slot, t, cost, rank) return { itemID = id, slot = slot, src = { t = t, cost = cost }, rank = rank, rl = 0, gain = 10 } end
local function fake(slot)
	if slot == 4 then return { r(30, 4, "ah", 1, 9) } end
	if slot == 5 then return { r(1, 5, "quest", nil, 9), r(2, 5, "ah", 500, 8), r(3, 5, "ah", 100, 7), r(4, 5, "bag", nil, 6), r(5, 5, "ah", 300, 5), r(6, 5, "ah", 50, 4), r(7, 5, "ah", 10, 3) } end
	if slot == 11 or slot == 12 then return { r(20, 12, "ah", 70, 5) } end
	return {}
end
local rows = AH.Rows({}, fake)
local ids = {}
for i, row in ipairs(rows) do ids[i] = row.itemID end
assert(table.concat(ids, ",") == "4,6,3,5,2,20", table.concat(ids, ","))
assert(rows[1].price == nil and rows[2].price == 50 and rows[1].group == "Chest" and rows[6].group == "Finger")
assert(rows[1].lo == nil and rows[1].hi == nil, "no random suffix: no range")

-- A live offer lists the row on its price though a quest is the easier source, as a copy; never for a bank row, nor with
-- the AH on Never; a bag row stays one.
local shared = { r(100, 5, "quest", nil, 9), r(101, 5, "bag", nil, 8), r(102, 5, "bank", nil, 7), r(103, 5, "vendor", 9, 6) }
local cacheWas, ahWas = W.ns.AHCache, W.ns.db.prefs.src.ah
W.ns.AHCache = { [100] = { price = 40, seen = 1 }, [101] = { price = 40, seen = 1 }, [102] = { price = 40, seen = 1 } }
local function one(slot) return slot == 5 and shared or {} end
rows = AH.Rows({ level = 20 }, one)
assert(#rows == 2 and rows[1].itemID == 101 and rows[1].src.t == "bag" and rows[1].price == nil, "the bag row")
assert(rows[2].itemID == 100 and rows[2].price == 40 and rows[2].src.t == "ah" and rows[2].src.cost == 40 and rows[2].src.effort == rows[2].effort, "the offer")
assert(rows[2] ~= shared[1] and shared[1].src.t == "quest" and shared[1].price == nil and shared[1].group == nil and shared[2].group == nil, "the list's rows are untouched")
W.ns.db.prefs.src.ah = "never"
assert(#AH.Rows({ level = 20 }, one) == 1, "AH on Never")
W.ns.AHCache, W.ns.db.prefs.src.ah = cacheWas, ahWas

-- A random-suffix row (rsMean) gets lo, hi from Score.Range at its future level (one State per level), else now.
local Score = W.ns.Score
local realRange, realState, realCurrent = Score.Range, Score.State, Score.Current
local asked, states = {}, 0
Score.Current = function() return "now" end
Score.State = function(level) states = states + 1 return "at" .. level end
Score.Range = function(id, st, slot) asked[#asked + 1] = id .. " " .. st .. " " .. slot return -8, 31 end
W.ns.Items[106], W.ns.Items[107], W.ns.Items[108] = { rsMean = {} }, { rsMean = {} }, { rsMean = {} }
local function later(id, slot)
	local row = r(id, slot, "ah", 5)
	row.future = 24
	return row
end
local function rs(slot)
	if slot == 5 then return { r(106, 5, "ah", 5), r(100, 5, "ah", 9) } end
	if slot == 7 then return { later(107, 7) } end
	if slot == 8 then return { later(108, 8) } end
	return {}
end
rows = AH.Rows({}, rs)
assert(rows[1].itemID == 106 and rows[1].lo == -8 and rows[1].hi == 31 and rows[2].lo == nil, "the rs row only")
assert(table.concat(asked, ",") == "106 now 5,107 at24 7,108 at24 8" and states == 1, table.concat(asked, ","))
Score.Range, Score.State, Score.Current = realRange, realState, realCurrent
W.ns.Items[106], W.ns.Items[107], W.ns.Items[108] = nil, nil, nil

-- Sort: a stable copy; price counts bags as 0; names case-blind with uncached names last both ways; level; gain.
local function order(list)
	local out = {}
	for i, row in ipairs(list) do out[i] = row.itemID end
	return table.concat(out, ",")
end
local list = {
	{ itemID = 1, price = 50, rl = 12, gain = 5 }, { itemID = 2, rl = 10, gain = 20 }, { itemID = 3, price = 50, rl = 12, gain = 9 },
	{ itemID = 4, price = 10, rl = 14, gain = 20 },
}
local names = { [1] = "beta", [3] = "Alpha", [4] = "gamma" }
local function nameOf(id) return names[id] end
assert(order(AH.Sort(list, nil, false, nameOf)) == "1,2,3,4" and AH.Sort(list) ~= list, "no column: same order, new table")
assert(order(AH.Sort(list, "price", false, nameOf)) == "2,4,1,3", "bags 0, ties stable")
assert(order(AH.Sort(list, "price", true, nameOf)) == "1,3,4,2")
assert(order(AH.Sort(list, "name", false, nameOf)) == "3,1,4,2" and order(AH.Sort(list, "name", true, nameOf)) == "4,1,3,2", "uncached last")
assert(order(AH.Sort(list, "level", false, nameOf)) == "2,1,3,4")
assert(order(AH.Sort(list, "gain", true, nameOf)) == "2,4,3,1", "gain ties stable")

-- ahAuto: opening the AH scans once the AH frame shows, at most every 15 min; a stopped scan counts; the player's own
-- browse search stops a running scan.
local hooks, savedHook = {}, hooksecurefunc
function hooksecurefunc(owner, name, fn) hooks[name] = fn end
AuctionHouseFrame = { shown = false, IsShown = function(self) return self.shown end }
W.ns.db.prefs.ahAuto = true
local before = #sent
W.fire("AUCTION_HOUSE_SHOW")
runTimers()
assert(#sent == before and not AH.Scanning(), "AH frame not shown yet: no scan")
W.fire("AUCTION_HOUSE_CLOSED")
AuctionHouseFrame.shown = true
now = now + 14 * 60
W.fire("AUCTION_HOUSE_SHOW")
runTimers()
assert(#sent == before, "14 min after the last scan: none")
W.fire("AUCTION_HOUSE_CLOSED")
now = now + 60
W.fire("AUCTION_HOUSE_SHOW")
runTimers()
assert(AH.Scanning() and #sent == before + 1 and sent[#sent].itemClassFilters, "15 min after: the scan starts")
hooks.SendBrowseQuery()
assert(not AH.Scanning() and scanned[#scanned] == false, "own search stops it")
W.fire("AUCTION_HOUSE_CLOSED")
W.fire("AUCTION_HOUSE_SHOW")
runTimers()
assert(not AH.Scanning() and #sent == before + 1, "the stopped scan counts for the gap")
W.fire("AUCTION_HOUSE_CLOSED")
now = now + 15 * 60
W.ns.db.prefs.ahAuto = false
W.fire("AUCTION_HOUSE_SHOW")
runTimers()
assert(not AH.Scanning(), "off again: no scan")
W.fire("AUCTION_HOUSE_CLOSED")
AuctionHouseFrame, hooksecurefunc = nil, savedHook

-- AH tab header clicks: a new column ascending ("gain" descending), the same column flips, a new table each time.
local savedFrame = CreateFrame
CreateFrame = function() return setmetatable({}, { __index = function(self) return function() return self end end }) end
assert(loadfile(here .. "/../UI/AHTab.lua"))("GearHerald", W.ns)
CreateFrame = savedFrame
local PadSort, none = W.ns.AHTab.PadSort, {}
local s = PadSort(none, "price")
assert(s.column == "price" and s.desc == false and s ~= none and none.column == nil, "empty: price ascending, input untouched")
assert(PadSort(none, "gain").desc == true, "empty: gain starts descending")
assert(PadSort(s, "price").desc == true and PadSort(PadSort(s, "price"), "price").desc == false, "same column flips")
local g = PadSort({ column = "gain", desc = false }, "name")
assert(g.column == "name" and g.desc == false, "another column resets to ascending")

-- Factions: a Horde character on the same realm gets its own cache and scan time; the Alliance one stays.
local alliance, allianceAt, unitFaction = W.ns.db.ah["Realm-Alliance"], AH.LastScan(), UnitFactionGroup
UnitFactionGroup = function() return "Horde" end
W.ns.Fire("EG_READY")
assert(next(W.ns.AHCache) == nil and AH.LastScan() == nil and W.ns.db.ah["Realm-Horde"].items == W.ns.AHCache)
assert(W.ns.db.ah["Realm-Alliance"] == alliance and alliance.at == allianceAt)
UnitFactionGroup = unitFaction
W.ns.Fire("EG_READY")
assert(AH.LastScan() == allianceAt and W.ns.AHCache[100], "back on the Alliance key")

io.stdout:write("ah_spec: all checks passed\n")
