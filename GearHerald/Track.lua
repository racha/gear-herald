-- Gear Herald tracker store: the items the player tracks with "Get Item" (at most CAP, oldest first), the source each is
-- tracked by and when one is done. No frames; UI/Tracker.lua draws it and UI/CharDetail.lua holds the button.
-- An item is done when it is in the bags, equipped or in the saved bank snapshot (C_Item counts, never the loot chat: Forever
-- marks loot lines secret).
--   Track.CAP                tracked items at most (5).
--   Track.Key(src)           "t:id" of a source: quest:166 drop:644 vendor:167 object:50 craft:164 (profession) ah:0 world:0 bag:0.
--   Track.List()             the live array { { id, slot, src = key, added, gain? } } (stored per character); do not change it outside Track.
--   Track.Has(itemID), Track.Full()
--   Track.Add(row)           row = { itemID, slot, src, gain, empty? }. true, or false and why: "tracked" | "owned" (already in your bags or
--                            worn: nothing is tracked) | "full". Fires EG_TRACK_CHANGED.
--   Track.Remove(itemID)     true when it was tracked. Fires EG_TRACK_CHANGED.
--   Track.Pick(entry, sources, ctx) -> src, changed   the entry's own source while it is still possible, else the easiest one.
--   Track.Blocks()           one table per entry for the tracker: { id, slot, name?, quality?, gainText, stale, src, kind, label, steps, owned,
--                            equipped, complete }. steps = {} without CharDetail.Steps. A source that died is replaced here
--                            (EG_TRACK_CHANGED, one chat line).
--   Track.Check()            removes every entry that is now in the bags or worn and announces it.
--   EG_TRACK_CHANGED         an item was added, removed or re-sourced.
--   Track.Here(ctx)          pure: { { entry, src } } for the tracked items that can be got in ctx.zone (an instance from its entrance
--                            too): the tracked source first, then the others; other faction, a class-locked or done quest never.
--   EG_TRACKED_HERE(itemID, entry, src, text)  on entering a zone (ZONE_CHANGED_NEW_AREA, PLAYER_ENTERING_WORLD) where a tracked item can be got,
--                            once per item per visit (again after you leave and come back), when prefs.alertZone. text = "drops from
--                            Edwin VanCleef" | "Quest: The Corrupter" | the step label. One chat line goes with it; in combat both wait for
--                            PLAYER_REGEN_ENABLED.
--   EG_GEAR_OBTAINED(itemID, entry)  the item landed in the bags (or was worn) and is no longer tracked. entry = { id, slot, src, added,
--                            gain?, gainText } ("Head +24%" | "Head New"). In combat it waits for PLAYER_REGEN_ENABLED, so the
--                            listener can draw at once; several arrive in the order they were obtained.
local _, ns = ...
local Track = {}
ns.Track = Track
Track.CAP = 5

local NONE = {}
local FACTION = { Alliance = 1, Horde = 2 }
-- With a secret character name there is no saved store; the list then lives for the session only.
local session, held = {}, {}

local function list()
	local char = ns.db and ns.Char()
	return char and char.tracked or session
end

local function ask(fn, ...)
	local ok, v = pcall(fn, ...)
	if ok and not ns.Secret(v) then return v end
end

local function owned(id) return not not (ask(C_Item.IsEquippedItem, id) or (ask(C_Item.GetItemCount, id, false) or 0) > 0 or ns.Suggest.InBank(id)) end

local function inCombat() return not not (InCombatLockdown and InCombatLockdown()) end

function Track.Key(src) return src.t .. ":" .. (src.id or src.prof or 0) end

function Track.List() return list() end

local function find(id)
	for i, e in ipairs(list()) do if e.id == id then return i, e end end
end

function Track.Has(id) return find(id) ~= nil end

function Track.Full() return #list() >= Track.CAP end

