-- Layer 1: leaf effects -> entries (plan section 5.2), or an AI reason, or a zero-value reason.
-- Entries hold physical amounts (Data/Effects.lua contract, plan 3.2); Score.Fx converts them at runtime.
local here = debug.getinfo(1, "S").source:match("^@(.*)[/\\]") or "."
local P = dofile(here .. "/parse.lua")

local F = {}

local function set(list)
	local t = {}
	for _, v in ipairs(list) do t[v] = true end
	return t
end

-- Constant tables of tools/build-data.lua (stat map, aura map, budget columns); the spec passes its own copy.
F.const = nil

F.CONF = { always = 0.8, data = 0.9, likely = 0.7, guess = 0.5, absorb = 0.7, dummy = 0.1, behind = 0.1, typeGuess = 0.8, typeSkill = 0.5 }
F.PPM_GUESS = 1

local STAT29 = { [0] = "str", [1] = "agi", [2] = "sta", [3] = "int", [4] = "spi" }
local ALL5 = { "str", "agi", "sta", "int", "spi" }
-- Self-buff auras -> stat key. Percent auras are converted with the rating per 1% when the value is a percent (< 10).
local BUFF = {
	[99] = "ap", [124] = "rap", [135] = "heal", [85] = "mp5", [84] = "hp5", [52] = "crit", [57] = "crit", [71] = "crit", [290] = "crit",
	[552] = "crit", [54] = "hit", [55] = "hit", [49] = "dodge", [47] = "parry", [51] = "block", [138] = "haste", [65] = "haste", [193] = "haste",
	[140] = "haste", [564] = "blockvalue", [274] = "blockvalue", [593] = "expertise", [674] = "armor",
}
local RATING = { expertise = 10 }
local SCHOOL = { [2] = "sp_holy", [4] = "sp_fire", [8] = "sp_nature", [16] = "sp_frost", [32] = "sp_shadow", [64] = "sp_arcane" }
local CREATURE = { [1] = "beast", [2] = "dragonkin", [4] = "demon", [8] = "elemental", [16] = "giant", [32] = "undead", [64] = "humanoid" }
local CREATURE_BITS = { 1, 2, 4, 8, 16, 32, 64 }
-- Weapon skill line -> weapon subclass.
local SKILL_SUB = { [43] = 7, [44] = 0, [54] = 4, [173] = 15, [136] = 10, [172] = 1, [160] = 5, [55] = 8, [45] = 2, [46] = 3, [226] = 18, [473] = 13, [229] = 6, [176] = 16 }
-- Professions, riding, lockpicking, first aid, cooking, fishing, languages: no combat value.
local SKILL_ZERO = set({ 164, 165, 171, 182, 186, 197, 202, 333, 356, 393, 633, 129, 185, 762, 98, 109, 113, 115, 111, 137, 138, 139, 140, 141, 313, 315, 673, 759 })

-- Forever ItemSparse stat types build-data.lua does not map (tools/audit stat_types.md): versus a creature type, or one weapon skill.
-- 127, 128, 131 and 136 are proven by Era twins; the rest follow the same +8 layout (AP 124+ / spell damage 132+).
local TYPE_CREATURE = {
	[125] = { "ap", "humanoid" }, [126] = { "ap", "elemental" }, [127] = { "ap", "demon", true }, [128] = { "ap", "undead", true },
	[129] = { "ap", "dragonkin" }, [131] = { "ap", "beast", true }, [133] = { "sp", "humanoid" }, [134] = { "sp", "elemental" },
	[135] = { "sp", "demon" }, [136] = { "sp", "undead", true }, [137] = { "sp", "dragonkin" }, [139] = { "sp", "beast" },
}
local TYPE_SKILL = { [90] = 1, [91] = 5, [93] = 0, [96] = 15, [103] = 7 }
-- Profession skills (112-117) and spell penetration (118-123).
local TYPE_ZERO = set({ 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123 })

