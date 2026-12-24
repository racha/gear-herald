-- Spec for tools/fx (layer 1 effects). Fixtures inline; the golden data part needs the wago dirs:
--   lua tools/fx/spec.lua [<wago-hotfix dir> <wago dir>]      (or env FX_HOTFIX / FX_WAGO)
local here = debug.getinfo(1, "S").source:match("^@(.*)[/\\]") or "."
local T = dofile(here .. "/tables.lua")
local P = dofile(here .. "/parse.lua")
local F = dofile(here .. "/formulas.lua")
F.const = T.const

local passed, failed = 0, 0

local function show(v)
	if type(v) == "number" then return P.num(v) end
	if type(v) ~= "table" then return tostring(v) end
	local keys = {}
	for k in pairs(v) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. show(v[k]) end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		io.write("FAIL ", name, "\n  ", tostring(err), "\n")
	end
end

local function eq(got, want, what)
	if show(got) ~= show(want) then error((what or "value") .. "\n  got  " .. show(got) .. "\n  want " .. show(want), 2) end
end

-- Effect row; damage effects aim at the enemy (target 6) unless told otherwise.
-- Fixture db: spells = { [id] = { e = { effect rows }, name, desc, aura = SpellAuraOptions, dur = seconds, cd = ms,
-- auraDesc = aura text, form = mask, sub = weapon subclass mask, inv = inventory type mask, creature = mask } }, items = { [id] = { ItemEffect rows } }, sets.
local function E(t)
	local row = { index = 0, effect = 6, aura = 0, pts = 0, period = 0, trigger = 0, misc = 0, misc1 = 0, chain = 0, target = 1, coef = 0, apcoef = 0 }
	for k, v in pairs(t) do row[k] = v end
	local hostile = row.effect == 2 or row.effect == 9 or row.effect == 8 or row.aura == 3 or row.aura == 53 or row.aura == 89
	if t.target == nil and hostile then row.target = 6 end
	row.lo, row.hi = row.lo or row.pts, row.hi or row.pts
	return row
end

local function fixture(spells, items, sets)
	local db = { effects = {}, names = {}, spells = {}, auraOpts = {}, cooldowns = {}, misc = {}, durations = {}, ppm = { [7] = { BaseProcRate = 2 } },
		restrict = {}, equipped = {}, shapeshift = {}, sets = {}, setSpells = {}, byItem = items or {}, sparse = {} }
	local dIndex = 0
	for id, s in pairs(spells) do
		for i, e in ipairs(s.e or {}) do e.index = e.index ~= 0 and e.index or i - 1 end
		db.effects[id] = s.e or {}
		db.names[id] = { Name_lang = s.name or ("Spell " .. id) }
		db.spells[id] = { Description_lang = s.desc or "", AuraDescription_lang = s.auraDesc }
		if s.aura then
			local a = { ProcChance = 0, ProcTypeMask_0 = 0, ProcCategoryRecovery = 0, SpellProcsPerMinuteID = 0 }
			for k, v in pairs(s.aura) do a[k] = v end
			db.auraOpts[id] = a
		end
		if s.dur then
			dIndex = dIndex + 1
			db.durations[dIndex] = { Duration = s.dur * 1000 }
			db.misc[id] = { DurationIndex = dIndex, SchoolMask = 1 }
		end
		if s.cd then db.cooldowns[id] = { RecoveryTime = s.cd, CategoryRecoveryTime = 0 } end
		if s.form then db.shapeshift[id] = { ShapeshiftMask_0 = s.form } end
		if s.sub then db.equipped[id] = { EquippedItemClass = 2, EquippedItemSubclass = s.sub } end
		if s.inv then db.equipped[id] = { EquippedItemClass = 2, EquippedItemInvTypes = s.inv } end
		if s.creature then db.restrict[id] = { TargetCreatureType = s.creature } end
	end
	for setId, set in pairs(sets or {}) do
		db.sets[setId] = { Name_lang = "Set " .. setId }
		for k, item in ipairs(set.items) do db.sets[setId]["ItemID_" .. (k - 1)] = item end
		db.setSpells[setId] = set.spells
	end
	return db
