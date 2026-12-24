-- Gear Herald suggestions: ranked upgrade rows from ns.Items, the bags, the saved bank and ns.AHCache (when AH.lua has filled it).
--   Suggest.For(slot, ctx)   slot = equipment slot id (1..18) or "all" (the best row per slot). Rows, highest gain first
--                            (then effort, rl, itemID):
--                            { itemID, slot, gain, effort, src, srcs, rl, rank, link?, reason?, empty?, future? } with gain at
--                            least Score.THRESHOLD, judged at the level the item is worn at, as Score.ForLink does:
--                            max(ctx.playerLevel, rl), or Judge's fromLevel when that is later (40 for an armor type), never
--                            past ctx.level (one Score.Build per level). srcs = up to 3 visible sources, easiest first, copies
--                            with .effort; src = srcs[1]. rl = the client's required level when it has the item (above 1), else
--                            Score.ReqLevel; the later level when an armor type is only worn from there. empty = the slot
--                            holds nothing. future = rl when it is above ctx.playerLevel (a look-ahead row, the UI marks it). ctx = { class, level (may look ahead), spec,
--                            faction, zone, cont, money, playerLevel?, prefs?, solo?, totals?, equipped?, bags?, skills?,
--                            standing?, done?, onQuest?, bank? }; equipped/bags/bank default to what the player wears, carries and
--                            kept in the bank (Score.FromLink entries), totals to the live ratings, solo to the prefs. A bank
--                            item that is also in the bags shows once, as the bag row (src { t = "bank" }, effort 1 otherwise). reason is Judge's
--                            note ("effects", "random"). A bind-on-pickup item's craft source needs ctx.skills to meet it
--                            (Effort.Best bop). A Forever-new copy (dupOf) ranks right behind its sourced twin
--                            when both are listed. Every carried and banked copy is judged: one row per itemID and target slot,
--                            the best roll. An owned item has no data or AH row, except a random-suffix one of which no
--                            owned roll is an upgrade.
--   Suggest.All()            { [slot 1..18] = rows } for the player now (rings and trinkets share one list, each row on
--                            the weaker slot of the pair); cached until gear, spec, level, carried gear (EG_BAGS_CHANGED),
--                            bank, ratings, prefs, AH scan, loaded items, zone key, the quest log or a needed standing change.
--   Suggest.Top(slot, n)     the first n rows of Suggest.All()[slot] that land on slot ({} when none).
--   Suggest.Warm()           loads era/fx/stub items of the player's level window into the client cache in the background
--                            (BATCH per TICK); EG_ITEMS_LOADED fires at most once per TICK while they arrive.
--                            Suggest.Warming() is true until the queue is sent.
--   Suggest.Context(level)   ctx for the player now, at level (default: own level plus prefs.ahead, at most 60), with skills and lazy standing / done
--                            / onQuest lookups; ctx.count(itemID) (bags and bank) and ctx.currency(currencyID), 0 when unreadable.
--   Suggest.Bags()           equippable bag items as Score.FromLink entries, cached until EG_BAGS_CHANGED, gear or loaded items.
--   EG_BAGS_CHANGED          fired at most once a frame after BAG_UPDATE_DELAYED, only when the carried gear links (bags
--                            0-4, sorted) changed: junk loot and moves within the bags fire nothing.
--   Suggest.Bank()           the character bank's items as Score.FromLink entries, from ns.Char().bank (the gear links saved the
--                            last time the bank was open; a session table while the character's name is secret).
--                            Suggest.InBank(itemID) is true when one of them is that item. EG_BANK_CHANGED fires when the
--                            saved list changes.
--   Suggest.Ignored()        { [itemID] = true }: the items the player hid; never suggested (list, bags, AH, tooltips).
--                            Per character; a session table while the character's name is secret.
--   Suggest.Ignore(itemID, on)  hides (on) or restores an item; hiding also untracks it. Fires EG_PREFS_CHANGED.
--   ns.AHCache[itemID] = { price = copper, seen = time }   AH.lua's contract; listed items must be in ns.Items.
-- The per-slot index of what a class can ever wear is built once per class.
local _, ns = ...
local Suggest = {}
ns.Suggest = Suggest
local Score, Effort = ns.Score, ns.Effort

