-- Gear Herald stat weights and stat rules, from docs/scoring-research.md (2026-11-19).
--   ns.Weights[CLASS][specKey] = { label, role = "melee"|"ranged"|"caster"|"healer"|"tank", hit = "melee"|"spell",
--     max = { [statKey] = EP per point at 60; dps = melee weapon DPS, rdps = ranged weapon DPS }, twoHand = "yes"|"no"|
--     "either", offhand = "shield"|"weapon"|"held"|"any", dw = dual wield (from the class level in Score.lua DUAL_WIELD), slow = main-hand speed scaling,
--     dagger = main-hand dagger bonus, wlock = warlock spirit floor, spiInt = Spirit at most this share of Int }
--   ns.Ratings      rating per 1% (defense: per skill point) at every level.
--   ns.Caps         hit % against same-level mobs (leveling) and a level 63 boss (max); expertise %; defense skill
--                   over 300 for tanks; DW white-hit % (counted at DW_HIT_SHARE past the single-weapon cap).
--   ns.LevelMods    the doc's one leveling table, applied to max below 60 (Weights.Resolve in Score.lua).
--   ns.SoloMods     added in solo mode below 60.
--   ns.ArmorSteps   value factor per armor step below the class's heaviest wearable type, by role (Score.ArmorFactor;
--                   melee only in solo mode).
--   ns.Fx           effect scoring constants (Score.Fx): assumed proc rate, EP per DPS / HPS, trigger events per minute
--                   by role, creature-type and condition shares, weapon-skill EP, confidence floor and the per-item cap.
--   ns.SchoolShare  [CLASS][specKey] = { [school] = share of w.sp a one-school spell damage point (sp_<school>) is
--                   worth; under40 = share of every other school below level 40 }.
--   ns.WeightProfiles  { easygear = ns.Weights, leveling = ns.WeightsLeveling's fitted brackets (Data/WeightsLeveling.lua,
--                   tools/weightfit) over Gear Herald's specs }; a spec may carry brackets, fitted ones are in-use weights.
--   ns.StatWeights  the profile layer. Default is the ns.DEFAULT_WEIGHTS base (fitted brackets, level modifiers, floors);
--                   a custom profile is account-wide (db.profiles[name].stats, 0..MAX) and scores as written; each spec of
--                   a character picks one (ns.Char().weights.use). Get(class, specKey, level, profile) -> stats, fitted;
--                   Bracket(class, specKey, level) -> lo, hi; Store(); Using(specKey, weights?) -> "default" | name;
--                   Choices(); For(weights, specKey) -> base, mult?, stats?; Keys(class, specKey, extra?) -> the editor's
--                   stat keys; Shown(class, specKey, level, solo) -> name, stats; NewName(class, specKey); FreeName(name).
--                   Use(specKey, name), Create(name, stats, specKey) -> name, SetStat(name, stat, x), Delete(name),
--                   Adopt() (1.0.x multipliers, on login) and the tools' SetProfile(base) fire EG_WEIGHTS_CHANGED then
--                   EG_PREFS_CHANGED. Export(name, stats) -> Pawn scale string; Import(text, specKey) -> name, skipped | nil, why.
--
-- Build 2 numbers, each with the GearQuest benchmark line it fixes (tools/gqbench, 653 class/spec/level/slot cases):
--   ArmorSteps melee 1/.9/.78/.62, tank 1/.8/.6/.4, ranged 1/.95/.85, caster and healer 1/.97/.94/.9: "Paladins get
--     cloth"; Prot L20-25 feet picked cloth Surfer Shoes over mail. Replaces the old +-10% at 40 rule.
--   LevelMods.physical sp x.15, heal x0, int x.4 for melee, ranged and tank below 60: Ret 20.5% agreement, 103 caster
--     picks for Ret, 115 "caster stats for melee" in our top 3.
--   Hunter dps bm .1, mm .1, sv .15 (was 1/1/1.5): Int staves won hunter main hand, 37 "caster stats for ranged".
--   Hunter rdps bm 5.5, mm 6, sv 5 (was 4/4.5/3.5): 1 DPS = 14 RAP at about .4 per RAP; ranged slot agreement.
--   LevelMods sta .35, hp5 .15 (tanks .3), armor .03 (tanks .06) as floors below 60: "HP5 unweighted, stamina near
--     zero". Tanks keep their own sta 1.
-- Sim truth (validated wowsims cells, 2026-12-04):
--   The sta, hp5 and armor floors hold for dps roles only with Extra survival (solo): the dps sims give them no value
--     (sub rogue took Stamina at .35 over a fitted .088). armorTie .002 instead, so a white chest still fills an empty
--     slot (shadow 3); it moves no sim cell.
--   Melee ArmorSteps only with Extra survival: plate arms, fury and ret took leather and cloth in the sims.
-- AI data test (tools/aitest rulings, area weights):
--   Hunter ap = rap: generic attack power raises ranged attack power too (k0092, k0506, k0740).
--   Feral bear ap .4 (half of str, as 1 str = 2 AP in forms): worn AP was ignored (k0388).
--   Healer sp = heal: SPELL_POWER is damage and healing, so it heals point for point (k0043, k0454). The data also
--     maps SPELL_DAMAGE_DONE (damage only, which sits beside a HEALING_DONE total on healer gear) to sp, so those
--     items count their damage part as healing until that stat gets its own key (build-data.lua, Score.lua).
--   Ret sp .3 (was the TBC-style 1.6): spell damage is minor for Classic ret; caster rings ranked first (k0751).
--   Prot paladin int .75, mp5 .6: leveling prot paladins are mana-bound (k0526); int is x.4 below 60.
-- Tank and healer audit (2026-12-03):
--   Tank dodge, parry and def at 60 at least their 55-59 fit: avoidance fell to 0 at 60 (prot warrior's neck was Onyxia
--     Tooth Pendant, agi/crit/hit). Bear armor .16 as at 55-59: Forever's bear forms still multiply armor (wowsims-forever
--     talents_feral_combat.go, BearFormTriggered effect 2).
--   Healer armor floor .015 below 60 (half the .03): a plain armor shield (4129) beat +15 healing shields at 30-36.
--   Paladin and shaman healer spiInt .5: they get little regen from Spirit while casting.
--
-- The in-game probe (levels 1 and 25) found every ns.Ratings value flat at every level, settling doc items 1 and 2.
-- Still unverified for Forever (doc section 6; the fallback is what these tables hold):
--   3 hit floor, DW hit cap 27% (27–29 in sources); 4 haste rule; 5 AP per Str/Agi;
--   6 spell power giving healing (assumed yes, as its tooltip says); 7 forms ignore weapon DPS (assumed yes: ferals dps 0); 8 armor type at
--   40, DW off-hand 50%, slow-2H and dagger bonuses (Classic values); 9 weapon DPS weights below 60 (proposals);
--   10 Fury, healer and Discipline weights derived from other specs and Method orderings (no sim); 11–14 GearQuest's
--   numbers, Pawn details and level 30–59 behaviour unobserved.
-- Solo stamina adds .15 (the leveling table's DPS line), not the doc's solo .25: .25 contradicts its own example A.
local _, ns = ...

ns.Ratings = { hit = 10, crit = 14, haste = 10, expertise = 10, dodge = 12, parry = 15, block = 5, def = 1 }
ns.Caps = { leveling = { melee = 5, spell = 4, dw = 24 }, max = { melee = 8, spell = 17, dw = 27 }, expertise = 6.5, tankExpertise = 14, def = 140 }
ns.DW_HIT_SHARE, ns.PARRY_EXPERTISE_SHARE = 0.4, 0.4
ns.LevelMods = {
	mult = { hit = 0.6, expertise = 0.3, haste = 0.5, crit = 0.8, dps = 1.25, rdps = 1.25 }, physical = { sp = 0.15, heal = 0, int = 0.4 },
	sta = 0.35, hp5 = 0.15, tankHp5 = 0.3, armor = 0.03, tankArmor = 0.06, healerArmor = 0.015, armorTie = 0.002, casterInt = 0.6, casterSpi = 0.35, warlockSpi = 0.4,
	healer = { int = 0.9, spi = 0.6, mp5 = 0.5, crit = 0.3 },
}
ns.SoloMods = { sta = 0.15, casterInt = 0.15, casterSpi = 0.15, casterMp5 = 0.15, armor = 0.01 }
local casterSteps = { 1, 0.97, 0.94, 0.9 }
ns.ArmorSteps = { melee = { 1, 0.9, 0.78, 0.62 }, tank = { 1, 0.8, 0.6, 0.4 }, ranged = { 1, 0.95, 0.85, 0.85 }, caster = casterSteps, healer = casterSteps }
-- Wand DPS for wand users: below 40 the wand is a real damage source, after it a filler.
ns.WAND = { low = 2, high = 0.5, until_ = 40 }

-- Plan db_fx section 5.1; every number is tunable on the benchmark, none measured in game.
ns.Fx = {
	PPM = 1.0, AP_PER_DPS = 14, SP_PER_DPS = 3.5, HEAL_PER_HPS = 3.5,
	HITS = { melee = 1.3, tank = 1.2, ranged = 1.0 }, LOW_HITS = { [20] = 0.85, [40] = 0.93 },
	CASTS = { caster = 24, healer = 20, melee = 3, tank = 3, ranged = 2 }, RANGED_SHOTS = 1.5,
	TAKEN = { tank = 30, melee = 12, ranged = 6, caster = 6, healer = 4 }, STA_PER_HPS = 3,
	CREATURE = { humanoid = 0.35, beast = 0.3, undead = 0.15, demon = 0.08, elemental = 0.08, dragonkin = 0.05, giant = 0.03 },
	COND = { behind = 0.5, form = 1, pvp = 0 }, SKILL = { leveling = 0.4, max = 3 },
	CONF_FLOOR = 0.5, CAP = 0.6, FLOOR = 0.6,
}
local holy = { holy = 1 }
ns.SchoolShare = {
	MAGE = { fire = { fire = 1, under40 = 0.15 }, frost = { frost = 1, under40 = 0.15 }, arcane = { arcane = 1, under40 = 0.15 } },
	-- Demonology plays the fire brand build (Searing Pain, Immolate, Soul Fire): 75% of its own damage is fire in the sim.
	WARLOCK = { affl = { shadow = 0.85, fire = 0.15 }, demo = { shadow = 0.25, fire = 0.75 }, destro = { shadow = 0.5, fire = 0.5 } },
	PRIEST = { shadow = { shadow = 1 }, holy = { holy = 0.1 }, disc = { holy = 0.1 } },
	SHAMAN = { ele = { nature = 0.85, fire = 0.1, frost = 0.05 }, enh = { nature = 0.5, fire = 0.3 } },
	DRUID = { balance = { nature = 0.5, arcane = 0.5 } },
	PALADIN = { ret = holy, prot = holy },
}

local function spec(label, role, max, o)
	o = o or {}
	return {
		label = label, role = role, max = max, hit = (role == "caster" or role == "healer") and "spell" or "melee",
		twoHand = o.twoHand or "either", offhand = o.offhand or "any", dw = o.dw == true, slow = o.slow == true,
		dagger = o.dagger == true, wlock = o.wlock == true, tank = role == "tank", spiInt = o.spiInt,
	}
end

ns.Weights = {
	WARRIOR = {
		arms = spec("Arms", "melee", { str = 1, hit = 1.1, crit = 1, expertise = 1, agi = 0.8, haste = 0.8, ap = 0.45, sta = 0.1, dps = 5 }, { twoHand = "yes", slow = true }),
		fury = spec("Fury", "melee", { str = 1, hit = 1.1, expertise = 1.1, crit = 1, haste = 0.8, agi = 0.8, ap = 0.45, sta = 0.1, dps = 5 }, { twoHand = "no", offhand = "weapon", dw = true, slow = true }),
		prot = spec("Protection", "tank", { sta = 1, str = 0.6, expertise = 1.5, hit = 0.8, crit = 0.5, agi = 0.4, block = 0.3, def = 0.6, dodge = 0.563, parry = 0.2, blockvalue = 0.15, armor = 0.02, dps = 1 }, { twoHand = "no", offhand = "shield" }),
	},
	PALADIN = {
		holy = spec("Holy", "healer", { sp = 1, heal = 1, int = 0.9, crit = 0.6, mp5 = 0.5, spi = 0.4, haste = 0.2, sta = 0.1 }, { spiInt = 0.5 }),
		prot = spec("Protection", "tank", { sta = 1, str = 0.6, expertise = 1.5, block = 0.8, int = 0.75, mp5 = 0.6, sp = 0.5, crit = 0.4, agi = 0.4, hit = 0.4, def = 0.3, dodge = 0.2, parry = 0.225, blockvalue = 0.15, armor = 0.02, dps = 1 }, { twoHand = "no", offhand = "shield" }),
		ret = spec("Retribution", "melee", { str = 1, sp = 0.3, expertise = 1.8, crit = 1, int = 0.9, haste = 0.9, agi = 0.7, hit = 1.1, ap = 0.4, sta = 0.1, dps = 5 }, { twoHand = "yes", slow = true }),
	},
	HUNTER = {
		bm = spec("Beast Mastery", "ranged", { agi = 1, hit = 1.4, crit = 0.9, expertise = 0.7, int = 0.6, haste = 0.4, rap = 0.3, ap = 0.3, mp5 = 0.25, rdps = 5.5, dps = 0.1 }, { offhand = "weapon", dw = true }),
		mm = spec("Marksmanship", "ranged", { agi = 1, hit = 1.1, crit = 0.85, int = 0.6, haste = 0.4, expertise = 0.3, rap = 0.3, ap = 0.3, rdps = 6, dps = 0.1 }, { offhand = "weapon", dw = true }),
		sv = spec("Survival", "ranged", { agi = 1, hit = 1.1, crit = 0.8, int = 0.65, expertise = 0.6, haste = 0.4, mp5 = 0.4, rap = 0.2, ap = 0.2, str = 0.17, rdps = 5, dps = 0.15 }, { offhand = "weapon", dw = true }),
	},
	ROGUE = {
		assa = spec("Assassination", "melee", { agi = 1, expertise = 1.45, hit = 0.95, crit = 0.9, haste = 0.7, str = 0.55, ap = 0.5, dps = 4.4 }, { twoHand = "no", offhand = "weapon", dw = true, dagger = true }),
		combat = spec("Combat", "melee", { agi = 1, expertise = 1.5, hit = 1.25, haste = 0.9, crit = 0.75, str = 0.6, ap = 0.55, dps = 3.5 }, { twoHand = "no", offhand = "weapon", dw = true }),
		sub = spec("Subtlety", "melee", { agi = 1, expertise = 1.3, hit = 1.1, crit = 0.8, haste = 0.8, str = 0.55, ap = 0.5, dps = 3 }, { twoHand = "no", offhand = "weapon", dw = true, dagger = true }),
	},
	PRIEST = {
		disc = spec("Discipline", "healer", { sp = 1, heal = 1, int = 0.9, spi = 0.5, mp5 = 0.5, crit = 0.5, haste = 0.2, sta = 0.1 }, { offhand = "held" }),
		holy = spec("Holy", "healer", { sp = 1, heal = 1, int = 0.85, spi = 0.6, mp5 = 0.5, crit = 0.45, haste = 0.2, sta = 0.1 }, { offhand = "held" }),
		shadow = spec("Shadow", "caster", { sp = 1, hit = 1.2, crit = 0.9, haste = 0.65, int = 0.25, spi = 0.1 }, { offhand = "held" }),
	},
	SHAMAN = {
		ele = spec("Elemental", "caster", { sp = 1, hit = 1.3, haste = 0.95, crit = 0.7, int = 0.2, mp5 = 0.1 }),
		enh = spec("Enhancement", "melee", { str = 1, haste = 1, expertise = 1.8, hit = 1, int = 0.9, crit = 0.85, agi = 0.65, sp = 0.6, ap = 0.45, dps = 5 }, { offhand = "shield", slow = true }),
		resto = spec("Restoration", "healer", { sp = 1, heal = 1, int = 0.8, crit = 0.7, mp5 = 0.5, spi = 0.4, sta = 0.1 }, { spiInt = 0.5 }),
	},
	MAGE = {
		arcane = spec("Arcane", "caster", { sp = 1, hit = 1.8, int = 1, crit = 0.8, haste = 0.65, mp5 = 0.4, spi = 0.25 }, { offhand = "held" }),
		fire = spec("Fire", "caster", { sp = 1, hit = 1.5, crit = 0.75, int = 0.45, mp5 = 0.25, spi = 0.1 }, { offhand = "held" }),
		frost = spec("Frost", "caster", { sp = 1, hit = 1.6, haste = 1.1, crit = 0.65, int = 0.2 }, { offhand = "held" }),
	},
	WARLOCK = {
		-- The sim's hit .5 is floored at 1.0: the doc says the sim understates it for Affliction.
		affl = spec("Affliction", "caster", { sp = 1, hit = 1, crit = 0.7, haste = 0.2, int = 0.2, spi = 0.2 }, { offhand = "held", wlock = true }),
		demo = spec("Demonology", "caster", { sp = 1, hit = 1.3, haste = 0.85, crit = 0.75, int = 0.45, mp5 = 0.3 }, { offhand = "held", wlock = true }),
		destro = spec("Destruction", "caster", { sp = 1, hit = 1.15, crit = 0.85, haste = 0.8, int = 0.5, mp5 = 0.3 }, { offhand = "held", wlock = true }),
	},
	DRUID = {
		balance = spec("Balance", "caster", { sp = 1, hit = 1.1, haste = 0.85, crit = 0.65, int = 0.3, mp5 = 0.15 }, { offhand = "held" }),
		feralcat = spec("Feral (cat)", "melee", { agi = 1, str = 0.9, crit = 0.8, hit = 0.7, expertise = 0.65, haste = 0.55, ap = 0.35 }),
		feralbear = spec("Feral (bear)", "tank", { sta = 1, str = 0.8, agi = 0.6, ap = 0.4, expertise = 2, hit = 1.2, crit = 0.6, dodge = 0.6, def = 0.3, armor = 0.16 }),
		resto = spec("Restoration", "healer", { sp = 1, heal = 1, int = 0.85, spi = 0.6, mp5 = 0.5, crit = 0.4, haste = 0.2, sta = 0.1 }, { offhand = "held" }),
	},
}

---------------------------------------------------------------------------------------------------------------------
-- Profiles: which stat table scores gear. Each is shaped like ns.Weights; a spec in one may carry brackets =
-- { { upTo = level, stats = { [statKey] = EP } }, ... } (ascending upTo), used in place of max up to that level.
-- fitted = its brackets are the weights in use (Score.Resolve adds no leveling modifiers to them); suffix = "best": unrolled
-- random-suffix rows score at the pool's best suffix for the spec (Score.lua), else at the pool mean.
-- leveling: Data/WeightsLeveling.lua (tools/weightfit), Gear Herald's spec for any spec it lacks.
local function leveling(fit)
	if not fit then return ns.Weights end

	local out = {}
	for class, specs in pairs(ns.Weights) do
		out[class] = {}
		for key, s in pairs(specs) do
			local f = fit[class] and fit[class][key]
			out[class][key] = f and setmetatable({ max = f.max or s.max, brackets = f.brackets, fitted = true, suffix = f.suffix }, { __index = s }) or s
		end
	end
	return out
end
ns.WeightProfiles = { easygear = ns.Weights, leveling = leveling(ns.WeightsLeveling) }

local StatWeights = {}
ns.StatWeights = StatWeights

local EMPTY = {}
StatWeights.BASES = { easygear = true, leveling = true }
-- What a missing or unknown base scores with.
local DEFAULT = "leveling"
-- A custom weight's range; the editor and import round to hundredths.
StatWeights.MAX = 20
-- The editor's row order; a stat outside it follows, sorted.
local ORDER = { "str", "agi", "sta", "int", "spi", "ap", "rap", "sp", "heal", "hit", "crit", "haste", "expertise", "def", "dodge", "parry",
	"block", "blockvalue", "mp5", "hp5", "armor", "dps", "rdps", "wand" }
local RANK = {}
for i, key in ipairs(ORDER) do RANK[key] = i end

local function specOf(profile, class, specKey)
	local p = ns.WeightProfiles[profile] or ns.WeightProfiles.easygear
	return p[class] and p[class][specKey] or ns.Weights[class] and ns.Weights[class][specKey]
end

-- The first bracket that reaches level (an upTo = 60 bracket replaces max at 60), else max (the level 60 table); fitted
-- is true for a fitted profile's bracket.
function StatWeights.Get(class, specKey, level, profile)
	local s = specOf(profile, class, specKey)
	if not s then return nil end

	for _, b in ipairs(s.brackets or EMPTY) do if level <= b.upTo then return b.stats, s.fitted end end
	return s.max, false
end

-- lo, hi: the levels of Default's bracket that holds level; nil past the brackets (the level 60 table).
function StatWeights.Bracket(class, specKey, level)
	local s, lo = specOf(ns.DEFAULT_WEIGHTS or DEFAULT, class, specKey), 1
	for _, b in ipairs(s and s.brackets or EMPTY) do
		if level <= b.upTo then return lo, b.upTo end
		lo = b.upTo + 1
	end
end

local function profiles() return ns.db and ns.db.profiles or EMPTY end

-- The player's weights store (ns.Char().weights); nil before the db or with a secret name.
function StatWeights.Store()
	local char = ns.db and ns.Char and ns.Char()
	return char and char.weights
end

-- "default" or the saved profile a store (default the player's) uses for specKey; a name no longer saved reads as default.
function StatWeights.Using(specKey, weights)
	weights = weights or StatWeights.Store()
	local name = weights and weights.use and weights.use[specKey]
	return name and profiles()[name] and name or "default"
end

-- "default", then every saved profile name, sorted: the Stat weights row's choices.
function StatWeights.Choices()
	local out = {}
	for name in pairs(profiles()) do out[#out + 1] = name end
	table.sort(out)
	table.insert(out, 1, "default")
	return out
end

-- base, mult?, stats? for a weights store: stats is the custom profile it uses for specKey (scored as written); else
-- Default's base. A store passed by code may name its base (profile = "easygear" for the tools and specs) or carry a
-- 1.0.x custom base with multipliers (profile = "custom", base, mult = { [specKey] = { [stat] = x } }).
function StatWeights.For(weights, specKey)
	local name = StatWeights.Using(specKey, weights or EMPTY)
	if name ~= "default" then return nil, nil, profiles()[name].stats end

	local profile = weights and weights.profile or ns.DEFAULT_WEIGHTS or DEFAULT
	if profile ~= "custom" then return StatWeights.BASES[profile] and profile or DEFAULT, nil end

	local base, mult = weights.base, weights.mult and weights.mult[specKey]
	return StatWeights.BASES[base] and base or DEFAULT, mult and next(mult) and mult or nil
end

-- The stats a spec uses (non-zero in any profile or bracket, or in extra), plus wand DPS for casters and healers, in ORDER.
function StatWeights.Keys(class, specKey, extra)
	local seen, out = {}, {}
	local function add(stats)
		for k, v in pairs(stats or EMPTY) do
			if v ~= 0 and not seen[k] then seen[k], out[#out + 1] = true, k end
		end
	end
	for _, name in ipairs({ "easygear", "leveling" }) do
		local s = specOf(name, class, specKey) or EMPTY
		add(s.max)
		for _, b in ipairs(s.brackets or EMPTY) do add(b.stats) end
	end
	add(extra)
	local role = (specOf("easygear", class, specKey) or EMPTY).role
	if (role == "caster" or role == "healer") and not seen.wand then out[#out + 1] = "wand" end
	table.sort(out, function(a, b)
		local ra, rb = RANK[a] or #ORDER + 1, RANK[b] or #ORDER + 1
		if ra ~= rb then return ra < rb end
		return a < b
	end)
	return out
end

-- name, stats the player's store scores specKey with at level: a custom profile as written, or Default's resolved
-- weights (bracket, level modifiers, solo).
function StatWeights.Shown(class, specKey, level, solo)
	local name = StatWeights.Using(specKey)
	if name ~= "default" then return name, profiles()[name].stats end
	return name, ns.Score.WeightsFor(class, specKey, level, solo, EMPTY) or EMPTY
end

-- "Paladin Retribution custom": the name a copy of Default starts from.
function StatWeights.NewName(class, specKey)
	local spec = ns.Weights[class] and ns.Weights[class][specKey]
	return class:sub(1, 1) .. class:sub(2):lower() .. " " .. (spec and spec.label or specKey) .. " custom"
end

local function changed()
	ns.Fire("EG_WEIGHTS_CHANGED")
	ns.Fire("EG_PREFS_CHANGED")
end

local function round(x)
	x = x == x and x or 0
	return math.floor(math.max(0, math.min(StatWeights.MAX, x)) * 100 + 0.5) / 100
end

-- name made valid (ns.ProfileName) and free: " 2", " 3" ... added while it is taken. nil for an empty name.
function StatWeights.FreeName(name)
	name = ns.ProfileName(name)
	if not name then return nil end

	local taken, out, n = profiles(), name, 1
	while taken[out] do
		n = n + 1
		local suffix = " " .. n
		out = ns.ProfileName(name, #suffix) .. suffix
	end
	return out
end

-- Selects "default" or a saved profile for specKey in the player's store.
function StatWeights.Use(specKey, name)
	local w = StatWeights.Store()
	if not w or not (name == "default" or profiles()[name]) or StatWeights.Using(specKey) == name then return end

	w.use[specKey] = name ~= "default" and name or nil
	changed()
end

-- Saves a copy of stats (numbers only, rounded into 0..MAX) as a new profile under a free form of name and selects it
-- for specKey. The saved name, or nil without a db or a name.
function StatWeights.Create(name, stats, specKey)
	local db, w = ns.db, StatWeights.Store()
	name = StatWeights.FreeName(name)
	if not (db and name) then return nil end

	local copy = {}
	for stat, x in pairs(stats or EMPTY) do if type(stat) == "string" and type(x) == "number" then copy[stat] = round(x) end end
	db.profiles[name] = { stats = copy }
	if w and specKey then w.use[specKey] = name end
	changed()
	return name
end

-- x rounded into 0..MAX; a name that is not saved or a non-number does nothing.
function StatWeights.SetStat(name, stat, x)
	local p = profiles()[name]
	if not p or type(x) ~= "number" then return end

	p.stats[stat] = round(x)
	changed()
end

-- Deletes a saved profile for the account; every character's spec that used it goes back to Default.
function StatWeights.Delete(name)
	local db = ns.db
	if not (db and db.profiles[name]) then return end

	db.profiles[name] = nil
	for _, char in pairs(db.chars) do
		local use = char.weights and char.weights.use or EMPTY
		for specKey, n in pairs(use) do if n == name then use[specKey] = nil end end
	end
	changed()
end

-- 1.0.x custom multipliers (weights.profile = "custom", mult = { [specKey] = { [stat] = x } }) become one profile per spec,
-- NewName's "<Class> <Spec> custom", holding Default's weights at this level times the multipliers, selected for that
-- spec. Runs on the character's own login, the only time its class and level are known (Core.lua keeps the fields until then).
function StatWeights.Adopt()
	local w = StatWeights.Store()
	local level, _, class = UnitLevel("player"), UnitClass("player")
	if not (w and w.mult) or ns.Secret(level) or ns.Secret(class) then return end

	local mult = w.mult
	w.profile, w.mult = nil, nil
	for specKey, m in pairs(mult) do
		local default = type(specKey) == "string" and type(m) == "table" and ns.Score.WeightsFor(class, specKey, level, ns.db.prefs.solo, EMPTY)
		if default then
			local stats = {}
			for stat, x in pairs(default) do stats[stat] = x * (tonumber(m[stat]) or 1) end
			StatWeights.Create(StatWeights.NewName(class, specKey), stats, specKey)
		end
	end
end
ns.On("PLAYER_LOGIN", StatWeights.Adopt)

-- The tools (tools/weightfit) still score with either base: name is "easygear" or "leveling".
function StatWeights.SetProfile(name)
	if not StatWeights.BASES[name] or ns.DEFAULT_WEIGHTS == name then return end

	ns.DEFAULT_WEIGHTS = name
	changed()
end

---------------------------------------------------------------------------------------------------------------------
-- Pawn scale strings: ( Pawn: v1: "Name": Stat=value, Stat=value ). Pawn's stat names for Classic, as its scale tags
-- and the Forever scales (tools/refbench/src/pawn.lua reads them) spell them. Wand DPS has no Pawn name (Pawn's IsWand
-- is a flat bonus per wand), so it is not exported and a profile's wand weight stays ours.
local PAWN = {
	str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit", ap = "Ap", rap = "Rap", sp = "SpellPower",
	heal = "Healing", hit = "HitRating", crit = "CritRating", haste = "HasteRating", expertise = "ExpertiseRating", def = "DefenseRating",
	dodge = "DodgeRating", parry = "ParryRating", block = "BlockRating", blockvalue = "BlockValue", mp5 = "Mp5", hp5 = "Hp5", armor = "Armor",
	dps = "MeleeDps", rdps = "RangedDps",
}
-- Read: every PAWN name, plus Pawn's other names for the same stat (the larger value wins). Dps is any weapon's DPS.
local FROM_PAWN = { SpellDamage = { "sp" }, SpellHitRating = { "hit" }, SpellCritRating = { "crit" }, SpellHasteRating = { "haste" }, Dps = { "dps", "rdps" } }
for key, name in pairs(PAWN) do FROM_PAWN[name] = { key } end

local function number(x) return (string.format("%.2f", x):gsub("%.?0+$", "")) end

-- A Pawn scale string of stats under name; stats Pawn has no name for, and zeros, are left out.
function StatWeights.Export(name, stats)
	local parts = {}
	for _, key in ipairs(ORDER) do
		local x = stats[key]
		if PAWN[key] and x and x ~= 0 then parts[#parts + 1] = PAWN[key] .. "=" .. number(x) end
	end
	return string.format('( Pawn: v1: "%s": %s )', (name:gsub('"', "'")), table.concat(parts, ", "))
end

-- Saves a Pawn scale string as a new profile (its name, made free; "Imported" when it has none), selected for specKey.
-- name, skipped (numeric entries Gear Herald has no stat for), or nil, the reason. Pawn's Class= and Spec= tags and
-- non-numeric entries are not stats and are not counted.
function StatWeights.Import(text, specKey)
	local name, body = (type(text) == "string" and text or ""):match('%(%s*Pawn%s*:%s*v1%s*:%s*"([^"]*)"%s*:(.-)%)')
	if not body then return nil, "That is not a Pawn scale string." end

	local stats, skipped, found = {}, 0, false
	for entry in body:gmatch("[^,]+") do
		local key, x = entry:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
		x = tonumber(x)
		if x and FROM_PAWN[key] then
			found = true
			for _, stat in ipairs(FROM_PAWN[key]) do stats[stat] = math.max(stats[stat] or x, x) end
		elseif x and key ~= "Class" and key ~= "Spec" then
			skipped = skipped + 1
		end
	end
	if not found then return nil, "That scale has no stats Gear Herald knows." end

	local saved = StatWeights.Create(ns.ProfileName(name) or "Imported", stats, specKey)
	if not saved then return nil, "Not saved: settings are not loaded yet." end
	return saved, skipped
end
