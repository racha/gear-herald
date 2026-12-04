-- Gear Herald effort: how hard one source is to get, 0 (in your bags) … 5 (raid; your bank is 1), after the player's preferences.
--   Effort.Kind(src, ctx?)    preference key of a source: bag bank ah vendor quest craft world rare dungeon raid rep pvp
--                             event unknown. Any source with src.evt is "event" (hidden by default). A vendor with
--                             src.pvp is "pvp"; a vendor or quest with src.rep = { f, s } "rep" until ctx.standing[f]
--                             reaches s, then "vendor" or "quest".
--   Effort.Of(src, ctx, bop?, il?) 0..5, or nil when hidden (a drop or chest from a raid not open on Forever or a world
--                             boss, a quest reward or non-PvP vendor item whose item level il is RAID_QUEST_IL or more,
--                             preference Never, over max effort, outside "only this zone", quest already done, a bop craft
--                             whose profession or rank ctx.skills lacks, a quest whose src.lvl (the chain's highest
--                             required level) is above ctx.level and not in the log).
--                             ctx = { level, playerLevel?, zone, cont, money?, skills = { [prof] =
--                             rank }?, standing = { [factionID] = reaction }?, done = { [questID] = bool }?, onQuest =
--                             { [questID] = bool }?, prefs? } (prefs default to ns.db.prefs, a missing kind to
--                             ns.DEFAULT_PREFS). Quest in the log -1; quest that needs an item first (src.need) +1;
--                             quest whose profession gate (src.prof, src.skill) ctx.skills does not meet is hidden;
--                             quest not open yet (src.lvl above the player's own level) or whose chain's highest quest
--                             level (src.qlvl, else src.lvl) is above own level + 2: +1, above + 6: +2 (only reachable
--                             through look-ahead); dungeon or raid above the player's level +1. A quest whose chain starts
--                             with an item from an instance (src.from = "dungeon" | "raid") is at least that instance's
--                             base before preferences and max effort.
--   Effort.Best(srcs, ctx, faction, bop?, il?)  (bop and il as in Of) the easiest visible source, its effort, and up to 3 visible sources easiest first
--                             (copies with .effort set; data order breaks ties); other-faction and quests whose class
--                             mask (src.cls) excludes ctx.class are skipped.
--   Effort.Here(src, ctx)     true when the source is placed in the player's zone (an instance from its entrance zone too); false without
--                             ctx.zone. Ignores preferences: the tracker alerts about a tracked source whatever Never says.
--   Effort.Word(n)            "Easy" | "Moderate" | "Hard".
--   Effort.Rank(gain, effort) gain / (1 + effort · K).
local _, ns = ...
local Effort = {}
ns.Effort = Effort

-- K 0.15: with 0.35, effort reordering cost 5.6 points of GearQuest agreement cold, 10.8 with its weights
-- (tools/gqbench); a dungeon drop now needs about 25% more gain than a quest reward to rank above it.
local K = 0.15
local BASE = { bag = 0, bank = 1, ah = 1, vendor = 1, quest = 2, world = 3, rare = 3, craft = 3, event = 3, unknown = 3, dungeon = 4, rep = 4, raid = 5, pvp = 5 }
local PREF = { prefer = -1, normal = 0, avoid = 2 }
local NONE = {}
-- Raids not open on Forever (2026-12-03: the first raids, Barrow Deeps, Hyjal Summit and Onyxia's Lair, open 12-09; the classic
-- raids have no date). Their drops and the world bosses' are hidden whatever the preferences; open a raid by removing its zone.
local CLOSED = { [166] = true, [232] = true, [247] = true, [287] = true, [320] = true }
-- Every quest reward from item level 70 up needs one of those raids (2026-12-03, 197 sources): Naxxramas tier 3 through the
-- Argent Dawn, Temple of Ahn'Qiraj turn-ins, the Ahn'Qiraj Cenarion and Bronze Dragonflight quests in Tanaris and Silithus,
-- the Glacial set (Frozen Runes), the Fall of Ossirian, Zul'Gurub heads, Lord of Blackrock (Nefarian's head), Nefarius's
-- Corruption, the Nightmare dragons in Moonglade and Thunderfury. Open content's quest gear tops out about 65. Vendors the
-- same (25 sources): Naxxramas tier 3 at Light's Hope (Naxxramas tokens) and the Brood of Nozdormu rings (AQ40 reputation);
-- the one open item it also hides is Sun Shades (208424, il 100 novelty, armor only). PvP vendors are open content.
-- ponytail: item level stands in for "this quest needs a raid"; upgrade path: mark raid-linked quests in tools/build-data.lua
-- from QuestieDB's objective/source items.
local RAID_QUEST_IL = 70

local function zoneOf(id) return id and ns.Zones and ns.Zones[id] end

function Effort.Kind(src, ctx)
	local t, rep = src.t, src.rep
	if src.evt then return "event" end
	if t == "vendor" and src.pvp then return "pvp" end
	if rep and (t == "vendor" or t == "quest") and ((ctx and ctx.standing or NONE)[rep.f] or 0) < rep.s then return "rep" end
	if t ~= "drop" then return (t == "object" or t == "world") and "world" or t end

	local zone = zoneOf(src.zone)
	-- A boss outside an instance is a world boss: raid effort.
	if (src.inst and zone and zone.raid) or (src.boss and not src.inst) then return "raid" end
	if src.inst then return "dungeon" end
	return src.rare and "rare" or "world"
