-- Gear Herald Auction House scan: one browse query per slot group from prefs.behind below the player's level (at least 1)
-- to prefs.ahead above it, the cheapest price of every item the data knows into ns.AHCache (Suggest's "ah" source), saved
-- per realm and faction. It only reads the AH; nothing here buys.
--   AH.Scan()              needs the AH open; a running scan restarts. Fires EG_AH_PROGRESS(n, total, slotName) as group
--                          n of total is queried, then EG_AH_SCANNED(complete).
--   AH.Cancel()            stops the scan; its late results are ignored. The AH closing cancels too (EG_AH_SCANNED(false)).
--   AH.Scanning()          true while a scan runs.
--   AH.LastScan()          time() of the last finished scan on this realm and faction, or nil.
--   prefs.ahAuto           AUCTION_HOUSE_SHOW starts AH.Scan() once the AH frame shows, at most every AUTO_GAP (a
--                          stopped scan counts). A browse search of the player's own stops any running scan.
--   AH.Rows(ctx, suggest)  AH and bag upgrades for the UI: per slot the best 5 Suggest rows (suggest defaults to
--                          Suggest.For) as copies, a row with a visible AH offer on that offer (src, effort, rank) whatever its
--                          easiest source, cheapest first, each with price (copper, nil for bags) and group (AH.SLOTS name);
--                          a random-suffix item (ns.Items rsMean) also gets lo, hi (Score.Range at its future level, else now).
--   AH.Sort(rows, column, desc, nameOf)  a sorted copy for the column headers: column "price" (bags 0), "name"
--                          (nameOf(itemID) -> cached name or nil; uncached last either way), "level" (required) or
--                          "gain"; nil keeps the given order. Ties keep the given order, so the sort is stable.
--   AH.Merge(results, found)  folds GetBrowseResults() rows into found and ns.AHCache, cheapest per itemID.
--   AH.SLOTS               the slot groups, in scan order: { name, slots, kind, inv }.
--   AH.PriceSort()         browse sort, cheapest first.
--   ns.db.ah[realm .. "-" .. faction] = { at = time, items = ns.AHCache }   entries older than a day are dropped at login.
--                          A finished scan drops the cached ids its queries covered (class, subclass, slot, level range)
--                          but did not see; a group that failed, timed out or hit the page cap drops nothing.
-- ponytail: random-suffix items list once per suffix under one itemID; we keep the cheapest and Suggest scores the base
-- stats (or rsMean), with no per-auction link search. Upgrade path: SendSearchQuery(itemKey) and score each auction's link.
local _, ns = ...
local AH = {}
ns.AH = AH
ns.AHCache = {}

-- RequestMoreBrowseResults pages: price sort puts the cheap junk first, so a big group needs a few more pages.
local DAY, WAIT, TIMEOUT, MORE_PAGES, PER_SLOT, LAST_SLOT, AUTO_GAP, AUTO_DELAY = 86400, 0.3, 10, 4, 5, 18, 900, 1
local NONE = {}

-- inv = Enum.InventoryType indices for the item class filter.
AH.SLOTS = {
	{ name = "Head", slots = { 1 }, kind = "armor", inv = { 1 } },
	{ name = "Neck", slots = { 2 }, kind = "misc", inv = { 2 } },
	{ name = "Shoulder", slots = { 3 }, kind = "armor", inv = { 3 } },
	{ name = "Back", slots = { 15 }, kind = "cloak", inv = { 16 } },
	{ name = "Chest", slots = { 5 }, kind = "armor", inv = { 5, 20 } },
	{ name = "Wrist", slots = { 9 }, kind = "armor", inv = { 9 } },
	{ name = "Hands", slots = { 10 }, kind = "armor", inv = { 10 } },
	{ name = "Waist", slots = { 6 }, kind = "armor", inv = { 6 } },
	{ name = "Legs", slots = { 7 }, kind = "armor", inv = { 7 } },
	{ name = "Feet", slots = { 8 }, kind = "armor", inv = { 8 } },
	{ name = "Finger", slots = { 11, 12 }, kind = "misc", inv = { 11 } },
	{ name = "Trinket", slots = { 13, 14 }, kind = "misc", inv = { 12 } },
	{ name = "Weapon", slots = { 16, 18 }, kind = "weapon" },
	{ name = "Off hand", slots = { 17 }, kind = "offhand" },
}
local GROUP = {}
for _, entry in ipairs(AH.SLOTS) do for _, slot in ipairs(entry.slots) do GROUP[slot] = entry.name end end

-- ponytail: one armor type per query, the best the class wears now; lower types would need a query each.
local function maxArmor()
	local _, class = UnitClass("player")
	local high = UnitLevel("player") >= 40
	if class == "WARRIOR" or class == "PALADIN" then return high and 4 or 3 end
	if class == "HUNTER" or class == "SHAMAN" then return high and 3 or 2 end
	if class == "ROGUE" or class == "DRUID" then return 2 end
	return 1
end

local function filters(entry)
	if entry.kind == "weapon" then return { { classID = 2 } } end
	if entry.kind == "offhand" then return { { classID = 4, subClassID = 6, inventoryType = 14 }, { classID = 4, subClassID = 0, inventoryType = 23 } } end

	local sub = (entry.kind == "armor" and maxArmor()) or (entry.kind == "cloak" and 1) or 0
	local out = {}
	for i, inv in ipairs(entry.inv) do out[i] = { classID = 4, subClassID = sub, inventoryType = inv } end
	return out
end

function AH.PriceSort() return { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } } end