local NONE, LAST_SLOT = {}, 18
local PAIRED, PAIR = { [11] = true, [12] = true }, { [12] = 11, [14] = 13 }
local OTHER = { [11] = 12, [12] = 11, [13] = 14, [14] = 13, [16] = 17, [17] = 16 }
local BATCH, TICK = 40, 0.5

local index = {}
local ownIgnored = {}

function Suggest.Ignored()
	local char = ns.db and ns.Char()
	return char and char.ignored or ownIgnored
end

function Suggest.Ignore(id, on)
	Suggest.Ignored()[id] = on and true or nil
	if on and ns.Track then ns.Track.Remove(id) end
	ns.Fire("EG_PREFS_CHANGED")
end

local function indexFor(class)
	if index[class] then return index[class] end

	local by = {}
	for slot = 1, LAST_SLOT do by[slot] = {} end
	for id, item in pairs(ns.Items or NONE) do
		if Score.CanUse(item, class, 60) then
			for _, slot in ipairs(Score.SlotsFor(item.slot, class) or NONE) do
				local list = by[slot]
				if list then list[#list + 1] = id end
			end
		end
	end
	index[class] = by
	return by
end

---------------------------------------------------------------------------------------------------------------------
-- Live item data

-- Live stats of era, effect and stub items, and the client's quality and required level; kept once found (the client
-- cache only grows). Misses are kept too, until the next EG_ITEMS_LOADED.
local live, info, noLive, noInfo = {}, {}, {}, {}

ns.On("EG_ITEMS_LOADED", function() noLive, noInfo = {}, {} end)

local function liveStats(id, cls)
	if live[id] == nil and not noLive[id] then
		local s, d = Score.LinkStats("item:" .. id, cls)
		if s and next(s) then live[id] = { stats = s, dps = d } else noLive[id] = true end
	end
	return live[id]
end

local function clientInfo(id)
	if info[id] or noInfo[id] then return info[id] end

	noInfo[id] = true
	local api = C_Item
	local get, cached = api and api.GetItemInfo, api and api.IsItemDataCachedByID
	if not get or (cached and not cached(id)) then return nil end
	local ok, name, _, q, _, rl = pcall(get, id)
	if not ok or not name or ns.Secret(q) or ns.Secret(rl) or type(q) ~= "number" then return nil end

	noInfo[id] = nil
	info[id] = { q = q, rl = type(rl) == "number" and rl or 0 }
	return info[id]
end

-- E9: a client level above 1 replaces ours; 0 or 1 on a quest reward is the quest's to gate, as in Score.ReqLevel.
local function levelOf(id, item)
	local client = clientInfo(id)
	if client and client.rl > 1 then return client.rl end
	return Score.ReqLevel(item)
end

local function hasQuest(item)
	for _, s in ipairs(item.src or NONE) do if s.t == "quest" then return true end end
	return false
end

-- What gets scored: the data entry, or a copy with live stats and level. Unrolled random-suffix items use the suffix
-- pool mean when the data has it (rsMean), else base stats with Judge's "random" note. nil for a stub the client has
-- not loaded yet, or one below green without a quest source. Items with effects or a set get a copy carrying itemID,
-- which Score.Fx looks them up by; ns.Items itself never gets one.
local function view(id, item, rl)
	local stats, dps = item.rsMean or item.stats, item.dps
	if item.era or item.fx or item.stub then
		local got = liveStats(id, item.cls)
		if got then stats, dps = got.stats, got.dps or dps end
	end
	if item.stub then
		local client = clientInfo(id)
		if not stats or not client or (client.q < 2 and not hasQuest(item)) then return nil end
	end
	local keyed = item.fx or item.set or (ns.Effects or NONE)[id]
	if not keyed and stats == item.stats and dps == item.dps and rl == Score.ReqLevel(item) then return item end

	return { itemID = id, slot = item.slot, cls = item.cls, sub = item.sub, rl = rl, allow = item.allow, spd = item.spd, fx = item.fx, set = item.set, rs = item.rs, rsMean = item.rsMean, stats = stats, dps = dps }
end

---------------------------------------------------------------------------------------------------------------------
-- Rows

