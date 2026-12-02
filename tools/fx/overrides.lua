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
}