---------------------------------------------------------------------------------------------------------------------
-- Cache

local saved

local function valid(id, e, now)
	return (ns.Items or NONE)[id] and type(e) == "table" and type(e.price) == "number" and type(e.seen) == "number" and now - e.seen <= DAY
end

local function load(now)
	local realm, faction = GetRealmName(), UnitFactionGroup("player")
	if ns.Secret(realm) or ns.Secret(faction) or not realm or not faction then return end

	local ah, key = ns.db.ah or {}, realm .. "-" .. faction
	ns.db.ah = ah
	-- Caches were per realm before; the first character to log in there takes the old one.
	if ah[key] == nil and type(ah[realm]) == "table" then ah[key], ah[realm] = ah[realm], nil end
	local old = type(ah[key]) == "table" and ah[key] or NONE
	local items = {}
	for id, e in pairs(type(old.items) == "table" and old.items or NONE) do
		if valid(id, e, now) then items[id] = { price = e.price, seen = e.seen } end
	end
	saved = { at = type(old.at) == "number" and old.at or nil, items = items }
	ah[key] = saved
	ns.AHCache = items
end

ns.On("EG_READY", function() load(time()) end)

function AH.LastScan() return saved and saved.at end

function AH.Merge(results, found)
	local items, cache, now = ns.Items or NONE, ns.AHCache, time()
	for _, r in ipairs(results) do
		local key, price = r.itemKey, r.minPrice
		local id = not ns.Secret(key) and type(key) == "table" and key.itemID
		if id and not ns.Secret(id) and not ns.Secret(price) and type(price) == "number" and items[id] then
			if not found[id] or price < found[id].price then found[id] = { price = price, seen = now } end
			cache[id] = found[id]
		end
	end
end

---------------------------------------------------------------------------------------------------------------------
-- Scan: one query in flight at a time. gen changes on every start and stop, so a timer or result from an older scan
-- sees a different gen (or no scan) and does nothing.

local gen, open, scan = 0, false

function AH.Scanning() return scan ~= nil end

-- What the browse query asked for: AH required level, item class, subclass and inventory type.
local function covers(query, item)
	local rl = ns.Score.ReqLevel(item)
	if rl < query.minLevel or rl > query.maxLevel then return false end

	for _, f in ipairs(query.itemClassFilters) do
		if item.cls == f.classID and (not f.subClassID or item.sub == f.subClassID) and (not f.inventoryType or item.slot == f.inventoryType) then return true end
	end
	return false
end

local function finish(complete)
	local found, missed, queries, items = scan.found, scan.missed, scan.queries, ns.Items or NONE
	scan, gen = nil, gen + 1
	-- A group that answered in full saw every listing it asked for, so a covered id it did not see is gone.
	for at, query in pairs(complete and queries or NONE) do
		if not missed[at] then
			for id in pairs(ns.AHCache) do if not found[id] and covers(query, items[id] or NONE) then ns.AHCache[id] = nil end end
		end
	end
	if complete and saved then saved.at = time() end
	ns.debug("ah: scan %s", complete and "done" or "stopped")
	ns.Fire("EG_AH_SCANNED", complete)
end

local send