local CC_AURA = set({ 2, 5, 6, 7, 11, 12, 25, 26, 27, 33, 60, 95 })
local CLASS_MOD = set({ 107, 108, 111, 112 })
local ZERO_AURA = set({ 17, 123, 144, 155, 154, 151, 82 })
local ZERO_EFFECT = set({ 5, 18, 24, 25, 33, 36, 38, 39, 43, 44, 47, 50, 53, 54, 57, 59, 60, 67, 76, 80, 83, 86, 92, 100, 101, 104, 108, 113, 118, 126, 132, 252 })
local SUMMON_EFFECT = set({ 28, 41, 42, 56, 73, 74, 90, 97, 112, 150, 152 })
-- Leaf auras the classifier knows and sends to AI on purpose; anything else is listed as unknown.
local AI_AURA = set({ 4, 10, 14, 31, 32, 58, 75, 77, 87, 101, 104, 115, 117, 118, 129, 130, 142, 149, 158, 172, 180, 197, 226, 232, 306, 319, 41, 43, 189, 59, 168, 19, 76, 16, 18, 36, 56, 78, 98, 103, 116, 134, 161, 178, 201, 214, 216 })
local AI_EFFECT = set({ 17, 31, 58, 64, 68, 77, 121, 128, 140, 142, 151 })
local SELF = set({ 0, 1, 21, 25, 30, 31, 37, 38 })

-- ProcTypeMask_0 -> trigger class, in priority order.
local ON = {
	{ "melee", 0x4 + 0x10 }, { "ranged", 0x40 + 0x100 }, { "spell", 0x10000 + 0x1000 }, { "heal", 0x4000 + 0x400 },
	{ "taken", 0x8 + 0x20 + 0x80 + 0x200 + 0x20000 + 0x100000 },
}

function F.onOf(mask)
	for _, o in ipairs(ON) do if mask & o[2] ~= 0 then return o[1] end end
	return nil
end

-- A rating aura above this percent is a cast-time or special modifier (Focus: -100000%), not a stat.
local MAX_PCT = 50

local function round2(v) return math.floor(v * 100 + 0.5) / 100 end

local function ratingOf(key, v)
	local per = F.const.PCT_RATING[key] or RATING[key]
	if per and math.abs(v) < 10 then return v * per end
	return v
end

-- Stat key of a buff aura, or nil.
local function buffKey(e)
	local aura, misc = e.aura, e.misc
	if aura == 29 then return misc == -1 and "all" or STAT29[misc] end
	if aura == 13 then
		if misc & 126 == 126 then return "sp" end
		return SCHOOL[misc]
	end
	if aura == 22 then return misc == 1 and "armor" or nil end
	return BUFF[aura]
end

