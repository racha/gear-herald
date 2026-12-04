-- Effect corrections the client data cannot give (tools/fx/README.md). Applied after the formulas.
--   [itemID] = { ppm = n, why = "..." }                     proc rate of that item's procs
--   ["s" .. spellID] = { ppm = n, why = "..." }             proc rate of that spell wherever it appears (item id wins)
--   [itemID or "s" .. spellID] = { entries = { { k = ..., ... } }, why = "..." }   replace the entries of that source
-- Every row needs a why. A why that names an in-game measurement ("measured", "in-game") sets c = 1.
return {
	-- Talisman of Ascendance. The buff ends after 6 spells: casts carry 0..5 stacks, mean 2.5. At ns.Fx.CASTS (caster 24,
	-- healer 20 a minute) 6 casts take 15 s (caster) or 18 s (healer) of the 20 s, once a 60 s cooldown.
	s28200 = {
		why = "Stacking on-use averaged over its cooldown: 2.5 mean stacks x 40 damage (75 healing) x 15 s (18 s) / 60 s.",
		entries = {
			{ k = "stat", s = "sp", by = { caster = 25 }, c = 0.7, n = "Ascendance" },
			{ k = "stat", s = "heal", by = { healer = 56.25 }, c = 0.7, n = "Ascendance" },
		},
	},
	-- Swine Fists: "Spells and attacks against Swine deal ... Nature damage". Swine is a creature family, not a type the
	-- client tables gate, so the formula read it as every hit.
	s1293783 = { why = "Only against Swine (boars), a creature family too narrow to value.", entries = {} },
	-- Rates the client tables do not state (ProcChance 100 with no PPM row), from wowsims-forever's db.json procRate.
	s1300781 = { ppm = 1.85, why = "Kindling Stave (Ignition): 1.85 procs per minute on harmful casts (wowsims EV-0219); the client column reads 100." },
	s21978 = { ppm = 1.8, why = "Blade of Eternal Darkness (Engulfing Shadows): 1.8 procs per minute on harmful casts (wowsims EV-0025); the client column reads 100." },
	s27656 = { ppm = 1.95, why = "Heart of Wyrmthalak (Flame Lash): 1.95 procs per minute on melee and ranged hits (wowsims); the client column reads 100." },
	-- Felstriker: chance on hit (no client rate; wowsims 0.5 per minute), 3 s (SpellDuration) of 100% hit and crit. The crit
	-- part is what 100% adds over about 25% raid crit (75% x 14 rating), the hit part an 8% miss chance (80 rating, capped).
	-- ponytail: fixed base crit and miss; the real gain is 100% minus the wearer's own crit and hit.
	s16551 = {
		why = "100% hit and crit for 3 s at 0.5 procs per minute (wowsims db.json); the formula sends a 100% aura to AI.",
		entries = {
			{ k = "stat", s = "crit", v = 1050, ppm = 0.5, dur = 3, c = 0.9, n = "Felstriker" },
			{ k = "stat", s = "hit", v = 80, ppm = 0.5, dur = 3, c = 0.9, n = "Felstriker" },
		},
	},
}
