-- Effects: Data/Effects.lua entries to EP (plan db_fx 5.3-5.5, goldens 8.2), set marginal, caps, Why fx rows,
-- school spell damage, no-data fallback: lua tests/fx_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", {})
local ns = W.ns
local Score = ns.Score

local function near(a, b, eps) return math.abs(a - b) < (eps or 1e-9) end
local function build(class, spec, level, equipped, totals) return Score.Build({ class = class, spec = spec, level = level, equipped = equipped or {}, totals = totals or {} }) end
local function fx(item, st, slot) return (Score.Fx(item, st, slot)) end
local function trinket(id, stats) return { itemID = id, slot = 12, cls = 4, sub = 0, stats = stats or {} } end

-- No Effects.lua: nothing changes, the data's own fx flag still makes the note.
local plain = { itemID = 1, slot = 5, cls = 4, sub = 2, fx = true, stats = { agi = 10 } }
local st = build("ROGUE", "combat", 60)
assert(ns.Effects == nil and fx(plain, st, 5) == 0 and select(2, Score.Fx(plain, st, 5))[1] == nil)
assert(Score.Value(plain, st, 5) == 10 and Score.Judge(plain, st).reason == "effects" and Score.Why(plain, st, 5).notes.effects)
assert(#Score.Why(plain, st, 5).fx == 0 and Score.Why(plain, st, 5).fxCapped == false)

ns.Effects = {
	[21180] = { { k = "stat", s = "ap", v = 280, dur = 20, cd = 120, n = "Earthstrike" }, { k = "stat", s = "rap", v = 280, dur = 20, cd = 120, n = "Earthstrike" } },
	[647] = { { k = "stat", s = "str", v = 200, dur = 12, ppm = 1, c = 0.5, n = "Destiny" } },
	[267369] = { { k = "dmg", v = 49, ppm = 1, c = 0.4, n = "Blazewind Blast" } },
	[11815] = { { k = "xatk", v = 1, pct = 1, on = "melee", c = 0.7, n = "Hand of Justice" } },
	[871] = { { k = "xatk", v = 1, ppm = 1, c = 0.5, n = "Flurry Axe" } },
	[900] = { { k = "ep", v = 40, n = "Big estimate", est = true } },
}
ns.SetEffects = {
	[161] = { n = 5,
		{ at = 3, { k = "stat", s = "ap", v = 15, up = 1, cond = "humanoid", n = "Set (3): Defias Edge" }, { k = "stat", s = "rap", v = 15, up = 1, cond = "humanoid", n = "Set (3): Defias Edge" } },
		{ at = 4, { k = "dmg", v = 75, pct = 5, on = "melee", cond = "behind", c = 0.8, n = "Set (4): Devious Strike" } },
		{ at = 5, { k = "skill", sub = 15, v = 1, up = 1, n = "Set (5): Dagger Skill" } },
	},
	[200] = { n = 2, { at = 2, { k = "ep", v = 6, n = "Set (2): Other" } } },
}
ns.FxLeft = {}

-- Goldens (8.2), level 60.
local arms = build("WARRIOR", "arms", 60)
assert(near(fx(trinket(21180), arms, 13), 21, 0.01), "Earthstrike, Arms")
local destiny = { itemID = 647, slot = 17, cls = 2, sub = 8, stats = { str = 10 }, dps = 53.89, spd = 3.6 }
assert(near(fx(destiny, arms, 16), 27.19, 0.01), "Destiny, Arms")
local ret = build("PALADIN", "ret", 60)
local wolfsbane = { itemID = 267369, slot = 17, cls = 2, sub = 5, stats = {}, dps = 40, spd = 3.4 }
assert(near(fx(wolfsbane, ret, 16), 3.00, 0.01), "Wolfsbane, Retribution")
local mh50 = { slot = 17, cls = 2, sub = 5, stats = {}, dps = 50, spd = 3.4 }
assert(near(fx(trinket(11815), build("PALADIN", "ret", 60, { [16] = mh50 }), 13), 2.90, 0.01), "Hand of Justice, Retribution")
local axe = { itemID = 871, slot = 13, cls = 2, sub = 0, stats = {}, dps = 40, spd = 1.5 }
assert(near(fx(axe, build("ROGUE", "combat", 60), 16), 5.78, 0.01), "Flurry Axe in the main hand, Combat")
local sword2 = { slot = 13, cls = 2, sub = 7, stats = {}, dps = 30, spd = 2.0 }
local function defias(id, slot) return { itemID = id, slot = slot, cls = 4, sub = 2, set = 161, stats = { agi = 10 } } end
local three = { [16] = sword2, [1] = defias(1, 1), [3] = defias(3, 3), [5] = defias(5, 5) }
assert(near(fx(defias(7, 7), build("ROGUE", "combat", 60, three), 7), 8.45, 0.01), "Defias 3 -> 4, Combat")
local two = { [16] = sword2, [1] = defias(1, 1), [3] = defias(3, 3) }
assert(near(fx(defias(7, 7), build("ROGUE", "combat", 60, two), 7), 2.89, 0.01), "Defias 2 -> 3, Combat (rap unweighted)")
assert(fx(trinket(11815), ret, 13) == 0, "Hand of Justice, no main hand")
local total, rows = Score.Fx(trinket(900), build("WARRIOR", "arms", 30), 13)
assert(near(total, 18, 0.01) and near(rows[1].value, 18, 0.01) and rows[1].est, "cap: no stats, level 30, sum 40")

-- Rows: label, kind, unit, amount, stat, confidence; value descending, zero rows dropped.
total, rows = Score.Fx(trinket(21180), arms, 13)
assert(#rows == 1 and rows[1].label == "Earthstrike" and rows[1].unit == "stat" and rows[1].stat == "ap" and near(rows[1].amount, 280 / 6) and rows[1].c == 1)
total, rows = Score.Fx(wolfsbane, ret, 16)
assert(rows[1].unit == "dps" and near(rows[1].amount, 49 / 60) and rows[1].c == 0.4 and rows[1].kind == "dmg")

-- Every kind and rate, against the formulas with this spec's weights; the cap is lifted until the cap checks.
local F = ns.Fx
local floor = F.FLOOR
F.FLOOR = 1000
local function one(entry, item, s, slot)
	ns.Effects[5000] = { entry }
	item.itemID = 5000
	return fx(item, s, slot)
end
local mh = { slot = 13, cls = 2, sub = 15, stats = {}, dps = 40, spd = 2.0 }
local combat = build("ROGUE", "combat", 60, { [16] = mh })
local events = 60 / 2.0 * F.HITS.melee
local dpsEP = F.AP_PER_DPS * 0.55
assert(near(one({ k = "stat", s = "agi", v = 100, up = 1 }, trinket(), combat, 13), 100), "stat, passive")
assert(near(one({ k = "stat", s = "agi", v = 100, dur = 10, cd = 60 }, trinket(), combat, 13), 100 * 10 / 60), "stat, on use")
assert(near(one({ k = "stat", s = "agi", v = 100, dur = 10, ppm = 2 }, trinket(), combat, 13), 100 * (1 - math.exp(-2 * 10 / 60))), "stat, ppm")
assert(near(one({ k = "stat", s = "agi", v = 100, dur = 10, pct = 5 }, trinket(), combat, 13), 100 * (1 - math.exp(-0.05 * events * 10 / 60))), "stat, pct on melee")
assert(one({ k = "stat", s = "agi", v = 100, ppm = 2 }, trinket(), combat, 13) == 0, "stat proc without a duration")
assert(near(one({ k = "dmg", v = 120, cd = 60 }, trinket(), combat, 13), 2 * dpsEP), "dmg, on use")
assert(near(one({ k = "dmg", v = 60, pct = 10 }, trinket(), combat, 13), 60 * 0.1 * events / 60 * dpsEP), "dmg, pct")
assert(near(one({ k = "xatk", v = 1, ppm = 2 }, trinket(), combat, 13), 2 * 80 / 60 * dpsEP), "xatk off the worn main hand")
assert(near(one({ k = "heal", v = 60, ppm = 1 }, trinket(), arms, 13), 1 * F.STA_PER_HPS * 0.1), "heal: HPS as stamina")
local holy = build("PALADIN", "holy", 60)
assert(near(one({ k = "mana", v = 120, ppm = 1 }, trinket(), holy, 13), 10 * 0.5), "mana, ppm: mp5 × w.mp5")
assert(near(one({ k = "mana", v = 300, cd = 300 }, trinket(), holy, 13), 5 * 0.5), "mana, on use")
assert(near(one({ k = "heal", v = 600, cd = 60 }, trinket(), holy, 13), 10 * F.STA_PER_HPS * 0.1), "heal, healer")
assert(one({ k = "dmg", v = 600, cd = 60 }, trinket(), holy, 13) == 0, "healers count no damage")
assert(near(one({ k = "dmg", v = 35, pct = 10, on = "spell" }, trinket(), build("MAGE", "fire", 60), 13), 35 * 0.1 * F.CASTS.caster / 60 * F.SP_PER_DPS), "on spell cast")
assert(near(one({ k = "heal", v = 60, pct = 10, on = "heal" }, trinket(), holy, 13), 60 * 0.1 * F.CASTS.healer / 60 * F.STA_PER_HPS * 0.1), "on heal")
assert(one({ k = "dmg", v = 60, pct = 10, on = "heal" }, trinket(), combat, 13) == 0, "no heals cast by a rogue")
local tank = build("WARRIOR", "prot", 60, { [16] = mh })
assert(near(one({ k = "dmg", v = 20, pct = 100, on = "taken" }, trinket(), tank, 13), 20 * F.TAKEN.tank / 60 * F.AP_PER_DPS * 0.6 / 2), "damage shield, tank dpsEP from str")
local bow = { slot = 15, cls = 2, sub = 2, stats = {}, dps = 30, spd = 3.0 }
local bm = build("HUNTER", "bm", 60, { [18] = bow })
assert(near(one({ k = "dmg", v = 60, pct = 10, on = "ranged" }, trinket(), bm, 13), 60 * 0.1 * 20 * F.RANGED_SHOTS / 60 * F.AP_PER_DPS * 0.3), "on ranged, ranged dpsEP from rap")
assert(one({ k = "dmg", v = 60, pct = 10, on = "ranged" }, trinket(), combat, 13) == 0, "ranged procs only for the ranged role")
local hit = { k = "dmg", v = 60, pct = 10, on = "hit" }
assert(near(one(hit, trinket(), bm, 13), 60 * 0.1 * (20 * F.RANGED_SHOTS + 25 * F.HITS.ranged * 0.1) / 60 * F.AP_PER_DPS * 0.3), "on hit: shots plus unarmed swings")
assert(near(one(hit, trinket(), build("ROGUE", "combat", 60), 13), 60 * 0.1 * 25 * F.HITS.melee / 60 * dpsEP), "on hit: no weapon worn swings an average 2.4 one")
local bmMh = build("HUNTER", "bm", 60, { [16] = mh, [18] = bow })
assert(near(one(hit, trinket(), bmMh, 13), 60 * 0.1 * (20 * F.RANGED_SHOTS + 30 * F.HITS.ranged * 0.1) / 60 * F.AP_PER_DPS * 0.3), "on hit: shots plus a tenth of the swings")
assert(near(one(hit, trinket(), combat, 13), 60 * 0.1 * events / 60 * dpsEP), "on hit: melee swings")
assert(near(one({ k = "dmg", v = 60, pct = 50, cd = 20, on = "hit" }, trinket(), combat, 13), 60 / (20 + 60 / (0.5 * events)) * dpsEP), "on hit: cooldown, then the trigger")
local procBow = { slot = 15, cls = 2, sub = 2, stats = {}, dps = 10, spd = 2.8 }
assert(one({ k = "dmg", v = 60, ppm = 2 }, procBow, combat, 18) == 0, "bow proc: a rogue never shoots it")
assert(one({ k = "dmg", v = 60, ppm = 2 }, procBow, build("HUNTER", "bm", 60), 18) > 0, "bow proc: a hunter does")
assert(one({ k = "dmg", v = 60, ppm = 2, on = "spell" }, trinket(), combat, 13) == 0, "spell PPM: a rogue casts none")
assert(near(one({ k = "dmg", v = 60, ppm = 2, on = "spell" }, trinket(), build("MAGE", "fire", 60), 13), 2 * F.SP_PER_DPS), "spell PPM: a caster")
for _, form in ipairs({ "feralcat", "feralbear" }) do
	assert(one({ k = "dmg", v = 60, ppm = 2, on = "spell" }, trinket(), build("DRUID", form, 60, { [16] = mh }), 13) == 0, form .. ": no spells in form")
end
assert(one({ k = "dmg", v = 60, ppm = 2, on = "spell" }, trinket(), build("DRUID", "balance", 60), 13) > 0, "balance casts")
assert(near(one({ k = "ep", v = 7 }, trinket(), combat, 13), 7), "ep")

-- Weapon skill and weapon-type gates: the main hand's subclass; leveling worth less than max.
assert(near(one({ k = "skill", sub = 15, v = 5, up = 1 }, trinket(), combat, 13), 5 * F.SKILL.max), "dagger skill, dagger in hand")
assert(one({ k = "skill", sub = 7, v = 5, up = 1 }, trinket(), combat, 13) == 0, "sword skill, dagger in hand")
assert(near(one({ k = "skill", sub = 15, v = 5, up = 1 }, trinket(), build("ROGUE", "combat", 30, { [16] = mh }), 13), 5 * F.SKILL.leveling))
assert(one({ k = "stat", s = "agi", v = 10, up = 1, sub = 7 }, trinket(), combat, 13) == 0, "needs a sword in hand")

-- A weapon carrying a proc counts its own swings; a 2H in the main hand leaves no off hand.
local fury = build("WARRIOR", "fury", 60, { [16] = mh, [17] = { slot = 13, cls = 2, sub = 7, stats = {}, dps = 30, spd = 1.5 } })
assert(near(one({ k = "dmg", v = 60, pct = 10 }, trinket(), fury, 13), 60 * 0.1 * (30 * F.HITS.melee + 40) / 60 * F.AP_PER_DPS * 0.45), "dual wield adds the off hand")
local oh = { slot = 13, cls = 2, sub = 7, stats = {}, dps = 30, spd = 1.5 }
assert(near(one({ k = "dmg", v = 60, pct = 10 }, oh, fury, 17), 60 * 0.1 * 40 / 60 * F.AP_PER_DPS * 0.45), "off-hand carrier: its own swings, no specials")
local big = { slot = 17, cls = 2, sub = 8, stats = {}, dps = 50, spd = 3.0 }
assert(near(one({ k = "dmg", v = 60, pct = 10 }, trinket(), build("WARRIOR", "fury", 60, { [16] = big }), 13), 60 * 0.1 * 20 * F.HITS.melee / 60 * F.AP_PER_DPS * 0.45))
assert(near(one({ k = "dmg", v = 60, pct = 10 }, big, fury, 16), 60 * 0.1 * 20 * F.HITS.melee / 60 * F.AP_PER_DPS * 0.45), "2H carrier: its own speed")
local low = build("ROGUE", "combat", 15, { [16] = mh })
assert(near(one({ k = "dmg", v = 60, pct = 10 }, trinket(), low, 13), 60 * 0.1 * events * 0.85 / 60 * F.AP_PER_DPS * low.w.ap), "LOW_HITS below 20")
assert(one({ k = "dmg", v = 60, pct = 10 }, trinket(), build("MAGE", "fire", 60, { [16] = mh }), 13) == 0, "casters make no melee events")

-- Conditions and confidence.
assert(near(one({ k = "stat", s = "agi", v = 10, up = 1, cond = "undead" }, trinket(), combat, 13), 10 * F.CREATURE.undead))
assert(one({ k = "stat", s = "agi", v = 10, up = 1, cond = "pvp" }, trinket(), combat, 13) == 0)
assert(one({ k = "stat", s = "agi", v = 10, up = 1, cond = "form" }, trinket(), combat, 13) == 0, "form: ferals only")
assert(near(one({ k = "stat", s = "agi", v = 10, up = 1, cond = "form" }, trinket(), build("DRUID", "feralcat", 60), 13), 10))
assert(near(one({ k = "stat", s = "agi", v = 10, up = 1, c = 0.6 }, trinket(), combat, 13), 10 * 0.8), "confidence 0.6 counts 80%")

-- AI estimates (by): class-qualified spec over bare spec over role; a pair runs on level from rl to 60; missing = 0.
local by = { ["ROGUE.combat"] = 2, combat = 3, melee = 4 }
assert(near(one({ k = "dmg", by = by, est = true }, trinket(), combat, 13), 2 * dpsEP))
by["ROGUE.combat"] = nil
assert(near(one({ k = "dmg", by = by }, trinket(), combat, 13), 3 * dpsEP))
by.combat = nil
assert(near(one({ k = "dmg", by = by }, trinket(), combat, 13), 4 * dpsEP))
assert(one({ k = "dmg", by = { caster = 9 } }, trinket(), combat, 13) == 0)
assert(near(one({ k = "ep", by = { melee = 6 } }, trinket(), combat, 13), 6))
local early = { itemID = 5000, slot = 12, cls = 4, sub = 0, rl = 20, stats = {} }
ns.Effects[5000] = { { k = "stat", s = "agi", by = { melee = { 10, 30 } } } }
local c40, c10 = build("ROGUE", "combat", 40), build("ROGUE", "combat", 10)
assert(near(fx(early, c40, 13), 20 * c40.w.agi) and near(fx(early, combat, 13), 30) and near(fx(early, c10, 13), 10 * c10.w.agi))

-- Proc rate: never above the trigger; a cooldown is waited out, then the trigger; a cooldown under 1 s is a client artefact (Sear, cd 0.01).
local fire = build("MAGE", "fire", 60)
assert(near(one({ k = "dmg", v = 7, pct = 100, cd = 0.01, on = "spell" }, trinket(), fire, 13), 7 * F.CASTS.caster / 60 * F.SP_PER_DPS), "Sear: casts, not 100 a second")
assert(near(one({ k = "dmg", v = 60, pct = 100, cd = 10 }, trinket(), combat, 13), 60 / (10 + 60 / events) * dpsEP), "cooldown caps a frequent trigger")
assert(near(one({ k = "dmg", v = 60, pct = 1, cd = 60 }, trinket(), combat, 13), 60 / (60 + 60 / (0.01 * events)) * dpsEP), "rare trigger: cooldown plus the wait")
assert(near(one({ k = "dmg", v = 60, pct = 15, cd = 20, on = "taken" }, trinket(), tank, 13), 60 / (20 + 60 / 4.5) * F.AP_PER_DPS * 0.6 / 2), "15% of 30 hits taken, cd 20: one per 20 + 60 / 4.5 s")
assert(near(one({ k = "mana", v = 28, pct = 100, cd = 0.01, on = "heal" }, trinket(), holy, 13), 28 * F.CASTS.healer / 60 * 5 * 0.5), "mana proc: same rate")
assert(near(one({ k = "stat", s = "agi", v = 100, dur = 10, pct = 1, cd = 60 }, trinket(), combat, 13), 100 * 10 / (60 + 60 / (0.01 * events))), "proc uptime waits out cd, then the trigger")

-- Trigger gating: no spell procs for warriors, rogues and hunters; no melee procs off a held item, a relic or a hunter's
-- off hand; being hit counts for tanks, for melee only solo, never for hunters or casters.
assert(one({ k = "dmg", v = 7, pct = 100, on = "spell" }, trinket(), combat, 13) == 0, "rogue: no spells")
assert(one({ k = "dmg", v = 7, pct = 100, on = "spell" }, trinket(), bm, 13) == 0, "hunter: no spells")
assert(one({ k = "dmg", v = 7, pct = 100, on = "spell" }, trinket(), arms, 13) == 0, "warrior: no spells")
assert(one({ k = "dmg", v = 7, pct = 100, on = "spell" }, trinket(), ret, 13) > 0, "ret casts")
local feralMh = build("DRUID", "feralcat", 60, { [16] = mh })
assert(one({ k = "dmg", v = 60, pct = 10 }, { slot = 23, cls = 4, sub = 0, stats = {} }, combat, 17) == 0, "held: never swings")
assert(one({ k = "dmg", v = 60, ppm = 1 }, { slot = 28, cls = 4, sub = 8, stats = {} }, feralMh, 18) == 0, "relic: never swings")
assert(one({ k = "dmg", v = 600, cd = 60 }, { slot = 23, cls = 4, sub = 0, stats = {} }, combat, 17) > 0, "held on-use still counts")
local hunterOh = { slot = 13, cls = 2, sub = 7, stats = {}, dps = 30, spd = 2 }
assert(one({ k = "dmg", v = 60, ppm = 2 }, hunterOh, build("HUNTER", "bm", 60, { [18] = bow }), 17) == 0, "hunter off hand: no melee procs")
assert(one({ k = "dmg", v = 60, ppm = 2 }, hunterOh, fury, 17) > 0, "fury off hand still procs")
local thorns = { k = "dmg", v = 80, pct = 100, on = "taken" }
assert(one(thorns, trinket(), bm, 13) == 0 and one(thorns, trinket(), fire, 13) == 0 and one(thorns, trinket(), holy, 13) == 0, "taken: not hunters, casters, healers")
assert(one(thorns, trinket(), combat, 13) == 0, "taken: melee in a group")
local soloRogue = Score.Build({ class = "ROGUE", spec = "combat", level = 30, solo = true, equipped = { [16] = mh }, totals = {} })
assert(near(one(thorns, trinket(), soloRogue, 13), 80 * F.TAKEN.melee / 60 * F.AP_PER_DPS * soloRogue.w.ap), "taken: solo melee")

F.FLOOR = floor

-- Capped stats: a hit proc on top of the item's own hit counts only up to the cap.
local capped = build("WARRIOR", "arms", 60, {}, { hit = 70 })
assert(near(one({ k = "stat", s = "hit", v = 20, up = 1 }, trinket(nil, { hit = 0 }), capped, 13), 10 * 1.1), "hit cap 80: 10 of 20 count")

-- Set marginal (5.4): below a threshold 0, crossing it the bonus, a same-set swap 0, breaking another set its bonus.
local rogue1 = build("ROGUE", "combat", 60, { [16] = sword2 })
assert(fx(defias(1, 1), rogue1, 1) == 0, "first piece, no 1-piece bonus")
local four = { [16] = sword2, [1] = defias(1, 1), [3] = defias(3, 3), [5] = defias(5, 5), [7] = defias(7, 7) }
local st4 = build("ROGUE", "combat", 60, four)
assert(st4.sets[161] == 4)
assert(near(Score.Value(defias(8, 7), st4, 7) - Score.Base(7, 7, st4), 0), "same-set swap nets 0")
assert(fx(defias(8, 8), st4, 8) == 0, "5th piece: dagger skill, a sword in hand")
local daggerFour = { [16] = mh, [1] = defias(1, 1), [3] = defias(3, 3), [5] = defias(5, 5), [7] = defias(7, 7) }
assert(near(fx(defias(9, 10), build("ROGUE", "combat", 60, daggerFour), 10), F.SKILL.max), "5th piece with a dagger")
local other = { itemID = 2001, slot = 9, cls = 4, sub = 2, set = 200, stats = { agi = 4 } }
local st2 = build("ROGUE", "combat", 60, { [9] = other, [10] = { itemID = 2002, slot = 10, cls = 4, sub = 2, set = 200, stats = {} } })
assert(near(st2.wornValue[9], 4 + 6), "the worn piece carries its set marginal")
local bracer = { itemID = 3000, slot = 9, cls = 4, sub = 2, stats = { agi = 4 } }
assert(near(Score.Value(bracer, st2, 9) - Score.Base(9, 9, st2), -6), "breaking a set subtracts its bonus")
local why = Score.Why(bracer, st2, 9)
assert(#why.fx == 1 and why.fx[1].label == "Set (2 of 2): Other" and near(why.fx[1].value, -6) and why.fx[1].set, "Why: replaced rows negative")
local live = { itemID = 2001, slot = 9, cls = 4, sub = 2, stats = {} }
ns.Items = { [2001] = { set = 200 }, [2002] = { set = 200 } }
assert(build("ROGUE", "combat", 60, { [9] = live, [10] = { itemID = 2002, slot = 10, stats = {} } }).sets[200] == 2, "live items find their set through itemID")
ns.Items = {}

-- Why: new rows positive, replaced rows negative, merged by label and stat; rows + fx sum to Value - Base.
local function sum(list)
	local t = 0
	for _, r in ipairs(list) do t = t + r.value end
	return t
end
local wornHoj = build("PALADIN", "ret", 60, { [16] = mh50, [13] = trinket(11815) })
why = Score.Why(trinket(21180), wornHoj, 13)
assert(#why.fx == 2 and why.fx[1].label == "Earthstrike" and why.fx[1].value > 0 and why.fx[2].label == "Hand of Justice" and near(why.fx[2].value, -2.9006, 0.01))
assert(near(sum(why.rows) + sum(why.fx), Score.Value(trinket(21180), wornHoj, 13) - Score.Base(12, 13, wornHoj)))
why = Score.Why(trinket(11815), wornHoj, 13)
assert(#why.fx == 0, "same effect in and out: merged to nothing")
why = Score.Why(trinket(900), build("WARRIOR", "arms", 30), 13)
assert(why.fxCapped == true and near(why.fx[1].value, 18, 0.01) and why.fx[1].est)

-- Without itemID: stat value only, the old flag for the note; FxLeft decides the note once Effects.lua is loaded.
local noId = { slot = 12, cls = 4, sub = 0, fx = true, stats = { agi = 5 } }
assert(Score.Value(noId, combat, 13) == 5 and fx(noId, combat, 13) == 0 and Score.Judge(noId, combat).reason == "effects")
local valued = { itemID = 11815, slot = 12, cls = 4, sub = 0, fx = true, stats = { agi = 5 } }
assert(Score.Judge(valued, combat).reason == nil and not Score.Why(valued, combat, 13).notes.effects, "fully valued: no note")
ns.FxLeft[11815] = true
assert(Score.Judge(valued, combat).reason == "effects" and Score.Why(valued, combat, 13).notes.effects)
ns.FxLeft[11815] = nil

-- One-school spell damage: w.sp × the spec's school share; Mage off-schools 0.15 below 40, 0 from 40.
local wand = { slot = 2, cls = 4, sub = 0, stats = { sp_fire = 10 } }
assert(Score.Value(wand, build("MAGE", "frost", 60), 2) == 0 and near(Score.Value(wand, build("MAGE", "fire", 60), 2), 10))
assert(near(Score.Value(wand, build("MAGE", "frost", 30), 2), 10 * 0.15 * build("MAGE", "frost", 30).w.sp))
assert(near(Score.Value({ slot = 2, cls = 4, sub = 0, stats = { sp_shadow = 10 } }, build("WARLOCK", "destro", 60), 2), 5 * build("WARLOCK", "destro", 60).w.sp))
assert(Score.Value({ slot = 2, cls = 4, sub = 0, stats = { sp_holy = 10 } }, build("ROGUE", "combat", 60), 2) == 0)
local r = Score.Why(wand, build("MAGE", "fire", 60), 2).rows[1]
assert(r.key == "sp_fire" and r.weight == 1 and r.value == 10, "Why shows the school under its own key")

-- Block value: the shield tanks weigh it.
assert(near(Score.Value({ slot = 14, cls = 4, sub = 6, stats = { blockvalue = 20 } }, build("WARRIOR", "prot", 60), 17), 3))

-- Generated data: Talisman of Ascendance averaged over its cooldown (overrides.lua), Swine Fists only against swine.
local data = {}
assert(loadfile(here .. "/../Data/Effects.lua"))("GearHerald", data)
local asc = data.Effects[22678]
assert(asc[1].s == "sp" and asc[1].by.caster == 25 and asc[2].s == "heal" and asc[2].by.healer == 56.25 and not asc[1].est)
assert(data.Effects[10760] == nil, "Swine Fists")

-- Client proc data (build-effects.lua): Gloves of Holy Might fire on any weapon hit, 15%, at most once in 20 s; a client
-- PPM row; a proc aura with a 0 mask keeps its AI estimate.
local gloves = data.Effects[867][1]
assert(gloves.on == "hit" and gloves.pct == 15 and gloves.cd == 20 and gloves.src == "client" and not gloves.ppm)
local smite = data.Effects[5028][1]
assert(smite.ppm == 2 and smite.on == "spell" and smite.src == "client")
local masked = data.Effects[228175][1]
assert(masked.est and masked.by and not masked.on and not masked.src)
ns.Effects[867] = data.Effects[867]
local item867 = { itemID = 867, slot = 10, cls = 4, sub = 2, stats = {} }
local _, r867 = Score.Fx(item867, build("HUNTER", "bm", 40, { [18] = bow }), 10)
assert(r867[1] and r867[1].value > 0, "867: a hunter's shots proc it")
_, r867 = Score.Fx(item867, build("WARRIOR", "fury", 40, { [16] = mh, [17] = oh }), 10)
assert(near(r867[1].amount, 112 / (20 + 60 / (0.15 * (30 * F.HITS.melee + 40)))), "867: Fury, 20 s cooldown then the next 15% hit")
_, r867 = Score.Fx(item867, build("HUNTER", "bm", 40, { [16] = mh, [18] = bow }), 10)
assert(near(r867[1].amount, 112 / (20 + 60 / (0.15 * (20 * F.RANGED_SHOTS + 30 * F.HITS.ranged * 0.1)))), "867: BM with a melee weapon, cooldown then shots and a tenth of the swings")
ns.Effects[5028] = data.Effects[5028]
local scepter = { itemID = 5028, slot = 23, cls = 4, sub = 0, stats = {} }
assert(fx(scepter, build("DRUID", "feralcat", 42), 17) == 0 and fx(scepter, build("DRUID", "balance", 42), 17) > 0, "5028: feral cat 0, balance casts")

-- Ranged-only hit the live harvest drops from Items.lua (Trueaim Gauntlets +3%): hunters only.
local trueaim = data.Effects[13255] and data.Effects[13255][1]
assert(trueaim and trueaim.s == "hit" and trueaim.by.ranged == 30 and not trueaim.by.melee and not trueaim.est, "13255: ranged hit")
ns.Effects[13255] = data.Effects[13255]
local item13255 = { itemID = 13255, slot = 10, cls = 4, sub = 3, stats = {} }
assert(fx(item13255, build("HUNTER", "bm", 60), 10) > 0 and fx(item13255, build("WARRIOR", "arms", 60), 10) == 0, "13255: BM yes, Arms no")

-- ProcChance 100 with a sub-second recovery and "chance" in the text is no every-cast proc: a wowsims rate where one
-- exists (Ignition 1.85), else 1.8 a minute (Blood Siphon). Only Sear ("Harmful spell casts sear") keeps every cast.
local ignition, siphon = data.Effects[11750][1], data.Effects[10844][1]
assert(ignition.ppm == 1.85 and ignition.on == "spell" and not ignition.pct, "11750: Ignition PPM")
assert(siphon.ppm == 1.8 and siphon.on == "spell" and not siphon.pct and siphon.c == 0.5, "10844: Blood Siphon PPM guess")
ns.Effects[11750] = data.Effects[11750]
local _, r11750 = Score.Fx({ itemID = 11750, slot = 17, cls = 2, sub = 10, stats = {}, dps = 34.14, spd = 2.9 }, build("MAGE", "fire", 60), 16)
assert(near(r11750[1].amount, 70 * 1.85 / 60), "11750: about 2.2 DPS, not 28")
for id, list in pairs(data.Effects) do
	for _, e in ipairs(list) do assert(not (e.pct == 100 and e.cd and e.cd < 1) or id == 273003, "every-cast proc with a sub-second recovery: " .. id) end
end

-- Felstriker: 3 s of 100% hit and crit at 0.5 a minute, from the client duration, not an AI flat crit.
local fel = data.Effects[12590]
assert(fel[1].s == "crit" and fel[1].ppm == 0.5 and fel[1].dur == 3 and not fel[1].est and fel[2].s == "hit" and fel[2].dur == 3, "12590: Felstriker proc")

-- Heart of Wyrmthalak: 1.95 a minute on melee and ranged hits for 140 Fire, not an AI 2.33 DPS.
local heart = data.Effects[22321][1]
assert(heart.k == "dmg" and heart.v == 140 and heart.ppm == 1.95 and heart.on == "hit" and not heart.est, "22321: Flame Lash")
ns.Effects[22321] = data.Effects[22321]
local _, r22321 = Score.Fx({ itemID = 22321, slot = 12, cls = 4, sub = 0, stats = {} }, build("WARRIOR", "fury", 60, { [16] = mh, [17] = oh }), 13)
assert(near(r22321[1].amount, 140 * 1.95 / 60), "22321: about 4.6 DPS")

io.stdout:write("fx_spec: all checks passed\n")
