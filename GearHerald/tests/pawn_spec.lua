-- Pawn scale strings (Weights.lua StatWeights.Export/Import): round trip, unknown stats, bad strings, a name clash.
-- lua tests/pawn_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", { class = "PALADIN" })
W.login()
local SW, db = W.ns.StatWeights, W.ns.db

-- Export: Pawn's names in the editor's order, two decimals at most, zeros and wand DPS (no Pawn name) left out.
local stats = { str = 1, agi = 0.8, sta = 0.35, int = 0, sp = 0.3, heal = 0.1, hit = 1.1, crit = 1, haste = 0.9, expertise = 1.8, ap = 0.4, rap = 0.2,
	def = 0.2, dodge = 0.3, parry = 0.25, block = 0.5, blockvalue = 0.15, mp5 = 0.6, hp5 = 0.15, armor = 0.03, dps = 5, rdps = 1.25, wand = 2, spi = 0.12 }
local text = SW.Export("Ret 30", stats)
assert(text == '( Pawn: v1: "Ret 30": Strength=1, Agility=0.8, Stamina=0.35, Spirit=0.12, Ap=0.4, Rap=0.2, SpellPower=0.3, Healing=0.1, HitRating=1.1, '
	.. "CritRating=1, HasteRating=0.9, ExpertiseRating=1.8, DefenseRating=0.2, DodgeRating=0.3, ParryRating=0.25, BlockRating=0.5, BlockValue=0.15, "
	.. "Mp5=0.6, Hp5=0.15, Armor=0.03, MeleeDps=5, RangedDps=1.25 )", text)
assert(SW.Export('Say "hi"', { str = 1 }) == "( Pawn: v1: \"Say 'hi'\": Strength=1 )", "a quote in the name")

-- Round trip: every exported stat comes back; the new profile is selected for the spec given.
local name, skipped = SW.Import(text, "ret")
assert(name == "Ret 30" and skipped == 0 and SW.Using("ret") == "Ret 30", tostring(name))
local back = db.profiles[name].stats
for key, x in pairs(stats) do
	if key ~= "wand" and x ~= 0 then assert(back[key] == x, key) end
end
assert(back.wand == nil and back.int == nil)

-- Name clash: " 2"; no name: "Imported"; whitespace and text around the string are fine.
assert(SW.Import("copy this:  " .. text .. "  \n", "holy") == "Ret 30 2" and SW.Using("holy") == "Ret 30 2")
assert(SW.Import('( Pawn: v1: "  ": Strength=1 )') == "Imported")

-- Unknown stats: numeric ones are skipped and counted; Pawn's Class=/Spec= entries are not stats; Pawn's other names
-- (SpellDamage, SpellHitRating, Dps) map, the larger value winning; values are clamped into 0..20, two decimals.
name, skipped = SW.Import('( Pawn: v1: "Other": Class=Paladin, Spec=3, Strength=2.345, FireSpellDamage=1, IsSword=5, MinDamage=0.1, '
	.. "SpellPower=0.4, SpellDamage=0.7, HitRating=1, SpellHitRating=0.5, Dps=3, MeleeDps=4, Agility=-1, Stamina=50 )")
local o = db.profiles[name].stats
assert(name == "Other" and skipped == 3, tostring(skipped))
assert(o.str == 2.35 and o.sp == 0.7 and o.hit == 1 and o.dps == 4 and o.rdps == 3 and o.agi == 0 and o.sta == 20, "aliases and clamps")

-- Bad strings: nothing saved, a reason back.
local before = 0
for _ in pairs(db.profiles) do before = before + 1 end
for _, bad in ipairs({ "", "hello", '( Pawn: v2: "X": Strength=1 )', '( Pawn: v1: "X" Strength=1 )', '( Pawn: v1: "X": Speed=2, IsWand=1 )', '( Pawn: v1: "X": Strength=abc )', 42 }) do
	local saved, why = SW.Import(bad)
	assert(saved == nil and type(why) == "string", tostring(bad))
end
local after = 0
for _ in pairs(db.profiles) do after = after + 1 end
assert(after == before, "nothing saved from a bad string")

io.stdout:write("pawn_spec: all checks passed\n")
