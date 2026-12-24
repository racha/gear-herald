-- Gear Herald tips (Herald Tips): now and then tells the player about gear worth going for, in chat, and lists it for the
-- page's Tips view (UI/Tips.lua). Tips are computed live from Suggest, never stored; only which tip keys were told, seen
-- or dismissed is kept, per character (ns.Char().tips). No frames.
--   Tips.Kind(row, ctx)      pure: "now" (bags, bank) | "quest" (Easy or Moderate) | "buy" (an affordable vendor, an AH
--                            offer seen within 12 h) | "dungeon" (an open, non-raid instance whose min level the player
--                            has reached) | nil.
--   Tips.Pick(now, ahead, ctx, prefs, state) -> tips   pure: now = Suggest.All(); ahead = { [slot] = Suggest.For(slot,
--                            ctx at level + AHEAD) } (11 and 13 hold their pair's rows). One { kind, key, row, rows,
--                            new, unseen, tracked = { [itemID] = bool } } per slot for now / quest / buy (Casual: +10% or
--                            an empty slot), one { kind = "dungeon", key, zone, name, min, max, bracket, rows, ... } per
--                            dungeon (Casual: 2 rows at least). Muted kinds and dismissed keys are left out. Ordered now,
--                            dungeon (bracket first, then highest min), quest, buy; by gain inside a kind.
--   Tips.Until(row, ctx) -> level | nil | false   the first level (STEP apart, within HORIZON) where a newly unlocked
--                            item (rl above the level the item is worn at, its quest or dungeon in reach) beats it by
--                            prefs.tipReplace % (REPLACE by default) in its slot; nil = lasts past the horizon; false = nothing to say (58+).
--   Tips.Lasting(untilLevel, wear, mode, rl?, level?)  pure: "good until ~L32" | "good for 12+ levels" | "from level 29"
--                            | nil (Detailed, cards); a sentence for Casual chat.
--   Tips.LastingOf(row, mode, compute?)  that text from the cache (compute fills a miss; the UI never computes);
--                            every gear, level or prefs change empties it, with mode Off too.
--   Tips.List() -> tips, ready   the cached list; ready is false while a refresh runs. {} with mode Off.
--   Tips.Refresh()           rebuilds the list, one job per frame, paused in combat; fires EG_TIPS_CHANGED when done.
--   Tips.Count() -> total, new   item rows listed, and those not seen in the Tips view yet.
--   Tips.Seen(), Tips.Dismiss(key, ...), Tips.Undismiss()   state changes (Undismiss brings every dismissed tip back);
--                            each fires EG_TIPS_CHANGED.
--   Tips.Dismissed()         the names of what was dismissed: dungeons, then items, sorted; "" for an item not loaded.
--   Tips.Track(itemID, slot) -> ok, why   Track.Add for the tip's row; why "tracked" | "owned" | "gone" (no longer one).
--   Tips.Check(reason, data?)  a trigger: level | login | zone | ready | death | leave | outgrown. Pended while
--                            blocked (combat, instance, taxi, dead, loading, the welcome not closed) or inside RATE of the
--                            last announcement (zone is dropped then); says nothing when nothing is new.
--   Tips.Announce(out, reason)  marks out.keys told, prints out.text() and fires EG_TIPS_ALERT(count, reason).
--   Tips.Store()             this character's { state, last?, level?, deaths?, deathAt? } (a session table without one).
--                            Says nothing at all before the Herald Tips setup (UI/TipsIntro.lua) is done.
--   /gh tips [reset|onboard] EG_SHOW_TIPS; reset forgets this character's tips; onboard opens the Herald Tips setup.
local _, ns = ...
local Tips = {}
ns.Tips = Tips

Tips.RATE, Tips.CASUAL_LEVELS, Tips.CASUAL_GAIN, Tips.AHEAD, Tips.HORIZON, Tips.STEP, Tips.REPLACE, Tips.MAX_LINES = 300, 3, 10, 5, 12, 1, 15, 6
Tips.DEATHS, Tips.DEATH_WINDOW, Tips.BEHIND, Tips.BEHIND_STEP, Tips.ZONE_BELOW, Tips.ZONE_ABOVE = 3, 1800, 10, 5, 5, 2

local NONE = {}
local SCAN, AH_AGE, NEAR_CAP, LAST_SLOT, THROTTLE, LINK_WAIT = 10, 43200, 58, 18, 0.5, 1
local DELAY = { level = 4, zone = 3, login = 20, leave = 5 }
local PAIR = { [12] = 11, [14] = 13 }
local ORDER = { now = 1, dungeon = 2, quest = 3, buy = 4 }
local KIND_PREF = { now = "tipNow", dungeon = "tipDungeon", quest = "tipQuest", buy = "tipBuy" }
-- login has no switch: it is the catch-up for level-ups made with the addon off.
local TRIGGER_PREF = { level = "tipOnLevel", zone = "tipOnZone", ready = "tipOnZone", death = "tipOnDeath", leave = "tipOnLeave", outgrown = "tipOutgrown" }
local PRIORITY = { level = 7, outgrown = 6, ready = 5, login = 4, leave = 3, death = 2, zone = 1 }
local PAPERDOLL = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
-- Death tips lead with what takes the hits.
local ARMOR = { [1] = true, [3] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true, [17] = true }
local WEAPON = { [16] = true, [17] = true, [18] = true }
local TRACK = "|cffffd100|Haddon:GearHerald:track:%d:%d|h[Track]|h|r"

local session = { state = {} }