end

-- Entries of one source in a fixture db.
local function run(spells, src, override)
	local db = fixture(spells)
	src.cd = src.cd or 0
	return F.source({ db = db, src = src, override = override })
end

local function entries(spells, src, override) return run(spells, src, override).entries end

-- Taxonomy (plan 5.2) ------------------------------------------------------------------------------------------------

test("proc direct damage, chance on hit: 1 ppm at 0.5", function()
	eq(entries({ [1] = { e = { E({ effect = 2, pts = 49, target = 6 }) } } }, { kind = "proc", spell = 1 }), { { k = "dmg", v = 49, ppm = 1, c = 0.5 } })
end)

test("proc damage with a 'times as much' dummy: c - 0.1", function()
	local got = entries({ [1] = { e = { E({ effect = 2, pts = 49 }), E({ effect = 3, pts = 3 }) }, desc = "Deals 3 times as much damage to Wolves." } }, { kind = "proc", spell = 1 })
	eq(got, { { k = "dmg", v = 49, ppm = 1, c = 0.4 } })
end)

test("chain targets stay single-target", function()
	eq(entries({ [1] = { e = { E({ effect = 2, pts = 30, chain = 3 }) } } }, { kind = "proc", spell = 1 }), { { k = "dmg", v = 30, ppm = 1, c = 0.5 } })
end)

test("proc periodic damage: all ticks, no stacking under ppm", function()
	eq(entries({ [1] = { e = { E({ aura = 3, pts = 10, period = 2 }) }, dur = 30 } }, { kind = "proc", spell = 1 }), { { k = "dmg", v = 150, ppm = 1, c = 0.5 } })
	eq(entries({ [1] = { e = { E({ aura = 3, pts = 10, period = 2 }) }, dur = 120 } }, { kind = "proc", spell = 1 }), { { k = "dmg", v = 300, ppm = 1, c = 0.5 } })
end)

test("proc heal and periodic heal", function()
	eq(entries({ [1] = { e = { E({ effect = 10, pts = 100 }) } } }, { kind = "proc", spell = 1 }), { { k = "heal", v = 100, ppm = 1, c = 0.5 } })
	eq(entries({ [1] = { e = { E({ aura = 8, pts = 5, period = 3 }) }, dur = 15 } }, { kind = "use", spell = 1, cd = 60 }), { { k = "heal", v = 25, cd = 60 } })
end)

test("drain: damage and heal", function()
	eq(entries({ [1] = { e = { E({ effect = 9, pts = 20 }) } } }, { kind = "proc", spell = 1 }), { { k = "dmg", v = 20, ppm = 1, c = 0.5 }, { k = "heal", v = 20, ppm = 1, c = 0.5 } })
end)

test("equip proc stat buff: flat chance, trigger class from the mask", function()
	local spells = {
		[1] = { e = { E({ aura = 42, trigger = 2 }) }, aura = { ProcChance = 5, ProcTypeMask_0 = 0x14 } },
		[2] = { e = { E({ aura = 29, misc = 0, pts = 50 }) }, dur = 10 },
	}
	eq(entries(spells, { kind = "equip", spell = 1 }), { { k = "stat", s = "str", v = 50, dur = 10, pct = 5, on = "melee", c = 0.9 } })
end)

