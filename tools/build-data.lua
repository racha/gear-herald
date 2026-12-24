-- Builds GearHerald/Data/{Items,Names,Zones,Enchants}.lua from QuestieDB Forever and wago.tools client tables.
-- Usage (Lua 5.4, repo root): lua tools/build-data.lua <questiedb dir> <wago dir> <wago-hotfix dir> [--no-harvest]
-- Sources, licences and the formulas below are documented in docs/DATA.md.

local QDB, WAGO = arg[1], arg[2]
if not QDB or not WAGO then error("usage: lua tools/build-data.lua <questiedb dir> <wago dir>", 0) end

local floor, fmt, concat, sort = math.floor, string.format, table.concat, table.sort
local function round(v) return floor(v + 0.5) end

-- CSV ------------------------------------------------------------------------------------

-- wago.tools CSV: quoted fields may hold commas, doubled quotes and newlines.
local function loadCsv(name, key, dir)
	local path = (dir or WAGO) .. "/" .. name .. ".csv"
	local f = assert(io.open(path, "rb"), "missing " .. path .. " (see docs/DATA.md)")
	local s = f:read("a"):gsub("\r\n", "\n")
	f:close()
	local rows, head, rec, i, n = {}, nil, {}, 1, #s
	key = key or "ID"
	while i <= n do
		local v
		if s:sub(i, i) == '"' then
			local buf, j = {}, i + 1
			while true do
				local q = assert(s:find('"', j, true), "unterminated quote in " .. path)
				buf[#buf + 1] = s:sub(j, q - 1)
				if s:sub(q + 1, q + 1) == '"' then
					buf[#buf + 1] = '"'
					j = q + 2
				else
					i = q + 1
					break
				end
			end
			v = concat(buf)
		else
			local e = s:find("[,\n]", i) or n + 1
			v = s:sub(i, e - 1)
			i = e
		end
		rec[#rec + 1] = v
		local c = s:sub(i, i)
		i = i + 1
		if c ~= "," then
			if not head then
				head = rec
			else
				local r = {}
				for k, name in ipairs(head) do r[name] = tonumber(rec[k]) or rec[k] end
				rows[r[key] or #rows + 1] = r
			end
			rec = {}
		end
	end
	return rows
end

local function byField(rows, field)
	local m = {}
	for _, r in pairs(rows) do m[r[field]] = r end
	return m
end

local function groupBy(rows, field)
	local m = {}
	for _, r in pairs(rows) do
		local k = r[field]
		m[k] = m[k] or {}
		m[k][#m[k] + 1] = r
	end
	for _, list in pairs(m) do sort(list, function(a, b) return a.ID < b.ID end) end
	return m
end

-- QuestieDB --------------------------------------------------------------------------------

-- QuestieDB's generator resolves paths from its own root and asks for Lua 5.1; give it both.
local function withRoot(fn)
	local saved = { dofile = dofile, loadfile = loadfile, open = io.open, lines = io.lines, version = _VERSION }
	local function fix(p) return (type(p) == "string" and p:sub(1, 1) ~= "/") and (QDB .. "/" .. p) or p end
	dofile = function(p) return saved.dofile(fix(p)) end
	loadfile = function(p, ...) return saved.loadfile(fix(p), ...) end
	io.open = function(p, ...) return saved.open(fix(p), ...) end
	io.lines = function(p, ...) return saved.lines(fix(p), ...) end
	_VERSION, loadstring, unpack = "Lua 5.1", load, table.unpack
	local ok, a, b = pcall(fn)
	dofile, loadfile, io.open, io.lines, _VERSION = saved.dofile, saved.loadfile, saved.open, saved.lines, saved.version
	if not ok then error(a, 0) end
	return a, b
end

local function loadQuestie()
	return withRoot(function()
		local config = dofile("src/config.lua")
		config.correctionManifest = dofile("src/corrections/manifest.lua")
		local flavor
		for _, f in ipairs(config.flavors) do if f.name == "Forever" then flavor = f end end
		local loaded = dofile("generator/flavor.lua").load(flavor, nil, true)
		local out = {}
		for name, entry in pairs(loaded) do out[name] = { rows = entry.entities, keys = entry.meta.keys } end
		return out
	end)
end

-- Support files are WoW addon modules; run them against just enough of QuestieLoader to read their tables.
local function loadSupport(rel)
	local modules = {}
	local function module(name)
		modules[name] = modules[name] or { private = {} }
		return modules[name]
	end
	local env = setmetatable({
		QuestieLoader = { ImportModule = function(_, n) return module(n) end, CreateModule = function(_, n) return module(n) end },
		UnitFactionGroup = function() return "Alliance" end,
	}, { __index = _G })
	module("Expansions").Current, module("Expansions").Wotlk, module("Expansions").Cata = 1, 3, 4
	local chunk = assert(loadfile(QDB .. "/" .. rel, "t", env))
	chunk("QuestieDB", {})
	return modules
end

local function evalString(s) return assert(load(s))() end

-- Load inputs --------------------------------------------------------------------------------

local function readCommit()
	local p = io.popen('git -C "' .. QDB .. '" rev-parse HEAD')
	local c = p:read("l")
	p:close()
	return c or "unknown"
end

local HOTFIX = arg[3]
if not HOTFIX then error("usage: lua tools/build-data.lua <questiedb dir> <wago dir> <wago-hotfix dir>", 0) end

local function readBuilds(dir)
	local b = {}
	for line in io.lines(dir .. "/BUILDS") do
		local k, v = line:match("^(%w+)=(%S+)")
		if k then b[k] = v end
	end
	return b
end

local commit, builds, hfBuilds = readCommit(), readBuilds(WAGO), readBuilds(HOTFIX)
if hfBuilds.wowf ~= builds.wowf then error("hotfix export is build " .. tostring(hfBuilds.wowf) .. ", base tables " .. tostring(builds.wowf), 0) end
builds.hotfix = assert(hfBuilds.hotfix, HOTFIX .. "/BUILDS has no hotfix= line (max PushID of Hotfixes.csv, docs/DATA.md)")
io.stderr:write("loading QuestieDB ", commit, "\n")
local Q = loadQuestie()
local IK, NK, OK, QK = Q.Item.keys, Q.Npc.keys, Q.Object.keys, Q.Quest.keys
local qItems, qNpcs, qObjects, qQuests = Q.Item.rows, Q.Npc.rows, Q.Object.rows, Q.Quest.rows

local zoneMods = loadSupport("support/Forever/Zones/areaIdToUiMapId.lua")
local areaToMap = evalString(zoneMods.ZoneDB.private.areaIdToUiMapId)
local areaToMapOverride = evalString(zoneMods.ZoneDB.private.areaIdToUiMapIdOverride)
local dungeons = loadSupport("support/Forever/Zones/dungeons.lua").ZoneDB.private.dungeons

local dropMods = loadSupport("support/Forever/DropTables/classicItemDrops.lua")
local dropChance = evalString(dropMods.QuestieClassicItemDrops.wowheadData)

io.stderr:write("loading wago ", builds.wowf or "?", " hotfix ", builds.hotfix, " / era ", builds.era or "?", "\n")
-- Item rows come from the hotfix-applied export (docs/DATA.md); the base table only proves the export is not smaller.
local wItem = loadCsv("Item", nil, HOTFIX)
local wSparse = loadCsv("ItemSparse", nil, HOTFIX)
do
	local function rowCount(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
	local baseSparse = rowCount(loadCsv("ItemSparse"))
	if rowCount(wSparse) < baseSparse then error("hotfix ItemSparse has fewer rows than the base export (" .. baseSparse .. ")", 0) end
end
local eSparse = loadCsv("era/ItemSparse")
local rpp = loadCsv("RandPropPoints")
local armorQuality, armorShield = loadCsv("ItemArmorQuality"), byField(loadCsv("ItemArmorShield"), "ItemLevel")
local armorTotal, armorLoc = byField(loadCsv("ItemArmorTotal"), "ItemLevel"), loadCsv("ArmorLocation")
local damage = {}
for _, t in ipairs({ "OneHand", "OneHandCaster", "TwoHand", "TwoHandCaster", "Ranged", "Wand", "Thrown" }) do
	damage[t] = byField(loadCsv("ItemDamage" .. t), "ItemLevel")
end
local wEffects = loadCsv("ItemEffect", nil, HOTFIX)
local wItemEffects = groupBy(loadCsv("ItemXItemEffect", nil, HOTFIX), "ItemID")
local wSpellEffects = groupBy(loadCsv("SpellEffect", nil, HOTFIX), "SpellID")
local eEffects = groupBy(loadCsv("era/ItemEffect"), "ParentItemID")
local eSpellEffects = groupBy(loadCsv("era/SpellEffect"), "SpellID")
local skillAbility = groupBy(loadCsv("SkillLineAbility"), "Spell")
local uiMaps, areas, maps = loadCsv("UiMap"), loadCsv("AreaTable"), loadCsv("Map")

-- Stats --------------------------------------------------------------------------------------

local STAT = {
	[3] = "agi", [4] = "str", [5] = "int", [6] = "spi", [7] = "sta",
	[12] = "def", [13] = "dodge", [14] = "parry", [15] = "block", [31] = "hit", [32] = "crit",
	[38] = "ap", [39] = "rap", [41] = "heal", [42] = "spdmg", [43] = "mp5", [45] = "sp", [46] = "hp5", [50] = "armor",
	[36] = "haste", [37] = "expertise", [48] = "blockvalue",
	[84] = "sp_holy", [85] = "sp_fire", [86] = "sp_nature", [87] = "sp_frost", [88] = "sp_shadow", [89] = "sp_arcane",
	-- All resistances: stored for the record, the engine has no weight for it.
	[124] = "res_all",
}
-- Not scored and not worth an fx flag: mana, health, resistances, spell penetration, fishing skill (117).
local STAT_IGNORED = { [0] = true, [1] = true, [47] = true, [51] = true, [52] = true, [53] = true, [54] = true, [55] = true, [56] = true, [117] = true }

-- Forever writes former Equip: percentages as ratings at the TBC level-60 rate; crit, hit and dodge are
-- measured on items in both clients (docs/DATA.md), parry and block are the same table's values, unmeasured.
local PCT_RATING = { crit = 14, hit = 10, dodge = 12, parry = 15, block = 5, haste = 10 }
local AURA = {
	[99] = "ap", [124] = "rap", [135] = "heal", [85] = "mp5", [84] = "hp5",
	[52] = "crit", [57] = "crit", [71] = "crit", [54] = "hit", [55] = "hit", [49] = "dodge", [47] = "parry", [51] = "block",
	[138] = "haste", [140] = "haste", [65] = "haste", [564] = "blockvalue", [274] = "blockvalue", [290] = "crit",
}
-- Aura 13 (spell damage) on one school: the same keys as stat types 84-89.
local SCHOOL = { [2] = "sp_holy", [4] = "sp_fire", [8] = "sp_nature", [16] = "sp_frost", [32] = "sp_shadow", [64] = "sp_arcane" }
local SPELL_SCHOOLS = 126
-- Dummy, resistances, and Era 1.15's spell-crit (552) and spell-hit (593) twins of auras already counted.
local AURA_IGNORED = { [4] = true, [22] = true, [552] = true, [593] = true }

-- RandPropPoints column per inventory type (the client's own grouping).
local BUDGET_SLOT = {
	[1] = 0, [4] = 0, [5] = 0, [7] = 0, [17] = 0, [20] = 0,
	[3] = 1, [6] = 1, [8] = 1, [10] = 1, [12] = 1,
	[2] = 2, [9] = 2, [11] = 2, [14] = 2, [16] = 2, [23] = 2,
	[13] = 3, [21] = 3, [22] = 3,
	[15] = 4, [25] = 4, [26] = 4, [28] = 4,
}
local function budgetColumn(q) return q >= 4 and "Epic" or q == 3 and "Superior" or "Good" end

-- Equip effects that are no permanent stat are marked partial: aura text naming a kind of area ("In a Snowy area, ...", also the
-- extra half of a "doubled in Snowy areas" bonus), or the off hand as the spell's only weapon (SpellEquippedItems inventory
-- types; tools/fx values that one). A do block: the main chunk is at Lua's 200-local limit.
do
	local PARTIAL = { area = "^%s*In an? ", offHand = 1 << 22 }
	local spells, equipped = loadCsv("Spell", nil, HOTFIX), groupBy(loadCsv("SpellEquippedItems", nil, HOTFIX), "SpellID")
	for _, e in pairs(wEffects) do
		local s, q = spells[e.SpellID], (equipped[e.SpellID] or {})[1]
		if e.TriggerType == 1 and (s and tostring(s.AuraDescription_lang):find(PARTIAL.area) or q and q.EquippedItemInvTypes == PARTIAL.offHand) then e.partial = true end
	end
end

local fxMissing = {}
local function noteFx(what) fxMissing[what] = (fxMissing[what] or 0) + 1 end

local function addStat(stats, key, v)
	if v and v ~= 0 then stats[key] = (stats[key] or 0) + v end
end

-- An item can carry the same bonus on two spells; keeping the larger avoids double counting. note (default noteFx) counts
-- what is not scored; the enchant build passes its own so the item report stays the items'. split (items): an all-school
-- spell damage aura is damage only (spdmg) unless a healing aura of the same amount makes it "damage and healing" (sp), and
-- a ranged attack power aura beside an equal melee one is the generic "+N Attack Power" line (ap only), as the client lists them.
local function auraStats(effects, valueOf, stats, note, split)
	-- Aura 189 (combat ratings), by its mask of rating indexes (crit: melee, ranged and spell). Its points are rating already.
	local RATING_MASK = { [16] = "block", [224] = "hit", [1792] = "crit", [8388608] = "expertise" }
	local best, fx = {}, false
	note = note or noteFx
	for _, e in ipairs(effects) do
		if e.Effect == 6 then
			local aura, misc, key, v = e.EffectAura, e.EffectMiscValue_0, nil, valueOf(e)
			if aura == 13 and (misc & SPELL_SCHOOLS) == SPELL_SCHOOLS then
				key = "sp"
			elseif aura == 13 and SCHOOL[misc] then
				key = SCHOOL[misc]
			elseif aura == 30 and misc == 95 then
				key = "def"
			elseif aura == 22 and misc == 1 then
				key = "armor"
			else
				key = aura == 189 and RATING_MASK[misc] or AURA[aura]
				if key and aura ~= 189 and PCT_RATING[key] and v < 10 then v = v * PCT_RATING[key] end
			end
			if key then
				if v > (best[key] or 0) then best[key] = v end
			elseif not AURA_IGNORED[aura] then
				fx = true
				note("aura " .. aura)
			end
		elseif e.Effect ~= 0 then
			fx = true
			note("effect " .. e.Effect)
		end
	end
	if split then
		if best.sp and best.sp == best.heal then best.heal = nil elseif best.sp then best.spdmg, best.sp = best.sp, nil end
		if best.rap and best.rap == best.ap then best.rap = nil end
	end
	for k, v in pairs(best) do addStat(stats, k, v) end
	return fx
end

local function weaponTable(sub, inv, caster)
	if sub == 2 or sub == 3 or sub == 18 then return "Ranged" end
	if sub == 19 then return "Wand" end
	if sub == 16 then return "Thrown" end
	local t = inv == 17 and "TwoHand" or "OneHand"
	return caster and t .. "Caster" or t
end

local ARMOR_COLS = { { "Cloth", "Clothmodifier" }, { "Leather", "Leathermodifier" }, { "Mail", "Chainmodifier" }, { "Plate", "Platemodifier" } }

local function foreverArmor(sub, inv, il, q)
	if sub == 6 then return armorShield[il] and armorShield[il]["Quality_" .. q] end
	local col = ARMOR_COLS[inv == 16 and 1 or sub]
	-- A robe (20) has a table row of zeros; the client gives it chest armor.
	local loc, total, qual = armorLoc[inv == 20 and 5 or inv], armorTotal[il], armorQuality[il]
	if not col or not loc or not total or not qual then return nil end
	return round(total[col[1]] * loc[col[2]] * qual["Qualitymod_" .. q])
end

-- Forever rows store stat shares of an item-level budget, not amounts (verified against Era, docs/DATA.md).
local function foreverStats(r, cls, sub)
	local inv, q, il = r.InventoryType, r.OverallQualityID, r.ItemLevel
	local stats, fx, dps, spd = {}, false, nil, nil
	local budgetRow, col = rpp[il], BUDGET_SLOT[inv]
	for i = 0, 9 do
		local t = r["StatModifier_bonusStat_" .. i]
		if t and t >= 0 then
			local key = STAT[t]
			if key and budgetRow and col then
				addStat(stats, key, round(r["StatPercentEditor_" .. i] * budgetRow[budgetColumn(q) .. "_" .. col] / 10000))
			elseif not STAT_IGNORED[t] then
				fx = true
				noteFx("stat " .. t)
			end
		end
	end
	if cls == 4 then addStat(stats, "armor", foreverArmor(sub, inv, il, q)) end
	if cls == 2 and r.ItemDelay > 0 then
		local t2h, t1h = inv == 17, inv == 13 or inv == 21 or inv == 22
		local tbl = damage[weaponTable(sub, inv, (r.Flags_1 & 0x200) ~= 0)][il]
		if tbl then
			spd = r.ItemDelay / 1000
			local d, dv = tbl["Quality_" .. q] * spd, r.DmgVariance
			-- Reduced caster damage (Flags_4 0x100): the shares wowsims-forever fitted to tooltips (R-0029), in no client table.
			if r.Flags_4 & 0x100 ~= 0 and (t2h or t1h) then d = d * (t2h and 29 / 39 or 2 / 3) end
			dps = (floor(d * (1 - dv / 2)) + floor(d * (1 + dv / 2) + 0.5)) / 2 / spd
		end
	end
	-- Caster weapons carry spell power (Flags_4 0x200) or healing (0x400) no stat slot states: the "of Magic" and "of Healing"
	-- shares of the budget's first column (wowsims-forever EV-0112).
	if budgetRow and r.Flags_4 & 0x600 ~= 0 then
		local budget = budgetRow[budgetColumn(q) .. "_0"]
		local heal = r.Flags_4 & 0x400 ~= 0 and 37600 * budget // 10000
		addStat(stats, heal and "heal" or "sp", heal or 20000 * budget // 10000)
		if heal then addStat(stats, "spdmg", heal // 3) end
	end
	local effects, partial = {}, {}
	for _, link in ipairs(wItemEffects[r.ID] or {}) do
		local e = wEffects[link.ItemEffectID]
		if e and e.TriggerType == 1 then
			local list = e.partial and partial or effects
			for _, se in ipairs(wSpellEffects[e.SpellID] or {}) do list[#list + 1] = se end
		end
	end
	local function points(e) return e.EffectBasePointsF end
	if auraStats(effects, points, stats, nil, true) then fx = true end
	if auraStats(partial, points, {}, nil, true) then fx = true end
	return stats, fx, dps, spd
end

local function eraStats(r, cls)
	local stats, fx, dps, spd = {}, false, nil, nil
	for i = 0, 9 do
		local t, v = r["StatModifier_bonusStat_" .. i], r["StatModifier_bonusAmount_" .. i]
		if t and t >= 0 and v ~= 0 then
			if STAT[t] then addStat(stats, STAT[t], v) elseif not STAT_IGNORED[t] then fx = true noteFx("stat " .. t) end
		end
	end
	addStat(stats, "armor", r.Resistances_0)
	if cls == 2 and r.ItemDelay > 0 and r.MaxDamage_0 > 0 then
		spd = r.ItemDelay / 1000
		dps = (r.MinDamage_0 + r.MaxDamage_0) / 2 / spd
	end
	local effects = {}
	for _, e in ipairs(eEffects[r.ID] or {}) do
		if e.TriggerType == 1 then
			for _, se in ipairs(eSpellEffects[e.SpellID] or {}) do effects[#effects + 1] = se end
		end
	end
	-- Era base points are one below the value shown (the classic 1..DieSides roll).
	if auraStats(effects, function(e) return e.EffectBasePoints + math.max(e.EffectDieSides, 1) end, stats, nil, true) then fx = true end
	return stats, fx, dps, spd
end

-- Random suffixes --------------------------------------------------------------------------------

-- Forever keeps an item's suffix pool in its bonus tree (ItemXBonusTree -> ItemBonusTreeNode -> ItemBonus), docs/DATA.md. A member
-- is a bonus list with a name (type 5, ItemNameDescription) and stat shares (type 2: stat type, share of the item's RandPropPoints
-- budget in 1/10000, the same budget as the item's own shares). ofItem: itemId -> treeId; pools: treeId -> list ids in node order;
-- lists: listId -> { n, stats = { key = share } }. Resistance suffixes are members with no scored stat.
local suffix = { ofItem = {}, pools = {}, lists = {}, unscored = 0 }
do
	local bonus = groupBy(loadCsv("ItemBonus", nil, HOTFIX), "ParentItemBonusListID")
	local names = loadCsv("ItemNameDescription", nil, HOTFIX)
	local function member(listId)
		local n, stats, shares = nil, {}, false
		for _, b in ipairs(bonus[listId] or {}) do
			if b.Type == 5 then n = names[b.Value_0] and names[b.Value_0].Description_lang end
			if b.Type == 2 then
				shares = true
				if STAT[b.Value_0] then addStat(stats, STAT[b.Value_0], b.Value_1) elseif not STAT_IGNORED[b.Value_0] then suffix.unscored = suffix.unscored + 1 end
			end
		end
		return n and shares and { n = n, stats = stats } or nil
	end
	for treeId, nodes in pairs(groupBy(loadCsv("ItemBonusTreeNode", nil, HOTFIX), "ParentItemBonusTreeID")) do
		local ids = {}
		for _, node in ipairs(nodes) do
			local m = node.ChildItemBonusListID > 0 and member(node.ChildItemBonusListID)
			if m then
				suffix.lists[node.ChildItemBonusListID] = m
				ids[#ids + 1] = node.ChildItemBonusListID
			end
		end
		if #ids > 0 then suffix.pools[treeId] = ids end
	end
	for itemId, links in pairs(groupBy(loadCsv("ItemXBonusTree", nil, HOTFIX), "ItemID")) do
		for _, link in ipairs(links) do
			if suffix.pools[link.ItemBonusTreeID] and not suffix.ofItem[itemId] then suffix.ofItem[itemId] = link.ItemBonusTreeID end
		end
	end
end

-- The item's stats plus the mean of its pool's rolled amounts (each round(share x budget / 10000), as the item's own stats).
function suffix.mean(stats, pool, budget)
	local out, ids = {}, suffix.pools[pool]
	for k, v in pairs(stats) do out[k] = v end
	for _, listId in ipairs(ids) do
		for k, share in pairs(suffix.lists[listId].stats) do addStat(out, k, round(share * budget / 10000) / #ids) end
	end
	for k, v in pairs(out) do out[k] = floor(v * 100 + 0.5) / 100 end
	return out
end

-- The RandPropPoints budget a suffix of item id rolls against (row r, inventory type inv); nil when it has no pool or no budget.
function suffix.budget(id, r, inv)
	local row, col = rpp[r.ItemLevel], BUDGET_SLOT[inv]
	local b = suffix.ofItem[id] and row and col and row[budgetColumn(r.OverallQualityID) .. "_" .. col]
	return b and b > 0 and b or nil
end

-- Zones ----------------------------------------------------------------------------------------

local function continentOf(mapId)
	local m = uiMaps[mapId]
	while m and m.Type > 2 do m = uiMaps[m.ParentUiMapID] end
	return m and m.Type == 2 and m.ID or nil
end

-- tools/data/npc_locations.lua: Forever dungeons dungeons.lua lacks, shaped like its rows, named by the client Map row; and
-- places for drop NPCs QuestieDB cannot place (read in dropSources).
local NPC_PLACES = dofile("tools/data/npc_locations.lua")
for areaId, d in pairs(NPC_PLACES.instances) do
	local a = areas[areaId]
	local m = a and maps[a.ContinentID]
	if not (m and m.InstanceType == 1) then error("tools/data/npc_locations.lua: instance " .. areaId .. " has no dungeon Map row", 0) end
	dungeons[areaId] = dungeons[areaId] or { m.MapName_lang, nil, d.ent[1], { d.ent } }
end

-- areaId -> dungeon entry (main id and alternative ids).
local instanceArea = {}
for areaId, d in pairs(dungeons) do
	instanceArea[areaId] = areaId
	for _, alt in ipairs(d[2] or {}) do instanceArea[alt] = areaId end
end

-- Blackrock Spire, Blackrock Depths and the Sunken Temple have their AreaTable row on the outdoor continent; the client's
-- Map row names them through AreaTableID instead.
local mapByArea, dungeonByName = {}, {}
for _, m in pairs(maps) do if m.AreaTableID > 0 then mapByArea[m.AreaTableID] = m end end
for areaId, d in pairs(dungeons) do
	local seen = dungeonByName[d[1]]
	if areas[areaId] and (not seen or areaId < seen) then dungeonByName[d[1]] = areaId end
end

local function instanceMap(m) return m and (m.InstanceType == 1 or m.InstanceType == 2) and m or nil end

-- The client's dungeon or raid Map row for an areaId, or nil (Alterac Valley's map is a battleground, InstanceType 3).
local function isForeverInstance(areaId)
	local a = areas[areaId]
	local m = instanceMap(a and maps[a.ContinentID]) or instanceMap(mapByArea[areaId])
	if m or a then return m end
	-- dungeons.lua's wing ids (Dire Maul 10022-10027) have no AreaTable row: the same-named dungeon's map.
	local main = dungeons[areaId] and dungeonByName[dungeons[areaId][1]]
	return main and isForeverInstance(main) or nil
end

-- A Forever instance with no uiMap (The Hall of Thanes) is keyed by its main areaId (areaKeyed); checked against UiMap ids below.
local areaKeyed = {}
local function mapOfArea(areaId)
	local inst = instanceArea[areaId]
	if not inst then
		local m = areaToMap[areaId] or areaToMapOverride[areaId]
		return (m and m > 0) and m or nil
	end
	local m = areaToMapOverride[inst] or areaToMapOverride[areaId]
	if m or not isForeverInstance(inst) then return m, inst end
	areaKeyed[inst] = true
	return inst, inst
end

local zones, zoneNpcLevels = {}, {}

-- dungeons.lua names every Dire Maul wing id (10022-10027, no AreaTable row) just "Dire Maul". The wing with the northernmost
-- entrance is North (Gordok); the others are West or East of it.
local function wingName(areaId)
	local d = dungeons[areaId]
	local ent = d[4] and d[4][1]
	if areas[areaId] or not ent then return d[1] end
	local north
	for id, o in pairs(dungeons) do
		local e = o[1] == d[1] and not areas[id] and o[4] and o[4][1]
		if e and (not north or e[3] < north[3]) then north = e end
	end
	return d[1] .. " - " .. (ent[3] <= north[3] and "North" or ent[2] < north[2] and "West" or "East")
end

local function ensureInstanceZone(mapId, areaId)
	if mapId == areaId and uiMaps[mapId] then error("instance areaId " .. areaId .. " is also a UiMap id: no free zone key", 0) end
	if zones[mapId] then return end
	local d, m = dungeons[areaId], isForeverInstance(areaId)
	local ent = d[4] and d[4][1]
	local entMap = ent and mapOfArea(ent[1])
	zones[mapId] = {
		name = wingName(areaId),
		cont = continentOf(mapOfArea(d[3]) or 0) or (entMap and continentOf(entMap)),
		inst = true,
		raid = m and m.InstanceType == 2 or nil,
		ent = entMap and { entMap, ent[2], ent[3] } or nil,
	}
end

for id, m in pairs(uiMaps) do
	if m.Type <= 3 and m.System == 0 then zones[id] = { name = m.Name_lang, cont = continentOf(id) } end
end

-- Locations ------------------------------------------------------------------------------------

local function r1(v) return floor(v * 10 + 0.5) / 10 end

-- Source-place rules (docs/DATA.md "Where a source is"): one table, the main chunk is at Lua's 200-local limit. counts are the
-- item loop's (loop is set only while it runs); mute > 0 while a needed or starter item's place is worked out.
local where = { counts = {}, mute = 0, loop = false, wingIds = {} }
function where.count(k, n) if where.loop and where.mute == 0 then where.counts[k] = (where.counts[k] or 0) + (n or 1) end end
-- Capitals (uiMap ids) and, with the starting zones, each faction's home zones: [1] Alliance, [2] Horde.
where.CAPITAL = { [1453] = 1, [1455] = 1, [1457] = 1, [1454] = 2, [1456] = 2, [1458] = 2 }
where.HOME = {
	{ [1453] = true, [1455] = true, [1457] = true, [1429] = true, [1426] = true, [1438] = true },
	{ [1454] = true, [1456] = true, [1458] = true, [1411] = true, [1412] = true, [1420] = true },
}

-- First spawn in the entity's own zone if it has one there, else in the lowest areaId; deterministic. avoid: uiMap ids not to
-- pick while another spawn is left (the other faction's home zones). An instance the client has no dungeon map for (the PvP halls
-- in Orgrimmar and Stormwind, uiMap 0) is placed at its dungeons.lua entrance, outdoors (ent = true).
local function locate(spawns, homeZone, avoid)
	if type(spawns) ~= "table" then return nil end
	local function ok(a) return not (avoid and avoid[mapOfArea(a) or 0]) end
	local areaId = spawns[homeZone] and ok(homeZone) and homeZone
	if not areaId then
		for a in pairs(spawns) do if ok(a) and (not areaId or a < areaId) then areaId = a end end
	end
	if not areaId then return avoid and locate(spawns, homeZone) or nil end
	local mapId, instArea = mapOfArea(areaId)
	if instArea and (mapId == 0 or not isForeverInstance(instArea)) then
		local ent = mapId == 0 and dungeons[instArea][4] and dungeons[instArea][4][1]
		local entMap = ent and mapOfArea(ent[1])
		if not entMap then return nil end
		return { zone = entMap, x = ent[2], y = ent[3], spawnCount = #spawns[areaId], ent = true }
	end
	if not mapId then return nil end
	if instArea then ensureInstanceZone(mapId, instArea) end
	local pt = spawns[areaId][1]
	local loc = { zone = mapId, inst = instArea and true or nil, spawnCount = #spawns[areaId] }
	if pt and pt[1] and pt[1] >= 0 then loc.x, loc.y = r1(pt[1]), r1(pt[2]) end
	return loc
end

-- The main areaId of a dungeon two or more of whose wings (dungeons.lua rows of one name with their own zones: Dire Maul
-- North, West, East) the spawns are in; nil otherwise.
function where.wings(spawns)
	local seen = {}
	for a in pairs(type(spawns) == "table" and spawns or {}) do
		local inst = instanceArea[a]
		local name, zone = inst and dungeons[inst][1], inst and mapOfArea(a)
		if name and zone then
			seen[name] = seen[name] or {}
			seen[name][zone] = true
		end
	end
	for name, zs in pairs(seen) do
		local n = 0
		for _ in pairs(zs) do n = n + 1 end
		if n >= 2 then return dungeonByName[name] end
	end
	return nil
end

function where.curated(row) return locate({ [row.area] = { row.x and { row.x, row.y } or nil } }, row.area) end

-- Where an NPC (rows = NPC_PLACES.npcs) or object (NPC_PLACES.objects) is: the curated row when it overrides QuestieDB or the
-- spawns span dungeon wings, else QuestieDB's spawns, else its zoneID (no point), else the curated row. Returns loc, and the row
-- when the place is the row's.
function where.place(rows, id, spawns, home, avoid)
	local row = rows[id]
	if row and row.override then return where.curated(row), row end
	local main = where.wings(spawns)
	if main then
		where.wingIds[id] = true
		if row then return where.curated(row), row end
		return locate({ [main] = {} }, main)
	end
	local loc = locate(spawns, home, avoid) or (type(spawns) ~= "table" and (home or 0) > 0 and locate({ [home] = {} }, home)) or nil
	if loc or not row then return loc end
	return where.curated(row), row
end
function where.npc(id, avoid)
	local npc = qNpcs[id]
	if npc then return where.place(NPC_PLACES.npcs, id, npc[NK.spawns], npc[NK.zoneID], avoid) end
end
function where.object(id, avoid)
	local obj = qObjects[id]
	if obj then return where.place(NPC_PLACES.objects, id, obj[OK.spawns], obj[OK.zoneID], avoid) end
end

for _, npc in pairs(qNpcs) do
	if not npc[NK.friendlyToFaction] and type(npc[NK.spawns]) == "table" then
		for areaId in pairs(npc[NK.spawns]) do
			local mapId = mapOfArea(areaId)
			local lo, hi = npc[NK.minLevel], npc[NK.maxLevel]
			if mapId and lo and hi and lo > 1 and hi <= 63 then
				zoneNpcLevels[mapId] = zoneNpcLevels[mapId] or {}
				local list = zoneNpcLevels[mapId]
				list[#list + 1] = lo
				list[#list + 1] = hi
			end
		end
	end
end

-- Sources --------------------------------------------------------------------------------------

-- Curated lists, docs/DATA.md: seasonal and event content, and the per-item corrections the rules cannot express.
local SEASONAL = dofile("tools/data/seasonal.lua")
local OVERRIDES = dofile("tools/data/overrides.lua")
where.costs = dofile("tools/data/vendor_costs.lua")

local function seasonalQuest(qid, q) return (SEASONAL.quests[qid] or SEASONAL.sorts[q[QK.zoneOrSort] or 0]) or nil end

-- itemId -> { prof, skill, spell } of the craft that makes it; filled under Sources below, read by obtainable().
local crafts = {}

local function nonEmpty(list) return type(list) == "table" and #list > 0 end

-- Items another item's use creates (Darkmoon decks from their cards): Forever client effects, use trigger, effect 24.
local madeByUse = {}
for itemId, links in pairs(wItemEffects) do
	for _, link in ipairs(links) do
		local e = wEffects[link.ItemEffectID]
		if e and e.TriggerType == 0 then
			for _, se in ipairs(wSpellEffects[e.SpellID] or {}) do
				if se.Effect == 24 and se.EffectItemType > 0 then madeByUse[se.EffectItemType] = itemId end
			end
		end
	end
end

-- tools/data/drop_additions.lua (docs/DATA.md): dungeon drops QuestieDB does not list, for gear it gives no source at all. Each NPC
-- must still be in QuestieDB Forever and placed (spawn or zoneID) in the row's instance, or the build stops. A row joins the
-- QuestieDB item row, so the source rules below treat it like any other; a row whose item QuestieDB now sources is skipped.
local dropAdditions = { added = 0, skipped = 0 }
do
	local function sourced(q)
		for _, key in ipairs({ "npcDrops", "objectDrops", "vendors", "itemDrops", "questRewards" }) do if q and nonEmpty(q[IK[key]]) then return true end end
		return false
	end
	local function inInstance(npc, area)
		local main = instanceArea[area]
		if not (main and isForeverInstance(main)) then return false end
		if instanceArea[npc[NK.zoneID] or 0] == main then return true end
		for a in pairs(type(npc[NK.spawns]) == "table" and npc[NK.spawns] or {}) do if instanceArea[a] == main then return true end end
		return false
	end
	local gap = {}
	for _, row in ipairs(dofile("tools/data/drop_additions.lua")) do
		local npc = qNpcs[row.npc]
		if type(row.note) ~= "string" or row.note == "" then error("tools/data/drop_additions.lua: item " .. row.item .. " has no note", 0) end
		if not (npc and inInstance(npc, row.area)) then error("tools/data/drop_additions.lua: NPC " .. row.npc .. " is not placed in " .. row.area .. " by QuestieDB", 0) end
		if gap[row.item] == nil then gap[row.item] = not sourced(qItems[row.item]) end
		if gap[row.item] then
			local q = qItems[row.item] or {}
			qItems[row.item], q[IK.npcDrops] = q, q[IK.npcDrops] or {}
			q[IK.npcDrops][#q[IK.npcDrops] + 1] = row.npc
			dropAdditions.added = dropAdditions.added + 1
		else
			dropAdditions.skipped = dropAdditions.skipped + 1
		end
	end
end

-- Something in the data says how to get the item: a drop, object, vendor, container, quest reward, craft or another item's
-- use, or it is a trade good (class 7: gathered, skinned or bought at the auction house).
local function obtainable(itemId)
	local it = qItems[itemId]
	if it then
		for _, key in ipairs({ "npcDrops", "objectDrops", "vendors", "itemDrops", "questRewards" }) do
			if nonEmpty(it[IK[key]]) then return true end
		end
	end
	local w = wItem[itemId]
	return crafts[itemId] ~= nil or madeByUse[itemId] ~= nil or (w ~= nil and w.ClassID == 7)
end

-- The item the player must already carry: the one that starts the quest, else a required source item, else the item the
-- quest hands out when no NPC or object starts it, else (turn-in only: every objective an item, none of them dropped) the
-- first objective item.
local function neededItem(q)
	local by = q[QK.startedBy]
	if by and nonEmpty(by[3]) then return by[3][1] end
	if nonEmpty(q[QK.requiredSourceItems]) then return q[QK.requiredSourceItems][1] end
	local given = (q[QK.sourceItemId] or 0) > 0 and q[QK.sourceItemId]
	if given and not (by and (nonEmpty(by[1]) or nonEmpty(by[2]))) then return given end
	local obj = q[QK.objectives]
	if obj and not q[QK.triggerEnd] and nonEmpty(obj[3]) and not nonEmpty(obj[1]) and not nonEmpty(obj[2]) then
		for _, o in ipairs(obj[3]) do
			local it = qItems[o[1]]
			if it and (nonEmpty(it[IK.npcDrops]) or nonEmpty(it[IK.objectDrops])) then return nil end
		end
		return obj[3][1][1]
	end
	return nil
end

-- requiredMinRep is { faction, points }; points -> standing 4 Neutral, 5 Friendly, 6 Honored, 7 Revered, 8 Exalted (the vendor rep
-- scale). Neutral is a real gate for factions that start below it (Brood of Nozdormu starts at Hated).
local REP_POINTS = { { 42000, 8 }, { 21000, 7 }, { 9000, 6 }, { 3000, 5 }, { 0, 4 } }
local function questRep(q)
	local r = q[QK.requiredMinRep]
	if not (r and r[1] and r[2]) then return nil end
	for _, p in ipairs(REP_POINTS) do if r[2] >= p[1] then return { f = r[1], s = p[2] } end end
	return nil
end

local unobtainable, needItems = 0, {}

local ALL_CLASSES = 1 + 2 + 4 + 8 + 16 + 64 + 128 + 256 + 1024
local ALLIANCE = 1 + 4 + 8 + 64 + 4294967296
local HORDE = 2 + 16 + 32 + 128 + 8589934592

local function raceFaction(mask)
	if not mask or mask == 0 then return nil end
	if mask & ALLIANCE == mask then return 1 end
	if mask & HORDE == mask then return 2 end
	return nil
end

-- QuestieDB class mask (bit n-1 for class id n, the same layout as ALL_CLASSES); nil for none or all.
local function classMask(mask)
	if not mask or mask <= 0 or (mask & ALL_CLASSES) == ALL_CLASSES then return nil end
	return mask
end

local function npcFaction(npc)
	local f = npc[NK.friendlyToFaction]
	if f == "A" then return 1 end
	if f == "H" then return 2 end
	return nil
end

-- Prequest ids, nearest first: the walk behind a quest's `chain` length and its Names `pre` list.
local function prequests(questId)
	local out, seen, fac = {}, {}
	-- QuestieDB lists both factions' versions in one preQuestSingle (96016: an Alliance and a Horde chain); skip the one masked
	-- to the other faction.
	local function single(list)
		for _, id in ipairs(fac and list or {}) do
			local p = qQuests[id]
			if raceFaction(p and p[QK.requiredRaces]) ~= 3 - fac then return id end
		end
		return list[1]
	end
	local q = qQuests[questId]
	while q and #out < 29 do
		fac = fac or raceFaction(q[QK.requiredRaces])
		local pre = q[QK.preQuestSingle] and single(q[QK.preQuestSingle]) or q[QK.preQuestGroup] and q[QK.preQuestGroup][1]
		if not pre or seen[pre] then break end
		seen[pre] = true
		out[#out + 1] = pre
		q = qQuests[pre]
	end
	return out
end

-- The first starter (key startedBy) or finisher with a place. A race-masked quest takes one, and a spawn, outside the other
-- faction's home zones while there is one (plain: ignore that). side 1 or 2: only NPCs friendly to that faction alone.
local function questNpcLocation(quest, key, side, plain)
	local by = quest[key]
	if not by then return nil end
	local fac = side or (not plain and raceFaction(quest[QK.requiredRaces]))
	local avoid = fac and where.HOME[3 - fac]
	for pass = 1, avoid and not side and 2 or 1 do
		local skip = pass == 1 and avoid
		for _, npcId in ipairs(by[1] or {}) do
			local npc = qNpcs[npcId]
			local f = npc and npc[NK.friendlyToFaction]
			local loc = npc and (not side or f == (side == 1 and "A" or "H")) and where.npc(npcId, skip or nil)
			if loc and not (skip and skip[loc.zone]) then return loc, "npc", npcId end
		end
		if not side then
			for _, objId in ipairs(by[2] or {}) do
				local loc = where.object(objId, skip or nil)
				if loc and not (skip and skip[loc.zone]) then return loc, "object", objId end
			end
		end
	end
	return nil
end

-- The item that starts a quest no NPC or object starts.
function where.starter(q)
	local by = q[QK.startedBy]
	if by and nonEmpty(by[3]) and not (nonEmpty(by[1]) or nonEmpty(by[2])) then return by[3][1] end
end

local function placed(src, loc)
	if loc then src.zone, src.x, src.y = loc.zone, loc.x, loc.y end
	return src
end

local function gated(src) return (src.need or src.evt) and 1 or 0 end

-- A location in one of Forever's new instances (areaKeyed) ranks below an outdoor one: a random world BoE that one of their
-- elites also drops stays outdoors. Classic dungeon sources rank like outdoor ones, as before those instances were placed.
local function placeRank(src) return src.zone and ((src.inst and areaKeyed[src.zone]) and 1 or 2) or 0 end

-- One candidate per (type, faction, class mask): one that needs no item and no event first, then one with a location
-- (placeRank), then the nearest level to the item's required level, then the lowest id.
local function pickBest(cands, rl)
	local best, keys = {}, {}
	for _, c in ipairs(cands) do
		-- A class-locked quest must not hide the open one for the same faction.
		local k = (c.src.fac or 0) * 2048 + (c.src.cls or 0)
		local b = best[k]
		local d, bd = math.abs((c.lvl or rl) - rl), b and math.abs((b.lvl or rl) - rl)
		local g, bg = gated(c.src), b and gated(b.src)
		local p, bp = placeRank(c.src), b and placeRank(b.src)
		if not b or g < bg or (g == bg and (p > bp or (p == bp and (d < bd or (d == bd and c.id < b.id))))) then best[k] = c end
	end
	for k in pairs(best) do keys[#keys + 1] = k end
	sort(keys)
	local out = {}
	for _, k in ipairs(keys) do out[#out + 1] = best[k].src end
	return out
end

local function questSources(item, rl)
	local function reqLevel(q)
		local l = q[QK.requiredLevel] or q[QK.questLevel]
		if l and l <= 0 then l = q[QK.questLevel] end
		return l
	end
	local cands = {}
	for _, qid in ipairs(item[IK.questRewards] or {}) do
		local q = qQuests[qid]
		if q then
			local lvl = reqLevel(q)
			local pre = prequests(qid)
			local chain, qlvl = #pre + 1, q[QK.questLevel] or 0
			-- lvl is the chain's highest required level: a step above the reward quest's gates the reward too.
			for _, x in ipairs(pre) do
				local sq = qQuests[x] or {}
				qlvl = math.max(qlvl, sq[QK.questLevel] or 0)
				local l = lvl and reqLevel(sq)
				if l and l > lvl then lvl = l end
			end
			local need, skill = neededItem(q), q[QK.requiredSkill]
			local src = placed({
				t = "quest", id = qid, lvl = lvl, qlvl = qlvl > 0 and qlvl or nil, fac = raceFaction(q[QK.requiredRaces]), cls = classMask(q[QK.requiredClasses]), chain = chain > 1 and chain or nil,
				evt = seasonalQuest(qid, q), need = need, rep = questRep(q), prof = skill and skill[1], skill = skill and (skill[2] or 0) > 0 and skill[2] or nil,
				rpt = ((q[QK.specialFlags] or 0) & 1) ~= 0 or nil,
			}, questNpcLocation(q, QK.startedBy))
			-- Q3: a quest behind an item nothing gives is not a way to get the reward. R1: neither is a chain with a step started by
			-- an item nothing gives (a placed item has a source; a deck made from its cards stays). A step item from an instance: from.
			local gate = need and not obtainable(need) and "q3"
			for i = 0, #pre do
				local sq = qQuests[i == 0 and qid or pre[i]]
				local st, n = sq and where.starter(sq), sq and neededItem(sq)
				if not gate and st and not obtainable(st) then gate = "unreachable" end
				for _, it in ipairs({ st or false, n or false }) do
					local p = it and where.item(it)
					if p and p.inst then src.from = (src.from == "raid" or (zones[p.zone] or {}).raid) and "raid" or "dungeon" end
				end
			end
			if gate == "q3" then unobtainable = unobtainable + 1 end
			if gate then where.count(gate) else cands[#cands + 1] = { id = qid, lvl = lvl, src = src } end
		end
	end
	return pickBest(cands, rl)
end

-- An NPC friendly to both factions placed in a capital (or at a PvP hall's entrance there) sells to that capital's faction.
-- A token vendor (tools/data/vendor_costs.lua) gets pay, with the item's own counts when known; copper stays only if it charges it too.
local function vendorSources(itemId, item, rl, cost)
	local cands = {}
	for _, npcId in ipairs(item[IK.vendors] or {}) do
		local npc = qNpcs[npcId]
		if npc then
			local loc = where.npc(npcId)
			local fac = npcFaction(npc)
			if not fac and loc and npc[NK.friendlyToFaction] == "AH" and where.CAPITAL[loc.zone] then
				fac = where.CAPITAL[loc.zone]
				where.count("capitalFac")
			end
			if loc and loc.ent then where.count("entrance") end
			local vc = where.costs.vendors[npcId]
			local pay = vc and ((where.costs.items[itemId] or {}).pay or vc.pay)
			cands[#cands + 1] = { id = npcId, src = placed({ t = "vendor", id = npcId, fac = fac, cost = (not vc or vc.copper) and cost or nil, pay = pay }, loc) }
		end
	end
	return pickBest(cands, rl)
end

local lowDrops = 0

-- bop: the item's required level when it binds on pickup (never a random world drop): a non-boss mob 10+ levels under it is a
-- wrong QuestieDB sighting and that source goes (the BoE twin of this rule is worldDrops).
-- row (items only): the item's client row, for the world-drop rule R8.
local function dropSources(itemId, item, rl, bop, row)
	local cands, chances, sells = {}, dropChance[itemId] or {}, {}
	-- An NPC QuestieDB lists as both dropping and selling the item sells it (Grunnda Wolfheart 13218, Frostwolf Supply Officer).
	for _, npcId in ipairs(item[IK.vendors] or {}) do sells[npcId] = true end
	for _, npcId in ipairs(item[IK.npcDrops] or {}) do
		local npc = qNpcs[npcId]
		if npc and not sells[npcId] then
			-- A curated place (tools/data/npc_locations.lua) carries its own boss flag, which replaces the spawn-count guess.
			local loc, curated = where.npc(npcId)
			local rank = npc[NK.rank] or 0
			-- QuestieDB has no boss flag: an instance elite with one or two spawn points is treated as a boss.
			local boss = rank == 3 or (curated and curated.boss) or (not curated and loc and loc.inst and rank >= 1 and loc.spawnCount <= 2) or nil
			-- QuestieDB counts several copies per kill above 100% (Essence of Hakkar 2307%); it still drops every time.
			local chance = chances[npcId] and math.min(100, floor(chances[npcId] * 100 + 0.5) / 100)
			local lvl = npc[NK.maxLevel]
			if bop and not boss and lvl and lvl > 0 and lvl + 10 < bop then
				lowDrops = lowDrops + 1
			elseif not chance or chance >= 0.5 or boss then
				local src = placed({ t = "drop", id = npcId, chance = chance, rare = (rank == 2 or rank == 4) or nil, boss = boss and true or nil, inst = loc and loc.inst }, loc)
				cands[#cands + 1] = { id = npcId, lvl = npc[NK.maxLevel], src = src, named = rank == 3 or (curated and curated.boss) }
			end
		end
	end
	-- R7: when at least half (and at least two) of the droppers are inside one instance, it is that dungeon's trash: show its best.
	local inInst, top, zoneSet, nZones, named = {}, nil, {}, 0, false
	for _, c in ipairs(cands) do
		local z = c.src.zone
		if c.src.inst then inInst[z] = (inInst[z] or 0) + 1 end
		if z and not zoneSet[z] then zoneSet[z], nZones = true, nZones + 1 end
		named = named or c.named
	end
	for z, n in pairs(inInst) do if not top or n > inInst[top] or (n == inInst[top] and z < top) then top = z end end
	if top and inInst[top] >= 2 and inInst[top] * 2 >= #cands then
		local plain, kept = pickBest(cands, rl)[1], {}
		for _, c in ipairs(cands) do if c.src.inst and c.src.zone == top then kept[#kept + 1] = c end end
		local best = pickBest(kept, rl)
		if best[1] ~= plain then where.count("r7") end
		return { best[1] }
	end
	-- R8: a bind-on-equip piece that 10 or more mobs over 3 or more zones drop, none a named boss (QuestieDB rank 3 or a curated
	-- one; the spawn-count guess marks every dungeon elite), is a random world drop.
	if row and row.Bonding == 2 and #cands >= 10 and nZones >= 3 and not named then
		where.count("r8")
		return { { t = "world" } }
	end
	local best = pickBest(cands, rl)
	return { best[1] }
end

-- A container listed for this many items holds random world loot (Battered and Solid Chests hold 100-370 each): for a
-- bind-on-equip item it is a world drop, not a place. Bind-on-pickup items keep theirs (Arena Master, Gurubashi chest).
-- R9: a small container (5 or more items: Shellfish Trap, Giant Clam) is random loot for a bind-on-equip green (row: the item's
-- client row). The main chunk is at Lua's 200-local limit, hence the do block.
local objectSources
do
local RANDOM_CONTAINER, SMALL_CONTAINER, containerItems = 15, 5, {}
for _, it in pairs(qItems) do
	for _, objId in ipairs(it[IK.objectDrops] or {}) do containerItems[objId] = (containerItems[objId] or 0) + 1 end
end

function objectSources(itemId, item, rl, bop, row)
	local cands, chances, random, small = {}, dropChance[itemId] or {}, false, false
	local green = row and row.Bonding == 2 and row.OverallQualityID == 2
	for _, objId in ipairs(item[IK.objectDrops] or {}) do
		local size = containerItems[objId] or 0
		local skip = not bop and (size >= RANDOM_CONTAINER or (green and size >= SMALL_CONTAINER))
		random = random or skip
		small = small or (skip and size < RANDOM_CONTAINER)
		local obj = not skip and qObjects[objId]
		if obj then
			local chance = chances[objId] and math.min(100, floor(chances[objId] * 100 + 0.5) / 100)
			if not chance or chance >= 0.5 then
				local loc, curated = where.object(objId)
				if curated then where.count("r10") end
				cands[#cands + 1] = { id = objId, src = placed({ t = "object", id = objId, chance = chance }, loc) }
			end
		end
	end
	if random and not cands[1] then
		if small then where.count("r9") end
		return { { t = "world" } }
	end

	local best = pickBest(cands, rl)
	return { best[1] }
end
end

-- R1/R2: the best place of an item a quest needs or starts with (a quest item: no world drop), in the source shape: a drop, object
-- or vendor with a zone, or the quest that gives it; nil when there is none. Memoized; a chain that loops back reads nil.
do
	local memo = {}
	function where.item(itemId)
		if memo[itemId] ~= nil then return memo[itemId] or nil end
		memo[itemId] = false
		local it = qItems[itemId]
		if not it then return nil end
		local w = wSparse[itemId] or eSparse[itemId]
		local rl, skipped, low = w and w.RequiredLevel or 0, unobtainable, lowDrops
		where.mute = where.mute + 1
		local cands = {}
		-- A bind-on-pickup item keeps a big container as its place (the Arena Master's chest), as gear does.
		local bop = w and w.Bonding == 1 and rl or nil
		for _, list in ipairs({ dropSources(itemId, it, rl, bop), objectSources(itemId, it, rl, bop), vendorSources(itemId, it, rl), questSources(it, rl) }) do
			for _, s in ipairs(list) do if s.t ~= "world" and (s.zone or s.t == "quest") then cands[#cands + 1] = { id = s.id, src = s } end end
		end
		where.mute, unobtainable, lowDrops = where.mute - 1, skipped, low
		local best = pickBest(cands, rl)[1]
		memo[itemId] = best or false
		return best
	end
end

-- itemId -> { prof = skillLine, skill = rank, spell = craft spell }, lowest rank wins, then lowest ids.
local function indexCrafts(spellEffects)
	for spellId, list in pairs(spellEffects) do
		for _, e in ipairs(list) do
			if e.Effect == 24 and e.EffectItemType > 0 then
				for _, a in ipairs(skillAbility[spellId] or {}) do
					local c = crafts[e.EffectItemType]
					-- MinSkillLineRank is 1 on every row; the rank where the recipe turns yellow is the closest real value.
					local skill = a.TrivialSkillLineRankLow
					if not c or skill < c.skill or (skill == c.skill and (a.SkillLine < c.prof or (a.SkillLine == c.prof and spellId < c.spell))) then
						crafts[e.EffectItemType] = { prof = a.SkillLine, skill = skill, spell = spellId }
					end
				end
			end
		end
	end
end
indexCrafts(wSpellEffects)
indexCrafts(eSpellEffects)

-- craft spell -> lowest recipe item id. A recipe is a class 9 item whose use (trigger 6) casts the craft spell or a
-- learn spell (effect 36) that triggers it; both clients' effect tables are read.
local learns = {}
local function indexLearns(spellEffects)
	for spellId, list in pairs(spellEffects) do
		for _, e in ipairs(list) do
			if e.Effect == 36 and e.EffectTriggerSpell > 0 then
				learns[spellId] = learns[spellId] or {}
				learns[spellId][#learns[spellId] + 1] = e.EffectTriggerSpell
			end
		end
	end
end
indexLearns(wSpellEffects)
indexLearns(eSpellEffects)

local recipeOf = {}
local function noteRecipe(itemId, spellId)
	local targets = { spellId }
	for _, s in ipairs(learns[spellId] or {}) do targets[#targets + 1] = s end
	for _, s in ipairs(targets) do
		if not recipeOf[s] or itemId < recipeOf[s] then recipeOf[s] = itemId end
	end
end
for id, it in pairs(wItem) do
	if it.ClassID == 9 then
		for _, link in ipairs(wItemEffects[id] or {}) do
			local e = wEffects[link.ItemEffectID]
			if e and e.TriggerType == 6 then noteRecipe(id, e.SpellID) end
		end
		for _, e in ipairs(eEffects[id] or {}) do
			if e.TriggerType == 6 then noteRecipe(id, e.SpellID) end
		end
	end
end

-- Event copies (tools/data/seasonal.lua copyNpcs): Forever-new items named like an older client item (a copy) that a listed
-- NPC drops; then the other copies the same mobs drop (QuestieDB records the event's loot on the starter-zone mobs it ran
-- beside); then the other copies in those copies' item sets. Non-copies those mobs drop are not touched.
local eventCopy = {}
do
	local older = {}
	for _, t in ipairs({ wSparse, eSparse }) do
		for id, r in pairs(t) do
			local n = r.Display_lang
			if n and n ~= "" and (not older[n] or id < older[n]) then older[n] = id end
		end
	end
	local function isCopy(id)
		local r = wSparse[id]
		return r and not eSparse[id] and older[r.Display_lang] and older[r.Display_lang] < id or false
	end
	local function dropsFrom(id, npcs)
		local q = qItems[id]
		for _, n in ipairs(q and q[IK.npcDrops] or {}) do if npcs[n] then return true end end
		return false
	end
	local mobs, sets = {}, {}
	for id in pairs(wSparse) do
		if isCopy(id) and dropsFrom(id, SEASONAL.copyNpcs) then
			for _, n in ipairs(qItems[id][IK.npcDrops]) do mobs[n] = true end
		end
	end
	for id, r in pairs(wSparse) do
		if isCopy(id) and dropsFrom(id, mobs) then
			eventCopy[id] = true
			if r.ItemSet > 0 then sets[r.ItemSet] = true end
		end
	end
	for id, r in pairs(wSparse) do
		if isCopy(id) and sets[r.ItemSet] then eventCopy[id] = true end
	end
end

-- Items ----------------------------------------------------------------------------------------

-- Shirt, tabard, bag, ammo and quiver never change a score.
local SKIP_INV = { [0] = true, [4] = true, [18] = true, [19] = true, [24] = true, [27] = true }
-- The hotfix export also carries Forever's placeholder, hidden-transmog and unused rows.
local JUNK_NAME = {
	"^Monster %- ", "Deprecated", "DEPRECATED", "^UNUSED", "^%[PH%]", "^%[TMP%]", "^%[DNT%]", "^DNT ", "^Test ", " TEST", "^TEST ", "%(TEST%)", "^QA ", "^OLD",
	"^Placeholder", "^Template Item", "^Hidden %a+$",
	-- Blizzard's test sets ("90 Epic Warrior Gun", "63 Green Frost Belt"); a quality word after the number, so "10 Pound Mud Snapper" stays.
	"^%d+ [EGB]%a+ ",
	-- R11: developer rows ("Tim's Test Ranged Weapon"); a capital, space-bounded " Test ", so "Testament" and "test" stay.
	" Test ", "^%a+'s Test",
}
where.JUNK_R11 = #JUNK_NAME - 1
local SRC_ORDER = { "quest", "vendor", "drop", "object", "craft", "world" }
local RECIPE_ORDER = { "vendor", "quest", "drop", "object" }
local MAX_SOURCES, MAX_RECIPE_SOURCES = 3, 2
-- With the hotfix export nearly every QuestieDB item has a client row; a jump here means the export is incomplete.
local MAX_STUBS = 50
local MAX_LEVEL = 60
-- Battleground and honor quartermasters: their stock is PvP gear even when the item row carries no rank. 13216-13219 are the
-- Alterac Valley Stormpike and Frostwolf Supply Officers (inside the valley and in Alterac Mountains).
local QUARTERMASTERS = {
	[14753] = true, [14754] = true, [15127] = true, [15126] = true, [12777] = true, [12781] = true, [12792] = true, [12793] = true,
	[13216] = true, [13217] = true, [13218] = true, [13219] = true,
}
-- Battleground reputations (client Faction rows): The League of Arathor 509, The Defilers 510, Frostwolf Clan 729, Stormpike Guard 730,
-- Warsong Outriders 889, Silverwing Sentinels 890. Gear behind one is PvP gear, whoever sells it.
local BG_FACTIONS = { [509] = true, [510] = true, [729] = true, [730] = true, [889] = true, [890] = true }

local items = {}
local counts = { items = 0, era = 0, fx = 0, stub = 0, emptied = 0, eventCopy = 0, unknown = 0, rl = 0, rep = 0, pvp = 0, worldDrop = 0, worldGap = 0, worldBoth = 0, src = {} }

local function isJunk(name)
	for i, p in ipairs(JUNK_NAME) do
		if name:find(p) then
			if i >= where.JUNK_R11 then where.count("r11") end
			return true
		end
	end
	return false
end

-- row: the item's client row (items only), for the world-drop rules R8 and R9.
local function questieSources(id, q, rl, cost, bop, row)
	return { quest = questSources(q, rl), vendor = vendorSources(id, q, rl, cost), drop = dropSources(id, q, rl, bop, row), object = objectSources(id, q, rl, bop, row) }
end

local function pick(bySrc, order, max)
	local src = {}
	for _, t in ipairs(order) do
		for _, s in ipairs(bySrc[t] or {}) do
			local dup = false
			for _, o in ipairs(src) do dup = dup or (s.t == "world" and o.t == "world") end
			if #src < max and not dup then src[#src + 1] = s end
		end
	end
	return src
end

-- Lowest level above 1 among quest sources: a level 1 quest says nothing about the reward.
local function lowestQuestLevel(srcs)
	local lo
	for _, s in ipairs(srcs or {}) do
		if s.lvl and s.lvl > 1 and (not lo or s.lvl < lo) then lo = s.lvl end
	end
	return lo
end

-- MinReputation holds a ReputationRank (3 Neutral .. 7 Exalted), not points; our standing is rank + 1 (4 .. 8).
-- RequiredPVPRank 5..18 is the honor rank 1..14 plus 4.
local function gateVendors(srcs, row)
	local f, s, pvp = row.MinFactionID, row.MinReputation + 1, row.RequiredPVPRank
	local rep = (f > 0 and s > 4) and { f = f, s = s } or nil
	local rank = pvp > 0 and math.max(pvp - 4, 1) or nil
	for _, v in ipairs(srcs) do
		if v.t == "vendor" then
			v.rep, v.pvp = rep, rank
			if not rank and ((not rep and QUARTERMASTERS[v.id]) or BG_FACTIONS[f]) then v.pvp = 0 end
		end
	end
end

-- A bind-on-equip piece "dropped" by a mob 10+ levels under its required level, or an epic one off a mob that is neither a
-- boss nor in an instance, is a random world drop: QuestieDB only records one sighting. Other sources stay.
local function worldDrops(src, row, rl)
	if row.Bonding ~= 2 then return src end
	local out, converted = {}, false
	for _, s in ipairs(src) do
		local npc = s.t == "drop" and qNpcs[s.id]
		local lvl = npc and npc[NK.maxLevel]
		local gap = lvl and lvl > 0 and lvl + 10 < rl
		local trash = row.OverallQualityID >= 4 and not s.boss and not s.inst
		if s.t == "drop" and (gap or trash) then
			converted = true
			counts.worldDrop = counts.worldDrop + 1
			if gap and trash then counts.worldBoth = counts.worldBoth + 1 elseif gap then counts.worldGap = counts.worldGap + 1 end
		else
			out[#out + 1] = s
		end
	end
	if not converted then return src end
	for _, s in ipairs(out) do if s.t == "world" then return out end end
	out[#out + 1] = { t = "world" }
	return out
end

-- Harvest (tools/harvest/README.md): the game client's own answers, when a run for this build has been imported. A row the
-- client refused (ok 0) is an item Forever does not have, and so is one in neither the Forever ItemSparse nor a loaded harvest
-- row (Era and Season of Discovery rows the client never answered); a live required level above 1 replaces a client row's 0
-- or 1. A loaded row's stats (when the client listed any), DPS, speed and subclass replace the computed ones: its tooltip drops conditional
-- equip spells.
local harvest, harvestCounts = {}, { rows = 0, refused = 0, absent = 0, absentIds = {}, rl = 0, statDiff = 0, diffIds = {}, sub = 0 }
-- Score.lua's live reader keys, plus the ones only the data stores (spell school damage, damage-only spell power, all resistances).
local HARVEST_STAT = {
	ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta", ITEM_MOD_INTELLECT_SHORT = "int",
	ITEM_MOD_SPIRIT_SHORT = "spi", ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_MELEE_ATTACK_POWER_SHORT = "ap", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
	ITEM_MOD_SPELL_POWER_SHORT = "sp", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "spdmg", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
	ITEM_MOD_HIT_RATING_SHORT = "hit", ITEM_MOD_CRIT_RATING_SHORT = "crit", ITEM_MOD_HIT_SPELL_RATING_SHORT = "hit",
	ITEM_MOD_CRIT_SPELL_RATING_SHORT = "crit", ITEM_MOD_EXPERTISE_RATING_SHORT = "expertise", ITEM_MOD_HASTE_RATING_SHORT = "haste",
	ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "def", ITEM_MOD_DODGE_RATING_SHORT = "dodge", ITEM_MOD_PARRY_RATING_SHORT = "parry",
	ITEM_MOD_BLOCK_RATING_SHORT = "block", ITEM_MOD_BLOCK_VALUE_SHORT = "blockvalue", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5",
	ITEM_MOD_POWER_REGEN0_SHORT = "mp5", ITEM_MOD_HEALTH_REGENERATION_SHORT = "hp5", ITEM_MOD_HEALTH_REGEN_SHORT = "hp5", RESISTANCE0_NAME = "armor",
	ITEM_MOD_HOLY_DAMAGE_DONE_SHORT = "sp_holy", ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = "sp_fire", ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = "sp_nature",
	ITEM_MOD_FROST_DAMAGE_DONE_SHORT = "sp_frost", ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = "sp_shadow", ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = "sp_arcane",
	ITEM_MOD_SPELL_RESISTANCE_ALL_SCHOOLS_SHORT = "res_all",
}
-- Until a new build is harvested, the last harvest's rows for the items it left alone (tools/harvest/carry.py).
local harvestFile = io.open("tools/harvest/wowf-" .. builds.wowf .. ".tsv", "rb") or io.open("tools/harvest/wowf-" .. builds.wowf .. ".carried.tsv", "rb")
if harvestFile then
	for line in harvestFile:lines() do
		local f = {}
		for v in (line .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = v end
		local id = tonumber(f[1])
		if id then
			local stats = (f[12] or "") ~= "" and {} or nil
			for k, v in (f[12] or ""):gmatch("([%w_]+)=([%-%d%.]+)") do if HARVEST_STAT[k] then addStat(stats, HARVEST_STAT[k], tonumber(v)) end end
			harvest[id] = { ok = f[2], rl = tonumber(f[6]), cls = tonumber(f[8]), sub = tonumber(f[9]), stats = stats, dps = tonumber(f[13]), spd = tonumber(f[14]) }
			harvestCounts.rows = harvestCounts.rows + 1
		end
	end
	harvestFile:close()
end
-- Without the live client's answers the stats silently fall back to the client tables, so that is opt-in. (A do block: the
-- main chunk is at Lua's 200-local limit.)
do
	local optOut = false
	for _, a in ipairs(arg) do if a == "--no-harvest" then optOut = true end end
	if harvestCounts.rows == 0 and not optOut then error("no rows in tools/harvest/wowf-" .. builds.wowf .. ".tsv: import a harvest (tools/harvest/README.md) or pass --no-harvest", 0) end
end

-- The live row's stats, DPS, speed and subclass over the computed ones; counts the items whose stats changed.
local function liveWins(id, live, stats, dps, spd, cls, sub)
	local function r2(v) return v and floor(v * 100 + 0.5) / 100 end
	local function covers(a, b)
		for k, v in pairs(a) do if b[k] ~= v then return false end end
		return true
	end
	if live.stats then
		if not (covers(stats, live.stats) and covers(live.stats, stats)) then
			harvestCounts.statDiff = harvestCounts.statDiff + 1
			harvestCounts.diffIds[#harvestCounts.diffIds + 1] = id
		end
		stats = {}
		for k, v in pairs(live.stats) do stats[k] = v end
	end
	if live.cls == cls and live.sub and live.sub ~= sub then sub, harvestCounts.sub = live.sub, harvestCounts.sub + 1 end
	if cls == 2 and live.dps and live.dps > 0 then dps, spd = r2(live.dps), r2(live.spd) or spd end
	return stats, dps, spd, sub
end

-- RequiredSkill on an item row that is a profession is its equip gate; riding, weapon skills and Forever's own lines are not kept.
local PROFESSIONS = { [129] = true, [164] = true, [165] = true, [171] = true, [182] = true, [185] = true, [186] = true, [197] = true, [202] = true, [333] = true, [356] = true, [393] = true }

-- tools/data/overrides.lua, applied after every rule; nil when the entry hides the item.
local overridden = 0
local variantKey, forEra = {}, {}
local function override(id, item)
	local o = OVERRIDES[id]
	if not o then return item end
	if type(o.why) ~= "string" or o.why == "" then error("tools/data/overrides.lua: item " .. id .. " has no why", 0) end
	overridden = overridden + 1
	if o.hide then return nil end
	item.src, item.rl = o.src or item.src, o.rl or item.rl
	return item
end

where.loop = true
for id, it in pairs(wItem) do
	local cls, sub = it.ClassID, it.SubclassID
	local fr, er = wSparse[id], eSparse[id]
	local r = fr or er
	local q = qItems[id]
	local inv = r and r.InventoryType or it.InventoryType
	local isReward = q and q[IK.questRewards] and #q[IK.questRewards] > 0
	local live = harvest[id] and harvest[id].ok == "1" and harvest[id]
	if (cls == 2 or cls == 4) and not SKIP_INV[inv] then
		if harvest[id] and harvest[id].ok == "0" then
			harvestCounts.refused = harvestCounts.refused + 1
		elseif harvestCounts.rows > 0 and not fr and not live then
			harvestCounts.absent = harvestCounts.absent + 1
			harvestCounts.absentIds[#harvestCounts.absentIds + 1] = id
		elseif not r then
			-- No stat row in either client: keep slot, type and where it comes from; the game supplies the rest.
			if q then
				local bySrc = questieSources(id, q, 0)
				local lv = lowestQuestLevel(bySrc.quest)
				if crafts[id] then bySrc.craft = { { t = "craft", prof = crafts[id].prof, skill = crafts[id].skill } } end
				local src = pick(bySrc, SRC_ORDER, MAX_SOURCES)
				for _, s in ipairs(src) do
					local npc = (s.t == "vendor" or s.t == "drop") and qNpcs[s.id]
					if not lv and npc and (npc[NK.minLevel] or 0) > 0 then lv = npc[NK.minLevel] end
				end
				if #bySrc.quest + #bySrc.vendor + #bySrc.drop + #bySrc.object > 0 then
					items[id] = { slot = inv, cls = cls, sub = sub, stub = true, lv = lv, src = src }
					counts.stub = counts.stub + 1
				end
			end
		elseif not isJunk(r.Display_lang) and (r.OverallQualityID >= 2 or isReward) and r.RequiredLevel <= MAX_LEVEL then
			local stats, fx, dps, spd
			if fr then stats, fx, dps, spd = foreverStats(fr, cls, sub) else stats, fx, dps, spd = eraStats(er, cls) end
			-- The Forever row is the truth even when it has no stat shares left; count the ones Era would have filled.
			if fr and er and not next(stats) and next((eraStats(er, cls))) then counts.emptied = counts.emptied + 1 end
			local rl = r.RequiredLevel
			local bySrc = q and questieSources(id, q, rl, r.BuyPrice > 0 and r.BuyPrice or nil, r.Bonding == 1 and (rl > 1 and rl or r.ItemLevel - 5), r) or {}
			if crafts[id] then bySrc.craft = { { t = "craft", prof = crafts[id].prof, skill = crafts[id].skill } } end
			local src = pick(bySrc, SRC_ORDER, MAX_SOURCES)
			if #src == 0 then
				-- Era items without a source stay out (3,600 raid and old-world pieces QuestieDB has no source for); the Forever-new
				-- ones are the only copy of that gear we can offer.
				if r.Bonding == 2 then src[1] = { t = "world" } elseif r.OverallQualityID >= 2 and not er then src[1] = { t = "unknown" } end
			end
			if #src > 0 then
				gateVendors(src, r)
				if live then stats, dps, spd, sub = liveWins(id, live, stats, dps, spd, cls, sub) end
				if rl <= 1 and live and (live.rl or 0) > 1 and live.rl <= MAX_LEVEL then
					rl = live.rl
					harvestCounts.rl = harvestCounts.rl + 1
				elseif rl <= 1 then
					rl = math.min(MAX_LEVEL, lowestQuestLevel(bySrc.quest) or math.max(0, r.ItemLevel - 5))
					if rl ~= r.RequiredLevel then counts.rl = counts.rl + 1 end
				end
				src = worldDrops(src, r, rl)
				if SEASONAL.items[id] or eventCopy[id] then for _, s in ipairs(src) do s.evt = true end end
				if eventCopy[id] then counts.eventCopy = counts.eventCopy + 1 end
				local allow, skill = r.AllowableClass, PROFESSIONS[r.RequiredSkill or 0] and { r.RequiredSkill, r.RequiredSkillRank or 0 } or nil
				local rsb = suffix.budget(id, r, inv)
				local item = override(id, {
					slot = inv, cls = cls, sub = sub, q = r.OverallQualityID, il = r.ItemLevel, rl = rl, bind = r.Bonding,
					allow = (allow > 0 and (allow & ALL_CLASSES) ~= ALL_CLASSES) and allow or nil,
					stats = stats, dps = dps, spd = spd, rs = suffix.ofItem[id] and true or nil, rsp = rsb and suffix.ofItem[id], rsb = rsb,
					rsMean = rsb and suffix.mean(stats, suffix.ofItem[id], rsb), fx = fx or nil, era = (not fr) or nil, set = r.ItemSet > 0 and r.ItemSet or nil, skill = skill, src = src,
				})
				if item then
					items[id] = item
					variantKey[id] = r.Display_lang .. "|" .. inv
					forEra[id] = er ~= nil
					counts.items = counts.items + 1
					if not fr then counts.era = counts.era + 1 end
					if fx then counts.fx = counts.fx + 1 end
					if item.src[1].t == "unknown" then counts.unknown = counts.unknown + 1 end
				end
			end
		end
	end
end
where.loop = false
-- Variants (Q4): same name and slot under several ids. A member whose only source is world or unknown, beside a member with a
-- real source, is a copy: an Era one goes; a Forever-new one stays (the only row of that version) and points at the sourced
-- twin with dupOf, so the addon can rank it behind the twin.
local function realSource(it)
	for _, s in ipairs(it.src) do if s.t ~= "world" and s.t ~= "unknown" then return true end end
	return false
end
local groups = {}
for id, key in pairs(variantKey) do
	groups[key] = groups[key] or {}
	groups[key][#groups[key] + 1] = id
end
counts.variantDropped, counts.dupOf = 0, 0
for _, ids in pairs(groups) do
	sort(ids)
	local twin
	for _, id in ipairs(ids) do if not twin and realSource(items[id]) then twin = id end end
	if twin and #ids > 1 then
		for _, id in ipairs(ids) do
			local it = items[id]
			if not realSource(it) then
				if forEra[id] then
					items[id] = nil
					counts.variantDropped, counts.items = counts.variantDropped + 1, counts.items - 1
					if it.era then counts.era = counts.era - 1 end
					if it.fx then counts.fx = counts.fx - 1 end
					if it.src[1].t == "unknown" then counts.unknown = counts.unknown - 1 end
				else
					it.dupOf = twin
					counts.dupOf = counts.dupOf + 1
				end
			end
		end
	end
end

if counts.stub > MAX_STUBS then error(counts.stub .. " stub items, expected under " .. MAX_STUBS .. ": stopping instead of emitting", 0) end
for _, it in pairs(items) do
	for _, s in ipairs(it.src) do
		counts.src[s.t] = (counts.src[s.t] or 0) + 1
		if s.rep then counts.rep = counts.rep + 1 end
		if s.pvp then counts.pvp = counts.pvp + 1 end
	end
end
counts.items = counts.items + counts.stub

-- Recipes --------------------------------------------------------------------------------------

local recipes = {}
local recipeCounts = { item = 0, trainer = 0, noSource = 0 }
for id, it in pairs(items) do
	local c = crafts[id]
	if c and it.src then
		for _, s in ipairs(it.src) do
			if s.t == "craft" then
				local rid = recipeOf[c.spell]
				if not rid then
					recipes[id] = { trainer = true }
					recipeCounts.trainer = recipeCounts.trainer + 1
				else
					local row = wSparse[rid] or eSparse[rid]
					local rq = qItems[rid]
					local bySrc = rq and questieSources(rid, rq, row and row.RequiredLevel or 0, row and row.BuyPrice > 0 and row.BuyPrice or nil) or {}
					local src = pick(bySrc, RECIPE_ORDER, MAX_RECIPE_SOURCES)
					if #src == 0 and row and (row.Bonding == 2 or row.Bonding == 3) then src[1] = { t = "world" } end
					if row then gateVendors(src, row) end
					if #src == 0 then recipeCounts.noSource = recipeCounts.noSource + 1 end
					recipes[id] = { item = rid, n = row and row.Display_lang or rq and rq[IK.name], src = src }
					recipeCounts.item = recipeCounts.item + 1
				end
			end
		end
	end
end

-- Enchants -------------------------------------------------------------------------------------

-- Permanent enchants (SpellEffect 53, EffectMiscValue_0 = the SpellItemEnchantment id) an enchanter casts (SkillLine 333) or an
-- item's use casts (armor kits, scopes, arcanums). One enchant id can come from several spells or items, one per slot (the same
-- +3 Agility on bracers, boots and cloaks), so each enchant lists its ways. docs/DATA.md.
-- One table: the main chunk is at Lua's 200-local limit.
local enchantData = { byId = {}, counts = { unscored = 0, dropped = 0, profOnly = 0, noSource = 0, noTarget = 0 } }
function enchantData.build()
	local enchants, enchantCounts = enchantData.byId, enchantData.counts
	-- Source picking counts what it skips; those counters report the items, so they are put back below.
	local skippedQuests, skippedDrops = unobtainable, lowDrops
	local ENCHANTING, PERMANENT_ENCHANT, MAX_SKILL = 333, 53, 300
	local wEnchant = loadCsv("SpellItemEnchantment", nil, HOTFIX)
	local wEquipped = groupBy(loadCsv("SpellEquippedItems", nil, HOTFIX), "SpellID")
	local wSpellName = loadCsv("SpellName", nil, HOTFIX)

	-- Enchantment stat type 1 (health) and 0 (mana) as stamina and intellect: 10 health per Stamina, 15 mana per Intellect (est.).
	local POOL_STAT = { [1] = { "sta", 10 }, [0] = { "int", 15 } }
	-- Aura 29 (modify stat) misc value; -1 is all five.
	local AURA_STAT = { [0] = "str", [1] = "agi", [2] = "sta", [3] = "int", [4] = "spi" }
	-- Equipment slots per inventory type (Score.SlotsFor's table, rings and trinkets both slots, a one-hander either hand).
	local INV_SLOTS = {
		[1] = { 1 }, [2] = { 2 }, [3] = { 3 }, [5] = { 5 }, [20] = { 5 }, [6] = { 6 }, [7] = { 7 }, [8] = { 8 }, [9] = { 9 }, [10] = { 10 },
		[11] = { 11, 12 }, [12] = { 13, 14 }, [13] = { 16, 17 }, [14] = { 17 }, [15] = { 18 }, [16] = { 15 }, [17] = { 16 }, [21] = { 16 },
		[22] = { 17 }, [23] = { 17 }, [25] = { 18 }, [26] = { 18 }, [28] = { 18 },
	}
	-- A weapon enchant names subclasses, not inventory types: one-handers go in either hand, ranged weapons in the ranged slot.
	local WEAPON_SLOTS = {
		[0] = { 16, 17 }, [1] = { 16 }, [2] = { 18 }, [3] = { 18 }, [4] = { 16, 17 }, [5] = { 16 }, [6] = { 16 }, [7] = { 16, 17 }, [8] = { 16 },
		[10] = { 16 }, [13] = { 16, 17 }, [15] = { 16, 17 }, [16] = { 18 }, [18] = { 18 }, [19] = { 18 }, [20] = { 16 },
	}
	local SHIELD_BITS = (1 << 5) | (1 << 6)

	local function ignoreFx() end

	-- stats, wdmg, proc of a SpellItemEnchantment row; partly is true when a part of it is not scored.
	local function enchantEffect(row)
		local stats, wdmg, proc, partly, auras = {}, nil, nil, false, {}
		for i = 0, 2 do
			local t, v, a = row["Effect_" .. i], row["EffectPointsMin_" .. i], row["EffectArg_" .. i]
			if t == 5 and POOL_STAT[a] then
				addStat(stats, POOL_STAT[a][1], floor(v / POOL_STAT[a][2] * 100 + 0.5) / 100)
			elseif t == 5 and STAT[a] then
				-- Enchants keep damage-only spell power as sp until Data/Enchants.lua and Enchant.lua take spdmg.
				addStat(stats, STAT[a] == "spdmg" and "sp" or STAT[a], v)
			elseif t == 4 and a == 0 then
				addStat(stats, "armor", v)
			elseif t == 2 then
				wdmg = (wdmg or 0) + v
			elseif t == 1 then
				proc = proc or a
			elseif t == 3 then
				for _, se in ipairs(wSpellEffects[a] or {}) do
					local aura, misc = se.EffectAura, se.EffectMiscValue_0
					if se.Effect == 6 and aura == 29 then
						for k, key in pairs(AURA_STAT) do if misc == -1 or misc == k then addStat(stats, key, se.EffectBasePointsF) end end
					elseif se.Effect == 6 and aura == 42 then
						proc = proc or a
					else
						auras[#auras + 1] = se
					end
				end
			elseif t ~= 0 then
				partly = true
			end
		end
		if auraStats(auras, function(e) return e.EffectBasePointsF end, stats, ignoreFx) then partly = true end
		return stats, wdmg, proc, partly
	end

	-- slots, cls, sub mask, inventory type mask of the gear a spell enchants (SpellEquippedItems); nil when it names none. The inventory
	-- types tell a shield from a held off-hand, which share slot 17.
	local function enchantTargets(spellId)
		local r = (wEquipped[spellId] or {})[1]
		if not r then return nil end

		local cls, subMask, invMask, seen, slots = r.EquippedItemClass, r.EquippedItemSubclass, r.EquippedItemInvTypes, {}, {}
		local function add(list) for _, s in ipairs(list) do if not seen[s] then seen[s], slots[#slots + 1] = true, s end end end
		if invMask > 0 then
			for inv, list in pairs(INV_SLOTS) do if invMask & (1 << inv) ~= 0 then add(list) end end
		elseif cls == 2 then
			for sub, list in pairs(WEAPON_SLOTS) do if subMask & (1 << sub) ~= 0 then add(list) end end
		elseif cls == 4 and subMask & SHIELD_BITS ~= 0 then
			add({ 17 })
		end
		if #slots == 0 then return nil end
		sort(slots)
		return slots, cls >= 0 and cls or nil, subMask > 0 and subMask or nil, invMask > 0 and invMask or nil
	end

	local function addWay(enchantId, way, spellId)
		local row = wEnchant[enchantId]
		if not row then return end
		if row.RequiredSkillID > 0 then
			enchantCounts.profOnly = enchantCounts.profOnly + 1
			return
		end
		way.slots, way.cls, way.sub, way.inv = enchantTargets(spellId)
		if not way.slots then
			enchantCounts.noTarget = enchantCounts.noTarget + 1
			return
		end
		local en = enchants[enchantId]
		if en == false then return end
		if not en then
			local stats, wdmg, proc, partly = enchantEffect(row)
			-- Nothing scored and no proc: the addon could only ever suggest over it, so it stays unknown (no suggestion).
			if not next(stats) and not wdmg and not proc then
				enchants[enchantId] = false
				enchantCounts.dropped = enchantCounts.dropped + 1
				return
			end
			if partly then enchantCounts.unscored = enchantCounts.unscored + 1 end
			en = { stats = stats, wdmg = wdmg, proc = proc, ways = {} }
			enchants[enchantId] = en
		end
		en.ways[#en.ways + 1] = way
	end

	local permanent = {}
	for spellId, list in pairs(wSpellEffects) do
		for _, e in ipairs(list) do
			if e.Effect == PERMANENT_ENCHANT and e.EffectMiscValue_0 > 0 then
				permanent[spellId] = e.EffectMiscValue_0
				break
			end
		end
	end

	local spellIds = {}
	for spellId in pairs(permanent) do spellIds[#spellIds + 1] = spellId end
	sort(spellIds)
	for _, spellId in ipairs(spellIds) do
		local name = wSpellName[spellId] and wSpellName[spellId].Name_lang
		for _, a in ipairs(skillAbility[spellId] or {}) do
			if a.SkillLine == ENCHANTING and name and not isJunk(name) then
				-- MinSkillLineRank is 1 on every row (both clients); the yellow rank, at most the 300 cap, is the closest real value.
				addWay(permanent[spellId], { n = name, spell = spellId, skill = math.min(MAX_SKILL, a.TrivialSkillLineRankLow) }, spellId)
				break
			end
		end
	end

	local useIds = {}
	for itemId in pairs(wItemEffects) do useIds[#useIds + 1] = itemId end
	sort(useIds)
	for _, itemId in ipairs(useIds) do
		local r = wSparse[itemId]
		for _, link in ipairs(wItemEffects[itemId]) do
			local e = wEffects[link.ItemEffectID]
			local enchantId = e and e.TriggerType == 0 and permanent[e.SpellID]
			if enchantId and r and not isJunk(r.Display_lang) then
				local q, rl = qItems[itemId], r.RequiredLevel
				local bySrc = q and questieSources(itemId, q, rl, r.BuyPrice > 0 and r.BuyPrice or nil) or {}
				if crafts[itemId] then bySrc.craft = { { t = "craft", prof = crafts[itemId].prof, skill = crafts[itemId].skill } } end
				local src = pick(bySrc, SRC_ORDER, MAX_SOURCES)
				if #src == 0 then
					enchantCounts.noSource = enchantCounts.noSource + 1
				else
					gateVendors(src, r)
					if SEASONAL.items[itemId] then for _, s in ipairs(src) do s.evt = true end end
					if rl <= 1 then rl = math.min(MAX_LEVEL, lowestQuestLevel(bySrc.quest) or math.max(0, r.ItemLevel - 5)) end
					local allow = r.AllowableClass
					addWay(enchantId, {
						n = r.Display_lang, item = itemId, rl = rl, allow = (allow > 0 and (allow & ALL_CLASSES) ~= ALL_CLASSES) and allow or nil, src = src,
					}, e.SpellID)
				end
				break
			end
		end
	end

	for id, en in pairs(enchants) do
		if not en or #en.ways == 0 then
			enchants[id] = nil
		else
			sort(en.ways, function(a, b)
				local la, lb = a.skill and a.skill / 5 or a.rl, b.skill and b.skill / 5 or b.rl
				if la ~= lb then return la < lb end
				return (a.spell or a.item) < (b.spell or b.item)
			end)
		end
	end
	unobtainable, lowDrops = skippedQuests, skippedDrops
end
enchantData.build()

-- Names ----------------------------------------------------------------------------------------

local OBJECTIVE_MAX = 160
local PRE_MAX = 10

local function objective(q)
	local parts = {}
	for _, line in ipairs(q[QK.objectivesText] or {}) do
		line = line:gsub("%s+", " "):match("^ ?(.-) ?$")
		if line ~= "" then parts[#parts + 1] = line end
	end
	local text = concat(parts, " ")
	if text == "" then return nil end
	if #text <= OBJECTIVE_MAX then return text end
	return (text:sub(1, OBJECTIVE_MAX + 1):match("^(.*)%s%S*$") or text:sub(1, OBJECTIVE_MAX)) .. "…"
end

local needQuest, needNpc, needObject = {}, {}, {}
local function want(s)
	if s.need then needItems[s.need] = true end
	for _, p in ipairs(s.pay or {}) do if p.i then needItems[p.i] = true end end
	if s.t == "quest" then needQuest[s.id] = true
	elseif s.t == "vendor" or s.t == "drop" then needNpc[s.id] = true
	elseif s.t == "object" then needObject[s.id] = true end
end
for _, it in pairs(items) do for _, s in ipairs(it.src) do want(s) end end
for _, rc in pairs(recipes) do for _, s in ipairs(rc.src or {}) do want(s) end end
for _, en in pairs(enchantData.byId) do for _, w in ipairs(en.ways) do for _, s in ipairs(w.src or {}) do want(s) end end end

-- Every needed quest's chain, the items its steps start with (where.starters) and the place of every needed or starter item
-- (where.from, R1/R2), whose own sources are needed in turn, until nothing new comes in.
where.from, where.starters = {}, {}
function where.keys(t)
	local out = {}
	for k in pairs(t) do out[#out + 1] = k end
	sort(out)
	return out
end
do
	local done, grew = {}, true
	while grew do
		grew = false
		for _, qid in ipairs(where.keys(needQuest)) do
			if not done[qid] then
				done[qid], grew = true, true
				for _, pre in ipairs(prequests(qid)) do needQuest[pre] = true end
				local st = qQuests[qid] and where.starter(qQuests[qid])
				if st then where.starters[st] = true end
			end
		end
		for _, list in ipairs({ where.keys(needItems), where.keys(where.starters) }) do
			for _, id in ipairs(list) do
				if where.from[id] == nil then
					local p = where.item(id)
					where.from[id], grew = p or false, true
					if p then want(p) end
				end
			end
		end
	end
end

local quests = {}
for qid in pairs(needQuest) do
	local q = qQuests[qid]
	if q then
		local pre, out = prequests(qid), {}
		for i = math.min(#pre, PRE_MAX), 1, -1 do
			if qQuests[pre[i]] then out[#out + 1] = pre[i] end
		end
		local entry = { n = q[QK.name], lvl = q[QK.questLevel], req = (q[QK.requiredLevel] or 0) > 0 and q[QK.requiredLevel] or nil, obj = objective(q), pre = #out > 0 and out or nil }
		local both = not raceFaction(q[QK.requiredRaces])
		for field, key in pairs({ by = QK.startedBy, to = QK.finishedBy }) do
			local loc, kind, id = questNpcLocation(q, key)
			local st = field == "by" and not loc and where.starter(q)
			if loc then
				entry[field] = { t = kind, id = id, zone = loc.zone, x = loc.x, y = loc.y }
				if kind == "npc" then needNpc[id] = true else needObject[id] = true end
				local plain = not both and questNpcLocation(q, key, nil, true)
				if plain and plain.zone ~= loc.zone then where.counts.homeZone = (where.counts.homeZone or 0) + 1 end
			elseif st then
				entry.by = { t = "item", id = st, from = where.from[st] or nil }
			end
			-- R5: a quest open to both factions with an Alliance and a Horde starter (finisher) names each faction's own.
			local a, ka, ia, h, kh, ih
			if both and loc then a, ka, ia = questNpcLocation(q, key, 1) end
			if a then h, kh, ih = questNpcLocation(q, key, 2) end
			if h then
				entry[field .. "A"] = { t = ka, id = ia, zone = a.zone, x = a.x, y = a.y }
				entry[field .. "H"] = { t = kh, id = ih, zone = h.zone, x = h.x, y = h.y }
				needNpc[ia], needNpc[ih] = true, true
				where.counts.perFaction = (where.counts.perFaction or 0) + 1
			end
		end
		quests[qid] = entry
	end
end

local npcs, objects = {}, {}
for npcId in pairs(needNpc) do
	local n = qNpcs[npcId]
	if n then
		local lo, hi, rank = n[NK.minLevel], n[NK.maxLevel], n[NK.rank]
		local sub = n[NK.subName]
		npcs[npcId] = {
			-- QuestieDB places some new raid mobs before it names them, and the detail panel joins the name into its text.
			n = n[NK.name] or "A creature", sub = (sub and sub ~= "") and sub or nil, lo = lo, hi = hi ~= lo and hi or nil,
			elite = (rank == 1 or rank == 2) or nil,
		}
	end
end
for objId in pairs(needObject) do
	local o = qObjects[objId]
	if o then objects[objId] = o[OK.name] end
end

for mapId, list in pairs(zoneNpcLevels) do
	local z = zones[mapId]
	if z and not z.inst and #list >= 4 then
		sort(list)
		z.min, z.max = list[floor(#list * 0.1) + 1], list[math.ceil(#list * 0.9)]
	end
end

-- Instance ranges: min is the client's recommended level (LFGDungeons -> ContentTuning.MinLevelSquish), max the curated one
-- in tools/data/dungeon_levels.lua (the client has none). Checked against the written zones under Output.
do
	local LEVELS = dofile("tools/data/dungeon_levels.lua")
	local tuning, lfgMin = loadCsv("ContentTuning", nil, HOTFIX), {}
	for _, r in pairs(loadCsv("LFGDungeons", nil, HOTFIX)) do
		local ct = r.TypeID ~= 4 and r.TypeID ~= 5 and tuning[r.ContentTuningID]
		if ct and ct.MinLevelSquish > 0 then lfgMin[r.Name_lang] = ct.MinLevelSquish end
	end
	for name, l in pairs(LEVELS) do
		if (l.lfg == nil) == (l.min == nil) then error("tools/data/dungeon_levels.lua: " .. name .. " needs exactly one of lfg or min", 0) end
		if l.lfg and not lfgMin[l.lfg] then error("tools/data/dungeon_levels.lua: " .. name .. ": no LFGDungeons row " .. l.lfg, 0) end
	end
	for _, z in pairs(zones) do
		local l = z.inst and LEVELS[z.name]
		if l then z.min, z.max = l.min or lfgMin[l.lfg], l.max end
	end
end

-- Output ---------------------------------------------------------------------------------------

local function num(v)
	if v == floor(v) then return fmt("%d", v) end
	return (fmt("%.2f", v):gsub("0+$", ""):gsub("%.$", ""))
end

local function str(v) return fmt("%q", v) end

local function fields(t, order)
	local out = {}
	for _, k in ipairs(order) do
		local v = t[k]
		if v ~= nil then
			local s
			if type(v) == "boolean" then s = v and "true" or "false"
			elseif type(v) == "string" then s = str(v)
			elseif type(v) == "table" then s = v.raw
			else s = num(v) end
			out[#out + 1] = k .. "=" .. s
		end
	end
	return concat(out, ",")
end

local STAT_ORDER = {
	"str", "agi", "sta", "int", "spi", "ap", "rap", "sp", "heal", "spdmg", "hit", "crit", "spellhit", "spellcrit", "def", "dodge", "parry", "block", "mp5", "hp5", "armor",
	"haste", "expertise", "blockvalue", "sp_fire", "sp_frost", "sp_arcane", "sp_nature", "sp_shadow", "sp_holy", "res_all",
}
local SRC_FIELDS = { "t", "id", "fac", "cls", "lvl", "qlvl", "zone", "x", "y", "chance", "rare", "boss", "inst", "group", "chain", "cost", "rep", "pvp", "prof", "skill", "need", "evt", "rpt", "from", "pay" }
local ITEM_FIELDS = { "slot", "cls", "sub", "stub", "lv", "q", "il", "rl", "bind", "allow", "stats", "dps", "spd", "rs", "rsp", "rsb", "rsMean", "fx", "era", "set", "dupOf", "skill", "src" }

local function rawList(list) return { raw = "{" .. concat(list, ",") .. "}" } end

function where.srcRaw(s)
	local copy = {}
	for k, v in pairs(s) do copy[k] = v end
	if s.rep then copy.rep = { raw = fmt("{f=%d,s=%d}", s.rep.f, s.rep.s) } end
	if s.pay then
		local pay = {}
		for i, p in ipairs(s.pay) do pay[i] = fmt("{%s=%d", p.c and "c" or "i", p.c or p.i) .. (p.n and fmt(",n=%d}", p.n) or "}") end
		copy.pay = rawList(pay)
	end
	return "{" .. fields(copy, SRC_FIELDS) .. "}"
end

-- A quest's by/to place; an item starter's from is a source.
function where.atRaw(at, order)
	local copy = {}
	for f, v in pairs(at) do copy[f] = v end
	if copy.from then copy.from = { raw = where.srcRaw(copy.from) } end
	return { raw = "{" .. fields(copy, order) .. "}" }
end

local function srcList(list)
	local out = {}
	for _, s in ipairs(list) do out[#out + 1] = where.srcRaw(s) end
	return rawList(out)
end

local function itemLine(id, it)
	local copy = {}
	for k, v in pairs(it) do copy[k] = v end
	if it.stats then copy.stats = { raw = "{" .. fields(it.stats, STAT_ORDER) .. "}" } end
	if it.rsMean then copy.rsMean = { raw = "{" .. fields(it.rsMean, STAT_ORDER) .. "}" } end
	if it.skill then copy.skill = { raw = fmt("{%d,%d}", it.skill[1], it.skill[2]) } end
	copy.src = srcList(it.src)
	return fmt("[%d]={%s},", id, fields(copy, ITEM_FIELDS))
end

local header = fmt("-- GENERATED by tools/build-data.lua from QuestieDB Forever %s and wago.tools wowf %s hotfix %s (Era %s fallback). Do not edit.\n", commit, builds.wowf or "?", builds.hotfix, builds.era or "?")
	.. "-- Data: QuestieDB (GPL-3, see docs/DATA.md) and Blizzard client tables (c) Blizzard Entertainment.\n"

local function writeFile(path, body)
	local f = assert(io.open(path, "w"))
	f:write(body)
	f:close()
	local s = assert(io.open(path, "rb"))
	local size = s:seek("end")
	s:close()
	return size
end

local ids = {}
for id in pairs(items) do ids[#ids + 1] = id end
sort(ids)
local itemsHeader = header .. fmt("-- %d items: %d from the Era client, %d stubs (no client stat row), %d with no known source.\n", counts.items, counts.era, counts.stub, counts.unknown)
local lines = { itemsHeader, "local _, ns = ...\n", "ns.Items = {\n" }
for _, id in ipairs(ids) do lines[#lines + 1] = itemLine(id, items[id]) .. "\n" end
lines[#lines + 1] = "}\n"

-- The pools the items above name (rsp) and their members: shares of the item's budget (rsb) in 1/10000.
function suffix.write(out)
	local used, members, rs = {}, {}, 0
	for _, it in pairs(items) do
		if it.rs then rs = rs + 1 end
		if it.rsp then used[it.rsp] = true end
	end
	out[#out + 1] = "-- Random-suffix pools (rsp): suffix ids; each suffix's stats are shares of the item's rsb budget in 1/10000.\nns.SuffixPools = {\n"
	local pools = {}
	for id in pairs(used) do pools[#pools + 1] = id end
	sort(pools)
	for _, id in ipairs(pools) do
		local list = {}
		for i, m in ipairs(suffix.pools[id]) do list[i], members[m] = fmt("%d", m), true end
		out[#out + 1] = fmt("[%d]={%s},\n", id, concat(list, ","))
	end
	out[#out + 1] = "}\nns.Suffixes = {\n"
	local ids = {}
	for id in pairs(members) do ids[#ids + 1] = id end
	sort(ids)
	for _, id in ipairs(ids) do
		local m = suffix.lists[id]
		out[#out + 1] = fmt("[%d]={n=%s,stats={%s}},\n", id, str(m.n), fields(m.stats, STAT_ORDER))
	end
	out[#out + 1] = "}\n"
	suffix.counts = { rs = rs, pools = #pools, members = #ids }
end
suffix.write(lines)
local itemsSize = writeFile("GearHerald/Data/Items.lua", concat(lines))

local function sortedIds(t)
	local out = {}
	for id in pairs(t) do out[#out + 1] = id end
	sort(out)
	return out
end

-- One table: the main chunk is at Lua's 200-local limit.
local NAME_FIELDS = {
	quest = { "n", "lvl", "req", "obj", "pre", "by", "to", "byA", "byH", "toA", "toH" }, by = { "t", "id", "zone", "x", "y", "from" }, npc = { "n", "sub", "lo", "hi", "elite" },
	recipe = { "item", "n", "src", "trainer" },
}

lines = { header, "local _, ns = ...\n" }
lines[#lines + 1] = "ns.Quests = {\n"
for _, id in ipairs(sortedIds(quests)) do
	local e = {}
	for k, v in pairs(quests[id]) do e[k] = v end
	if e.pre then
		local pre = {}
		for i, v in ipairs(e.pre) do pre[i] = fmt("%d", v) end
		e.pre = rawList(pre)
	end
	for _, k in ipairs({ "by", "to", "byA", "byH", "toA", "toH" }) do if e[k] then e[k] = where.atRaw(e[k], NAME_FIELDS.by) end end
	lines[#lines + 1] = fmt("[%d]={%s},\n", id, fields(e, NAME_FIELDS.quest))
end
lines[#lines + 1] = "}\nns.Npcs = {\n"
for _, id in ipairs(sortedIds(npcs)) do lines[#lines + 1] = fmt("[%d]={%s},\n", id, fields(npcs[id], NAME_FIELDS.npc)) end
lines[#lines + 1] = "}\nns.Objects = {\n"
for _, id in ipairs(sortedIds(objects)) do lines[#lines + 1] = fmt("[%d]=%s,\n", id, str(objects[id])) end
lines[#lines + 1] = "}\nns.Recipes = {\n"
for _, id in ipairs(sortedIds(recipes)) do
	local e = {}
	for k, v in pairs(recipes[id]) do e[k] = v end
	if e.src then e.src = srcList(e.src) end
	lines[#lines + 1] = fmt("[%d]={%s},\n", id, fields(e, NAME_FIELDS.recipe))
end
-- Names of the items a quest source needs (src.need), a vendor takes as payment (pay i=) or a quest starts with (by.t = "item"), and only those; where they come
-- from (R1/R2, the source shape), for those with a place.
for id in pairs(where.starters) do needItems[id] = true end
lines[#lines + 1] = "}\nns.ItemNames = {\n"
for _, id in ipairs(sortedIds(needItems)) do
	local row, qi = wSparse[id] or eSparse[id], qItems[id]
	local name = row and row.Display_lang ~= "" and row.Display_lang or qi and qi[IK.name]
	if name then lines[#lines + 1] = fmt("[%d]=%s,\n", id, str(name)) end
end
lines[#lines + 1] = "}\nns.ItemFrom = {\n"
for _, id in ipairs(sortedIds(needItems)) do
	if where.from[id] then lines[#lines + 1] = fmt("[%d]=%s,\n", id, where.srcRaw(where.from[id])) end
end
lines[#lines + 1] = "}\nns.CurrencyNames = {\n"
for _, id in ipairs(sortedIds(where.costs.currencies)) do lines[#lines + 1] = fmt("[%d]=%s,\n", id, str(where.costs.currencies[id])) end
lines[#lines + 1] = "}\n"
local namesSize = writeFile("GearHerald/Data/Names.lua", concat(lines))

function enchantData.write()
	local enchants, enchantCounts = enchantData.byId, enchantData.counts
	local ENCHANT_FIELDS = { "stats", "wdmg", "proc", "ways" }
	local WAY_FIELDS = { "n", "slots", "cls", "sub", "inv", "skill", "spell", "item", "rl", "allow", "src" }
	local enchantIds, wayCount, bySpell, lines = sortedIds(enchants), 0, 0, {}
	for _, id in ipairs(enchantIds) do
		local en, ways = enchants[id], {}
		for _, w in ipairs(en.ways) do
			local copy = {}
			for k, v in pairs(w) do copy[k] = v end
			local slots = {}
			for i, s in ipairs(w.slots) do slots[i] = fmt("%d", s) end
			copy.slots = rawList(slots)
			if w.src then copy.src = srcList(w.src) end
			ways[#ways + 1] = "{" .. fields(copy, WAY_FIELDS) .. "}"
			wayCount = wayCount + 1
			if w.spell then bySpell = bySpell + 1 end
		end
		local e = { stats = next(en.stats) and { raw = "{" .. fields(en.stats, STAT_ORDER) .. "}" } or nil, wdmg = en.wdmg, proc = en.proc, ways = rawList(ways) }
		lines[#lines + 1] = fmt("[%d]={%s},\n", id, fields(e, ENCHANT_FIELDS))
	end
	table.insert(lines, 1, header .. fmt("-- %d permanent enchants, %d ways (%d enchanter spells, %d items).\n", #enchantIds, wayCount, bySpell, wayCount - bySpell)
		.. "local _, ns = ...\nns.Enchants = {\n")
	lines[#lines + 1] = "}\n"
	enchantCounts.size = writeFile("GearHerald/Data/Enchants.lua", concat(lines))
	print(fmt("Enchants.lua %d bytes: %d enchants, %d ways (%d enchanter spells, %d items); left out: %d enchants with nothing scored, %d profession-only, %d spells or items with no target, %d items with no source; %d partly scored",
		enchantCounts.size, #enchantIds, wayCount, bySpell, wayCount - bySpell, enchantCounts.dropped, enchantCounts.profOnly, enchantCounts.noTarget, enchantCounts.noSource, enchantCounts.unscored))
end
enchantData.write()

local ZONE_FIELDS = { "name", "cont", "inst", "raid", "min", "max", "ent" }
local zids = {}
do
	-- Instance zones only when a source or quest refers to them: a drop candidate that lost the pick still made its zone.
	local used, seen = {}, {}
	local function collect(t)
		if seen[t] then return end
		seen[t] = true
		if t.zone then used[t.zone] = true end
		for _, v in pairs(t) do if type(v) == "table" then collect(v) end end
	end
	for _, t in ipairs({ items, quests, recipes, enchantData.byId, where.from }) do collect(t) end
	for id, z in pairs(zones) do if not z.inst or used[id] then zids[#zids + 1] = id end end
	for _, id in ipairs(zids) do
		local z = zones[id]
		if z.inst and not z.min then error("instance zone " .. id .. " " .. z.name .. " has no level range: add it to tools/data/dungeon_levels.lua", 0) end
	end
end
sort(zids)
lines = { header, "local _, ns = ...\n", "ns.Zones = {\n" }
for _, id in ipairs(zids) do
	local z = {}
	for k, v in pairs(zones[id]) do z[k] = v end
	if z.ent then z.ent = { raw = "{" .. num(z.ent[1]) .. "," .. num(z.ent[2]) .. "," .. num(z.ent[3]) .. "}" } end
	lines[#lines + 1] = fmt("[%d]={%s},\n", id, fields(z, ZONE_FIELDS))
end
lines[#lines + 1] = "}\n"
local zonesSize = writeFile("GearHerald/Data/Zones.lua", concat(lines))

print(fmt("Items.lua %d bytes, %d items (%d from Era fallback, %d with fx, %d stubs, %d with no known source)", itemsSize, counts.items, counts.era, counts.fx, counts.stub, counts.unknown))
print(fmt("drop additions (tools/data/drop_additions.lua): %d added, %d skipped (QuestieDB now sources the item)", dropAdditions.added, dropAdditions.skipped))
print(fmt("random suffixes: %d items with a pool, %d pools, %d suffixes; %d suffix stat shares not scored", suffix.counts.rs, suffix.counts.pools, suffix.counts.members, suffix.unscored))
print(fmt("bind-on-pickup drops from mobs 10+ levels under the item removed: %d; overrides applied: %d; event copies tagged evt: %d", lowDrops, overridden, counts.eventCopy))
if harvestCounts.rows > 0 then
	sort(harvestCounts.diffIds)
	local first = {}
	for i = 1, math.min(10, #harvestCounts.diffIds) do first[i] = harvestCounts.diffIds[i] end
	sort(harvestCounts.absentIds)
	local absent = {}
	for i = 1, math.min(10, #harvestCounts.absentIds) do absent[i] = harvestCounts.absentIds[i] end
	print(fmt("harvest %s: %d rows; %d refused by the client (dropped); %d in neither the Forever ItemSparse nor a loaded row (dropped: %s); %d live required levels used; %d items whose stats were replaced by different live ones (%s); %d live subclasses used",
		builds.wowf, harvestCounts.rows, harvestCounts.refused, harvestCounts.absent, concat(absent, " "), harvestCounts.rl, harvestCounts.statDiff, concat(first, " "), harvestCounts.sub))
else
	print("harvest: no tools/harvest/wowf-" .. builds.wowf .. ".tsv, stats not checked against the live client")
end
print(fmt("variants: %d sourceless Era copies dropped, %d Forever-new copies with dupOf", counts.variantDropped, counts.dupOf))
print(fmt("quest sources needing an item: %d items named; quests dropped because the needed item has no source: %d", #sortedIds(needItems), unobtainable))
print(fmt("drops turned into world drops: %d (%d by level gap only, %d by epic trash only, %d by both)", counts.worldDrop, counts.worldGap, counts.worldDrop - counts.worldGap - counts.worldBoth, counts.worldBoth))
function where.report()
	local c, steps, chained, placedNeed, wings = where.counts, { item = 0, from = 0, dungeon = 0 }, 0, 0, #where.keys(where.wingIds)
	for _, q in pairs(quests) do
		if q.by and q.by.t == "item" then steps.item, steps.from = steps.item + 1, steps.from + (q.by.from and 1 or 0) end
	end
	for _, it in pairs(items) do
		local hit = false
		for _, s in ipairs(it.src) do
			if s.from then steps.dungeon = steps.dungeon + 1 end
			for _, qid in ipairs(s.t == "quest" and { s.id, table.unpack(prequests(s.id)) } or {}) do hit = hit or (qQuests[qid] and where.starter(qQuests[qid]) ~= nil) end
			if s.need and where.from[s.need] then placedNeed = placedNeed + 1 end
		end
		if hit then chained = chained + 1 end
	end
	print(fmt("R1 item-started steps: %d quests by an item (%d with a place), %d items behind such a chain, %d quest sources with from=dungeon/raid; quest sources dropped: %d unreachable chains",
		steps.item, steps.from, chained, steps.dungeon, c.unreachable or 0))
	print(fmt("R2 needed items: %d quest sources whose need has a place (ns.ItemFrom %d)", placedNeed, #where.keys(where.from) - #where.keys(where.starters)))
	print(fmt("R3 PvP halls and capitals: %d vendor sources placed at a hall entrance, %d given the capital's faction; R4 NPCs/objects across dungeon wings without a curated row, placed in the main dungeon: %d (%s)",
		c.entrance or 0, c.capitalFac or 0, wings, concat(where.keys(where.wingIds), " ")))
	print(fmt("R5 factions: %d race-masked quest places moved out of the other faction's home zones, %d by/to with per-faction places", c.homeZone or 0, c.perFaction or 0))
	print(fmt("R7 dungeon trash shown in its instance: %d; R8 BoE world drops (10+ mobs, 3+ zones): %d; R9 small containers as world drops: %d; R10 curated object places: %d; R11 equippable client rows with a test name: %d",
		c.r7 or 0, c.r8 or 0, c.r9 or 0, c.r10 or 0, c.r11 or 0))
end
where.report()
print(fmt("rl resolved on %d items; sources with rep %d (vendor and quest), with pvp %d; emptied=%d (Forever row without stats, Era row with)", counts.rl, counts.rep, counts.pvp, counts.emptied))
print(fmt("Names.lua %d bytes: %d quests, %d npcs, %d objects; recipes %d (%d with recipe item, %d trainer, %d recipe items without source)", namesSize, #sortedIds(quests), #sortedIds(npcs), #sortedIds(objects), #sortedIds(recipes), recipeCounts.item, recipeCounts.trainer, recipeCounts.noSource))
print(fmt("Zones.lua %d bytes, %d zones", zonesSize, #zids))
print(fmt("total %d bytes", itemsSize + namesSize + zonesSize + enchantData.counts.size))
local parts = {}
for _, t in ipairs(SRC_ORDER) do parts[#parts + 1] = t .. "=" .. (counts.src[t] or 0) end
print("sources: " .. concat(parts, " "))
local fxList = {}
for k, n in pairs(fxMissing) do fxList[#fxList + 1] = k .. "=" .. n end
sort(fxList)
print("unscored (fx): " .. concat(fxList, " "))