function Track.Add(row)
	local id = row.itemID
	if Track.Has(id) then return false, "tracked" end
	if owned(id) then return false, "owned" end
	if Track.Full() then return false, "full" end

	local entries = list()
	entries[#entries + 1] = { id = id, slot = row.slot, src = row.src and Track.Key(row.src) or nil, added = time(), gain = not row.empty and row.gain and math.floor(row.gain + 0.5) or nil }
	ns.Fire("EG_TRACK_CHANGED")
	return true
end

function Track.Remove(id)
	local i = find(id)
	if not i then return false end

	table.remove(list(), i)
	ns.Fire("EG_TRACK_CHANGED")
	return true
end

---------------------------------------------------------------------------------------------------------------------
-- Source choice

-- The AH listing first (when scanned), then the data's own sources in their order.
local function sources(id)
	local out, offer = {}, (ns.AHCache or NONE)[id]
	if offer then out[1] = { t = "ah", cost = offer.price, seen = offer.seen } end
	for _, s in ipairs(((ns.Items or NONE)[id] or NONE).src or NONE) do out[#out + 1] = s end
	return out
end

-- ctx.owned says the item is already yours; prefs (Never, max effort, only this zone) never drop a tracked source.
function Track.Pick(entry, srcs, ctx)
	local mine, done, valid = FACTION[ctx.faction], ctx.done or NONE, {}
	for _, s in ipairs(srcs) do
		if not (s.fac and mine and s.fac ~= mine) and not (s.t == "quest" and done[s.id]) then valid[#valid + 1] = s end
	end
	for _, s in ipairs(valid) do if Track.Key(s) == entry.src then return s, false end end

	local pick = ns.Effort.Best(valid, ctx, ctx.faction) or valid[1] or { t = ctx.owned and "bag" or "unknown" }
	return pick, Track.Key(pick) ~= entry.src
end

---------------------------------------------------------------------------------------------------------------------
-- Blocks

local function slotName(slot) return ns.CharPage and ns.CharPage.SlotName(slot) or tostring(slot) end

-- A stored gain of nil is an empty slot (Add drops it then).
local function gainText(e, verdict)
	local gain, empty = e.gain, e.gain == nil
	if verdict and verdict.upgrade and verdict.gain then gain, empty = verdict.gain, verdict.empty end
	return slotName(e.slot) .. " " .. (empty and "New" or string.format("+%d%%", math.floor(gain + 0.5)))
end

local function stale(verdict, have) return not have and verdict ~= nil and verdict.upgrade == false and verdict.empty ~= true end

local function itemName(id)
	local ok, name, _, quality = pcall(C_Item.GetItemInfo, id)
	if ok and name and not ns.Secret(name) and not ns.Secret(quality) then return name, quality end
end

local function steps(src, e, ctx)
	local detail, item = ns.CharDetail, (ns.Items or NONE)[e.id]
	if not (detail and detail.Steps and detail.Env) then return nil end

	local row = { itemID = e.id, slot = e.slot, rl = item and ns.Score.ReqLevel(item) or nil }
	local ok, out = pcall(function() return detail.Steps(src, row, detail.Env(row, ctx)) end)
	if not ok then ns.debug("track steps %s: %s", tostring(e.id), tostring(out)) end
	return ok and out or nil
end

function Track.Blocks()
	local out, entries, repicked = {}, list(), false
	if not entries[1] then return out end

	local ctx = ns.Suggest.Context()
	for _, e in ipairs(entries) do
		local id, have = e.id, owned(e.id)
		local src, changed = Track.Pick(e, sources(id), setmetatable({ owned = have }, { __index = ctx }))
		local old = e.src
		if changed then e.src, repicked = Track.Key(src), true end

		local name, quality = itemName(id)
		local built = steps(src, e, ctx)
		local kind, label = built and built.kind or ns.Effort.Kind(src, ctx), built and built.label
		if changed and old and not have then ns.log(string.format("%s: the old way is gone, now via %s.", name or "An item", label or kind)) end

		local verdict = ns.Score.ForLink("item:" .. id)
		out[#out + 1] = {
			id = id, slot = e.slot, name = name, quality = quality, gainText = gainText(e, verdict), stale = stale(verdict, have),
			src = src, kind = kind, label = label, steps = built and built.steps or {}, owned = have, equipped = not not ask(C_Item.IsEquippedItem, id), complete = have,
		}
	end
	if repicked then ns.Fire("EG_TRACK_CHANGED") end
	return out
end

---------------------------------------------------------------------------------------------------------------------
-- Zone alerts

local function usable(src, ctx)
	local mine = FACTION[ctx.faction]
	if src.fac and mine and src.fac ~= mine then return false end
	if src.cls and ns.Score and not ns.Score.ClassAllowed(src.cls, ctx.class) then return false end
	return not (src.t == "quest" and (ctx.done or NONE)[src.id])
end

function Track.Here(ctx)
	local out = {}
	for _, e in ipairs(list()) do
		local srcs = (((ns.Items or NONE)[e.id] or NONE).src) or NONE
		local ordered = {}
		for _, s in ipairs(srcs) do if Track.Key(s) == e.src then ordered[#ordered + 1] = s end end
		for _, s in ipairs(srcs) do if Track.Key(s) ~= e.src then ordered[#ordered + 1] = s end end
		for _, s in ipairs(ordered) do
			if usable(s, ctx) and ns.Effort.Here(s, ctx) then
				out[#out + 1] = { entry = e, src = s }
				break
			end
		end
	end
	return out
end

local WHERE = { drop = "Npcs", vendor = "Npcs", quest = "Quests" }

-- The step label of Blocks, with who gives it when the data names them.
local function hereText(e, src, ctx)
	local built = steps(src, e, ctx)
	local label = built and built.label or ns.Effort.Kind(src, ctx)
	local name = ((ns[WHERE[src.t] or ""] or NONE)[src.id] or NONE).n
	if not name then return label end
	return src.t == "drop" and "drops from " .. name or label .. ": " .. name
end

-- id -> the source zone it was announced for; cleared once the item is no longer here, so coming back announces again.
local told, heldHere = {}, {}

local function announce(hit, text)
	local entry = hit.entry
	local _, _, link = pcall(C_Item.GetItemInfo, entry.id)
	if type(link) ~= "string" or ns.Secret(link) then link = itemName(entry.id) or ("item " .. entry.id) end
	ns.log(string.format("Tracked gear here: %s (%s)", link, text))
	ns.Fire("EG_TRACKED_HERE", entry.id, entry, hit.src, text)
end

local function zoneCheck()
	if not (ns.db and ns.db.prefs.alertZone) or not list()[1] then return end

	local ctx = ns.Suggest.Context()
	if not ctx.zone or ns.Secret(ctx.zone) then return end

	local here = {}
	for _, hit in ipairs(Track.Here(ctx)) do
		local id, zone = hit.entry.id, hit.src.zone
		here[id] = true
		if told[id] ~= zone then
			told[id] = zone
			local text = hereText(hit.entry, hit.src, ctx)
			if inCombat() then heldHere[#heldHere + 1] = { hit = hit, text = text } else announce(hit, text) end
		end
	end
	for id in pairs(told) do if not here[id] then told[id] = nil end end
end

for _, event in ipairs({ "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do ns.On(event, zoneCheck) end

---------------------------------------------------------------------------------------------------------------------
-- Done: in the bags or worn

local function deliver(e)
	if inCombat() then
		held[#held + 1] = e
		return
	end
	ns.Fire("EG_GEAR_OBTAINED", e.id, e)
end

function Track.Check()
	local entries, got = list(), {}
	for i = #entries, 1, -1 do
		if owned(entries[i].id) then table.insert(got, 1, table.remove(entries, i)) end
	end
	if not got[1] then return end

	for _, e in ipairs(got) do
		local ok, verdict = pcall(ns.Score.ForLink, "item:" .. e.id)
		e.gainText = gainText(e, ok and verdict or nil)
	end
	ns.Fire("EG_TRACK_CHANGED")
	for _, e in ipairs(got) do deliver(e) end
end

ns.On("PLAYER_REGEN_ENABLED", function()
	local out = held
	held = {}
	for _, e in ipairs(out) do ns.Fire("EG_GEAR_OBTAINED", e.id, e) end

	out, heldHere = heldHere, {}
	for _, h in ipairs(out) do announce(h.hit, h.text) end
end)

for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_ENTERING_WORLD" }) do ns.On(event, Track.Check) end