local function store()
	local char = ns.db and ns.Char()
	if not char then return session end
	if type(char.tips) ~= "table" then char.tips = { state = {} } end
	char.tips.state = char.tips.state or {}
	return char.tips
end
Tips.Store = store

local function mode() return ns.db and ns.db.prefs.tips or "off" end

-- Off, or the setup not done yet: no trigger runs, nothing is pended.
local function silent() return mode() == "off" or not (ns.db.tipsIntro and ns.db.tipsIntro.done) end

local function playerLevel()
	local level = UnitLevel("player")
	if ns.Secret(level) or type(level) ~= "number" then return nil end
	return level
end

local function round(x) return math.floor(x + 0.5) end

---------------------------------------------------------------------------------------------------------------------
-- Pick

function Tips.Kind(row, ctx)
	local src = row.src or NONE
	local kind = ns.Effort.Kind(src, ctx)
	if kind == "bag" or kind == "bank" then return "now" end
	if kind == "quest" then return (row.effort or 5) <= 3 and "quest" or nil end
	if kind == "vendor" then return (not src.cost or src.cost <= (ctx.money or 0)) and "buy" or nil end
	if kind == "ah" then return src.seen ~= nil and (ctx.now or time()) - src.seen <= AH_AGE and "buy" or nil end
	if kind ~= "dungeon" then return nil end

	local zone = (ns.Zones or NONE)[src.zone]
	return zone and zone.inst and not zone.raid and (zone.min or 99) <= (ctx.playerLevel or 0) and "dungeon" or nil
end

local function on(prefs, kind) return prefs[KIND_PREF[kind]] ~= false end

local function gainOf(row) return row.empty and math.huge or row.gain or 0 end

local function passes(row, casual) return not casual or row.empty or (row.gain or 0) >= Tips.CASUAL_GAIN end

-- No stats, no weapon damage, no suffix: all its worth is an on-use or proc guess (Satchel of Potions), never worth a tip.
local function statless(row)
	local e = (ns.Items or NONE)[row.itemID]
	return e ~= nil and next(e.stats or NONE) == nil and not e.dps and not e.rsMean
end

local function tipOf(t, state)
	local s = state[t.key]
	t.row, t.new, t.unseen, t.tracked = t.rows[1], s == nil, s == nil or s == "told", {}
	for _, row in ipairs(t.rows) do t.tracked[row.itemID] = ns.Track ~= nil and ns.Track.Has(row.itemID) end
	return t
end

-- The slot's first bag or bank row, else its first quest or buy row among SCAN; dismissed keys are passed over.
local function slotTip(rows, slot, ctx, prefs, state, casual)
	local kind, pick, n = nil, nil, 0
	for _, row in ipairs(rows or NONE) do
		if row.slot == slot and not row.future then
			local k = Tips.Kind(row, ctx)
			if k == "dungeon" then k = nil end
			if k then n = n + 1 end
			local usable = k and (k == "now" or n <= SCAN) and on(prefs, k) and state[k .. ":" .. row.itemID] ~= "gone" and not statless(row)
			if usable and k == "now" then return k, row end
			if usable and not pick and passes(row, casual) then kind, pick = k, row end
		end
	end
	return kind, pick
end

local function before(a, b)
	if a.kind ~= b.kind then return ORDER[a.kind] < ORDER[b.kind] end
	if a.kind == "dungeon" and a.bracket ~= b.bracket then return a.bracket end
	if a.kind == "dungeon" and a.min ~= b.min then return a.min > b.min end
	local ga, gb = gainOf(a.row), gainOf(b.row)
	if ga ~= gb then return ga > gb end
	return a.key < b.key
end

local function byGain(a, b)
	local ga, gb = gainOf(a), gainOf(b)
	if ga ~= gb then return ga > gb end
	return a.itemID < b.itemID
end