-- The level an item is worn at, max(own level, rl), never past ctx.level: what is out of reach there stays unlisted.
local function wornAt(ctx, rl) return math.min(math.max(ctx.playerLevel or ctx.level, rl), ctx.level) end

-- The row for one candidate seen from slot (nil when it is no upgrade or nothing visible sells it), judged at the level
-- it is worn at (at = prepare's builder). Rings and trinkets look at both slots, so they land on the weaker one.
-- nil, true: an upgrade, but every source is hidden.
local function rowFor(id, item, slot, srcs, ctx, at, rl, bop)
	local only = not PAIRED[item.slot] and slot or nil
	local v = Score.Judge(item, at(wornAt(ctx, rl)), only)
	-- An armor type the class wears only from 40 is worn from there, as Score.ForLink judges it.
	if v.reason == "level" and v.fromLevel and v.fromLevel <= ctx.level then
		rl = v.fromLevel
		v = Score.Judge(item, at(rl), only)
	end
	if not v.canUse or not v.upgrade then return nil end

	local src, effort, list = Effort.Best(srcs, ctx, ctx.faction, bop, ((ns.Items or NONE)[id] or NONE).il)
	if not src then return nil, true end

	return { itemID = id, slot = v.slot, gain = v.gain, effort = effort, src = src, srcs = list, rl = rl, future = ctx.playerLevel and rl > ctx.playerLevel and rl or nil, rank = Effort.Rank(v.gain, effort), link = item.link, reason = v.reason, empty = v.empty }
end

-- Upgrade % first: effort filters the list (max effort, Never, only this zone), and Prefer / Avoid only break ties.
local function better(a, b)
	if a.gain ~= b.gain then return a.gain > b.gain end
	if a.effort ~= b.effort then return a.effort < b.effort end
	if a.rl ~= b.rl then return a.rl < b.rl end
	return a.itemID < b.itemID
end

-- A copy has no source of its own worth more than its twin's, so it never ranks above it.
local function twinsFirst(rows)
	local items = ns.Items or NONE
	for i = #rows, 1, -1 do
		local twin = (items[rows[i].itemID] or NONE).dupOf
		for j = twin and #rows or 0, i + 1, -1 do
			if rows[j].itemID == twin then
				table.insert(rows, j, table.remove(rows, i))
				break
			end
		end
	end
end

local erred

local function try(fn, ...)
	local ok, row, hidden = pcall(fn, ...)
	if ok then return row, hidden end

	ns.debug("suggest: item skipped: %s", tostring(row))
	if not erred then ns.log("an item could not be scored and was skipped: " .. tostring(row)) end
	erred = true
end

local BAG_SRC, BANK_SRC = { { t = "bag" } }, { { t = "bank" } }

local function goesIn(invType, class, slot)
	for _, s in ipairs(Score.SlotsFor(invType, class) or NONE) do if s == slot then return true end end
	return false
end

local function candidate(id, item, slot, ctx, at)
	local rl = levelOf(id, item)
	if rl > ctx.level then return nil end

	local entry = view(id, item, rl)
	if not entry then return nil end

	local srcs, offer = item.src, (ns.AHCache or NONE)[id]
	-- Bind on pickup with no known source: nothing to buy, nowhere to go (961 of the 972 such items are Forever
	-- placeholders like the "Restored" set), so it is never suggested.
	if not offer and item.bind == 1 and #(srcs or NONE) == 1 and srcs[1].t == "unknown" then return nil end
	if offer then
		srcs = { { t = "ah", cost = offer.price, seen = offer.seen } }
		for _, s in ipairs(item.src or NONE) do srcs[#srcs + 1] = s end
	end
	return rowFor(id, entry, slot, srcs, ctx, at, rl, item.bind == 1)
end

-- Ids the client said it has no data for (items Forever removed): never suggested again this session.
local missing = {}

local function sameStats(a, b)
	for key, x in pairs(a) do if b[key] ~= x then return false end end
	for key in pairs(b) do if a[key] == nil then return false end end
	return true
end

-- Another roll of the item can be better than the one the player has.
local function rolls(id) return ((ns.Items or NONE)[id] or NONE).rs end

local function slotRows(slot, ctx, at, bags, bank, worn)
	-- seen = no data row: hidden items, and what the player has unless another roll can be better. The pair's other slot
	-- counts as worn too: a ring judged from 11 may land on 12.
	local ignored, rows, best = Suggest.Ignored(), {}, {}
	local seen, on = setmetatable({}, { __index = ignored }), {}
	for _, s in ipairs(OTHER[slot] and { slot, OTHER[slot] } or NONE) do on[#on + 1] = worn[s] end
	-- A worn link without a roll (rsMean) scores as the data row does.
	for _, w in ipairs(on) do if w.itemID and (w.rsMean or not rolls(w.itemID)) then seen[w.itemID] = true end end

	-- ponytail: a second copy of a worn ring, trinket or one-hander with the same stats is never offered; count copies if
	-- players ask.
	local function isWorn(entry)
		for _, w in ipairs(on) do if w.itemID == entry.itemID and sameStats(w.stats or NONE, entry.stats or NONE) then return true end end
		return false
	end
	-- Bags go first, so they win a tie with the bank.
	for _, list in ipairs({ bags, bank }) do
		local src = list == bags and BAG_SRC or BANK_SRC
		for _, entry in ipairs(list) do
			local id = entry.itemID
			if not ignored[id] and goesIn(entry.slot, ctx.class, slot) then
				local row, hidden
				if not isWorn(entry) then row, hidden = try(rowFor, id, entry, slot, src, ctx, at, Score.ReqLevel(entry)) end
				if row or hidden or not rolls(id) then seen[id] = true end
				local key = row and id .. ":" .. row.slot
				if row and (not best[key] or row.gain > best[key].gain) then best[key] = row end
			end
		end
	end
	for _, row in pairs(best) do rows[#rows + 1] = row end

	local items = ns.Items or NONE
	for _, id in ipairs(indexFor(ctx.class)[slot] or NONE) do
		if not seen[id] and not missing[id] then rows[#rows + 1] = try(candidate, id, items[id], slot, ctx, at) end
	end
	table.sort(rows, better)
	twinsFirst(rows)
	return rows
end

-- at(level): the Score.Build state at level, one per distinct level; nil for an unknown spec.
local function prepare(ctx)
	local prefs = ctx.prefs or (ns.db and ns.db.prefs) or NONE
	local solo = ctx.solo
	if solo == nil then solo = prefs.solo end
	local equipped, states = ctx.equipped or Score.Equipped(), {}
	return function(level)
		if states[level] == nil then states[level] = Score.Build({ class = ctx.class, level = level, spec = ctx.spec, solo = solo, equipped = equipped, totals = ctx.totals }) or false end
		return states[level] or nil
	end, equipped
end

function Suggest.For(slot, ctx)
	local at, worn = prepare(ctx)
	if not at(wornAt(ctx, 0)) then return {} end

	local bags, bank = ctx.bags or Suggest.Bags(), ctx.bank or Suggest.Bank()
	if slot ~= "all" then return slotRows(slot, ctx, at, bags, bank, worn) end

	local best = {}
	for s = 1, LAST_SLOT do
		for _, row in ipairs(slotRows(s, ctx, at, bags, bank, worn)) do
			if not best[row.slot] or better(row, best[row.slot]) then best[row.slot] = row end
		end
	end
	local rows = {}
	for _, row in pairs(best) do rows[#rows + 1] = row end
	table.sort(rows, better)
	return rows
end

---------------------------------------------------------------------------------------------------------------------
-- All slots, cached

local cache, cacheZone, ratings, ratingsDirty

local function clear() cache = nil end
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "EG_SPEC_CHANGED", "PLAYER_LEVEL_UP", "EG_BAGS_CHANGED", "EG_BANK_CHANGED", "EG_PREFS_CHANGED", "EG_AH_SCANNED", "EG_ITEMS_LOADED", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "SKILL_LINES_CHANGED", "MERCHANT_CLOSED", "CURRENCY_DISPLAY_UPDATE" }) do ns.On(event, clear) end

-- The ratings Score.Caps reads (melee and spell hit, expertise, defense); no other rating moves a score.
local CAP_RATINGS = { CR_HIT_MELEE or 6, CR_HIT_SPELL or 8, CR_EXPERTISE or 24, CR_DEFENSE_SKILL or 2 }

local function ratingTotals()
	local out = {}
	for i, index in ipairs(CAP_RATINGS) do
		local ok, v = pcall(GetCombatRating, index)
		out[i] = ok and not ns.Secret(v) and type(v) == "number" and v or 0
	end
	return table.concat(out, ",")
end

-- COMBAT_RATING_UPDATE fires on every buff that touches a rating; a rebuild mid-fight is wasted, so it waits.
local function onRatings()
	if InCombatLockdown and InCombatLockdown() then
		ratingsDirty = true
		return
	end
	ratingsDirty = false
	local now = ratingTotals()
	if now == ratings then return end

	ratings = now
	clear()
end
ns.On("COMBAT_RATING_UPDATE", onRatings)
ns.On("PLAYER_REGEN_ENABLED", function() if ratingsDirty then onRatings() end end)

function Suggest.All()
	if cache then return cache end

	local ctx = Suggest.Context()
	if ns.Secret(ctx.level) or type(ctx.level) ~= "number" then return {} end

	local at, worn = prepare(ctx)
	cache, cacheZone, ratings = {}, ctx.zone, ratingTotals()
	if not at(wornAt(ctx, 0)) then return cache end

	local bags, bank = Suggest.Bags(), Suggest.Bank()
	for slot = 1, LAST_SLOT do cache[slot] = PAIR[slot] and cache[PAIR[slot]] or slotRows(slot, ctx, at, bags, bank, worn) end
	return cache
end

function Suggest.Top(slot, n)
	local out = {}
	for _, row in ipairs(Suggest.All()[slot] or NONE) do
		if #out >= n then break end
		if row.slot == slot then out[#out + 1] = row end
	end
	return out
end

---------------------------------------------------------------------------------------------------------------------
-- Warm-up: era and effect items carry stale or missing stats in the data, stubs none; the client has the real ones.

local queue, waiting, warming, flushing = {}, {}, false, false

local function tick()
	for _ = 1, BATCH do
		local id = table.remove(queue)
		if not id then break end
		waiting[id] = true
		pcall(C_Item.RequestLoadItemDataByID, id)
	end
	if #queue == 0 then
		warming = false
		return
	end
	C_Timer.After(TICK, tick)
end

-- ponytail: whole level window per class, about 1,000 requests once per client cache; narrow to top candidates if it stutters
function Suggest.Warm()
	if warming or not (C_Item and C_Item.RequestLoadItemDataByID and C_Timer and C_Timer.After) then return end

	local _, class = UnitClass("player")
	local level = UnitLevel("player")
	if not class or ns.Secret(level) or type(level) ~= "number" then return end

	local items, seen = ns.Items or NONE, {}
	queue = {}
	for slot = 1, LAST_SLOT do
		for _, id in ipairs(indexFor(class)[slot] or NONE) do
			local item = items[id]
			if not seen[id] and (item.era or item.fx or item.stub) and live[id] == nil then
				seen[id] = true
				local at = item.stub and (item.lv or level) or Score.ReqLevel(item)
				if at >= level - 10 and at <= level then queue[#queue + 1] = id end
			end
		end
	end
	if #queue == 0 then return end

	warming = true
	tick()
end

function Suggest.Warming() return warming end

-- One item the client has not loaded (a worn piece the data lacks): load it, and the page refreshes when it lands.
function Suggest.Load(id)
	-- A failed load fires EG_ITEMS_LOADED as well, and whoever redraws on it would ask again without end.
	if missing[id] then return end

	waiting[id] = true
	pcall(C_Item.RequestLoadItemDataByID, id)
end

ns.On("ITEM_DATA_LOAD_RESULT", function(id, ok)
	if ns.Secret(id) or not waiting[id] then return end

	waiting[id] = nil
	if not ok then missing[id] = true end
	if flushing then return end
	flushing = true
	C_Timer.After(TICK, function()
		flushing = false
		ns.Fire("EG_ITEMS_LOADED")
	end)
end)

---------------------------------------------------------------------------------------------------------------------
-- Player

-- Kept until the carried gear changes (EG_BAGS_CHANGED), gear is worn or an item loads.
local bagCache, bagSig, bagQueued

function Suggest.Bags()
	if bagCache then return bagCache end

	local out, get = {}, C_Container
	if not get then return out end

	for bag = 0, 4 do
		for i = 1, get.GetContainerNumSlots(bag) or 0 do
			local link = get.GetContainerItemLink(bag, i)
			local entry = link and not ns.Secret(link) and Score.FromLink(link)
			if entry then out[#out + 1] = entry end
		end
	end
	bagCache = out
	return out
end

-- A link the client cannot place counts as gear, so an unknown item never hides a change.
local function isGear(link)
	local ok, _, _, _, loc = pcall(C_Item.GetItemInfoInstant, link)
	return not ok or ns.Secret(loc) or Score.INVTYPE[loc] ~= nil
end

-- The carried gear links, sorted: looting junk or moving gear between slots leaves it alone.
local function bagSignature()
	local links, get = {}, C_Container
	if not get then return "" end

	for bag = 0, 4 do
		for i = 1, get.GetContainerNumSlots(bag) or 0 do
			local link = get.GetContainerItemLink(bag, i)
			if link and not ns.Secret(link) and isGear(link) then links[#links + 1] = link end
		end
	end
	table.sort(links)
	return table.concat(links, "\n")
end

local function checkBags()
	bagQueued = false
	local sig = bagSignature()
	if sig == bagSig then return end

	bagSig, bagCache = sig, nil
	ns.Fire("EG_BAGS_CHANGED")
end

-- BAG_UPDATE_DELAYED comes in bursts while looting: one look per frame.
ns.On("BAG_UPDATE_DELAYED", function()
	if bagQueued then return end

	bagQueued = true
	C_Timer.After(0, checkBags)
end)
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "EG_ITEMS_LOADED" }) do ns.On(event, function() bagCache = nil end) end

---------------------------------------------------------------------------------------------------------------------
-- Bank: the gear links of the character bank tabs, saved while the bank is open (the client reads no bank slot otherwise)

-- Enum.BagIndex.CharacterBankTab_1 .. _9; the warband tabs after them are not ours.
local FIRST_TAB, LAST_TAB, BANK_CAP = 6, 14, 200
local bankOpen, sessionBank, bankIds = false, {}, nil

local function bankLinks()
	local char = ns.db and ns.Char()
	return char and char.bank or sessionBank
end

function Suggest.Bank()
	local out = {}
	for _, link in ipairs(bankLinks()) do
		local entry = Score.FromLink(link)
		if entry then out[#out + 1] = entry end
	end
	return out
end

function Suggest.InBank(id)
	if not bankIds then
		bankIds = {}
		for _, link in ipairs(bankLinks()) do
			local n = tonumber(link:match("item:(%d+)"))
			if n then bankIds[n] = true end
		end
	end
	return bankIds[id] == true
end

-- Nothing is saved when the bank reports no slots (not loaded yet): that would wipe the list.
local function snapshotBank()
	local get = C_Container
	if not (bankOpen and get) then return end

	local links, slots = {}, 0
	local first, last = Enum and Enum.BagIndex and Enum.BagIndex.CharacterBankTab_1 or FIRST_TAB, Enum and Enum.BagIndex and Enum.BagIndex.CharacterBankTab_9 or LAST_TAB
	for bag = first, last do
		local size = get.GetContainerNumSlots(bag)
		size = type(size) == "number" and not ns.Secret(size) and size or 0
		slots = slots + size
		for i = 1, size do
			local ok, link = pcall(get.GetContainerItemLink, bag, i)
			if ok and type(link) == "string" and not ns.Secret(link) and #links < BANK_CAP and isGear(link) then links[#links + 1] = link end
		end
	end
	if slots == 0 then return end

	local old = bankLinks()
	if table.concat(old, "\n") == table.concat(links, "\n") then return end

	local char = ns.db and ns.Char()
	if char then char.bank = links else sessionBank = links end
	ns.Fire("EG_BANK_CHANGED")
end

ns.On("BANKFRAME_OPENED", function()
	bankOpen = true
	snapshotBank()
end)
ns.On("BANKFRAME_CLOSED", function() bankOpen = false end)
ns.On("PLAYERBANKSLOTS_CHANGED", snapshotBank)
ns.On("BAG_UPDATE_DELAYED", snapshotBank)
ns.On("EG_BANK_CHANGED", function() bankIds = nil end)

-- { [id] = read(id) } filled on first look; a failing call or a secret answer counts as false.
local function lazy(read)
	return setmetatable({}, { __index = function(t, id)
		local ok, v = pcall(read, id)
		v = ok and not ns.Secret(v) and v or false
		rawset(t, id, v)
		return v
	end })
end

-- By id, not by walking the list: lines under a header the Skills page has collapsed are not in the list.
local function skill(id)
	local line = C_SkillInfo.GetSkillLineInfoByID(id)
	return line and line.rank
end

local function standing(id) return C_Reputation.GetFactionDataByID(id).reaction end

-- The player's standing with every faction a source asks for (19 in the data). UPDATE_FACTION fires on every kill: one
-- look a frame, and only a standing that moved clears the caches. An unreadable one keeps its last value.
local standings, standingsQueued

local function checkStandings()
	standingsQueued = false
	if not standings then
		standings = {}
		for _, item in pairs(ns.Items or NONE) do
			for _, s in ipairs(item.src or NONE) do if s.rep then standings[s.rep.f] = false end end
		end
	end

	local moved = false
	for id, old in pairs(standings) do
		local ok, now = pcall(standing, id)
		if ok and not ns.Secret(now) and now and now ~= old then standings[id], moved = now, true end
	end
	if moved then ns.Fire("EG_PREFS_CHANGED") end
end

ns.On("UPDATE_FACTION", function()
	if standingsQueued then return end

	standingsQueued = true
	C_Timer.After(0, checkStandings)
end)

local function done(id) return C_QuestLog.IsQuestFlaggedCompleted(id) end
local function onQuest(id) return C_QuestLog.IsOnQuest(id) end

-- A secret or unreadable level passes through; the callers refuse it.
local function lookAhead(own)
	local ahead = ns.db and ns.db.prefs.ahead or 0
	if ahead == 0 or ns.Secret(own) or type(own) ~= "number" then return own end
	return math.min(60, own + ahead)
end

-- The ns.Zones key for a map the player stands on: a dungeon's lower floor counts as the floor its map group lists, a
-- cave or sub-map as the nearest listed parent; the map itself when nothing matches.
local function zoneKey(id)
	local zones, at = ns.Zones or NONE, id
	for _ = 1, 8 do
		if not at or zones[at] then return at or id end
		local group = C_Map.GetMapGroupID and C_Map.GetMapGroupID(at)
		for _, floor in ipairs(group and C_Map.GetMapGroupMembersInfo(group) or NONE) do if zones[floor.mapID] then return floor.mapID end end
		local info = C_Map.GetMapInfo and C_Map.GetMapInfo(at)
		at = info and info.parentMapID
	end
	return id
end

local function currentZone()
	local zone = C_Map and C_Map.GetBestMapForUnit("player")
	return zone and zoneKey(zone)
end

-- A new area inside the same zone key (a town, a sub-zone) changes no row.
ns.On("ZONE_CHANGED_NEW_AREA", function() if cache and currentZone() ~= cacheZone then clear() end end)

-- Bags and bank; a currency's quantity. A failing call or a secret answer reads 0.
local function itemCount(id) return C_Item.GetItemCount(id, true) end
local function currency(id) return C_CurrencyInfo.GetCurrencyInfo(id).quantity end

function Suggest.Context(level)
	local _, class = UnitClass("player")
	local own, zone = UnitLevel("player"), currentZone()
	local here = zone and ns.Zones and ns.Zones[zone]
	local counts, currencies = lazy(itemCount), lazy(currency)
	return {
		class = class, level = level or lookAhead(own), playerLevel = own, spec = ns.Spec.Current(), faction = UnitFactionGroup("player"),
		zone = zone, cont = here and here.cont, money = GetMoney(), skills = lazy(skill), standing = lazy(standing), done = lazy(done),
		onQuest = lazy(onQuest), count = function(id) return counts[id] or 0 end, currency = function(id) return currencies[id] or 0 end,
	}
end