local function statEntries(e, extra)
	local key = buffKey(e)
	local out = {}
	local keys = key == "all" and ALL5 or { key }
	for _, k in ipairs(keys) do
		local entry = { k = "stat", s = k, v = round2(ratingOf(k, e.pts)) }
		for f, v in pairs(extra) do entry[f] = v end
		out[#out + 1] = entry
	end
	return out
end

-- Was this equip aura already counted into the item's stats by build-data.lua (auraStats)?
function F.countedByData(e)
	local C = F.const
	local aura, misc = e.aura, e.misc
	if aura == 13 and (misc & C.SPELL_SCHOOLS == C.SPELL_SCHOOLS or C.SCHOOL[misc]) then return true end
	if aura == 30 and misc == 95 then return true end
	if aura == 22 and misc == 1 then return true end
	if aura == 552 or aura == 593 then return true end
	if aura == 189 then return C.RATING_MASK[misc] ~= nil end
	return C.AURA[aura] ~= nil
end

-- An equip spell that works in one kind of area only: its text says "In a Snowy area, ..." (build-data.lua's PARTIAL).
local function areaOnly(db, spell)
	local row = db.spells[spell]
	return row and tostring(row.AuraDescription_lang or ""):find(F.const.PARTIAL.area) and true
end

-- Key build-data.lua would give a counted equip aura (sets add it as a passive entry; items already have it).
local function dataKey(e)
	local C = F.const
	local aura, misc = e.aura, e.misc
	if aura == 13 then return (misc & C.SPELL_SCHOOLS == C.SPELL_SCHOOLS) and "sp" or C.SCHOOL[misc] end
	if aura == 30 then return "def" end
	if aura == 22 then return "armor" end
	if aura == 189 then return C.RATING_MASK[misc] end
	return C.AURA[aura] or BUFF[aura]
end

local function creatureEntries(mask, base)
	local out = {}
	for _, bit in ipairs(CREATURE_BITS) do
		if mask & bit ~= 0 then
			local entry = {}
			for f, v in pairs(base) do entry[f] = v end
			entry.cond = CREATURE[bit]
			out[#out + 1] = entry
		end
	end
	return out
end

local function ai(reason, known) return { ai = reason, unknown = not known and reason or nil } end
local function zero(reason) return { zero = reason } end

-- Passive equip aura (item equip spell or set bonus, no proc): entries, ai, zero, or stat (already in the item's stats).
local function passive(e, isSet)
	local aura, misc = e.aura, e.misc
	if F.countedByData(e) then
		if not isSet then return { stat = true } end
		if aura == 552 or aura == 593 then return statEntries({ aura = aura, misc = misc, pts = e.pts }, { up = 1 }) end
		local key = dataKey(e)
		return { entries = { { k = "stat", s = key, v = round2(aura == 189 and e.pts or ratingOf(key, e.pts)), up = 1 } } }
	end
	if buffKey(e) then return { entries = statEntries(e, { up = 1 }) } end
	if aura == 15 then return { entries = { { k = "dmg", v = e.pts, pct = 100, on = "taken" } } } end
	if aura == 102 or aura == 131 or aura == 180 then
		local s = aura == 102 and "ap" or aura == 131 and "rap" or "sp"
		if misc & ~127 ~= 0 or misc == 0 then return ai("creature type mask " .. misc, true) end
		return { entries = creatureEntries(misc, { k = "stat", s = s, v = e.pts, up = 1 }) }
	end
	if aura == 30 then
		if SKILL_SUB[misc] then return { entries = { { k = "skill", sub = SKILL_SUB[misc], v = e.pts, up = 1 } } } end
		if SKILL_ZERO[misc] then return zero("profession skill " .. misc) end
		return ai("skill line " .. misc, true)
	end
	if aura == 8 and e.period > 0 then return { entries = { { k = "stat", s = "hp5", v = round2(e.pts * 5 / e.period), up = 1 } } } end
	if aura == 24 and misc == 0 and e.period > 0 then return { entries = { { k = "stat", s = "mp5", v = round2(e.pts * 5 / e.period), up = 1 } } } end
	if aura == 22 then return zero("resistance") end
	if ZERO_AURA[aura] then return zero("utility aura " .. aura) end
	if CLASS_MOD[aura] then return ai("class-spell modifier (aura " .. aura .. ")", true) end
	if aura == 4 then return { dummy = true } end
	return ai("equip aura " .. aura, AI_AURA[aura])
end

-- A leaf that fires on a rate (proc, on-use, timer): its entries without the rate fields.
local function fired(e, leaf)
	local ef, aura, misc = e.effect, P.AURA_EFFECT[e.effect] and e.aura or nil, e.misc
	-- Damage aimed at the caster is a drawback (Flee, Gneuro-Logical Shock), not damage dealt.
	if e.target == 1 and (ef == 2 or ef == 9 or ef == 8 or aura == 3 or aura == 53 or aura == 89) then return ai("damage to self", true) end
	if ef == 2 then return { entries = { { k = "dmg", v = e.pts } } } end
	if ef == 10 then return { entries = { { k = "heal", v = e.pts } } } end
	if ef == 9 or ef == 8 then return { entries = { { k = "dmg", v = e.pts }, { k = "heal", v = e.pts } } } end
	if ef == 19 then return { entries = { { k = "xatk", v = e.pts } } } end
	if ef == 30 or ef == 137 then
		if misc == 0 then return { entries = { { k = "mana", v = e.pts } } } end
		return ai("energize power " .. misc, true)
	end
	if ef == 3 then return { dummy = true } end
	if not aura then
		if SUMMON_EFFECT[ef] then return ai("summon (effect " .. ef .. ")", true) end
		if ZERO_EFFECT[ef] then return zero("non-combat effect " .. ef) end
		return ai("effect " .. ef, AI_EFFECT[ef])
	end
	local ticks = e.period > 0 and leaf.dur > 0 and math.floor(leaf.dur / e.period + 1e-9) or 0
	if aura == 3 or aura == 53 or aura == 89 then
		if ticks == 0 then return ai("periodic damage without duration", true) end
		return { entries = { { k = "dmg", v = e.pts * ticks } }, periodic = true }
	end
	if aura == 8 then
		if ticks == 0 then return ai("periodic heal without duration", true) end
		return { entries = { { k = "heal", v = e.pts * ticks } }, periodic = true }
	end
	if aura == 24 and misc == 0 then
		if ticks == 0 then return ai("periodic mana without duration", true) end
		return { entries = { { k = "mana", v = e.pts * ticks } } }
	end
	if aura == 69 then return { entries = { { k = "heal", v = e.pts } }, c = F.CONF.absorb } end
	if aura == 4 then return { dummy = true } end
	if buffKey(e) then
		if F.const.PCT_RATING[buffKey(e)] and math.abs(e.pts) > MAX_PCT then return ai("percent aura of " .. P.num(e.pts) .. " (aura " .. aura .. ")", true) end
		if not SELF[e.target] then return ai("debuff on the target (aura " .. aura .. ")", true) end
		if leaf.dur <= 0 then return ai("stat buff without duration", true) end
		return { entries = statEntries(e, { dur = leaf.dur }) }
	end
	if aura == 22 then return zero("resistance buff") end
	if ZERO_AURA[aura] then return zero("utility aura " .. aura) end
	if CLASS_MOD[aura] then return ai("class-spell modifier (aura " .. aura .. ")", true) end
	if CC_AURA[aura] then return ai("crowd control or debuff (aura " .. aura .. ")", true) end
	if aura == 15 then return ai("damage shield buff", true) end
	return ai("aura " .. aura, AI_AURA[aura])
end

-- Rate of a fired leaf: fields + confidence, or an AI reason. ctx: { db, src, override, text }.
function F.rate(leaf, ctx)
	local src, override = ctx.src, ctx.override
	if leaf.via then
		if src.kind ~= "equip" and src.kind ~= "set" then return nil, "proc aura inside a " .. src.kind .. " effect" end
		if override and override.ppm then return { ppm = override.ppm }, override.c or F.CONF.data end
		local db, spell = ctx.db, leaf.via.spell
		local a = db.auraOpts[spell]
		if a and (a.SpellProcsPerMinuteID or 0) > 0 then
			local p = db.ppm[a.SpellProcsPerMinuteID]
			if p then return { ppm = round2(p.BaseProcRate) }, F.CONF.data end
		end
		local chance = a and a.ProcChance or 0
		local on = F.onOf(a and a.ProcTypeMask_0 or 0)
		if chance <= 0 then return nil, "proc without a chance" end
		if not on then return nil, "proc trigger mask " .. (a and a.ProcTypeMask_0 or 0) end
		if chance < 100 then
			for _, d in ipairs(P.effects(db, spell)) do
				if d.aura == 4 and d.pts > 1 and ctx.text:find("times as likely", 1, true) then return { pct = round2(chance / d.pts), on = on }, F.CONF.likely, d end
			end
			return { pct = chance, on = on }, F.CONF.data
		end
		local rec = a.ProcCategoryRecovery or 0
		if rec > 0 then return { pct = 100, on = on, cd = rec / 1000 }, F.CONF.data end
		-- "Adds 4 Fire damage to your weapon attack": every hit. A text that still says "chance" hides its real rate.
		if (on == "melee" or on == "ranged" or on == "spell") and not ctx.text:find("chance", 1, true) then return { pct = 100, on = on }, F.CONF.always end
		return nil, "always-proc, trigger unclear"
	end
	if leaf.tick then
		if src.kind ~= "equip" and src.kind ~= "set" then return nil, "timed trigger inside a " .. src.kind .. " effect" end
		if leaf.tick <= 0 then return nil, "timed trigger without period" end
		return { cd = leaf.tick }, 1
	end
	if src.kind == "use" then
		if src.cd <= 0 then return nil, "on-use without cooldown" end
		return { cd = src.cd }, 1
	end
	if src.kind == "proc" then
		if override and override.ppm then return { ppm = override.ppm }, override.c or F.CONF.likely end
		return { ppm = F.PPM_GUESS }, F.CONF.guess
	end
	return nil, nil
end

-- Conditions read from the client: form-only, one weapon type, creature types the spell may hit.
local function conditions(db, spells)
	local out = {}
	for _, spell in ipairs(spells) do
		local s = db.shapeshift[spell]
		if s and (s.ShapeshiftMask_0 or 0) ~= 0 then out.form = true end
		local q = db.equipped[spell]
		if q and q.EquippedItemClass == 2 and (q.EquippedItemSubclass or 0) > 0 then
			local m, n, sub = q.EquippedItemSubclass, 0, nil
			for b = 0, 20 do if m & (1 << b) ~= 0 then n, sub = n + 1, b end end
			if n == 1 then out.sub = sub end
		end
		local r = db.restrict[spell]
		if r and (r.TargetCreatureType or 0) > 0 then out.creature = r.TargetCreatureType end
	end
	return out
end

local function apply(entries, fields)
	for _, entry in ipairs(entries) do for f, v in pairs(fields) do if entry[f] == nil then entry[f] = v end end end
end

-- One source (item effect row or set bonus) -> { entries, ai = reason?, zero = { reasons }, leaves = { classification } }.
-- ctx: { db, src, override (overrides.lua row or nil) }.
function F.source(ctx)
	local db, src = ctx.db, ctx.src
	local leaves = P.leaves(db, src)
	local res = { entries = {}, zero = {}, leaves = {}, unknown = {} }
	local dummies, consumed, valued = 0, nil, false
	local text = P.text(db, src.spell, { n = 0 })
	ctx.text = text:lower()
	for _, leaf in ipairs(leaves) do
		local e = leaf.e
		local passiveLeaf = not leaf.via and not leaf.tick and (src.kind == "equip" or src.kind == "set")
		local out
		if passiveLeaf then
			if not P.AURA_EFFECT[e.effect] then
				out = e.effect == 3 and { dummy = true } or SUMMON_EFFECT[e.effect] and ai("summon (effect " .. e.effect .. ")", true)
					or ZERO_EFFECT[e.effect] and zero("non-combat effect " .. e.effect) or ai("equip effect " .. e.effect, AI_EFFECT[e.effect])
			else
				-- Off-hand hit is not in the item's stats, so like a set bonus it needs an entry.
				local q = db.equipped[leaf.spell]
				out = passive(e, src.kind == "set" or q and q.EquippedItemInvTypes == F.const.PARTIAL.offHand)
				if (out.stat or out.entries) and areaOnly(db, leaf.spell) then out = zero("only in one kind of area") end
			end
		else
			out = fired(e, leaf)
			if out.entries then
				local rate, c, used = F.rate(leaf, ctx)
				if not rate then
					out = ai(c or "no rate", true)
				else
					if used then consumed = used end
					c = math.min(c or 1, out.c or 1)
					for _, entry in ipairs(out.entries) do
						for f, v in pairs(rate) do entry[f] = v end
						if out.periodic and entry.ppm and leaf.dur > 0 then entry.v = entry.v * math.min(1, 60 / (entry.ppm * leaf.dur)) end
						entry.c = c
					end
				end
			end
		end
		local class = out.stat and "stat" or out.dummy and "dummy" or out.zero and "zero" or out.ai and "ai" or "valued"
		res.leaves[#res.leaves + 1] = { spell = leaf.spell, effect = e.effect, aura = P.AURA_EFFECT[e.effect] and e.aura or 0, pts = e.pts, class = class, reason = out.ai or out.zero, coef = e.coef ~= 0 and e.coef or nil, apcoef = e.apcoef ~= 0 and e.apcoef or nil, dummy = out.dummy and e or nil }
		if out.unknown then res.unknown[#res.unknown + 1] = out.unknown end
		if out.dummy then dummies = dummies + 1 end
		if out.zero then res.zero[#res.zero + 1] = out.zero end
		if out.ai and not res.ai then res.ai = out.ai end
		if out.entries then
			valued = true
			for _, entry in ipairs(out.entries) do entry.c = entry.c or 1 res.entries[#res.entries + 1] = entry end
		end
	end
	for _, l in ipairs(res.leaves) do
		if l.class == "dummy" then
			if consumed and l.dummy == consumed then
				l.class = "marker"
			elseif valued then
				l.class = "marker"
				for _, entry in ipairs(res.entries) do entry.c = entry.c - F.CONF.dummy end
			elseif not res.ai and text == "" then
				l.class, l.reason = "zero", "dummy without tooltip text"
				res.zero[#res.zero + 1] = l.reason
			elseif not res.ai then
				res.ai = "dummy " .. (l.effect == 3 and "effect" or "aura") .. " only"
				l.class, l.reason = "ai", res.ai
			else
				l.class, l.reason = "ai", res.ai
			end
		end
		l.dummy = nil
	end
	local cond = conditions(db, { src.spell })
	if ctx.text:find("from behind", 1, true) then
		for _, entry in ipairs(res.entries) do entry.cond, entry.c = "behind", entry.c - F.CONF.behind end
	end
	if cond.form then apply(res.entries, { cond = "form" }) end
	if cond.sub then apply(res.entries, { sub = cond.sub }) end
	if cond.creature then
		local out = {}
		for _, entry in ipairs(res.entries) do
			if entry.cond then
				out[#out + 1] = entry
			else
				for _, x in ipairs(creatureEntries(cond.creature & 127, entry)) do out[#out + 1] = x end
			end
		end
		res.entries = out
	end
	for _, entry in ipairs(res.entries) do
		entry.v = round2(entry.v)
		entry.c = round2(entry.c)
		if entry.c >= 1 then entry.c = nil end
	end
	return res
end

-- Stat amount of a Forever ItemSparse stat slot i: build-data.lua's item-level budget formula.
local function budgetColumn(q) return q >= 4 and "Epic" or q == 3 and "Superior" or "Good" end
function F.amount(row, rpp)
	return function(i)
		local b, col = rpp[row.ItemLevel], F.const.BUDGET_SLOT[row.InventoryType]
		if not b or not col then return nil end
		return math.floor(row["StatPercentEditor_" .. i] * b[budgetColumn(row.OverallQualityID) .. "_" .. col] / 10000 + 0.5)
	end
end

-- Forever stat types build-data.lua leaves unmapped -> { entries, ai = { reason per type }, zero }.
-- amount(i) is the stat amount of slot i (build-data's budget formula).
function F.statTypes(row, amount)
	local C = F.const
	local res = { entries = {}, ai = {}, zero = {} }
	for i = 0, 9 do
		local t = row["StatModifier_bonusStat_" .. i]
		if t and t >= 0 and not C.STAT[t] and not C.STAT_IGNORED[t] then
			local v = amount(i)
			local cr, sk = TYPE_CREATURE[t], TYPE_SKILL[t]
			if not v or v == 0 then
				res.zero[#res.zero + 1] = "stat type " .. t .. " without amount"
			elseif cr then
				local c = not cr[3] and F.CONF.typeGuess or nil
				for _, s in ipairs(cr[1] == "ap" and { "ap", "rap" } or { "sp" }) do res.entries[#res.entries + 1] = { k = "stat", s = s, v = v, up = 1, cond = cr[2], c = c } end
			elseif sk then
				res.entries[#res.entries + 1] = { k = "skill", sub = sk, v = v, up = 1, c = F.CONF.typeSkill }
			elseif TYPE_ZERO[t] then
				res.zero[#res.zero + 1] = "stat type " .. t
			else
				res.ai[#res.ai + 1] = { type = t, v = v, reason = "unproven stat type " .. t }
			end
		end
	end
	return res
end

F.CREATURE = CREATURE

return F
