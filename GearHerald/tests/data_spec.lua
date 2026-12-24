-- Schema, size and known samples for the generated Data/Items.lua, Data/Names.lua, Data/Zones.lua and Data/Enchants.lua;
-- Data/WeightsLeveling.lua counts toward the size (its shape is weights_spec's).
local root = (arg and arg[0] and arg[0]:match("(.*)/tests/")) or "GearHerald"
local MAX_BYTES = 3.5 * 1024 * 1024

local ns = {}
local total = 0
for _, name in ipairs({ "Zones", "Items", "Names", "Enchants", "WeightsLeveling" }) do
	local path = root .. "/Data/" .. name .. ".lua"
	local f = assert(io.open(path, "rb"), "missing " .. path)
	total = total + f:seek("end")
	f:close()
	assert(loadfile(path))("GearHerald", ns)
end
assert(total < MAX_BYTES, "data is " .. total .. " bytes, limit " .. MAX_BYTES)
local Items, Zones = assert(ns.Items, "ns.Items missing"), assert(ns.Zones, "ns.Zones missing")
-- The public repo ships GearHerald/ without tools/: the checks against the generators' inputs need it.
local hasTools = io.open(root .. "/../tools/build-data.lua", "rb")
if hasTools then hasTools:close() else print("data_spec: skipped, tools/ absent (curated places and harvest checks)") end
local Quests, Npcs, Objects, Recipes = assert(ns.Quests, "ns.Quests missing"), assert(ns.Npcs, "ns.Npcs missing"), assert(ns.Objects, "ns.Objects missing"), assert(ns.Recipes, "ns.Recipes missing")
local ItemNames, ItemFrom = assert(ns.ItemNames, "ns.ItemNames missing"), assert(ns.ItemFrom, "ns.ItemFrom missing")
local CurrencyNames = assert(ns.CurrencyNames, "ns.CurrencyNames missing")
local needed = {}

local function check(cond, id, msg) if not cond then error("item/zone " .. tostring(id) .. ": " .. msg, 2) end end
local function isInt(v) return type(v) == "number" and v == math.floor(v) end
local function optType(v, t) return v == nil or type(v) == t end

local STAT_KEYS = {}
for k in ("str agi sta int spi ap rap sp heal spdmg hit crit spellhit spellcrit def dodge parry block mp5 hp5 armor haste expertise blockvalue res_all"):gmatch("%S+") do STAT_KEYS[k] = true end
for k in ("fire frost arcane nature shadow holy"):gmatch("%S+") do STAT_KEYS["sp_" .. k] = true end
local SRC_TYPES = { quest = true, vendor = true, drop = true, object = true, world = true, craft = true, unknown = true }
local SRC_INTS = { "id", "lvl", "qlvl", "zone", "chain", "cost", "prof", "skill", "fac", "pvp", "cls", "need" }
local CLASS_BITS = { 1024, 256, 128, 64, 16, 8, 4, 2, 1 }
local SRC_BOOLS = { "rare", "boss", "inst", "group", "evt", "rpt" }

for id, z in pairs(Zones) do
	check(isInt(id) and type(z.name) == "string", id, "zone name")
	check(z.cont == nil or isInt(z.cont), id, "cont")
	check(optType(z.inst, "boolean") and optType(z.raid, "boolean"), id, "inst/raid")
	check((z.min == nil) == (z.max == nil) and (z.min == nil or z.min <= z.max), id, "min/max")
	check(z.ent == nil or (isInt(z.ent[1]) and type(z.ent[2]) == "number" and type(z.ent[3]) == "number"), id, "ent")
end

local function checkSrc(id, s)
	check(SRC_TYPES[s.t], id, "src type " .. tostring(s.t))
	for _, k in ipairs(SRC_INTS) do check(s[k] == nil or isInt(s[k]), id, "src " .. k) end
	for _, k in ipairs(SRC_BOOLS) do check(optType(s[k], "boolean"), id, "src " .. k) end
	check(s.fac == nil or s.fac == 1 or s.fac == 2, id, "src fac")
	check(s.zone == nil or Zones[s.zone], id, "src zone " .. tostring(s.zone) .. " not in Zones")
	check((s.x == nil) == (s.y == nil) and (s.x == nil or (s.x >= 0 and s.x <= 100 and s.y >= 0 and s.y <= 100)), id, "src x/y")
	check(s.chance == nil or (s.chance > 0 and s.chance <= 100), id, "src chance")
	if s.cls then
		local rest = s.cls
		for _, bit in ipairs(CLASS_BITS) do if rest >= bit then rest = rest - bit end end
		check(s.t == "quest" and s.cls > 0 and rest == 0 and s.cls < 1503, id, "src cls " .. s.cls)
	end
	-- Vendors gate at Friendly and up; quests also at Neutral (factions that start below it).
	local repLo = s.t == "quest" and 4 or 5
	check(s.rep == nil or ((s.t == "vendor" or s.t == "quest") and isInt(s.rep.f) and s.rep.f > 0 and isInt(s.rep.s) and s.rep.s >= repLo and s.rep.s <= 8), id, "src rep")
	check(s.need == nil or (s.t == "quest" and type(ItemNames[s.need]) == "string"), id, "src need " .. tostring(s.need) .. " without an ItemNames entry")
	check((s.rpt == nil and s.prof == nil) or s.t == "quest" or s.t == "craft", id, "src rpt/prof")
	check(s.evt == nil or s.evt == true, id, "src evt")
	check(s.from == nil or (s.t == "quest" and (s.from == "dungeon" or s.from == "raid")), id, "src from")
	if s.need then needed[s.need] = true end
	check(s.pay == nil or (s.t == "vendor" and #s.pay > 0), id, "src pay")
	for _, p in ipairs(s.pay or {}) do
		check((p.n == nil or (isInt(p.n) and p.n > 0)) and ((p.c and CurrencyNames[p.c]) or (p.i and ItemNames[p.i])), id, "src pay " .. tostring(p.c or p.i) .. " unnamed")
		if p.i then needed[p.i] = true end
	end
	check(s.pvp == nil or (s.t == "vendor" and s.pvp >= 0 and s.pvp <= 14), id, "src pvp")
	if s.t == "quest" then check(Quests[s.id], id, "quest " .. s.id .. " has no Names entry") end
	if s.t == "vendor" or s.t == "drop" then check(Npcs[s.id], id, "npc " .. s.id .. " has no Names entry") end
	if s.t == "object" then check(Objects[s.id], id, "object " .. s.id .. " has no Names entry") end
end

local count, stubs, unknown, withRep, withPvp, era, newStats, withNeed, withEvt, withSet, randoms = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
for id, it in pairs(Items) do
	count = count + 1
	check(isInt(id) and id > 0, id, "id")
	for _, k in ipairs({ "slot", "cls", "sub" }) do check(isInt(it[k]), id, k) end
	check(it.cls == 2 or it.cls == 4, id, "cls")
	check(optType(it.stub, "boolean") and optType(it.lv, "number"), id, "stub/lv")
	check(type(it.src) == "table" and #it.src >= 1 and #it.src <= 3, id, "src count")
	if it.stub then
		stubs = stubs + 1
		check(it.stub == true and (it.lv == nil or (isInt(it.lv) and it.lv > 0 and it.lv <= 70)), id, "stub lv")
		for _, k in ipairs({ "q", "il", "rl", "bind", "stats" }) do check(it[k] == nil, id, "stub has " .. k) end
	else
		for _, k in ipairs({ "q", "il", "rl", "bind" }) do check(isInt(it[k]), id, k) end
		check(it.rl <= 60, id, "rl > 60")
		check(it.il < 10 or it.rl > 1, id, "unresolved rl " .. it.rl)
		check(it.allow == nil or isInt(it.allow), id, "allow")
		check(optType(it.dps, "number") and optType(it.spd, "number") and (it.dps == nil) == (it.spd == nil), id, "dps/spd")
		check(optType(it.rs, "boolean") and optType(it.fx, "boolean") and optType(it.era, "boolean"), id, "flags")
		check(it.set == nil or (isInt(it.set) and it.set > 0), id, "set")
		check(it.skill == nil or (isInt(it.skill[1]) and isInt(it.skill[2]) and it.skill[3] == nil), id, "skill")
		check(it.dupOf == nil or (isInt(it.dupOf) and it.dupOf ~= id and Items[it.dupOf]), id, "dupOf")
		check(type(it.stats) == "table", id, "stats")
		for k, v in pairs(it.stats) do check(STAT_KEYS[k] and type(v) == "number", id, "stat " .. tostring(k)) end
		check((it.rsp == nil) == (it.rsb == nil) and (it.rsp == nil) == (it.rsMean == nil) and (it.rsp == nil or it.rs), id, "rsp/rsb/rsMean")
		if it.rs then
			randoms = randoms + 1
			check(isInt(it.rsb) and it.rsb > 0 and ns.SuffixPools[it.rsp], id, "suffix pool " .. tostring(it.rsp))
			for k, v in pairs(it.rsMean) do check(STAT_KEYS[k] and type(v) == "number" and v >= (it.stats[k] or 0), id, "rsMean " .. tostring(k)) end
		end
		if it.era then era = era + 1 end
		if it.set then withSet = withSet + 1 end
		if it.stats.haste or it.stats.expertise then newStats = newStats + 1 end
	end
	for _, s in ipairs(it.src) do
		checkSrc(id, s)
		if s.t == "unknown" then unknown = unknown + 1 check(#it.src == 1 and not it.stub, id, "unknown must be the only source") end
		if s.rep then withRep = withRep + 1 end
		if s.pvp then withPvp = withPvp + 1 end
		if s.need then withNeed = withNeed + 1 end
		if s.evt then withEvt = withEvt + 1 end
	end
end
assert(count > 5000, "only " .. count .. " items")
-- The hotfix-applied export gives nearly every item a Forever row (docs/DATA.md): Era fallbacks and stubs are the rest.
assert(stubs <= 50, stubs .. " stubs")
assert(era <= 700, era .. " Era fallback items")
-- Every haste/expertise row that passes the filters carries the stat: 147 at hotfix 114084, 43 once the harvest of client
-- 1.60.1.70959 dropped the ids the live client refuses (the rest were never in the game).
assert(newStats >= 40, newStats .. " items with haste or expertise")
assert(withNeed > 0 and withEvt > 0 and withSet > 1000, "need/evt/set counts " .. withNeed .. "/" .. withEvt .. "/" .. withSet)
assert(unknown > 0 and withRep > 0 and withPvp > 0, "no unknown, rep or pvp sources")
-- Every random-suffix item has its pool (1,665 at hotfix 114084; 1,654 before, when only Era rows said rs).
assert(randoms >= 1600, randoms .. " random-suffix items")

local function nameCheck(kind, id, ok) if not ok then error(kind .. " " .. tostring(id) .. ": bad entry", 2) end end
for id, q in pairs(Quests) do
	nameCheck("quest", id, isInt(id) and type(q.n) == "string" and isInt(q.lvl) and optType(q.obj, "string") and (q.req == nil or (isInt(q.req) and q.req > 0)))
	nameCheck("quest obj", id, q.obj == nil or #q.obj <= 163)
	for _, p in ipairs(q.pre or {}) do nameCheck("quest pre", id, isInt(p) and p ~= id and Quests[p] and #q.pre <= 10) end
	for _, field in ipairs({ "by", "to", "byA", "byH", "toA", "toH" }) do
		local at = q[field]
		if at and at.t == "item" then
			-- A quest started by an item: its place (the source shape) is the item's ItemFrom row, when it has one.
			nameCheck("quest by item", id, field == "by" and isInt(at.id) and ItemNames[at.id] and at.zone == nil and (at.from == nil or at.from == ItemFrom[at.id] or at.from.id == ItemFrom[at.id].id))
		else
			nameCheck("quest " .. field, id, at == nil or ((at.t == "npc" or at.t == "object") and isInt(at.id) and Zones[at.zone] and (at.x == nil) == (at.y == nil)))
			if at then nameCheck("quest " .. field .. " name", id, (at.t == "npc" and Npcs[at.id]) or (at.t == "object" and Objects[at.id])) end
			if at and at.x then nameCheck("quest " .. field .. " xy", id, at.x >= 0 and at.x <= 100 and at.y >= 0 and at.y <= 100) end
		end
	end
	-- Per-faction places come in pairs, NPCs only, beside the shared one.
	for _, f in ipairs({ "by", "to" }) do
		nameCheck("quest " .. f .. "A/H", id, (q[f .. "A"] == nil) == (q[f .. "H"] == nil) and (q[f .. "A"] == nil or (q[f] and q[f .. "A"].t == "npc" and q[f .. "H"].t == "npc")))
	end
end
assert(Quests[166] and Quests[166].to, "quest 166 has no turn-in")
for id, n in pairs(Npcs) do
	nameCheck("npc", id, isInt(id) and type(n.n) == "string" and optType(n.sub, "string") and n.sub ~= "" and optType(n.elite, "boolean"))
	nameCheck("npc level", id, (n.lo == nil or isInt(n.lo)) and (n.hi == nil or (isInt(n.hi) and n.lo and n.hi ~= n.lo)))
end
for id, n in pairs(Objects) do nameCheck("object", id, isInt(id) and type(n) == "string") end

local recipeVendor, recipeTrainer = false, false
for id, rc in pairs(Recipes) do
	nameCheck("recipe", id, Items[id] and (rc.trainer == true) ~= (rc.item ~= nil))
	if rc.trainer then
		recipeTrainer = true
	else
		nameCheck("recipe item", id, isInt(rc.item) and optType(rc.n, "string") and type(rc.src) == "table" and #rc.src <= 2)
		for _, s in ipairs(rc.src) do
			checkSrc(id, s)
			if s.t == "vendor" then recipeVendor = true end
		end
	end
end
assert(recipeVendor and recipeTrainer, "need a vendor-sold recipe and a trainer recipe")
assert(Quests[166] and Quests[166].n == "The Defias Brotherhood", "quest 166 name")

local function srcOf(id, t)
	for _, s in ipairs(Items[id] and Items[id].src or {}) do if s.t == t then return s end end
	error("item " .. id .. " has no " .. t .. " source")
end

-- Tunic of Westfall: reward of "The Defias Brotherhood" (166), Gryan Stoutmantle at Sentinel Hill, Alliance only.
local q = srcOf(2041, "quest")
assert(q.id == 166 and q.zone == 1436 and q.fac == 1 and math.abs(q.x - 56.3) < 0.2 and math.abs(q.y - 47.5) < 0.2, "2041 quest source")
assert(Items[2041].slot == 5 and Items[2041].q == 3, "2041 slot/quality")

-- Class-locked quests carry their class mask (1 Warrior .. 128 Mage .. 1024 Druid).
assert(srcOf(6975, "quest").cls == 1, "6975 quest class mask")
assert(srcOf(7513, "quest").cls == 128, "7513 quest class mask")

-- Choker of the Fire Lord: an epic BoE with one recorded sighting on a level 5-6 owl; that is a world drop, not a source.
for _, s in ipairs(Items[288926].src) do assert(not (s.t == "drop" and s.id == 1998), "288926 drop from NPC 1998") end
assert(srcOf(288926, "world"), "288926 world drop")

-- Cape of the Brotherhood: Edwin VanCleef (639), boss of The Deadmines.
local d = srcOf(5193, "drop")
assert(d.id == 639 and d.boss and d.inst and Zones[d.zone].name == "The Deadmines" and Zones[d.zone].inst, "5193 drop source")
assert(Zones[d.zone].ent[1] == 1436, "Deadmines entrance in Westfall")

-- Ephemeral Choker: Faldrim Anvilmar (261306) in The Hall of Thanes, a Forever dungeon with no uiMap (keyed by areaId 16919)
-- and spawns at {-1,-1}: no coordinates, the entrance in Ironforge.
local thanes = srcOf(270227, "drop")
assert(thanes.id == 261306 and thanes.inst and thanes.boss and thanes.zone == 16919 and not thanes.x, "270227 drop source")
local hall = Zones[16919]
assert(hall.name == "The Hall of Thanes" and hall.inst and not hall.raid and hall.min == 13 and hall.max == 18, "Hall of Thanes zone")
assert(hall.ent[1] == 1455 and hall.ent[2] == 27.63 and hall.ent[3] == 47.83, "Hall of Thanes entrance in Ironforge")

-- Double Link Tunic: a random world BoE that the Excavation Site elite Thicket Lurker (260800) also drops keeps its outdoor
-- drop, Rok'Alim the Pounder (4499) in Dustwallow Marsh.
-- Minor Recombobulator needs Engineering 140 to equip (ItemSparse RequiredSkill / RequiredSkillRank).
assert(Items[4381].skill[1] == 202 and Items[4381].skill[2] == 140, "4381 engineering gate")
-- Enforcer Pauldrons: The Corrupter opens at 25, but its chain runs to the level-40 1488.
local corrupter = srcOf(6747, "quest")
assert(corrupter.id == 1488 and corrupter.lvl == 25 and corrupter.qlvl == 40 and corrupter.chain == 5, "6747 chain levels")
local brig = srcOf(1717, "drop")
assert(brig.id == 4499 and not brig.inst and brig.zone == 1441 and brig.x, "1717 outdoor drop source")

-- Ironfoe: Emperor Dagran Thaurissan (9019) in Blackrock Depths, whose AreaTable row sits on the continent; the client's
-- Map row 230 names it through AreaTableID.
local brd = srcOf(11684, "drop")
assert(brd.id == 9019 and brd.inst and brd.boss and Zones[brd.zone].name == "Blackrock Depths" and Zones[brd.zone].inst, "11684 drop source")
assert(not Zones[brd.zone].raid and Zones[brd.zone].ent[1] == 1427, "Blackrock Depths zone, entrance in Searing Gorge")

-- Barbarous Blade: King Gordok (11501) in Dire Maul North, a dungeons.lua wing id (10022) with no AreaTable row, named by
-- its entrance (the northernmost of the wings).
local dm = srcOf(18520, "drop")
assert(dm.id == 11501 and dm.inst and Zones[dm.zone].name == "Dire Maul - North" and Zones[dm.zone].inst and not Zones[dm.zone].raid, "18520 drop source")
assert(Zones[dm.zone].ent[1] == 1444, "Dire Maul entrance in Feralas")
assert(Zones[236].name == "Dire Maul - West" and Zones[239].name == "Dire Maul - East", "Dire Maul wing names")

-- Every instance zone is one a source or quest refers to (a losing drop candidate in Onyxia's Lair made one before).
do
	local used = {}
	local function walk(t) if t.zone then used[t.zone] = true end for _, v in pairs(t) do if type(v) == "table" then walk(v) end end end
	for _, t in ipairs({ Items, Quests, Recipes, ns.Enchants, ItemFrom }) do walk(t) end
	for id, z in pairs(Zones) do if z.inst then assert(used[id], "instance zone " .. id .. " " .. z.name .. " unused") end end
end

-- Plunder (261311) has no spawns; QuestieDB's zoneID places it in The Hall of Thanes, without coordinates.
local plunder = srcOf(270228, "drop")
assert(plunder.id == 261311 and plunder.zone == 16919 and plunder.inst and not plunder.x, "270228 drop source")

-- Curated places (tools/data/npc_locations.lua) for NPCs QuestieDB cannot place. Leggings off Impaan the Imprisoner (247206),
-- a boss of Blackmaw Hold; Zul'Alai (258905) in The Drowned City. Both dungeons are in the client Map table, not in dungeons.lua.
local bm = srcOf(280058, "drop")
assert(bm.id == 247206 and bm.boss and bm.inst and bm.zone == 16554 and not bm.x, "280058 drop source")
assert(Zones[16554].name == "Blackmaw Hold" and Zones[16554].inst and Zones[16554].ent[1] == 1447, "Blackmaw Hold zone, entrance in Azshara")
local dc = srcOf(271718, "drop")
assert(dc.id == 258905 and dc.inst and dc.zone == 16550 and Zones[16550].name == "The Drowned City", "271718 drop source")

-- Instance ranges: min is the client's recommended level (LFGDungeons -> ContentTuning), max the curated one
-- (tools/data/dungeon_levels.lua). Every instance zone has one, max at most 60, raids 60-60.
do
	local want = {
		["The Deadmines"] = { 16, 24 }, ["Shadowfang Keep"] = { 18, 28 }, ["Blackrock Depths"] = { 48, 60 }, ["Scholomance"] = { 57, 60 },
		["The Hall of Thanes"] = { 13, 18 }, ["Ruins of Lordaeron"] = { 15, 20 }, ["Excavation Site: Wetlands"] = { 26, 29 },
		["City of Dalaran"] = { 28, 33 }, ["The Drowned City"] = { 35, 40 }, ["Krol'dok Stronghold"] = { 40, 45 }, ["Alcaz Prison"] = { 48, 53 },
		["Blackmaw Hold"] = { 55, 60 }, ["The Shaper's Terrace"] = { 60, 60 }, ["Molten Core"] = { 60, 60 }, ["Blackrock Spire"] = { 53, 60 },
		["Dire Maul"] = { 54, 60 }, ["Dire Maul - North"] = { 54, 60 }, ["Dire Maul - West"] = { 54, 60 }, ["Dire Maul - East"] = { 54, 60 },
	}
	local seen = {}
	for id, z in pairs(Zones) do
		if z.inst then
			assert(isInt(z.min) and isInt(z.max) and z.min <= z.max and z.max <= 60, "instance zone " .. id .. " range")
			if z.raid then assert(z.min == 60 and z.max == 60, "raid " .. id .. " " .. z.name .. " not 60-60") end
			local w = want[z.name]
			if w then
				seen[z.name] = true
				assert(z.min == w[1] and z.max == w[2], z.name .. " " .. z.min .. "-" .. z.max .. ", want " .. w[1] .. "-" .. w[2])
			end
		end
	end
	for name in pairs(want) do assert(seen[name], name .. " missing from Zones") end
	assert(Zones[232].raid and Zones[232].name == "Molten Core", "Molten Core keeps its raid flag")
end
if hasTools then
	local places = dofile(root .. "/../tools/data/npc_locations.lua")
	for _, rows in ipairs({ places.npcs, places.objects }) do
		for id, row in pairs(rows) do assert(type(row.src) == "string" and row.src:match("^https://"), "npc_locations " .. id .. " has no source URL") end
	end
end

-- Grunnda Wolfheart (13218) sells, not drops, the Frostwolf Supply Officer stock: a PvP vendor source for the Horde.
for _, s in ipairs(Items[19083].src) do assert(not (s.t == "drop" and s.id == 13218), "19083 drop from 13218") end
local av = srcOf(19083, "vendor")
assert(av.id == 13219 and av.fac == 2 and av.pvp == 0, "19083 Frostwolf Supply Officer source")

-- Drops with no place left: Sabella No-Eyes (269151, two items; no place found anywhere) and Lokholar the Ice Lord (13256,
-- Alterac Valley, a battleground with no zone) (202 before tools/data/npc_locations.lua, 612 before the Classic instances on a
-- continent row and Dire Maul's wings were placed, 636 before Forever's new instances).
local zoneless = 0
for _, it in pairs(Items) do
	for _, s in ipairs(it.src) do if s.t == "drop" and not s.zone then zoneless = zoneless + 1 end end
end
assert(zoneless <= 3, zoneless .. " drop sources without a zone")

-- Agile Boots: Defias Profiteer (1669) in Westfall, both factions.
local v = srcOf(4788, "vendor")
assert(v.id == 1669 and v.zone == 1436 and v.fac == nil and v.cost > 0, "4788 vendor source")

-- Pix Xizzix (227853, Booty Bay) takes only Tarnished Undermine Real (currency 3469): every item he sells has its count and no copper cost.
do
	local pix = 0
	for id, it in pairs(Items) do
		for _, s in ipairs(it.src) do
			if s.t == "vendor" and s.id == 227853 then
				pix = pix + 1
				assert(not s.cost and s.pay and #s.pay == 1 and s.pay[1].c == 3469 and isInt(s.pay[1].n), id .. " Pix price")
			end
		end
	end
	assert(pix == 37 and CurrencyNames[3469] == "Tarnished Undermine Real", pix .. " Pix items")
	assert(srcOf(272393, "vendor").pay[1].n == 100 and srcOf(228175, "vendor").pay[1].n == 15, "Pix counts")
end

assert(Zones[1436].name == "Westfall" and Zones[1436].cont == 1415, "Westfall zone")

-- Hakkari Breastplate and Shroud: QuestieDB's level-17 Black Bear Patriarch (1189) sighting is gone; BoP never drops off-level.
for _, id in ipairs({ 10781, 10782 }) do
	for _, s in ipairs(Items[id] and Items[id].src or {}) do assert(not (s.t == "drop" and s.id == 1189), id .. " still drops from NPC 1189") end
end

-- Red and Green Winter Hat: Winter Veil drops, every source marked as an event.
for _, id in ipairs({ 21524, 21525 }) do
	assert(Items[id] and #Items[id].src > 0, id .. " missing")
	for _, s in ipairs(Items[id].src) do assert(s.evt == true, id .. " source without evt") end
end

-- Darkmoon Card: Heroism: a Darkmoon Faire turn-in (event) of the Warlords Deck, which the player must carry; repeatable.
local dmf = srcOf(19287, "quest")
assert(dmf.id == 7928 and dmf.evt and dmf.rpt and dmf.need and ItemNames[dmf.need], "19287 quest gates")

-- Erudite's Amulet: Friend of the Library (78150, sort -284) stays a plain quest source: no event, and QuestieDB names no item it needs.
local lib = srcOf(277204, "quest")
assert(lib.id == 78150 and not lib.evt and not lib.need, "277204 library quest")

-- Haste from Forever stat type 36 (239517; Lightbreaker Wrists 239512 is not in the live client), one-school spell damage from 85/87 (Elemental Mage Staff), set id.
assert(Items[239517].stats.haste == 20 and not Items[239512], "239517 haste")
assert(Items[944].stats.sp_fire == 100 and Items[944].stats.sp_frost == 100 and not Items[944].stats.sp, "944 school damage")
assert(Items[10010].set == 1972, "10010 set id")

-- Live client wins (tools/harvest): Forever's caster-weapon spell power no client table holds (Staff of Jordan, Ironbark Staff);
-- all resistances; the generic +14 Attack Power without its forest-only bonus spell or a ranged copy; cloth and armor of
-- Blindwatcher's Sight; Shilly Mitts' live stats; healing and damage-only spell power kept apart (Devout Robe).
local function stats(id) return assert(Items[id], id .. " missing").stats end
assert(stats(873).sp == 60 and stats(20069).sp == 88, "873/20069 spell power")
assert(stats(12065).res_all == 7 and not Items[12065].fx, "12065 all resistances")
assert(stats(270275).ap == 14 and not stats(270275).rap, "270275 attack power")
assert(Items[273645].sub == 1 and stats(273645).armor == 35, "273645 cloth armor")
assert(stats(9609).sp == 5 and stats(9609).spi == 6 and stats(9609).armor == 68, "9609 live stats")
assert(stats(16690).heal == 20 and stats(16690).spdmg == 7 and not stats(16690).sp, "16690 healing and damage")
-- Combat rating auras (189) are stats, without the half that needs water or mountains: Stillwater Striders, Talusguard Legplates.
assert(stats(278930).crit == 14 and stats(278920).block == 5, "278930 crit, 278920 block")
-- A bonus for one kind of area is no permanent stat: Fang of the Forlorn, Sporebloom Bracers, Fallen Grove Sabatons, Girdle of
-- Living Granite, Phantomspeaker Mask.
assert(stats(278223).heal == 184 and stats(278223).spdmg == 61 and not stats(278250).hp5 and not stats(278253).mp5, "278223, 278250, 278253 area bonus")
assert(stats(278268).heal == 40 and stats(278268).spdmg == 13 and stats(278450).heal == 35 and stats(278450).spdmg == 12, "278268, 278450 area bonus")
-- Off-hand-only hit (Vaelorian's Clutches) is no plain hit; only the specs with an off-hand weapon get their share, from Effects.lua.
assert(not stats(278264).hit, "278264 off-hand hit")
-- In neither the Forever ItemSparse nor the harvest: not on Forever.
assert(not Items[227868] and not Items[221027], "227868/221027 not on Forever")

-- Every item the client lists with spell power carries sp or heal.
if hasTools then
	local harvest = assert(io.open(root .. "/../tools/harvest/wowf-1.60.1.70959.tsv", "rb"), "missing harvest")
	local noSp = {}
	for line in harvest:lines() do
		local id, ok, statList = line:match("^(%d+)\t(%d?)\t[^\t]*\t[^\t]*\t[^\t]*\t[^\t]*\t[^\t]*\t[^\t]*\t[^\t]*\t[^\t]*\t[^\t]*\t([^\t]*)")
		local it = id and ok == "1" and statList:find("ITEM_MOD_SPELL_POWER_SHORT=", 1, true) and Items[tonumber(id)]
		if it and not it.stub and not it.stats.sp and not it.stats.heal then noSp[#noSp + 1] = id end
	end
	harvest:close()
	assert(#noSp == 0, #noSp .. " items with live spell power and no sp/heal: " .. table.concat(noSp, " ", 1, math.min(10, #noSp)))
end

-- Level-30 Infernal event copies (seasonal.lua copyNpcs): 288900 is one (Lawbringer Boots 288885 is not in the live client);
-- Thunderfury's level-45 copy (289294) drops from Super Hogger (278256), who also drops event copies, so it is one too.
for _, s in ipairs(Items[288900].src) do assert(s.evt == true, "288900 source without evt") end
for _, s in ipairs(Items[289294].src) do assert(s.evt == true and s.id == 278256, "289294 should be Super Hogger's event drop") end

-- Enchants: an effect (stats, weapon damage or a proc) and its ways, each an enchanter's spell (skill) or an item (rl, sources).
local Enchants = assert(ns.Enchants, "ns.Enchants missing")
local enchantCount, bySpell, byItem = 0, 0, 0
for id, en in pairs(Enchants) do
	enchantCount = enchantCount + 1
	check(isInt(id) and id > 0 and (en.stats or en.wdmg or en.proc), id, "enchant effect")
	for k, v in pairs(en.stats or {}) do check(STAT_KEYS[k] and type(v) == "number" and v > 0, id, "enchant stat " .. tostring(k)) end
	check((en.wdmg == nil or (isInt(en.wdmg) and en.wdmg > 0)) and (en.proc == nil or isInt(en.proc)), id, "enchant wdmg/proc")
	check(type(en.ways) == "table" and #en.ways > 0, id, "enchant ways")
	for _, w in ipairs(en.ways) do
		check(type(w.n) == "string" and type(w.slots) == "table" and #w.slots > 0, id, "way name/slots")
		for i, s in ipairs(w.slots) do check(isInt(s) and s >= 1 and s <= 18 and (i == 1 or s > w.slots[i - 1]), id, "way slot " .. tostring(s)) end
		check((w.cls == nil or w.cls == 2 or w.cls == 4) and (w.sub == nil or isInt(w.sub)) and (w.inv == nil or isInt(w.inv)) and (w.allow == nil or isInt(w.allow)), id, "way masks")
		if w.spell then
			bySpell = bySpell + 1
			check(isInt(w.spell) and isInt(w.skill) and w.skill >= 1 and w.skill <= 300 and not w.item and not w.src, id, "enchanter way")
		else
			byItem = byItem + 1
			check(isInt(w.item) and isInt(w.rl) and w.rl >= 0 and w.rl <= 60 and not w.skill and type(w.src) == "table" and #w.src >= 1 and #w.src <= 3, id, "item way")
			for _, s in ipairs(w.src) do checkSrc(id, s) end
		end
	end
end
assert(enchantCount > 100 and bySpell > 100 and byItem > 20, "enchants " .. enchantCount .. ", ways " .. bySpell .. " spells / " .. byItem .. " items")

local function wayOf(id, field, value)
	for _, w in ipairs(Enchants[id] and Enchants[id].ways or {}) do if w[field] == value then return w end end
	error("enchant " .. id .. " has no way with " .. field .. " " .. tostring(value))
end

-- Enchant Bracer - Minor Agility (7779): enchant 247, +3 Agility, wrists, yellow at Enchanting 115; the same enchant from boots and
-- cloak spells is a way of its own.
local bracer = wayOf(247, "spell", 7779)
assert(bracer.n == "Enchant Bracer - Minor Agility" and bracer.skill == 115 and #bracer.slots == 1 and bracer.slots[1] == 9 and bracer.cls == 4, "247 bracer way")
assert(Enchants[247].stats.agi == 3 and wayOf(247, "spell", 7867).slots[1] == 8, "247 stats / boots way")

-- Light Armor Kit (2304): enchant 15, +8 Armor +1 Stamina (Forever's kits add stamina), chest, legs, hands, feet; crafted by
-- leatherworkers, required level 0.
local kit = wayOf(15, "item", 2304)
assert(kit.n == "Light Armor Kit" and kit.rl == 0 and table.concat(kit.slots, ",") == "5,7,8,10", "15 kit way")
assert(Enchants[15].stats.armor == 8 and Enchants[15].stats.sta == 1, "15 kit stats")
local crafted = false
for _, s in ipairs(kit.src) do if s.t == "craft" and s.prof == 165 then crafted = true end end
assert(crafted, "15 kit crafted by leatherworking")

-- Crusader (20034): a proc, kept with its spell and no stats; Enchant Shield - Lesser Spirit is told from a held off-hand by its
-- inventory type (shield, 14).
assert(Enchants[1900].proc == 20007 and not Enchants[1900].stats and wayOf(1900, "spell", 20034).skill == 300, "1900 crusader")
assert(wayOf(255, "spell", 13485).inv == 2 ^ 14, "255 shield inventory type")

-- ItemFrom: where a needed or starter item comes from, in the source shape (no world drops), its NPC, object or quest named.
local starters = {}
for _, q in pairs(Quests) do if q.by and q.by.t == "item" then starters[q.by.id] = true end end
for id, s in pairs(ItemFrom) do
	checkSrc(id, s)
	nameCheck("item from", id, ItemNames[id] and (s.t == "drop" or s.t == "object" or s.t == "vendor" or s.t == "quest") and (s.zone or s.t == "quest"))
end
-- ItemNames holds exactly the items a quest source needs (items, recipes, enchant ways and ItemFrom rows) or a quest starts with.
for id, n in pairs(ItemNames) do nameCheck("item name", id, isInt(id) and type(n) == "string" and n ~= "" and (needed[id] or starters[id])) end

-- Random suffixes: pools from Forever's bonus trees (ItemXBonusTree -> ItemBonusTreeNode -> ItemBonus), each suffix a name and
-- stat shares of the item's budget (rsb) in 1/10000.
local Pools, Suffixes = assert(ns.SuffixPools, "ns.SuffixPools missing"), assert(ns.Suffixes, "ns.Suffixes missing")
for id, pool in pairs(Pools) do
	check(isInt(id) and #pool > 0, id, "suffix pool")
	for _, m in ipairs(pool) do check(Suffixes[m], id, "pool member " .. tostring(m) .. " not in Suffixes") end
end
for id, sfx in pairs(Suffixes) do
	check(isInt(id) and type(sfx.n) == "string" and sfx.n:match("^of ") and type(sfx.stats) == "table", id, "suffix")
	for k, v in pairs(sfx.stats) do check(STAT_KEYS[k] and isInt(v) and v > 0, id, "suffix share " .. tostring(k)) end
end
-- Dervish Tunic (6603, green chest, ilvl 30, budget 11): its pool holds "of the Bear" (6666 Strength and Stamina, +7 each), and
-- rsMean is its armor plus the pool's mean roll.
local tunic = Items[6603]
assert(tunic.rs and tunic.rsb == 11 and tunic.rsMean.armor == tunic.stats.armor and tunic.rsMean.sta > 3, "6603 suffix mean")
local bear
for _, m in ipairs(Pools[tunic.rsp]) do if Suffixes[m].n == "of the Bear" then bear = Suffixes[m] end end
assert(bear and bear.stats.str == 6666 and math.floor(bear.stats.str * tunic.rsb / 10000 + 0.5) == 7, "6603 of the Bear")
-- A Forever-new random item (no Era row) gets its pool too.
assert(Items[280306].rs and Items[280306].rsMean, "280306 Forever-new random item")

-- Battleground reputation gear is PvP: Highlander's Plate Girdle from Samuel Hawke, League of Arathor (509) Honored.
local loa = srcOf(20041, "vendor")
assert(loa.rep and loa.rep.f == 509 and loa.pvp == 0, "20041 League of Arathor vendor is PvP")

-- A drop addition (tools/data/drop_additions.lua): Blackstone Ring from Princess Theradras (12201), whom QuestieDB places in Maraudon.
local ring = srcOf(17713, "drop")
assert(ring.id == 12201 and ring.boss and ring.inst and Zones[ring.zone].name == "Maraudon", "17713 Maraudon drop")

-- Item-started chain steps (R1): Furs of the Earthen Ring's chain starts with the Titan Relic (270866) from Relic Guardian
-- (260326) in Excavation Site: Wetlands; the reward source says the chain starts in a dungeon.
local function srcOfQuest(id, qid)
	for _, s in ipairs(Items[id] and Items[id].src or {}) do if s.t == "quest" and s.id == qid then return s end end
	error("item " .. id .. " has no quest " .. qid .. " source")
end
local furs = Quests[95664].by
assert(furs.t == "item" and furs.id == 270866 and furs.from.id == 260326 and furs.from.zone == 16732 and furs.from.inst, "95664 starts with the Titan Relic")
assert(ItemFrom[270866] and ItemFrom[270866].id == 260326 and ItemNames[270866] == "Titan Relic", "270866 ItemFrom / ItemNames")
assert(srcOfQuest(271719, 98823).from == "dungeon", "271719 chain starts in a dungeon")
-- Seal of Wrynn (2933, quest 396, a 12-step chain): its first step The Unsent Letter (373, before 389, past the 10 in pre)
-- starts with a letter Edwin VanCleef (639) drops in The Deadmines.
do
	local seal, step = srcOf(2933, "quest"), Quests[373].by
	assert(seal.id == 396 and seal.chain == 12 and seal.from == "dungeon" and Quests[389].pre[1] == 373, "2933 chain")
	assert(step.t == "item" and step.from.id == 639 and Zones[step.from.zone].name == "The Deadmines", "2933 chain starter from VanCleef")
end
-- Faction chains: The Tempest's Weapons (96016, Alliance) shares a preQuestSingle with the Horde chain; its pre is the Alliance
-- one (Call of Air 94789 from Ironforge).
do
	local pre, horde = Quests[96016].pre, { [1531] = true, [79360] = true, [79364] = true, [79361] = true, [79366] = true }
	assert(table.concat(pre, ",") == "94789,96264,79358,96135", "96016 pre is the Alliance chain: " .. table.concat(pre, ","))
	for _, p in ipairs(pre) do assert(not horde[p], "96016 pre holds Horde quest " .. p) end
	assert(srcOfQuest(280604, 96016).chain == 5 and srcOfQuest(280604, 79442).chain == 6, "280604 chain lengths per faction")
	assert(srcOfQuest(280604, 96016).lvl == 30 and srcOfQuest(280604, 79442).lvl == 30, "280604 chains open at 30")
end
-- A quest source's lvl is the chain's highest required level: 79678 opens at 26, a step before it at 32.
assert(srcOfQuest(213105, 79678).lvl == 32, "213105 chain required level")
-- PvP halls (R3): Warlord's Silk Cowl from Lady Palanseer, Hall of Legends: placed at its entrance in Orgrimmar, Horde.
local pal = srcOf(16533, "vendor")
assert(pal.zone == 1454 and pal.fac == 2 and pal.x, "16533 vendor in Orgrimmar")
-- Dire Maul library (R4): Falrin Treeshaper takes the Anthion chain in Dire Maul - West.
assert(Zones[Quests[8948].to.zone].name == "Dire Maul - West" and Zones[Quests[8949].by.zone].name == "Dire Maul - West", "8948 Falrin in Dire Maul - West")
-- Synthetic continent areas (R6): Bodley stands in Blackrock Mountain (Burning Steppes, at the entrance), not "Eastern Kingdoms".
assert(Quests[8961].by.zone == 1428, "8961 Bodley in Burning Steppes")
-- Dungeon trash (R7): most of the Earthen Rod's droppers are in Uldaman, so the shown one is too.
local uld = srcOf(9381, "drop")
assert(uld.inst and Zones[uld.zone].name == "Uldaman", "9381 Uldaman drop")
-- Random world drops (R8): the Combat Cloak, a BoE green 77 mobs in 10 zones drop; small containers (R9): Seer's Boots.
assert(Items[4716].src[1].t == "world" and #Items[4716].src == 1, "4716 world drop")
assert(Items[2983].src[1].t == "world", "2983 Shellfish Trap is random loot")
-- Per faction (R5): Friend of the Library names Garion Wendell (Stormwind) and Owen Thadd (Undercity); Call of Fire
-- (Alliance) is at the Loch Modan brazier, not Durotar's.
assert(Quests[78150].byA.id == 211033 and Quests[78150].byH.id == 211022, "78150 per-faction givers")
assert(Quests[94468].by.zone == 1432, "94468 brazier in Loch Modan")
-- Curated objects (R10): Sothos and Jarien's Heirlooms in Stratholme.
assert(Zones[srcOf(22328, "object").zone].name == "Stratholme", "22328 heirlooms in Stratholme")
-- Junk names (R11): Tim's Test Ranged Weapon.
assert(not Items[240993], "240993 is a test item")
-- Blizzard's test sets: 90 Epic Warrior Gun, 90 Epic Frost Gloves, 63 Green Rogue Belt.
for _, id in ipairs({ 20146, 20328, 20311 }) do assert(not Items[id], id .. " is a test item") end
for id, name in pairs(ItemNames) do assert(not name:find("^%d+ [EGB]%a+ "), id .. " " .. name .. " is a test item") end

-- Effects.lua (tools/build-effects.lua) is built from Items.lua: every id it values or leaves to the AI is an item, and both
-- headers name the same client builds.
do
	local fx = {}
	assert(loadfile(root .. "/Data/Effects.lua"))("GearHerald", fx)
	local offHand, strikes = fx.Effects[278264][1], fx.Effects[278218][1]
	assert(offHand.s == "hit" and offHand.by.combat < 5 and offHand.by.fury and not (offHand.by.arms or offHand.by.melee or offHand.by.ranged), "278264 off-hand hit by spec")
	assert(strikes.k == "xatk" and strikes.by.fury > strikes.by.tank and strikes.by.tank > 0 and not fx.FxLeft[278218], "278218 strikes again")
	assert(not fx.Effects[18470] and not fx.Effects[278915], "area-only Spirit and Strength")
	for _, t in ipairs({ "Effects", "FxLeft" }) do
		for id in pairs(assert(fx[t], "ns." .. t .. " missing")) do assert(Items[id], "ns." .. t .. " " .. id .. " is not in Items") end
	end
	local function builds(name)
		local f = assert(io.open(root .. "/Data/" .. name .. ".lua", "rb"))
		local line = f:read("*l")
		f:close()
		return assert(line:match("(wowf %S+ hotfix %S+ %(Era [%d%.]+)"), name .. ".lua header names no builds")
	end
	local items, effects = builds("Items"), builds("Effects")
	assert(items == effects, "Effects.lua (" .. effects .. ") and Items.lua (" .. items .. ") name different builds")
end
