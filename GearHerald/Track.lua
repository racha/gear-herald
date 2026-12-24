-- Gear Herald tracker store: the items the player tracks with "Get Item" (oldest first), per spec, the source each is
-- tracked by and when one is done. No frames; UI/Tracker.lua draws it and UI/CharDetail.lua holds the button.
-- An item is done when it is in the bags, equipped or in the saved bank snapshot (C_Item counts, never the loot chat: Forever
-- marks loot lines secret). A random-suffix item is done only with a roll that is an upgrade for the entry's spec, judged
-- while that spec is the current one; until then the entry stays, as if the item were not owned.
--   Track.Key(src)           "t:id" of a source: quest:166 drop:644 vendor:167 object:50 craft:164 (profession) ah:0 world:0 bag:0.
--   Track.List()             the live array { { id, slot, src = key, added, gain?, spec? } } of every spec (stored per character); do
--                            not change it outside Track. An entry without spec (saved before 1.1.0) belongs to the current spec.
--   Track.Of(specKey?)       the entries of that spec (default Spec.Current(), the page's spec chip), in tracking order.
--   Track.Has(itemID, specKey?)  tracked for that spec (default the current one).
--   Track.Add(row)           row = { itemID, slot, src, gain, empty? }, tracked for the current spec; the same item may be tracked for
--                            another spec too. true, or false and why: "tracked" | "owned" (done already: nothing
--                            is tracked). Fires EG_TRACK_CHANGED.
--   Track.Remove(itemID, specKey?)  that spec's entry, or with no specKey every spec's; true when one was tracked. Fires
--                            EG_TRACK_CHANGED.
--   Track.Pick(entry, sources, ctx) -> src, changed   the entry's own source while it is still possible, else the easiest one.
--   Track.Blocks()           one table per entry of the current spec for the tracker: { id, slot, name?, quality?, gainText, stale, src, kind, label, steps, owned,
--                            equipped, complete }. steps = {} without CharDetail.Steps. A source that died is replaced here
--                            (EG_TRACK_CHANGED, one chat line).
--   Track.Check()            removes every entry (every spec) that is done and announces it, once per item.
--   EG_TRACK_CHANGED         an item was added, removed or re-sourced.
--   Track.Here(ctx)          pure: { { entry, src } } for the tracked items (every spec, one hit per item) that can be got in ctx.zone
--                            (an instance from its entrance too): the tracked source first, then the others; other faction, a
--                            class-locked or done quest never.
--   EG_TRACKED_HERE(itemID, entry, src, text)  on entering a zone (ZONE_CHANGED_NEW_AREA, PLAYER_ENTERING_WORLD) where a tracked item can be got,
--                            once per item per visit (again after you leave and come back), when prefs.alertZone. text = "drops from
--                            Edwin VanCleef" | "Quest: The Corrupter" | the step label; several items at once fire once, for the
--                            first, with text "3 tracked items here". One chat line goes with it; in combat both wait for
--                            PLAYER_REGEN_ENABLED (all that was held is then one alert).
--   EG_GEAR_OBTAINED(itemID, entry)  the item landed in the bags (or was worn) and is no longer tracked. entry = { id, slot, src, added,
--                            gain?, gainText } ("Head +24%" | "Head New"). In combat it waits for PLAYER_REGEN_ENABLED, so the
--                            listener can draw at once; several arrive in the order they were obtained.
local _, ns = ...
local Track = {}
ns.Track = Track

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

local function current() return ns.Spec and ns.Spec.Current() end

local function specOf(e) return e.spec or current() end

local function rolls(id) return ((ns.Items or NONE)[id] or NONE).rs end

-- The link that ends the entry, nil while there is none.
local function doneLink(e)
	local id, Score, Suggest = e.id, ns.Score, ns.Suggest
	if not owned(id) then return nil end
	if not rolls(id) then return "item:" .. id end
	if specOf(e) ~= current() then return nil end

	local best, gain
	for _, list in ipairs({ Suggest.Bags(), Suggest.Bank() }) do
		for _, entry in ipairs(list) do
			local v = entry.itemID == id and ask(Score.ForLink, entry.link)
			if v and v.upgrade and (not gain or v.gain > gain) then best, gain = entry.link, v.gain end
		end
	end
	if best then return best end

	-- A worn roll gains nothing over itself: it is good enough once the average roll would not beat it.
	local st = Score.Current()
	for slot, entry in pairs(st and st.worn or NONE) do
		local average = entry.itemID == id and Score.FromLink("item:" .. id)
		if average and not Score.Judge(average, st, slot).upgrade then return entry.link end
	end
end

function Track.Key(src) return src.t .. ":" .. (src.id or src.prof or 0) end

function Track.List() return list() end

function Track.Of(key)
	key = key or current()
	local out = {}
	for _, e in ipairs(list()) do if specOf(e) == key then out[#out + 1] = e end end
	return out
end

function Track.Has(id, key)
	key = key or current()
	for _, e in ipairs(list()) do if e.id == id and specOf(e) == key then return true end end
	return false
end

function Track.Add(row)
	local id = row.itemID
	if Track.Has(id) then return false, "tracked" end
	if doneLink({ id = id }) then return false, "owned" end

	local entries = list()
	entries[#entries + 1] = { id = id, slot = row.slot, src = row.src and Track.Key(row.src) or nil, added = time(), gain = not row.empty and row.gain and math.floor(row.gain + 0.5) or nil, spec = current() }
	ns.Fire("EG_TRACK_CHANGED")
	return true
end

function Track.Remove(id, key)
	local entries, removed = list(), false
	for i = #entries, 1, -1 do
		local e = entries[i]
		if e.id == id and (not key or specOf(e) == key) then
			table.remove(entries, i)
			removed = true
		end
	end
	if removed then ns.Fire("EG_TRACK_CHANGED") end
	return removed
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

	local pick = ns.Effort.Best(valid, ctx, ctx.faction, nil, ((ns.Items or NONE)[entry.id] or NONE).il) or valid[1] or { t = ctx.owned and "bag" or "unknown" }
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

-- have = false over an owned item: the roll the player has does not count, so its steps read as not owned.
local function steps(src, e, ctx, have)
	local detail, item = ns.CharDetail, (ns.Items or NONE)[e.id]
	if not (detail and detail.Steps and detail.Env) then return nil end

	local row = { itemID = e.id, slot = e.slot, rl = item and ns.Score.ReqLevel(item) or nil }
	local ok, out = pcall(function()
		local env = detail.Env(row, ctx)
		if have ~= false or not owned(e.id) then return detail.Steps(src, row, env) end

		return detail.Steps(src, row, setmetatable({ count = function(id) return id == e.id and 0 or env.count(id) end, equipped = function() return false end }, { __index = env }))
	end)
	if not ok then ns.debug("track steps %s: %s", tostring(e.id), tostring(out)) end
	return ok and out or nil
end

function Track.Blocks()
	local out, entries, repicked = {}, Track.Of(), false
	if not entries[1] then return out end

	local ctx = ns.Suggest.Context()
	for _, e in ipairs(entries) do
		local id, link = e.id, doneLink(e)
		local have = link ~= nil
		local src, changed = Track.Pick(e, sources(id), setmetatable({ owned = have }, { __index = ctx }))
		local old = e.src
		if changed then e.src, repicked = Track.Key(src), true end

		local name, quality = itemName(id)
		local built = steps(src, e, ctx, have)
		local kind, label = built and built.kind or ns.Effort.Kind(src, ctx), built and built.label
		if changed and old and not have then ns.log(string.format("%s: the old way is gone, now via %s.", name or "An item", label or kind)) end

		local verdict = ns.Score.ForLink(link or "item:" .. id)
		out[#out + 1] = {
			id = id, slot = e.slot, name = name, quality = quality, gainText = gainText(e, verdict), stale = stale(verdict, have),
			src = src, kind = kind, label = label, steps = built and built.steps or {}, owned = have, equipped = have and not not ask(C_Item.IsEquippedItem, id), complete = have,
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
	local out, seen = {}, {}
	for _, e in ipairs(list()) do
		local srcs = (((ns.Items or NONE)[e.id] or NONE).src) or NONE
		local ordered = {}
		for _, s in ipairs(srcs) do if Track.Key(s) == e.src then ordered[#ordered + 1] = s end end
		for _, s in ipairs(srcs) do if Track.Key(s) ~= e.src then ordered[#ordered + 1] = s end end
		for _, s in ipairs(ordered) do
			if not seen[e.id] and usable(s, ctx) and ns.Effort.Here(s, ctx) then
				seen[e.id] = true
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

local function linkOf(id)
	local _, _, link = pcall(C_Item.GetItemInfo, id)
	if type(link) ~= "string" or ns.Secret(link) then return itemName(id) or ("item " .. id) end
	return link
end

-- hits = { { hit, text } }: one toast and one chat line, however many items.
local function announce(hits)
	local first = hits[1]
	if not first then return end

	local entry, text = first.hit.entry, first.text
	if hits[2] then
		local links = {}
		for i, h in ipairs(hits) do links[i] = linkOf(h.hit.entry.id) end
		text = string.format("%d tracked items here", #hits)
		ns.log("Tracked gear here: " .. table.concat(links, ", "))
	else
		ns.log(string.format("Tracked gear here: %s (%s)", linkOf(entry.id), text))
	end
	ns.Fire("EG_TRACKED_HERE", entry.id, entry, first.hit.src, text)
end

local function zoneCheck()
	if not (ns.db and ns.db.prefs.alertZone) or not list()[1] then return end

	local ctx = ns.Suggest.Context()
	if not ctx.zone or ns.Secret(ctx.zone) then return end

	local here, fresh = {}, {}
	for _, hit in ipairs(Track.Here(ctx)) do
		local id, zone = hit.entry.id, hit.src.zone
		here[id] = true
		if told[id] ~= zone then
			told[id] = zone
			fresh[#fresh + 1] = { hit = hit, text = hereText(hit.entry, hit.src, ctx) }
		end
	end
	for id in pairs(told) do if not here[id] then told[id] = nil end end
	if not inCombat() then return announce(fresh) end

	for _, h in ipairs(fresh) do heldHere[#heldHere + 1] = h end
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
	local entries, removed, got, seen, links = list(), {}, {}, {}, {}
	for i = #entries, 1, -1 do
		local id, link = entries[i].id, doneLink(entries[i])
		if link then
			links[id] = link
			table.insert(removed, 1, table.remove(entries, i))
		end
	end
	if not removed[1] then return end

	-- The same item tracked for two specs is one item obtained.
	for _, e in ipairs(removed) do
		if not seen[e.id] then got[#got + 1] = e end
		seen[e.id] = true
	end

	for _, e in ipairs(got) do
		local ok, verdict = pcall(ns.Score.ForLink, links[e.id])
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
	announce(out)
end)

-- The last two only matter to random-suffix items: a roll the client had not loaded, or one another spec waits for.
for _, event in ipairs({ "EG_BAGS_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_ENTERING_WORLD", "EG_ITEMS_LOADED", "EG_SPEC_CHANGED" }) do ns.On(event, Track.Check) end