test("all-stats buff makes one entry per stat; percent crit becomes rating", function()
	local got = entries({ [1] = { e = { E({ aura = 29, misc = -1, pts = 5 }), E({ aura = 52, pts = 2 }) }, dur = 20 } }, { kind = "use", spell = 1, cd = 120 })
	eq(#got, 6)
	eq(got[1], { k = "stat", s = "str", v = 5, dur = 20, cd = 120 })
	eq(got[6], { k = "stat", s = "crit", v = 28, dur = 20, cd = 120 })
end)

test("on-use stat buff; no cooldown or no duration goes to AI", function()
	eq(entries({ [1] = { e = { E({ aura = 99, pts = 280 }) }, dur = 20 } }, { kind = "use", spell = 1, cd = 120 }), { { k = "stat", s = "ap", v = 280, dur = 20, cd = 120 } })
	eq(run({ [1] = { e = { E({ aura = 99, pts = 280 }) }, dur = 20 } }, { kind = "use", spell = 1, cd = 0 }).ai, "on-use without cooldown")
	eq(run({ [1] = { e = { E({ aura = 99, pts = 280 }) } } }, { kind = "use", spell = 1, cd = 60 }).ai, "stat buff without duration")
end)

test("self buff only: a stat aura on the enemy is a debuff for AI", function()
	eq(run({ [1] = { e = { E({ aura = 99, pts = -50, target = 6 }) }, dur = 10 } }, { kind = "proc", spell = 1 }).ai, "debuff on the target (aura 99)")
end)

test("damage to the caster is a drawback for AI; a huge percent aura is not a stat", function()
	eq(run({ [1] = { e = { E({ effect = 2, pts = 300, target = 1 }) } } }, { kind = "use", spell = 1, cd = 300 }).ai, "damage to self")
	eq(run({ [1] = { e = { E({ aura = 65, pts = -100000 }) }, dur = 4 } }, { kind = "proc", spell = 1 }).ai, "percent aura of -100000 (aura 65)")
end)

test("on-use damage and heal", function()
	eq(entries({ [1] = { e = { E({ effect = 2, pts = 300, target = 6 }) } } }, { kind = "use", spell = 1, cd = 90 }), { { k = "dmg", v = 300, cd = 90 } })
	eq(entries({ [1] = { e = { E({ effect = 10, pts = 800, lo = 640, hi = 960 }) } } }, { kind = "use", spell = 1, cd = 480 }), { { k = "heal", v = 800, cd = 480 } })
end)

test("absorb: heal at 0.7", function()
	eq(entries({ [1] = { e = { E({ aura = 69, pts = 500 }) }, dur = 15 } }, { kind = "use", spell = 1, cd = 300 }), { { k = "heal", v = 500, cd = 300, c = 0.7 } })
end)

test("damage shield on equip", function()
	eq(entries({ [1] = { e = { E({ aura = 15, pts = 3 }) } } }, { kind = "equip", spell = 1 }), { { k = "dmg", v = 3, pct = 100, on = "taken" } })
end)

test("extra attacks", function()
	eq(entries({ [1] = { e = { E({ effect = 19, pts = 1 }) } } }, { kind = "proc", spell = 1 }), { { k = "xatk", v = 1, ppm = 1, c = 0.5 } })
end)

test("mana return; rage goes to AI", function()
	eq(entries({ [1] = { e = { E({ effect = 30, pts = 120, misc = 0 }) } } }, { kind = "proc", spell = 1 }), { { k = "mana", v = 120, ppm = 1, c = 0.5 } })
	eq(run({ [1] = { e = { E({ effect = 30, pts = 10, misc = 1 }) } } }, { kind = "proc", spell = 1 }).ai, "energize power 1")
end)

test("equip spell damage and other auras build-data counts are stats already; on a set bonus they become entries", function()
	local res = run({ [1] = { e = { E({ aura = 13, misc = 4, pts = 20 }), E({ aura = 99, pts = 30 }) } } }, { kind = "equip", spell = 1 })
	eq(#res.entries, 0)
	eq(res.leaves[1].class, "stat")
	eq(entries({ [1] = { e = { E({ aura = 13, misc = 4, pts = 20 }), E({ aura = 99, pts = 30 }), E({ aura = 52, pts = 1 }) } } }, { kind = "set", spell = 1, at = 2 }),
		{ { k = "stat", s = "sp_fire", v = 20, up = 1 }, { k = "stat", s = "ap", v = 30, up = 1 }, { k = "stat", s = "crit", v = 14, up = 1 } })
end)

test("combat rating aura (189): a stat already, on a set bonus its points as written; an unknown mask goes to AI", function()
	local crit = { [1] = { e = { E({ aura = 189, misc = 1792, pts = 14 }) } } }
	eq(run(crit, { kind = "equip", spell = 1 }).leaves[1].class, "stat")
	eq(entries({ [1] = { e = { E({ aura = 189, misc = 224, pts = 5 }) } } }, { kind = "set", spell = 1, at = 2 }), { { k = "stat", s = "hit", v = 5, up = 1 } })
	eq(run({ [1] = { e = { E({ aura = 189, misc = 1, pts = 5 }) } } }, { kind = "equip", spell = 1 }).ai, "equip aura 189")
end)

test("a stat for one kind of area is no stat; movement speed there still goes to AI", function()
	local text = "In a Forest or Grassland area, Spirit increased by $w1."
	local res = run({ [1] = { auraDesc = text, e = { E({ aura = 29, misc = 4, pts = 16 }), E({ aura = 85, pts = 9 }) } } }, { kind = "equip", spell = 1 })
	eq(#res.entries, 0)
	eq({ res.leaves[1].class, res.leaves[2].class }, { "zero", "zero" })
	eq(run({ [1] = { auraDesc = text, e = { E({ aura = 129, pts = 5 }) } } }, { kind = "equip", spell = 1 }).ai, "equip aura 129")
end)

test("hit for the off hand alone is an entry, not a stat of the item", function()
	eq(entries({ [1] = { inv = 1 << 22, e = { E({ aura = 54, pts = 2 }) } } }, { kind = "equip", spell = 1 }), { { k = "stat", s = "hit", v = 20, up = 1 } })
end)

test("stat versus creature types: one entry per type", function()
	eq(entries({ [1] = { e = { E({ aura = 102, misc = 36, pts = 150 }), E({ aura = 131, misc = 64, pts = 15 }) } } }, { kind = "equip", spell = 1 }), {
		{ k = "stat", s = "ap", v = 150, up = 1, cond = "demon" }, { k = "stat", s = "ap", v = 150, up = 1, cond = "undead" },
		{ k = "stat", s = "rap", v = 15, up = 1, cond = "humanoid" } })
end)

test("weapon skill; profession skill is zero", function()
	eq(entries({ [1] = { e = { E({ aura = 30, misc = 173, pts = 1 }) } } }, { kind = "set", spell = 1, at = 5 }), { { k = "skill", sub = 15, v = 1, up = 1 } })
	eq(run({ [1] = { e = { E({ aura = 30, misc = 393, pts = 5 }) } } }, { kind = "equip", spell = 1 }).zero, { "profession skill 393" })
end)

test("form-only and weapon-type conditions", function()
	eq(entries({ [1] = { e = { E({ aura = 99, pts = 60 }) }, dur = 10, form = 1 } }, { kind = "use", spell = 1, cd = 60 }), { { k = "stat", s = "ap", v = 60, dur = 10, cd = 60, cond = "form" } })
	eq(entries({ [1] = { e = { E({ effect = 2, pts = 40 }) }, sub = 1 << 15 } }, { kind = "proc", spell = 1 }), { { k = "dmg", v = 40, ppm = 1, sub = 15, c = 0.5 } })
end)

test("proc only against a creature type", function()
	eq(entries({ [1] = { e = { E({ effect = 2, pts = 40 }) }, creature = 32 } }, { kind = "proc", spell = 1 }), { { k = "dmg", v = 40, ppm = 1, cond = "undead", c = 0.5 } })
end)

test("rates: ppm from SpellProcsPerMinute, 'times as likely', recovery, always-proc", function()
	local base = { [2] = { e = { E({ effect = 2, pts = 10 }) } } }
	local function with(aura, extra, desc)
		local s = { [1] = { e = { E({ aura = 42, trigger = 2 }), extra }, aura = aura, desc = desc }, [2] = base[2] }
		return run(s, { kind = "equip", spell = 1 })
	end
	eq(with({ SpellProcsPerMinuteID = 7, ProcChance = 100, ProcTypeMask_0 = 4 }).entries, { { k = "dmg", v = 10, ppm = 2, c = 0.9 } })
	local hoj = with({ ProcChance = 3, ProcTypeMask_0 = 0x14 }, E({ aura = 4, pts = 3 }), "1% chance. Dwarves are 3 times as likely to activate this effect.")
	eq(hoj.entries, { { k = "dmg", v = 10, pct = 1, on = "melee", c = 0.7 } })
	eq(hoj.leaves[2].class, "marker")
	eq(with({ ProcChance = 100, ProcTypeMask_0 = 4, ProcCategoryRecovery = 30000 }).entries, { { k = "dmg", v = 10, pct = 100, cd = 30, on = "melee", c = 0.9 } })
	eq(with({ ProcChance = 101, ProcTypeMask_0 = 4 }, nil, "Adds 4 Fire damage to your weapon attack.").entries, { { k = "dmg", v = 10, pct = 100, on = "melee", c = 0.8 } })
	eq(with({ ProcChance = 100, ProcTypeMask_0 = 4 }, nil, "Chance to strike your target.").ai, "always-proc, trigger unclear")
	eq(with({ ProcChance = 0, ProcTypeMask_0 = 4 }).ai, "proc without a chance")
end)

test("trigger class priority", function()
	eq(F.onOf(0x14), "melee")
	eq(F.onOf(0x40 + 0x10000), "ranged")
	eq(F.onOf(0x10000), "spell")
	eq(F.onOf(0x4000), "heal")
	eq(F.onOf(0x20000), "taken")
	eq(F.onOf(0x2), nil)
end)

test("text 'from behind': cond behind, c - 0.1", function()
	local spells = {
		[1] = { e = { E({ aura = 42, trigger = 2 }) }, aura = { ProcChance = 5, ProcTypeMask_0 = 4 }, desc = "A 5% chance when striking from behind to cause a bleed." },
		[2] = { e = { E({ aura = 3, pts = 15, period = 1 }) }, dur = 5 },
	}
	eq(entries(spells, { kind = "set", spell = 1, at = 4 }), { { k = "dmg", v = 75, pct = 5, on = "melee", cond = "behind", c = 0.8 } })
end)

test("timer trigger (aura 23): cd = period", function()
	local spells = { [1] = { e = { E({ aura = 23, trigger = 2, period = 10 }) } }, [2] = { e = { E({ effect = 10, pts = 50 }) } } }
	eq(entries(spells, { kind = "equip", spell = 1 }), { { k = "heal", v = 50, cd = 10 } })
end)

test("zero-value classes", function()
	eq(run({ [1] = { e = { E({ aura = 22, misc = 4, pts = 10 }) } } }, { kind = "equip", spell = 1 }).zero, { "resistance" })
	eq(run({ [1] = { e = { E({ effect = 24 }) } } }, { kind = "use", spell = 1, cd = 60 }).zero, { "non-combat effect 24" })
	eq(run({ [1] = { e = { E({ aura = 4 }) } } }, { kind = "equip", spell = 1 }).zero, { "dummy without tooltip text" })
end)

test("AI classes keep a reason", function()
	eq(run({ [1] = { e = { E({ aura = 107, pts = 5 }) } } }, { kind = "set", spell = 1, at = 2 }).ai, "class-spell modifier (aura 107)")
	eq(run({ [1] = { e = { E({ aura = 4 }) }, desc = "Increases the effects of potions." } }, { kind = "equip", spell = 1 }).ai, "dummy aura only")
	eq(run({ [1] = { e = { E({ aura = 12, target = 6 }) }, dur = 3 } }, { kind = "proc", spell = 1 }).ai, "crowd control or debuff (aura 12)")
	eq(run({ [1] = { e = { E({ effect = 28 }) } } }, { kind = "use", spell = 1, cd = 600 }).ai, "summon (effect 28)")
	local unknown = run({ [1] = { e = { E({ aura = 999 }) } } }, { kind = "equip", spell = 1 })
	eq(unknown.unknown, { "equip aura 999" })
end)

test("a source with a valued and an AI leaf keeps both: entries and a reason", function()
	local res = run({ [1] = { e = { E({ effect = 2, pts = 30 }), E({ aura = 12, target = 6 }) }, dur = 3 } }, { kind = "proc", spell = 1 })
	eq(res.entries, { { k = "dmg", v = 30, ppm = 1, c = 0.5 } })
	eq(res.ai, "crowd control or debuff (aura 12)")
end)

test("overrides: ppm replaces the rate, c from the override", function()
	eq(entries({ [1] = { e = { E({ effect = 2, pts = 49 }) } } }, { kind = "proc", spell = 1 }, { ppm = 2.5, c = 1 }), { { k = "dmg", v = 49, ppm = 2.5 } })
	local spells = { [1] = { e = { E({ aura = 42, trigger = 2 }) }, aura = { ProcChance = 5, ProcTypeMask_0 = 4 } }, [2] = { e = { E({ effect = 2, pts = 10 }) } } }
	eq(entries(spells, { kind = "equip", spell = 1 }, { ppm = 3 }), { { k = "dmg", v = 10, ppm = 3, c = 0.9 } })
end)

-- Trigger walk -------------------------------------------------------------------------------------------------------

test("trigger walk follows two levels, then stops", function()
	local spells = {
		[1] = { e = { E({ aura = 42, trigger = 2 }) }, aura = { ProcChance = 10, ProcTypeMask_0 = 4 } },
		[2] = { e = { E({ effect = 64, aura = 0, trigger = 3 }) } },
		[3] = { e = { E({ effect = 64, aura = 0, trigger = 4 }) } },
		[4] = { e = { E({ effect = 2, pts = 99 }) } },
	}
	local leaves = P.leaves(fixture(spells), { kind = "equip", spell = 1 })
	eq(#leaves, 1)
	eq({ leaves[1].spell, leaves[1].depth, leaves[1].e.effect, leaves[1].via.spell }, { 3, 2, 64, 1 })
	spells[2].e[1].trigger = 4
	leaves = P.leaves(fixture(spells), { kind = "equip", spell = 1 })
	eq({ leaves[1].spell, leaves[1].e.effect, leaves[1].e.pts }, { 4, 2, 99 })
end)

test("a proc aura inside an on-use buff goes to AI", function()
	local spells = { [1] = { e = { E({ aura = 42, trigger = 2 }) }, dur = 20 }, [2] = { e = { E({ effect = 2, pts = 10 }) } } }
	eq(run(spells, { kind = "use", spell = 1, cd = 120 }).ai, "proc aura inside a use effect")
end)

-- Sets ----------------------------------------------------------------------------------------------------------------

test("set sources sorted by threshold then spell; size counts the item slots", function()
	local db = fixture({}, {}, { [5] = { items = { 11, 12, 13 }, spells = { { SpellID = 9, Threshold = 3 }, { SpellID = 8, Threshold = 2 }, { SpellID = 7, Threshold = 3 } } } })
	local got = {}
	for _, s in ipairs(P.setSources(db, 5)) do got[#got + 1] = s.at .. ":" .. s.spell end
	eq(got, { "2:8", "3:7", "3:9" })
	eq(P.setSize(db, 5), 3)
end)

test("item sources: use cooldown is the largest of the item and spell cooldowns; learn rows are skipped", function()
	local db = fixture({ [1] = { e = {}, cd = 60000 }, [2] = { e = {} } }, { [100] = {
		{ TriggerType = 0, SpellID = 1, CoolDownMSec = 120000, CategoryCoolDownMSec = 20000 }, { TriggerType = 6, SpellID = 2 }, { TriggerType = 1, SpellID = 2 } } })
	local got = P.itemSources(db, 100)
	eq(#got, 2)
	eq({ got[1].kind, got[1].cd, got[2].kind }, { "use", 120, "equip" })
end)

-- Stat types ----------------------------------------------------------------------------------------------------------

test("unmapped Forever stat types: creature AP and spell damage, weapon skill, profession zero (112; fishing 117 is ignored by build-data), unknown to AI", function()
	local row = { StatModifier_bonusStat_0 = 128, StatModifier_bonusStat_1 = 135, StatModifier_bonusStat_2 = 96, StatModifier_bonusStat_3 = 112, StatModifier_bonusStat_4 = 124, StatModifier_bonusStat_5 = 3 }
	local amounts = { [0] = 150, 85, 1, 5, 9, 20 }
	local res = F.statTypes(row, function(i) return amounts[i] end)
	eq(res.entries, {
		{ k = "stat", s = "ap", v = 150, up = 1, cond = "undead" }, { k = "stat", s = "rap", v = 150, up = 1, cond = "undead" },
		{ k = "stat", s = "sp", v = 85, up = 1, cond = "demon", c = 0.8 }, { k = "skill", sub = 15, v = 1, up = 1, c = 0.5 } })
	eq(res.zero, { "stat type 112" })
	eq(res.ai, { { type = 124, v = 9, reason = "unproven stat type 124" } })
end)

-- Points: the extraction fix ------------------------------------------------------------------------------------------

test("Forever points: mean plus Variance range (Obsidian Armor 800 -> 600 to 1000)", function()
	eq({ T.forever({ EffectBasePointsF = 800, Variance = 0.5 }) }, { 800, 600, 1000 })
	eq({ T.forever({ EffectBasePointsF = 33, Variance = 0 }) }, { 33, 33, 33 })
end)

test("Era points: BasePoints + 1..DieSides (Obsidian Armor 599 + d401, Mana Spring 26 + d1)", function()
	eq({ T.era({ EffectBasePoints = 599, EffectDieSides = 401 }) }, { 800, 600, 1000 })
	eq({ T.era({ EffectBasePoints = 26, EffectDieSides = 1 }) }, { 27, 27, 27 })
	eq({ T.era({ EffectBasePoints = -31, EffectDieSides = 1 }) }, { -30, -30, -30 })
end)

-- Description resolver ------------------------------------------------------------------------------------------------

test("resolver tokens", function()
	local db = fixture({
		[1] = { e = { E({ aura = 69, pts = 800, lo = 600, hi = 1000 }), E({ aura = 3, pts = 15, period = 1 }) }, dur = 6, aura = { ProcChance = 3, CumulativeAura = 5, ProcCategoryRecovery = 45000 } },
		[2] = { e = { E({ aura = 35, pts = 33, period = 2 }) }, desc = "Restores $s1 mana." },
	})
	local u = { n = 0 }
	eq(P.resolve(db, 1, "absorbs $s1, mean $m1, $o2 over $d, every $t2 sec, $h%, ${$h/3}%, $2s1 from 2, x$u, $/10;s1, cd $proccooldown, $lcharge:charges;.", u),
		"absorbs 600 to 1000, mean 800, 90 over 6 sec, every 1 sec, 3%, 1%, 33 from 2, x5, 80, cd 45, charges.")
	eq(u.n, 0)
	eq(P.resolve(db, 1, "$@spelldesc2 within $a1 yards", u), "Restores 33 mana. within $a1 yards")
	eq(u.n, 1)
end)

-- Determinism ---------------------------------------------------------------------------------------------------------

test("same fixture -> same entries", function()
	local spells = { [1] = { e = { E({ aura = 29, misc = -1, pts = 5 }) }, dur = 20 } }
	eq(show(entries(spells, { kind = "use", spell = 1, cd = 60 })), show(entries(spells, { kind = "use", spell = 1, cd = 60 })))
end)

-- Golden data (plan 8.1, hand-checked against the hotfix tables 2026-11-20) ------------------------------------------

local HF, WAGO = arg[1] or os.getenv("FX_HOTFIX"), arg[2] or os.getenv("FX_WAGO")
if not HF or not WAGO or not io.open(HF .. "/SpellEffect.csv") then
	io.write("golden data skipped: pass <wago-hotfix dir> <wago dir> (or FX_HOTFIX / FX_WAGO)\n")
else
	local D = T.load(HF, WAGO)
	local ns = {}
	assert(loadfile(here .. "/../../GearHerald/Data/Items.lua"))("GearHerald", ns)

	local function item(id)
		local it = ns.Items[id]
		local db = it and it.era and D.era or D.hf
		local list, ai, texts = {}, {}, {}
		for _, src in ipairs(P.itemSources(db, id)) do
			local res = F.source({ db = db, src = src })
			for _, e in ipairs(res.entries) do list[#list + 1] = e end
			if res.ai then ai[#ai + 1] = "s" .. src.spell .. ": " .. res.ai end
			texts[src.spell] = P.text(db, src.spell)
		end
		local row = not (it and it.era) and D.hf.sparse[id]
		if row then
			local st = F.statTypes(row, F.amount(row, D.rpp))
			for _, e in ipairs(st.entries) do list[#list + 1] = e end
		end
		return list, ai, texts
	end

	local function set(id)
		local out = {}
		for _, src in ipairs(P.setSources(D.hf, id)) do
			local res = F.source({ db = D.hf, src = src })
			if #res.entries > 0 then
				local tier = { at = src.at }
				for _, e in ipairs(res.entries) do tier[#tier + 1] = e end
				out[#out + 1] = tier
			end
		end
		return out
	end

	test("golden: Wolfsbane 267369", function() eq(item(267369), { { k = "dmg", v = 49, ppm = 1, c = 0.4 } }) end)
	test("golden: Hand of Justice 11815", function() eq(item(11815), { { k = "xatk", v = 1, pct = 1, on = "melee", c = 0.7 } }) end)
	test("golden: Flurry Axe 871", function() eq(item(871), { { k = "xatk", v = 1, ppm = 1, c = 0.5 } }) end)
	test("golden: Destiny 647", function() eq(item(647), { { k = "stat", s = "str", v = 200, dur = 12, ppm = 1, c = 0.5 } }) end)
	test("golden: Shadowfang 1482", function() eq(item(1482), { { k = "dmg", v = 42, ppm = 1, c = 0.5 } }) end)
	test("golden: Earthstrike 21180", function()
		eq(item(21180), { { k = "stat", s = "ap", v = 280, dur = 20, cd = 120 }, { k = "stat", s = "rap", v = 280, dur = 20, cd = 120 } })
	end)
	test("golden: Blackhand's Breadth 13965 (crit is a stat; the target mark goes to AI)", function()
		local list, ai = item(13965)
		eq(list, {})
		eq(ai, { "s1318944: aura 306" })
	end)
	test("golden: Mark of the Champion 23206 / 23207", function()
		eq(item(23206), {
			{ k = "stat", s = "ap", v = 150, up = 1, cond = "demon" }, { k = "stat", s = "rap", v = 150, up = 1, cond = "demon" },
			{ k = "stat", s = "ap", v = 150, up = 1, cond = "undead" }, { k = "stat", s = "rap", v = 150, up = 1, cond = "undead" } })
		eq(item(23207), { { k = "stat", s = "sp", v = 85, up = 1, cond = "demon", c = 0.8 }, { k = "stat", s = "sp", v = 85, up = 1, cond = "undead" } })
	end)
	test("golden: Lifestone 833 (hp5 is a stat; the heal rolls 640 to 960, mean 800)", function()
		local list, _, texts = item(833)
		eq(list, { { k = "heal", v = 800, cd = 480 } })
		eq(texts[17712]:match("Restores ([%d ]+to [%d]+) Health"), "640 to 960")
	end)
	test("golden: Defias Leather set 161", function()
		eq(P.setSize(D.hf, 161), 5)
		eq(set(161), {
			{ at = 3, { k = "stat", s = "ap", v = 15, up = 1, cond = "humanoid" }, { k = "stat", s = "rap", v = 15, up = 1, cond = "humanoid" } },
			{ at = 4, { k = "dmg", v = 75, pct = 5, on = "melee", cond = "behind", c = 0.8 } },
			{ at = 5, { k = "skill", sub = 15, v = 1, up = 1 } } })
	end)
	test("extraction: Obsidian Armor (Thick Obsidian Breastplate 235040) shows the 600 to 1000 roll, not 800", function()
		local _, ai, texts = item(235040)
		eq(ai, { "s1215508: dummy aura only" })
		assert(texts[1215508]:find("absorbs 600 to 1000 of that school", 1, true), texts[1215508])
	end)
	test("extraction: Enamored Water Spirit 20503 reads Forever's Mana Spring, 33 mana every 2 sec (Era: 27)", function()
		local _, ai, texts = item(20503)
		eq(ai, { "s24854: summon (effect 28)" })
		assert(texts[24854]:find("restoring 33 Mana every 2 sec", 1, true), texts[24854])
		assert(P.text(D.era, 24854):find("restores 27 mana every 2 seconds", 1, true))
	end)
end

io.write(string.format("tools/fx spec: %d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end