function Tips.Pick(now, ahead, ctx, prefs, state)
	local m = prefs.tips or "casual"
	if m == "off" then return {} end

	local casual, out, zones, byZone = m == "casual", {}, {}, {}
	for slot = 1, LAST_SLOT do
		local kind, row = slotTip(now[slot], slot, ctx, prefs, state, casual)
		if row then out[#out + 1] = tipOf({ kind = kind, key = kind .. ":" .. row.itemID, rows = { row } }, state) end

		-- The slot's best row of every dungeon; one the player has outgrown only when it is the slot's best.
		local taken = {}
		for _, r in ipairs(on(prefs, "dungeon") and (ahead[slot] or ahead[PAIR[slot]]) or NONE) do
			local zone = r.slot == slot and Tips.Kind(r, ctx) == "dungeon" and r.src.zone
			local fits = zone and not taken[zone] and (not next(taken) or (ns.Zones[zone].max or 60) >= ctx.playerLevel)
			if fits and passes(r, casual) and not statless(r) and state["dungeon:" .. zone] ~= "gone" and state["dungeon:" .. zone .. ":" .. r.itemID] ~= "gone" then
				if not byZone[zone] then
					local z = ns.Zones[zone]
					byZone[zone] = { kind = "dungeon", key = "dungeon:" .. zone, zone = zone, name = z.name, min = z.min, max = z.max, bracket = z.min == ctx.playerLevel, rows = {} }
					zones[#zones + 1] = byZone[zone]
				end
				local rows = byZone[zone].rows
				rows[#rows + 1], taken[zone] = r, true
			end
		end
	end
	for _, t in ipairs(zones) do
		table.sort(t.rows, byGain)
		if #t.rows >= (casual and 2 or 1) and state[t.key] ~= "gone" then out[#out + 1] = tipOf(t, state) end
	end
	table.sort(out, before)
	return out
end

---------------------------------------------------------------------------------------------------------------------
-- How long an item lasts

-- When a replacement is really in reach, as Effort sees it: a quest chain once its top quest is at most 2 levels above
-- you (a level 30 pickup with level 40 quests is a level 38 item), a dungeon from its first level.
local function readyAt(r)
	local src = r.src or NONE
	local top = src.t == "quest" and (src.qlvl or src.lvl or 0) - 2 or src.zone and (ns.Zones[src.zone] or NONE).min or 0
	return math.max(r.rl or 0, top)
end

-- ponytail: one slot scan per level, up to 12 per item, run as jobs out of combat; upgrade path: one Build per level shared
-- across the items.
function Tips.Until(row, ctx)
	local Score, Suggest = ns.Score, ns.Suggest
	local entry = Score.FromLink(row.link or ("item:" .. row.itemID))
	if not entry then return false end

	local wear = math.max(ctx.playerLevel or ctx.level, row.rl or entry.rl or 0)
	if wear >= NEAR_CAP then return false end

	local worn, prefs = {}, {}
	for slot, e in pairs(ctx.equipped or Score.Equipped()) do worn[slot] = e end
	worn[row.slot] = entry
	for k, v in pairs(ctx.prefs or ns.db.prefs) do prefs[k] = v end
	prefs.onlyZone = false
	for level = wear + Tips.STEP, math.min(60, wear + Tips.HORIZON), Tips.STEP do
		local c = Suggest.Context(level)
		c.playerLevel, c.equipped, c.prefs = level, worn, prefs
		-- Rows wearable at wear already are today's upgrades; they only rank higher here because the weights change bracket.
		for _, r in ipairs(Suggest.For(row.slot, c)) do
			if r.gain < (prefs.tipReplace or Tips.REPLACE) then break end
			if r.itemID ~= row.itemID and (r.rl or 0) > wear and readyAt(r) <= level then return level end
		end
	end
	return nil
end

function Tips.Lasting(untilLevel, wear, m, rl, level)
	if m ~= "casual" then
		if rl and level and rl > level then return "from level " .. rl end
		if untilLevel == false then return nil end
		if untilLevel == nil then return "good for " .. Tips.HORIZON .. "+ levels" end
		return "good until ~L" .. untilLevel
	end
	if untilLevel == nil then return "a decent upgrade that will last for quite a bit" end
	if untilLevel == false then return "a quick upgrade" end
	if untilLevel - wear >= 8 then return "a decent upgrade that will last for quite a bit" end
	if untilLevel - wear >= 4 then return "a good upgrade for a few levels" end
	return "a quick upgrade"
end

local untilCache, lastCtx = {}, nil

local function untilKey(row, ctx) return (row.link or row.itemID) .. ":" .. tostring(ctx.playerLevel) .. ":" .. tostring(ctx.spec) end

local function untilOf(row, ctx)
	local key = untilKey(row, ctx)
	if untilCache[key] then return untilCache[key].v end

	local ok, v = pcall(Tips.Until, row, ctx)
	if not ok then
		ns.debug("tips: until %s: %s", tostring(row.itemID), tostring(v))
		v = false
	end
	untilCache[key] = { v = v }
	return v
end

function Tips.LastingOf(row, m, compute)
	local ctx = lastCtx or ns.Suggest.Context()
	local hit = untilCache[untilKey(row, ctx)]
	if not hit and not compute then return m ~= "casual" and row.rl and ctx.playerLevel and row.rl > ctx.playerLevel and "from level " .. row.rl or nil end

	local v = hit and hit.v
	if not hit then v = untilOf(row, ctx) end
	return Tips.Lasting(v, math.max(ctx.playerLevel or 0, row.rl or 0), m, row.rl, ctx.playerLevel)
end

---------------------------------------------------------------------------------------------------------------------
-- List and refresh

local list, ready, gen, jobs, paused, queued = {}, false, 0, {}, false, false
local lastNow, lastAhead
-- The dearest listed vendor price the player can pay and the cheapest one still out of reach.
local paid, unpaid = 0, math.huge

local function priceBounds(money)
	paid, unpaid = 0, math.huge
	for _, rows in pairs(lastNow) do
		for _, row in ipairs(rows) do
			local src = row.src or NONE
			local cost = src.t == "vendor" and src.cost
			if cost and cost <= money then paid = math.max(paid, cost) elseif cost then unpaid = math.min(unpaid, cost) end
		end
	end
end

local function run(my)
	if my ~= gen then return end
	if InCombatLockdown() then
		paused = true
		return
	end

	local job = table.remove(jobs, 1)
	if not job then return end
	local ok, err = pcall(job)
	if not ok then ns.debug("tips: %s", tostring(err)) end
	if my == gen and jobs[1] then C_Timer.After(0, function() run(my) end) end
end

function Tips.List()
	if mode() == "off" then return {}, true end
	return list, ready
end

function Tips.Refresh()
	gen, paused, jobs = gen + 1, false, {}
	if mode() == "off" then
		list, ready = {}, true
		return
	end

	ready = false
	local my, ctx = gen, ns.Suggest.Context()
	local level = ctx.playerLevel
	if ns.Secret(level) or type(level) ~= "number" then
		list, ready = {}, true
		return ns.Fire("EG_TIPS_CHANGED")
	end

	local ahead, aheadCtx, picked = {}, ns.Suggest.Context(math.min(60, level + Tips.AHEAD)), {}
	for slot = 1, LAST_SLOT do
		if not PAIR[slot] then jobs[#jobs + 1] = function() ahead[slot] = ns.Suggest.For(slot, aheadCtx) end end
	end
	jobs[#jobs + 1] = function()
		lastNow, lastAhead, lastCtx = ns.Suggest.All(), ahead, ctx
		priceBounds(ctx.money or 0)
		picked = Tips.Pick(lastNow, ahead, ctx, ns.db.prefs, store().state)
		-- Each before the last job, which publishes the list.
		for _, tip in ipairs(picked) do
			for _, row in ipairs(tip.rows) do table.insert(jobs, #jobs, function() untilOf(row, ctx) end) end
		end
	end
	jobs[#jobs + 1] = function()
		list, ready = picked, true
		ns.Fire("EG_TIPS_CHANGED")
	end
	run(my)
end

-- After a state or pref change: the same Suggest rows picked again, at once.
local function relist()
	if lastNow and lastCtx and ready then list = Tips.Pick(lastNow, lastAhead or NONE, lastCtx, ns.db.prefs, store().state) end
	ns.Fire("EG_TIPS_CHANGED")
end

local function refreshSoon()
	if queued then return end
	queued = true
	C_Timer.After(THROTTLE, function()
		queued = false
		Tips.Refresh()
	end)
end

local function invalidate()
	-- With mode Off the tooltip still reads and fills these; no refresh would replace them.
	untilCache, lastCtx = {}, nil
	if mode() == "off" then
		gen, list, ready = gen + 1, {}, true
		return
	end

	ready = false
	refreshSoon()
end

-- PLAYER_MONEY fires on every loot: only money crossing a listed vendor price changes a tip, and no gear or level did, so
-- what is known about how long items last stays.
ns.On("PLAYER_MONEY", function()
	local money = GetMoney()
	if mode() ~= "off" and lastNow and (money < paid or money >= unpaid) then refreshSoon() end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
	if not paused then return end
	paused = false
	run(gen)
end)

function Tips.Count()
	local total, new = 0, 0
	for _, tip in ipairs((Tips.List())) do
		total = total + #tip.rows
		if tip.unseen then new = new + #tip.rows end
	end
	return total, new
end

function Tips.Seen()
	local state, changed = store().state, false
	for _, tip in ipairs((Tips.List())) do
		local s = state[tip.key]
		if s == nil or s == "told" then state[tip.key], changed = "seen", true end
	end
	if changed then relist() end
end

function Tips.Dismiss(...)
	local state = store().state
	for _, key in ipairs({ ... }) do state[key] = "gone" end
	relist()
end

-- Older saves hold a used zonelater marker as "gone" too; it is no dismissed tip.
local function dismissed(key, v) return v == "gone" and not key:find("^zonelater:") end

function Tips.Undismiss()
	local state = store().state
	for key, v in pairs(state) do if dismissed(key, v) then state[key] = nil end end
	relist()
end

function Tips.Dismissed()
	local dungeons, items = {}, {}
	for key, v in pairs(store().state) do
		local gone = dismissed(key, v)
		local zone = gone and key:match("^dungeon:(%d+)$")
		local id = gone and not zone and tonumber(key:match(":(%d+)$"))
		if zone then dungeons[#dungeons + 1] = (ns.Zones[tonumber(zone)] or NONE).name or zone end
		if id then items[#items + 1] = C_Item.GetItemNameByID(id) or "" end
	end
	table.sort(dungeons)
	table.sort(items)
	for _, name in ipairs(items) do dungeons[#dungeons + 1] = name end
	return dungeons
end

function Tips.Track(id, slot)
	local row
	for _, tip in ipairs((Tips.List())) do
		for _, r in ipairs(tip.rows) do if r.itemID == id then row = row or r end end
	end
	for _, r in ipairs(not row and ns.Suggest.All()[slot] or NONE) do if r.itemID == id and r.slot == slot then row = row or r end end
	if not row then return false, "gone" end
	return ns.Track.Add(row)
end

---------------------------------------------------------------------------------------------------------------------
-- Chat

local function linkOf(id)
	local ok, name, link = pcall(C_Item.GetItemInfo, id)
	if ok and type(link) == "string" and not ns.Secret(link) then return link end
	if ok and type(name) == "string" and not ns.Secret(name) then return name end
	return "item " .. id
end

local function cached(id)
	local ok, _, link = pcall(C_Item.GetItemInfo, id)
	return ok and type(link) == "string" and not ns.Secret(link)
end

local function price(cost) return GetMoneyString and GetMoneyString(cost) or tostring(cost) end

local function slotName(slot) return ns.CharPage and ns.CharPage.SlotName(slot) or tostring(slot) end

local function nameIn(map, id) return id and ((ns[map] or NONE)[id] or NONE).n end

local function zoneName(id) return id and ((ns.Zones or NONE)[id] or NONE).name end

local function track(row) return string.format(TRACK, row.itemID, row.slot) end

local function gainText(row) return row.empty and "New" or string.format("+%d%%", round(row.gain or 0)) end

local function pressC() return ns.Pad and ns.Pad.On() and "open your Character window" or "press C" end

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

local function dpsText(row)
	if not WEAPON[row.slot] then return "" end
	local mine = ((ns.Items or NONE)[row.itemID] or NONE).dps or (ns.Score.FromLink("item:" .. row.itemID) or NONE).dps
	local worn = (ns.Score.Equipped()[row.slot] or NONE).dps
	if not (mine and worn) or mine - worn <= 0 then return "" end
	return string.format(" (+%.1f DPS)", mine - worn)
end

local function rollText(row)
	local ok, v = pcall(ns.Score.ForLink, row.link or ("item:" .. row.itemID))
	if not (ok and v and v.lo and v.hi) or round(v.lo) == round(v.hi) then return "" end
	return string.format(" %d%% to %d%% by roll", round(v.lo), round(v.hi))
end

local function whereText(row)
	local src = row.src or NONE
	local t, zone = src.t, zoneName(src.zone)
	if t == "bag" then return "in your bags" end
	if t == "bank" then return "in your bank" end
	if t == "ah" then return "Auction House, " .. price(src.cost or 0) end
	if t == "quest" then return "Quest: " .. (nameIn("Quests", src.id) or "a quest") .. (zone and ", " .. zone or "") end
	if t == "vendor" then return (nameIn("Npcs", src.id) or "A vendor") .. (zone and ", " .. zone or "") .. (src.cost and ", " .. price(src.cost) or "") end
	local boss = nameIn("Npcs", src.id)
	return (zone or "Somewhere") .. (boss and ", " .. boss or "")
end

-- Detailed: one line per item row.
local function detailLine(row, kind)
	local parts = { slotName(row.slot) .. " " .. linkOf(row.itemID) .. " " .. gainText(row) .. dpsText(row) .. rollText(row), whereText(row) }
	parts[#parts + 1] = Tips.LastingOf(row, "detailed", true)
	if kind ~= "now" then parts[#parts + 1] = track(row) end
	return table.concat(parts, " \194\183 ")
end

-- Casual: the headline tip as one sentence.
local function casualText(tip)
	local row = tip.row
	local link, src, slot = linkOf(row.itemID), row.src or NONE, slotName(row.slot):lower()
	if tip.kind == "dungeon" then
		local n = #tip.rows
		if tip.bracket and n >= 2 then return string.format("You just levelled enough to give %s a shot; %d items there can help you gear up, like %s.", tip.name, n, link) end
		return string.format("%s waiting in %s (level %d\226\128\147%d), like %s.", n == 1 and "1 upgrade is" or n .. " upgrades are", tip.name, tip.min, tip.max, link)
	end
	if tip.kind == "now" then
		local place = src.t == "bank" and "bank" or "bags"
		if row.empty then return string.format("%s in your %s fills your empty %s. Equip it!", link, place, slot) end
		return string.format("%s in your %s is a +%d%% upgrade for your %s. Equip it!", link, place, round(row.gain or 0), slot)
	end

	local lasting, zone = Tips.LastingOf(row, "casual", true), zoneName(src.zone)
	if tip.kind == "quest" then
		local how = (src.chain or 0) >= 2 and "start the quest chain " or "do the quest "
		return string.format("Hey! There is an easy upgrade for your %s ahead of you: %s%s%s to get %s, %s. %s", slot, how, nameIn("Quests", src.id) or "a quest", zone and " in " .. zone or "", link, lasting, track(row))
	end
	if src.t == "ah" then return string.format("%s is on the Auction House for %s: %s. %s", link, price(src.cost or 0), lasting, track(row)) end
	return string.format("%s%s sells %s%s: %s. %s", nameIn("Npcs", src.id) or "A vendor", zone and " in " .. zone or "", link, src.cost and " for " .. price(src.cost) or "", lasting, track(row))
end

local HEADLINE = { function(t) return t.kind == "dungeon" and t.bracket end, function(t) return t.kind == "now" end, function(t) return t.kind == "quest" end, function(t) return t.kind == "buy" end, function(t) return t.kind == "dungeon" end }

local function headline(tips)
	for _, match in ipairs(HEADLINE) do
		for _, t in ipairs(tips) do if match(t) then return t end end
	end
end

local function tail(more) return more > 0 and string.format(" (+%d more, %s)", more, pressC()) or " " .. pressC():gsub("^%l", string.upper) .. " for your tips." end

-- header, then one detail line per { row, kind }, at most MAX_LINES.
local function detailBlock(header, items)
	local lines = { header }
	for i, it in ipairs(items) do
		if i > Tips.MAX_LINES then
			lines[#lines + 1] = string.format("and %d more in Herald Tips (%s).", #items - Tips.MAX_LINES, pressC())
			break
		end
		lines[#lines + 1] = detailLine(it.row, it.kind)
	end
	return lines
end

local function itemsOf(tips)
	local out = {}
	for _, t in ipairs(tips) do for _, row in ipairs(t.rows) do out[#out + 1] = { row = row, kind = t.kind } end end
	return out
end

local function idsOf(items)
	local out = {}
	for i, it in ipairs(items) do out[i] = it.row.itemID end
	return out
end

local function keysOf(tips)
	local out = {}
	for i, t in ipairs(tips) do out[i] = t.key end
	return out
end

-- level and login: the tips' own lines. Casual one headline, Detailed a block.
local function tipLines(tips, header)
	local items = itemsOf(tips)
	return {
		keys = keysOf(tips), count = #items, ids = idsOf(items),
		text = function()
			if mode() ~= "casual" then return detailBlock(header, items) end
			local head = headline(tips)
			return { casualText(head) .. tail(#tips - 1) }
		end,
	}
end

-- A sentence about rows, with the rows as links (Casual, at most 3) or lines (Detailed).
local function rowLines(sentence, items, keys)
	return {
		keys = keys, count = #items, ids = idsOf(items),
		text = function()
			if mode() ~= "casual" then return detailBlock(sentence .. ":", items) end
			local links = {}
			for i = 1, math.min(3, #items) do links[i] = linkOf(items[i].row.itemID) end
			return { sentence .. ", like " .. table.concat(links, ", ") .. "." .. tail(0) }
		end,
	}
end

---------------------------------------------------------------------------------------------------------------------
-- Triggers

local function shallow(t)
	local out = {}
	for k, v in pairs(t) do out[k] = v end
	return out
end

-- New tips without their tracked rows; a new tip whose rows are all tracked is told silently.
local function freshTips(tips, state, kinds)
	local out = {}
	for _, tip in ipairs(tips) do
		if tip.new and (not kinds or kinds[tip.kind]) then
			local rows = {}
			for _, row in ipairs(tip.rows) do if not tip.tracked[row.itemID] then rows[#rows + 1] = row end end
			if rows[1] then
				local copy = shallow(tip)
				copy.rows, copy.row = rows, rows[1]
				out[#out + 1] = copy
			else
				state[tip.key] = "told"
			end
		end
	end
	return out
end

local function currentZone() return ns.Suggest.Context().zone end

-- The untracked rows of any listed tip whose source is in zone; prefix:<id> keys that are already set are left out.
local function rowsIn(tips, zone, prefix, state)
	local z = (ns.Zones or NONE)[zone] or NONE
	local ctx, items, keys, seen = { zone = zone, cont = z.cont }, {}, {}, {}
	for _, tip in ipairs(tips) do
		for _, row in ipairs(tip.rows) do
			local key = prefix .. row.itemID
			if not seen[row.itemID] and not tip.tracked[row.itemID] and not state[key] and ns.Effort.Here(row.src, ctx) then
				seen[row.itemID] = true
				items[#items + 1] = { row = row, kind = tip.kind }
				keys[#keys + 1] = key
			end
		end
	end
	return items, keys
end

local function inside()
	local ok, yes = pcall(IsInInstance)
	return not ok or ns.Secret(yes) or not not yes
end

local function prune(st, now)
	local kept = {}
	for _, t in ipairs(st.deaths or NONE) do if now - t <= Tips.DEATH_WINDOW then kept[#kept + 1] = t end end
	st.deaths = kept
	return kept
end

local BUILD = {}

function BUILD.level(tips, _, st)
	local level, fresh = playerLevel(), freshTips(tips, st.state)
	if not (level and fresh[1]) then return nil end
	if mode() == "casual" then
		local bracket = false
		for _, t in ipairs(fresh) do bracket = bracket or (t.kind == "dungeon" and t.bracket) end
		if not bracket and level - (st.level or 0) < Tips.CASUAL_LEVELS then return nil end
	end
	return tipLines(fresh, string.format("Level %d. %s you can go get:", level, plural(#itemsOf(fresh), "upgrade")))
end

function BUILD.login(tips, _, st)
	local level, fresh = playerLevel(), freshTips(tips, st.state)
	if not (level and fresh[1]) then return nil end
	if mode() == "casual" and st.level and level - st.level < Tips.CASUAL_LEVELS then return nil end
	return tipLines(fresh, string.format("Level %d. %s you can go get:", level, plural(#itemsOf(fresh), "upgrade")))
end

-- Once per zone per level, only zones that fit the level; a zone above it waits for the level-up that reaches it (ready).
function BUILD.zone(tips, _, st)
	local key, level, state = currentZone(), playerLevel(), st.state
	local zone = key and not ns.Secret(key) and (ns.Zones or NONE)[key]
	if not (zone and level and zone.min and zone.max) or zone.inst then return nil end
	if zone.max < level - Tips.ZONE_BELOW then return nil end
	if zone.min > level + Tips.ZONE_ABOVE then
		state["zonelater:" .. key] = state["zonelater:" .. key] or "told"
		return nil
	end
	local seen = "zoneseen:" .. key .. ":" .. level
	if state[seen] then return nil end

	local items, keys = rowsIn(tips, key, "zone:" .. key .. ":", state)
	if not items[1] then return nil end
	keys[#keys + 1] = seen
	return rowLines(string.format("%s. %s can be got here", zone.name, plural(#items, "upgrade")), items, keys)
end

function BUILD.ready(tips, _, st)
	local level, state = playerLevel(), st.state
	if not level then return nil end
	for key, s in pairs(state) do
		local id = s == "told" and tonumber(key:match("^zonelater:(%d+)$"))
		local zone = id and (ns.Zones or NONE)[id]
		if zone and (zone.min or 99) <= level then
			state[key] = "seen"
			local items, keys = rowsIn(tips, id, "zone:" .. id .. ":", state)
			if items[1] then return rowLines(string.format("You're ready for %s now: %s there", zone.name, plural(#items, "upgrade")), items, keys) end
		end
	end
end

local function weakFirst(worn, level)
	local function key(row)
		local w = worn[row.slot]
		return w and 1 or 0, ARMOR[row.slot] and 0 or 1, -(w and w.rl and level - w.rl or 0), -gainOf(row)
	end
	return function(a, b)
		local a1, a2, a3, a4 = key(a.row)
		local b1, b2, b3, b4 = key(b.row)
		if a1 ~= b1 then return a1 < b1 end
		if a2 ~= b2 then return a2 < b2 end
		if a3 ~= b3 then return a3 < b3 end
		if a4 ~= b4 then return a4 < b4 end
		return a.row.itemID < b.row.itemID
	end
end

function BUILD.death(tips, _, st)
	local now, level = time(), playerLevel()
	if not level or #prune(st, now) < Tips.DEATHS or now - (st.deathAt or 0) < Tips.DEATH_WINDOW then return nil end

	local fresh = freshTips(tips, st.state, { now = true, quest = true, buy = true })
	local items = itemsOf(fresh)
	if not items[1] then return nil end
	table.sort(items, weakFirst(ns.Score.Equipped(), level))
	local out = rowLines(string.format("Rough patch? %s nearby would make you sturdier", plural(#items, "easy upgrade")), items, keysOf(fresh))
	out.after = function()
		st.deaths, st.deathAt = {}, now
	end
	return out
end

local function dropsIn(row, inst)
	for _, src in ipairs(row.srcs or { row.src }) do if src.t == "drop" and src.zone == inst then return true end end
	return false
end

function BUILD.leave(_, inst, st)
	local zone = inst and (ns.Zones or NONE)[inst]
	if not (zone and zone.inst) or zone.raid then return nil end

	local all, items, keys, seen = ns.Suggest.All(), {}, {}, {}
	for slot = 1, LAST_SLOT do
		for _, row in ipairs(all[slot] or NONE) do
			local key = "leave:" .. inst .. ":" .. row.itemID
			if row.slot == slot and not row.future and not seen[row.itemID] and not st.state[key] and dropsIn(row, inst) and not (ns.Track and ns.Track.Has(row.itemID)) then
				seen[row.itemID] = true
				items[#items + 1] = { row = row, kind = "dungeon" }
				keys[#keys + 1] = key
			end
		end
	end
	if not items[1] then return nil end
	return rowLines(string.format("Still worth a rerun: %s left in %s", plural(#items, "upgrade"), zone.name), items, keys)
end

function BUILD.outgrown(_, _, st)
	local level = playerLevel()
	if not level then return nil end

	local worn, all, bucket, hits = ns.Score.Equipped(), ns.Suggest.All(), level - level % Tips.BEHIND_STEP, {}
	for _, slot in ipairs(PAPERDOLL) do
		local w = worn[slot]
		local lag, key = w and w.rl and level - w.rl, "outgrown:" .. slot .. ":" .. bucket
		if lag and lag >= Tips.BEHIND and not st.state[key] then
			local easy = {}
			for _, row in ipairs(all[slot] or NONE) do if row.slot == slot and not row.future and (row.effort or 5) <= 3 then easy[#easy + 1] = row end end
			if easy[1] then hits[#hits + 1] = { slot = slot, lag = lag, rows = easy, key = key } end
		end
	end
	if not hits[1] then return nil end
	table.sort(hits, function(a, b)
		if a.lag ~= b.lag then return a.lag > b.lag end
		return a.slot < b.slot
	end)

	local keys, ids, count = {}, {}, 0
	for i, h in ipairs(hits) do
		keys[i] = h.key
		count = count + #h.rows
		for _, row in ipairs(h.rows) do ids[#ids + 1] = row.itemID end
	end
	local function sentence(h) return string.format("Your %s is %d levels behind: %s.", slotName(h.slot):lower(), h.lag, (plural(#h.rows, "easy fix"):gsub("fixs$", "fixes"))) end
	return {
		keys = keys, count = count, ids = ids,
		text = function()
			if mode() == "casual" then return { sentence(hits[1]) .. tail(#hits - 1) } end
			local lines = {}
			for i, h in ipairs(hits) do if i <= Tips.MAX_LINES then lines[#lines + 1] = sentence(h) end end
			return lines
		end,
	}
end

local function triggerOn(reason)
	local pref = TRIGGER_PREF[reason]
	return not pref or ns.db.prefs[pref] ~= false
end

local function yes(fn, ...)
	if type(fn) ~= "function" then return false end
	local ok, v = pcall(fn, ...)
	return not ok or ns.Secret(v) or not not v
end

local loading = false

-- A secret or unreadable answer counts as blocked.
local function blocked()
	if InCombatLockdown() or loading or not (ns.db.guide and ns.db.guide.done) then return true end
	return inside() or yes(UnitOnTaxi, "player") or yes(UnitIsDeadOrGhost, "player")
end

local pending, retryQueued, rateTimer, waiting = {}, false, false, nil
local retry

local function pend(reason, data, wait)
	pending[reason] = data or true
	if not wait or rateTimer then return end

	rateTimer = true
	C_Timer.After(wait + 1, function()
		rateTimer = false
		retry()
	end)
end

-- Highest priority first; once one is said the rest meet the rate limit and wait for its timer (zone is dropped).
retry = function()
	local order = {}
	for reason in pairs(pending) do order[#order + 1] = reason end
	table.sort(order, function(a, b) return PRIORITY[a] > PRIORITY[b] end)
	for _, reason in ipairs(order) do
		local data = pending[reason]
		pending[reason] = nil
		Tips.Check(reason, data ~= true and data or nil)
	end
end

local function scheduleRetry()
	if mode() == "off" then pending = {} end
	if retryQueued or not next(pending) then return end

	retryQueued = true
	C_Timer.After(2, function()
		retryQueued = false
		retry()
	end)
end

function Tips.Check(reason, data)
	if silent() or not triggerOn(reason) then return end
	if blocked() then return pend(reason, data) end

	local st = store()
	local wait = Tips.RATE - (time() - (st.last or 0))
	if wait > 0 then
		if reason == "zone" then return end
		return pend(reason, data, wait)
	end

	local tips, isReady = Tips.List()
	if not isReady then
		if waiting and PRIORITY[waiting[1]] > PRIORITY[reason] then return pend(reason, data) end
		if waiting then pend(waiting[1], waiting[2]) end
		waiting = { reason, data }
		return
	end

	local ok, out = pcall(BUILD[reason], tips, data, st)
	if not ok then return ns.debug("tips: %s check: %s", reason, tostring(out)) end
	if out then Tips.Announce(out, reason) end
end

local function say(lines)
	ns.log(lines[1])
	for i = 2, #lines do print("   " .. lines[i]) end
end

function Tips.Announce(out, reason)
	local st = store()
	for _, key in ipairs(out.keys) do st.state[key] = "told" end
	st.last = time()
	if reason == "level" or reason == "login" then st.level = playerLevel() end
	if out.after then out.after() end

	local missing = false
	for _, id in ipairs(out.ids or NONE) do
		if not cached(id) then
			missing = true
			ns.Suggest.Load(id)
		end
	end
	local function speak() say(out.text()) end
	if missing then C_Timer.After(LINK_WAIT, function() pcall(speak) end) else speak() end
	relist()
	ns.Fire("EG_TIPS_ALERT", out.count, reason)
end

ns.On("EG_TIPS_CHANGED", function()
	if not (waiting and ready) then return end
	local w = waiting
	waiting = nil
	Tips.Check(w[1], w[2])
	scheduleRetry()
end)

local function later(reason, data)
	if silent() or not triggerOn(reason) then return end
	C_Timer.After(DELAY[reason] or 0, function() Tips.Check(reason, data) end)
end

---------------------------------------------------------------------------------------------------------------------
-- Events

for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "EG_SPEC_CHANGED", "PLAYER_LEVEL_UP", "EG_BAGS_CHANGED", "EG_BANK_CHANGED", "EG_PREFS_CHANGED", "EG_ITEMS_LOADED", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "SKILL_LINES_CHANGED", "MERCHANT_CLOSED", "CURRENCY_DISPLAY_UPDATE", "EG_TRACK_CHANGED" }) do
	ns.On(event, invalidate)
end

for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_CONTROL_GAINED", "PLAYER_UNGHOST", "PLAYER_ALIVE", "ZONE_CHANGED_NEW_AREA", "LOADING_SCREEN_DISABLED" }) do
	ns.On(event, scheduleRetry)
end

ns.On("LOADING_SCREEN_ENABLED", function() loading = true end)
ns.On("LOADING_SCREEN_DISABLED", function() loading = false end)

ns.On("PLAYER_LEVEL_UP", function()
	if silent() then return end
	C_Timer.After(DELAY.level, function()
		Tips.Check("level")
		Tips.Check("ready")
		Tips.Check("outgrown")
	end)
end)

local lastZone, wasInside, lastInst, loggedIn

-- Leaving an instance (inside, then not) tips about the one left, in place of the zone tip; a new zone key refreshes and
-- tips about the zone.
local function moved(login)
	local now, zone = inside(), currentZone()
	local left = wasInside and not now and lastInst
	if now and zone then lastInst = zone end
	if left then later("leave", left) end
	wasInside = now
	if zone == lastZone and not login then return end

	lastZone = zone
	invalidate()
	if not (login or left or now) then later("zone") end
end

ns.On("PLAYER_ENTERING_WORLD", function()
	if not ns.db then return end
	moved(not loggedIn)
	if loggedIn then return end

	loggedIn = true
	later("login")
end)
ns.On("ZONE_CHANGED_NEW_AREA", function() if ns.db then moved(false) end end)

ns.On("PLAYER_DEAD", function()
	if not ns.db or mode() == "off" or inside() then return end
	local st = store()
	local deaths = prune(st, time())
	deaths[#deaths + 1] = time()
end)
for _, event in ipairs({ "PLAYER_UNGHOST", "PLAYER_ALIVE" }) do
	ns.On(event, function()
		if ns.db and #((store().deaths) or NONE) >= Tips.DEATHS then Tips.Check("death") end
	end)
end

ns.On("EG_AH_SCANNED", invalidate)

function Tips.TrackClick(id, slot)
	local link = linkOf(id)
	local ok, why = Tips.Track(id, slot)
	if ok then return ns.log("Tracking " .. link .. ". " .. pressC():gsub("^%l", string.upper) .. " for the steps.") end
	if why == "tracked" then return ns.log(link .. " is already tracked.") end
	if why == "owned" then return ns.log("You already have " .. link .. ".") end
	ns.log(link .. " is no longer an upgrade.")
end

ns.On("PLAYER_LOGIN", function()
	if not (EventRegistry and EventRegistry.RegisterCallback) then return end
	EventRegistry:RegisterCallback("SetItemRef", function(_, link)
		local id, slot = tostring(link):match("^addon:GearHerald:track:(%d+):(%d+)$")
		if id then Tips.TrackClick(tonumber(id), tonumber(slot)) end
	end, Tips)
end)

function ns.commands.tips(args)
	local sub = (args[1] or ""):lower()
	if sub == "onboard" then
		if InCombatLockdown() then return ns.log("Herald Tips setup opens out of combat.") end
		return ns.TipsIntro and ns.TipsIntro.Open()
	end
	if sub ~= "reset" then return ns.Fire("EG_SHOW_TIPS") end

	local char = ns.Char()
	if char then char.tips = { state = {} } else session = { state = {} } end
	untilCache, pending, waiting = {}, {}, nil
	Tips.Refresh()
	ns.log("tips reset")
end
