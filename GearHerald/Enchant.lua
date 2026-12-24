-- Gear Herald enchant suggestions: the best permanent enchant (Data/Enchants.lua) for the item worn in a slot.
--   Enchant.Of(link)         the enchant id in field 2 of an item link ("item:id:enchant:..."); nil for none (0 or empty).
--   Enchant.Best(slot, ctx?, st?)  { enchant = way, effect, id, value, current = id?, gain = value - current value } for the
--                            item worn in slot, or nil: nothing worn, an unknown current enchant (not in the data, or a proc), or
--                            no candidate better than the current one. effect = ns.Enchants[id] ({ stats?, wdmg?, proc?, ways });
--                            way = one of its ways, the easiest that fits: { n, slots, cls?, sub?, inv?, skill?, spell?, item?,
--                            rl?, allow?, src? }. A way fits the worn item when slot is in slots and its class, subclass mask
--                            and inventory type mask (when set) take the item, allow takes the class, and the level reaches
--                            it: skill <= min(300, 5 x level) for an enchanter's spell, rl <= level for an item. Value =
--                            Score.Value of the stats plus weapon damage as DPS (wdmg / the worn weapon's speed). ctx defaults
--                            to Suggest.Context() (playerLevel, else level, and class), st to Score.State(); capped stats count
--                            on top of the real totals less the current enchant's, the worn item's own rating kept. With both defaulted, cached per slot
--                            until Suggest's cache would clear (gear, spec, level, bags, ratings, prefs, AH scan, loaded items,
--                            zone, turned-in quest).
local _, ns = ...
local Enchant = {}
ns.Enchant = Enchant
local Score = ns.Score

local NONE = {}
local MAX_SKILL, SKILL_PER_LEVEL = 300, 5

function Enchant.Of(link)
	if type(link) ~= "string" or ns.Secret(link) then return nil end

	local id = tonumber(link:match("item:%-?%d+:(%d+)"))
	return id and id > 0 and id or nil
end

-- Lua 5.1 has no bit operators in the game.
local function hasBit(mask, n) return n ~= nil and n >= 0 and math.floor(mask / 2 ^ n) % 2 == 1 end

local function fits(way, slot, worn)
	if way.cls and way.cls ~= worn.cls then return false end
	if way.sub and not hasBit(way.sub, worn.sub) then return false end
	if way.inv and not hasBit(way.inv, worn.slot) then return false end
	for _, s in ipairs(way.slots) do if s == slot then return true end end
	return false
end

local function reachable(way, level, class)
	if not Score.ClassAllowed(way.allow, class) then return false end
	if way.skill then return way.skill <= math.min(MAX_SKILL, SKILL_PER_LEVEL * level) end
	return (way.rl or 0) <= level
end

-- ponytail: a proc has no value: ns.Effects is keyed by item id, not spell. A spell-keyed table would let procs compete.
local function value(e, worn, st, slot)
	if e.proc then return nil end

	local dps = e.wdmg and (worn.spd or 0) > 0 and e.wdmg / worn.spd or nil
	return Score.Value({ stats = e.stats or NONE, dps = dps, cls = dps and worn.cls, sub = dps and worn.sub }, st, slot)
end

local function best(slot, ctx, st)
	local worn = st and (st.worn or NONE)[slot]
	local level = ctx and (ctx.playerLevel or ctx.level)
	if not (worn and ns.Enchants) or type(level) ~= "number" or ns.Secret(level) then return nil end

	-- The enchant adds on top of the real totals: a state whose worn piece in slot has no stats to free (Score's parts
	-- frees the worn piece's own rating as if replacing it).
	local on, bare = {}, {}
	for k, v in pairs(st) do on[k] = v end
	for k, v in pairs(worn) do bare[k] = v end
	bare.stats = NONE
	on.worn = setmetatable({ [slot] = bare }, { __index = st.worn })
	st = on

	local current, now = Enchant.Of(worn.link), 0
	if current then
		local e = ns.Enchants[current]
		-- The new enchant replaces this one, so its rating is not in the totals either is measured on.
		local totals = {}
		for k, v in pairs(st.totals or NONE) do totals[k] = v - ((e and e.stats or NONE)[k] or 0) end
		st.totals = totals
		now = e and value(e, worn, st, slot)
		if not now then return nil end
	end

	local top
	for id, e in pairs(ns.Enchants) do
		-- Ways come easiest first, so the first that fits is the one to name.
		for _, way in ipairs(e.ways) do
			if fits(way, slot, worn) and reachable(way, level, ctx.class) then
				local v = value(e, worn, st, slot)
				if v and (not top or v > top.value or (v == top.value and id < top.id)) then top = { enchant = way, effect = e, id = id, value = v } end
				break
			end
		end
	end
	if not top or top.value <= now then return nil end

	top.current, top.gain = current, top.value - now
	return top
end

local cache = {}
local function clear() cache = {} end
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "EG_SPEC_CHANGED", "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED", "COMBAT_RATING_UPDATE", "EG_PREFS_CHANGED", "EG_AH_SCANNED", "EG_ITEMS_LOADED", "ZONE_CHANGED_NEW_AREA", "QUEST_TURNED_IN" }) do ns.On(event, clear) end

-- Only the player's own answer (default ctx and st) is cached: the key is the slot alone.
function Enchant.Best(slot, ctx, st)
	local own = not (ctx or st)
	if own and cache[slot] ~= nil then return cache[slot] or nil end

	st = st or Score.State()
	-- No state (a secret level, no spec yet): asked again next time, not cached as "none".
	if not st then return nil end

	local top = best(slot, ctx or ns.Suggest.Context(), st)
	if own then cache[slot] = top or false end
	return top
end