local function nextGroup()
	scan.at, scan.pages = scan.at + 1, 0
	local entry = AH.SLOTS[scan.at]
	if not entry then return finish(true) end

	ns.Fire("EG_AH_PROGRESS", scan.at, #AH.SLOTS, entry.name)
	send(gen)
end

send = function(g)
	if g ~= gen then return end
	local CAH = C_AuctionHouse
	if not CAH.IsThrottledMessageSystemReady() then return C_Timer.After(WAIT, function() send(g) end) end

	local entry = AH.SLOTS[scan.at]
	local ok, err
	if scan.pages == 0 then
		local level, prefs = UnitLevel("player"), ns.db.prefs
		local query = { searchString = "", minLevel = math.max(1, level - prefs.behind), maxLevel = level + prefs.ahead, filters = {}, itemClassFilters = filters(entry), sorts = AH.PriceSort() }
		scan.queries[scan.at] = query
		ok, err = pcall(CAH.SendBrowseQuery, query)
	else
		ok, err = pcall(CAH.RequestMoreBrowseResults)
	end
	if not ok then
		ns.debug("ah: %s query failed: %s", entry.name, tostring(err))
		scan.missed[scan.at] = true
		return nextGroup()
	end

	scan.ticket, scan.waiting = scan.ticket + 1, true
	local ticket = scan.ticket
	C_Timer.After(TIMEOUT, function()
		if g ~= gen or scan.ticket ~= ticket or not scan.waiting then return end
		ns.debug("ah: %s timed out", entry.name)
		scan.missed[scan.at] = true
		nextGroup()
	end)
end

local function onResults()
	if not (scan and scan.waiting) then return end

	scan.waiting = false
	local CAH = C_AuctionHouse
	local ok, results = pcall(CAH.GetBrowseResults)
	AH.Merge(ok and type(results) == "table" and results or NONE, scan.found)
	local full = CAH.HasFullBrowseResults()
	if not ns.Secret(full) and full == false and scan.pages < MORE_PAGES then
		scan.pages = scan.pages + 1
		return send(gen)
	end
	-- Past the page cap (or an unreadable answer) the group's later pages went unseen.
	if ns.Secret(full) or full ~= true then scan.missed[scan.at] = true end
	nextGroup()
end

function AH.Scan()
	if not open then return ns.log("open the Auction House first") end

	gen = gen + 1
	scan = { at = 0, pages = 0, ticket = 0, found = {}, queries = {}, missed = {} }
	ns.debug("ah: scan start at level %s", tostring(UnitLevel("player")))
	nextGroup()
end

function AH.Cancel()
	if scan then finish(false) end
end

local tried, hooked

-- Blizzard's browse list shows every browse result, so the player's own search would get our next query's rows.
local function autoScan()
	local AHF = AuctionHouseFrame
	if not (open and AHF and AHF:IsShown()) or scan then return end
	if not hooked then
		hooked = true
		hooksecurefunc(AHF, "SendBrowseQuery", function() pcall(AH.Cancel) end)
	end
	local now = time()
	if not ns.db.prefs.ahAuto or now - math.max(AH.LastScan() or 0, tried or 0) < AUTO_GAP then return end

	tried = now
	AH.Scan()
end

ns.On("AUCTION_HOUSE_SHOW", function()
	open = true
	-- Blizzard_AuctionHouseUI loads on demand from this same event, and its OnShow may send a favorites search; a second
	-- later the frame is up and that answer is in, so it cannot land in our first group.
	C_Timer.After(AUTO_DELAY, function()
		local ok, err = pcall(autoScan)
		if not ok then ns.debug("ah: auto scan failed: %s", tostring(err)) end
	end)
end)
ns.On("AUCTION_HOUSE_CLOSED", function()
	open = false
	AH.Cancel()
end)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", onResults)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", onResults)

---------------------------------------------------------------------------------------------------------------------
-- Rows

local function cheaper(a, b)
	local pa, pb = a.price or 0, b.price or 0
	if pa ~= pb then return pa < pb end
	return (a.rank or 0) > (b.rank or 0)
end

local SORT_KEY = {
	price = function(row) return row.price or 0 end,
	level = function(row) return row.rl end,
	gain = function(row) return row.gain end,
}

function AH.Sort(rows, column, desc, nameOf)
	local out, at = {}, {}
	for i, row in ipairs(rows) do out[i], at[row] = row, i end
	if not column then return out end

	local key = SORT_KEY[column] or function(row)
		local name = nameOf(row.itemID)
		return name and name:lower()
	end
	table.sort(out, function(a, b)
		local ka, kb = key(a), key(b)
		if ka == kb then return at[a] < at[b] end
		if ka == nil or kb == nil then return kb == nil end
		if desc then return ka > kb end
		return ka < kb
	end)
	return out
end

-- A copy of a Suggest row for the AH list: a bag row as it is, else on its AH offer; nil without one the preferences show.
local function offerRow(row, ctx, group)
	local copy, offer = { group = group }, (ns.AHCache or NONE)[row.itemID]
	for k, v in pairs(row) do copy[k] = v end
	local t = row.src.t
	if t == "bag" then return copy end
	if t == "bank" or t ~= "ah" and not offer then return nil end

	if t ~= "ah" then
		local src = { t = "ah", cost = offer.price, seen = offer.seen }
		local effort = ns.Effort.Of(src, ctx)
		if not effort then return nil end
		src.effort = effort
		copy.src, copy.effort, copy.rank = src, effort, ns.Effort.Rank(row.gain, effort)
	end
	copy.price = copy.src.cost
	return copy
end

function AH.Rows(ctx, suggest)
	suggest = suggest or ns.Suggest.For
	local Score, out, seen, states = ns.Score, {}, {}, {}
	for slot = 1, LAST_SLOT do
		local picked = {}
		-- Rings and trinkets come back from both slots of the pair (and one-handers from both hands): one row per item.
		for _, row in ipairs(suggest(slot, ctx)) do
			local group = GROUP[row.slot]
			local copy = #picked < PER_SLOT and group and not seen[row.itemID] and offerRow(row, ctx, group)
			if copy then seen[row.itemID], picked[#picked + 1] = true, copy end
		end
		table.sort(picked, cheaper)
		for _, row in ipairs(picked) do
			local future = row.future
			if ((ns.Items or NONE)[row.itemID] or NONE).rsMean then
				local st = future and (states[future] or Score.State(future)) or Score.Current()
				if future then states[future] = st end
				if st then row.lo, row.hi = Score.Range(row.itemID, st, row.slot) end
			end
			out[#out + 1] = row
		end
	end
	return out
end