end

-- -1 same zone, 0 same continent or unknown, +1 another continent. An instance (legacy map id) counts from its
-- entrance's map.
local function distance(src, ctx)
	local zone = zoneOf(src.zone)
	if not zone or not ctx.zone then return 0 end

	local entrance = zone.ent and zone.ent[1]
	if src.zone == ctx.zone or entrance == ctx.zone then return -1 end
	local cont = (zoneOf(entrance) or zone).cont or zone.cont
	if not cont or not ctx.cont then return 0 end
	return cont == ctx.cont and 0 or 1
end

local function modifiers(src, ctx, kind)
	local n = distance(src, ctx)
	local own = ctx.playerLevel or ctx.level or 0
	if kind == "quest" then
		if src.group then n = n + 1 end
		if src.need then n = n + 1 end
		if (src.chain or 0) >= 3 then n = n + 1 end
		local top = src.qlvl or src.lvl or 0
		if top > own + 6 then n = n + 2 elseif top > own + 2 or (src.lvl or 0) > own then n = n + 1 end
		if src.id and (ctx.onQuest or NONE)[src.id] then n = n - 1 end
	end
	if (kind == "dungeon" or kind == "raid") and ((zoneOf(src.zone) or NONE).min or 0) > own then n = n + 1 end
	local chance = src.chance
	if chance then n = n + (chance < 1 and 2 or chance < 5 and 1 or 0) end
	if src.cost and ctx.money and src.cost > ctx.money * 0.1 then n = n + 1 end
	-- A token or currency price adds one unless you already hold enough of each (an unknown count needs at least one).
	for _, p in ipairs(src.pay or NONE) do
		local have = p.c and ctx.currency and ctx.currency(p.c) or p.i and ctx.count and ctx.count(p.i)
		if not have or have < (p.n or 1) then return n + 1 end
	end
	return n
end

-- Only this zone: your bags, or a source placed in this zone (an instance from its entrance zone too). The AH, crafts
-- and sources with no known place are hidden, so inside a dungeon the list is what drops there.
local function sameZone(src, ctx) return src.t == "bag" or Effort.Here(src, ctx) end

function Effort.Here(src, ctx) return ctx.zone ~= nil and src.zone ~= nil and distance(src, ctx) < 0 end

function Effort.Of(src, ctx, bop, il)
	local kind = Effort.Kind(src, ctx)
	local base = BASE[kind]
	if not base or (kind == "quest" and src.id and (ctx.done or NONE)[src.id]) then return nil end
	local t = src.t
	if (t == "drop" or t == "object") and CLOSED[src.zone] or t == "drop" and src.boss and not src.inst then return nil end
	if (t == "quest" or t == "vendor" and not src.pvp) and (il or 0) >= RAID_QUEST_IL then return nil end
	local unskilled = src.prof and ((ctx.skills or NONE)[src.prof] or 0) < (src.skill or 1)
	if unskilled and (kind == "quest" or (kind == "craft" and bop)) then return nil end
	-- A quest shows once the look-ahead level reaches the chain's required level (src.lvl, the highest across the chain);
	-- its quest level only makes it harder (modifiers), never hides it.
	local at = ctx.level or ctx.playerLevel
	if kind == "quest" and at and (src.lvl or 0) > at and not (src.id and (ctx.onQuest or NONE)[src.id]) then return nil end

	local prefs = ctx.prefs or (ns.db and ns.db.prefs) or NONE
	local pref = (prefs.src or NONE)[kind] or ((ns.DEFAULT_PREFS or NONE).src or NONE)[kind] or "normal"
	if pref == "never" or (prefs.onlyZone and not sameZone(src, ctx)) then return nil end

	if kind == "craft" and src.prof and ((ctx.skills or NONE)[src.prof] or 0) >= (src.skill or 0) then base = 2 end
	local raw = base + modifiers(src, ctx, kind)
	if src.t == "quest" and (src.from == "dungeon" or src.from == "raid") then raw = math.max(raw, BASE[src.from]) end
	local n = math.max(0, math.min(5, raw + (PREF[pref] or 0)))
	if n > (prefs.maxEffort or 5) then return nil end
	return n
end

local FACTION, MAX_LISTED = { Alliance = 1, Horde = 2 }, 3

function Effort.Best(srcs, ctx, faction, bop, il)
	local mine, list, at = FACTION[faction], {}, {}
	for i, src in ipairs(srcs or NONE) do
		local locked = src.cls and ns.Score and not ns.Score.ClassAllowed(src.cls, ctx.class)
		local n = not locked and not (src.fac and mine and src.fac ~= mine) and Effort.Of(src, ctx, bop, il)
		if n then
			local copy = {}
			for k, v in pairs(src) do copy[k] = v end
			copy.effort, at[copy] = n, i
			list[#list + 1] = copy
		end
	end
	table.sort(list, function(a, b)
		if a.effort ~= b.effort then return a.effort < b.effort end
		return at[a] < at[b]
	end)
	for i = #list, MAX_LISTED + 1, -1 do list[i] = nil end
	local best = list[1]
	return best, best and best.effort, list
end

function Effort.Word(n)
	if n <= 1 then return "Easy" end
	return n <= 3 and "Moderate" or "Hard"
end

function Effort.Rank(gain, effort) return gain / (1 + effort * K) end
