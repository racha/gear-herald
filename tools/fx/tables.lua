-- Spell and item tables for tools/build-effects.lua, normalised so Forever (hotfix) and Era rows read the same.
-- The CSV loader and the stat/aura maps come from tools/build-data.lua through tools/audit/lib.lua, never copied.
local here = debug.getinfo(1, "S").source:match("^@(.*)[/\\]") or "."
local repo = here .. "/../.."
local lib = dofile(repo .. "/tools/audit/lib.lua")

local T = {}
local api

T.const = {}
for _, name in ipairs({ "STAT", "STAT_IGNORED", "PCT_RATING", "AURA", "SCHOOL", "AURA_IGNORED", "BUDGET_SLOT", "RATING_MASK", "PARTIAL" }) do T.const[name] = lib.buildConst(repo, name) end
T.const.SPELL_SCHOOLS = lib.buildNumber(repo, "SPELL_SCHOOLS")

local function round2(v) return math.floor(v * 100 + 0.5) / 100 end

-- Forever stores the mean and a Variance (range = mean * (1 -+ var / 2)); Era stores BasePoints + 1..DieSides.
-- Scoring uses the mean, the text shows the range: the game rolls inside it (Obsidian Armor 600 to 1000, mean 800).
function T.forever(r)
	local pts, var = r.EffectBasePointsF or 0, r.Variance or 0
	local lo, hi = pts, pts
	if var > 0 then lo, hi = round2(pts * (1 - var / 2)), round2(pts * (1 + var / 2)) end
	return pts, lo, hi
end

function T.era(r)
	local bp, ds = r.EffectBasePoints or 0, r.EffectDieSides or 0
	if ds <= 1 then return bp + math.max(ds, 1), bp + math.max(ds, 1), bp + math.max(ds, 1) end
	return bp + (1 + ds) / 2, bp + 1, bp + ds
end

local function effectRow(r, points)
	local pts, lo, hi = points(r)
	return {
		index = r.EffectIndex or 0, effect = r.Effect or 0, aura = r.EffectAura or 0, pts = pts, lo = lo, hi = hi,
		period = (r.EffectAuraPeriod or 0) / 1000, trigger = r.EffectTriggerSpell or 0, misc = r.EffectMiscValue_0 or 0,
		misc1 = r.EffectMiscValue_1 or 0, chain = r.EffectChainTargets or 0, target = r.ImplicitTarget_0 or 0,
		coef = r.EffectBonusCoefficient or 0, apcoef = r.BonusCoefficientFromAP or 0,
	}
end

local function load(name, dir) return api.loadCsv(name, nil, dir) end

local function exists(dir, name) return lib.exists(dir .. "/" .. name .. ".csv") end

-- Rows of one difficulty (0, the normal world) keyed by field; the lowest ID wins a tie.
local function bySpell(rows, field)
	local m, ids = {}, {}
	for id in pairs(rows) do ids[#ids + 1] = id end
	table.sort(ids)
	for _, id in ipairs(ids) do
		local r = rows[id]
		if (r.DifficultyID or 0) == 0 and not m[r[field]] then m[r[field]] = r end
	end
	return m
end

local function effectsBySpell(rows, points)
	local m = {}
	for _, r in pairs(rows) do
		if (r.DifficultyID or 0) == 0 then
			local list = m[r.SpellID] or {}
			m[r.SpellID] = list
			list[#list + 1] = effectRow(r, points)
		end
	end
	for _, list in pairs(m) do table.sort(list, function(a, b) return a.index < b.index end) end
	return m
end

-- One client's tables. `fallback` (the Forever db) answers what an Era table lacks.
local function open(dir, era, fallback)
	local db = { era = era }
	local function opt(name, fn)
		if not exists(dir, name) then return {} end
		return fn(load(name, dir))
	end
	local function same(rows) return rows end
	db.effects = opt("SpellEffect", function(rows) return effectsBySpell(rows, era and T.era or T.forever) end)
	db.names = opt("SpellName", same)
	db.spells = opt("Spell", same)
	db.auraOpts = opt("SpellAuraOptions", function(rows) return bySpell(rows, "SpellID") end)
	db.cooldowns = opt("SpellCooldowns", function(rows) return bySpell(rows, "SpellID") end)
	db.misc = opt("SpellMisc", function(rows) return bySpell(rows, "SpellID") end)
	db.durations = opt("SpellDuration", same)
	db.ppm = opt("SpellProcsPerMinute", same)
	db.restrict = opt("SpellTargetRestrictions", function(rows) return bySpell(rows, "SpellID") end)
	db.equipped = opt("SpellEquippedItems", function(rows) return bySpell(rows, "SpellID") end)
	db.shapeshift = opt("SpellShapeshift", function(rows) return bySpell(rows, "SpellID") end)
	db.sets = opt("ItemSet", same)
	db.setSpells = opt("ItemSetSpell", function(rows) return api.groupBy(rows, "ItemSetID") end)
	db.itemEffects = opt("ItemEffect", same)
	db.sparse = opt("ItemSparse", same)
	if era then
		db.byItem = api.groupBy(db.itemEffects, "ParentItemID")
	else
		local links = opt("ItemXItemEffect", function(rows) return api.groupBy(rows, "ItemID") end)
		db.byItem = {}
		for item, list in pairs(links) do
			local out = {}
			for _, link in ipairs(list) do out[#out + 1] = db.itemEffects[link.ItemEffectID] end
			db.byItem[item] = out
		end
	end
	if fallback then
		for k, v in pairs(db) do
			if type(v) == "table" and type(fallback[k]) == "table" and k ~= "byItem" then setmetatable(v, { __index = fallback[k] }) end
		end
	end
	return db
end

-- hfDir: hotfix-applied wowf export; wagoDir: base export with era/ and RandPropPoints.
function T.load(hfDir, wagoDir)
	api = api or lib.buildHead(repo, "-", wagoDir)
	local hf = open(hfDir, false)
	local era = open(wagoDir .. "/era", true, hf)
	return { hf = hf, era = era, rpp = load("RandPropPoints", wagoDir) }
end

T.open = open

return T
