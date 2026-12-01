-- Score: capped EP with weapon sets (docs/scoring-research.md sections 4 and 5), can-use, slots: lua tests/score_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", {})
local Score, Weights = W.ns.Score, W.ns.Weights

local function near(a, b) return math.abs(a - b) < 1e-9 end
local function build(class, spec, level, o)
	o = o or {}
	-- These cases pin the Gear Herald profile's numbers, so they say so; the player default is Leveling.
	return Score.Build({ class = class, spec = spec, level = level, solo = o.solo, equipped = o.equipped or {}, totals = o.totals or {}, skills = o.skills, weights = o.weights or { profile = "easygear" } })
end
local function delta(st, item, slot) return Score.Value(item, st, slot) - (st.wornValue[slot] or 0) end

-- Every class has its specs and each spec its rules.
for class, specs in pairs(Weights) do
	for _, key in ipairs(W.ns.Spec.List(class)) do assert(specs[key], class .. " " .. key) end
	for key, s in pairs(specs) do
		assert(type(s.label) == "string" and type(s.max) == "table" and (s.hit == "melee" or s.hit == "spell"), key)
		assert(s.twoHand == "yes" or s.twoHand == "no" or s.twoHand == "either", key)
		assert(s.offhand == "shield" or s.offhand == "weapon" or s.offhand == "held" or s.offhand == "any", key)
		assert(s.max.spellhit == nil and s.max.spellcrit == nil, "one hit and one crit rating")
	end
end
assert(Weights.DRUID.feralcat.max.dps == nil and Weights.DRUID.feralbear.max.dps == nil, "forms ignore weapon DPS")

-- Resolve: max at 60; leveling modifiers below; solo adds; wand by level.
local arms = Weights.WARRIOR.arms
local w60, w25, s25 = Score.Resolve(arms, 60), Score.Resolve(arms, 25), Score.Resolve(arms, 25, true)
assert(w60.hit == 1.1 and near(w25.hit, 1.1 * 0.6) and near(w25.expertise, 0.3) and near(w25.crit, 0.8) and near(w25.dps, 6.25))
assert(near(w25.armor, 0.03) and near(w25.sta, 0.35) and near(w25.hp5, 0.15) and near(s25.sta, 0.5) and near(s25.armor, 0.04))
assert(Score.Resolve(arms, 60, true) == w60, "solo only while leveling")
local frost = Score.Resolve(Weights.MAGE.frost, 28)
assert(near(frost.int, 0.6) and near(frost.spi, 0.35) and frost.wand == 2 and Score.Resolve(Weights.MAGE.frost, 45).wand == 0.5)
assert(near(Score.Resolve(Weights.WARLOCK.affl, 30).spi, 0.4) and near(Score.Resolve(Weights.PRIEST.holy, 30).crit, 0.3))

---------------------------------------------------------------------------------------------------------------------
-- The doc's sanity examples (section 5).

-- A. Warrior 25 Arms, solo: the 2H weapon (+5 DPS = +31.25) beats the Sta chest (+5 since the stamina floor .35).
local sword13 = { slot = 17, cls = 2, sub = 8, stats = {}, dps = 13 }
local chest10 = { slot = 5, cls = 4, sub = 3, stats = { str = 10 } }
local st = build("WARRIOR", "arms", 25, { solo = true, equipped = { [16] = sword13, [5] = chest10 } })
local sword18, staChest = { slot = 17, cls = 2, sub = 8, stats = {}, dps = 18 }, { slot = 5, cls = 4, sub = 3, stats = { sta = 22, str = 4 } }
assert(near(delta(st, sword18, 16), 31.25) and near(delta(st, staChest, 5), 5))
local sword, chest = Score.Judge(sword18, st), Score.Judge(staChest, st)
assert(sword.upgrade and sword.slot == 16 and chest.upgrade)

-- B. Mage 28 Frost: the SP robe beats the Int/Spi robe, solo or not.
local robeA, robeB = { slot = 20, cls = 4, sub = 1, stats = { int = 14, spi = 10 } }, { slot = 20, cls = 4, sub = 1, stats = { sp = 20, int = 6 } }
for _, solo in ipairs({ false, true }) do
	st = build("MAGE", "frost", 28, { solo = solo })
	assert(Score.Value(robeB, st, 5) > Score.Value(robeA, st, 5), "solo " .. tostring(solo))
end
assert(near(Score.Value(robeA, st, 5), 14 * 0.75 + 10 * 0.5) and near(Score.Value(robeB, st, 5), 20 + 6 * 0.75))
-- Hit check: 3% on gear, 4% cap while leveling: a +20 hit ring counts 10 of its 20.
st = build("MAGE", "frost", 28, { totals = { hit = 30 } })
local ring = { slot = 11, cls = 4, sub = 0, stats = { hit = 20 } }
assert(near(Score.Value(ring, st, 11), 10 * st.w.hit))

-- C. Hunter 24 BM, solo: the bow (+5 DPS × 5.5 × 1.25 = +34.375) beats the Agi chest (+9 agi, +10 sta × .5) in EP; % is per slot, against the worn piece.
local bow11, agi5 = { slot = 15, cls = 2, sub = 2, stats = {}, dps = 11 }, { slot = 5, cls = 4, sub = 2, stats = { agi = 5 } }
st = build("HUNTER", "bm", 24, { solo = true, equipped = { [18] = bow11, [5] = agi5 } })
local bow16, agiChest = { slot = 15, cls = 2, sub = 2, stats = {}, dps = 16 }, { slot = 5, cls = 4, sub = 2, stats = { agi = 14, sta = 10 } }
assert(near(delta(st, bow16, 18), 34.375) and near(delta(st, agiChest, 5), 14))
assert(Score.Judge(bow16, st).upgrade and Score.Judge(agiChest, st).upgrade)

---------------------------------------------------------------------------------------------------------------------
-- Caps: hit above the cap counts 0; DW white hits at 0.4 to their cap; tank expertise at 0.4 to the parry cap.

st = build("WARRIOR", "arms", 60, { totals = { hit = 80 } })
local hitRing = { slot = 11, cls = 4, sub = 0, stats = { hit = 30, str = 5 } }
assert(near(Score.Value(hitRing, st, 11), 5), "at the cap: the hit counts 0, the strength still counts")
st = build("WARRIOR", "arms", 60, { totals = { hit = 70 } })
assert(near(Score.Value(hitRing, st, 11), 10 * 1.1 + 5))
-- The worn item's own hit is freed: same hit as the worn ring is no loss.
st = build("WARRIOR", "arms", 60, { totals = { hit = 80 }, equipped = { [11] = { slot = 11, cls = 4, sub = 0, stats = { hit = 30 } } } })
assert(near(Score.Value({ slot = 11, cls = 4, sub = 0, stats = { hit = 30 } }, st, 11), 30 * 1.1))
st = build("WARRIOR", "fury", 60, { totals = { hit = 60 } })
assert(near(Score.Value({ slot = 11, cls = 4, sub = 0, stats = { hit = 50 } }, st, 11), (20 + 30 * 0.4) * 1.1), "DW past 8%")
st = build("WARRIOR", "prot", 60, { totals = { expertise = 60, def = 130 } })
assert(near(Score.Value({ slot = 2, cls = 4, sub = 0, stats = { expertise = 20 } }, st, 2), (5 + 15 * 0.4) * 1.5))
assert(near(Score.Value({ slot = 2, cls = 4, sub = 0, stats = { def = 20 } }, st, 2), 10 * 0.3), "defense to 440")
assert(build("WARRIOR", "arms", 60).caps.def == nil, "defense capped for tanks only")

-- Live reading: the player's rating from the client at the flat table rate, talent hit added; secret or missing → 0.
local ratings = { [6] = { 30, 2 }, [24] = { 0, 0 } }
function GetCombatRating(i) return (ratings[i] or { 0 })[1] end
function GetCombatRatingBonus(i) return (ratings[i] or { 0, 0 })[2] end
function GetHitModifier() return 1 end
local caps, totals = Score.Caps(arms, 60, false)
assert(near(caps.hit[1][1], 80) and near(totals.hit, 30 + 10) and near(caps.expertise[1][1], 65) and totals.expertise == 0, "flat rate")
issecretvalue = function(v) return v == 30 end
caps, totals = Score.Caps(arms, 60, false)
assert(near(caps.hit[1][1], 80) and near(totals.hit, 10), "secret rating: 0, talent hit still counted")
issecretvalue, GetCombatRating, GetCombatRatingBonus, GetHitModifier = nil, nil, nil, nil
caps, totals = Score.Caps(Weights.MAGE.fire, 30, false)
assert(near(caps.hit[1][1], 40) and totals.hit == 0, "spell hit 4% while leveling")

---------------------------------------------------------------------------------------------------------------------
-- Weapon sets: 2H vs MH + OH (off-hand weapon DPS at half), 1H vs half a worn 2H, rings vs the weaker one.

local mh, oh = { slot = 13, cls = 2, sub = 7, stats = {}, dps = 10 }, { slot = 13, cls = 2, sub = 7, stats = {}, dps = 10 }
st = build("WARRIOR", "fury", 60, { equipped = { [16] = mh, [17] = oh } })
assert(near(st.wornValue[16], 50) and near(st.wornValue[17], 25), "off-hand DPS ×0.5")
local twoHander = { slot = 17, cls = 2, sub = 8, stats = {}, dps = 16 }
local v = Score.Judge(twoHander, st)
assert(v.slot == 16 and near(v.gain, Score.Pct(5, 75, 60)))
v = Score.Judge({ slot = 13, cls = 2, sub = 7, stats = {}, dps = 12 }, st)
assert(v.slot == 16 and near(v.gain, Score.Pct(10, 50, 60)), "a better 1H goes main hand")
st = build("WARRIOR", "fury", 60, { equipped = { [16] = twoHander } })
v = Score.Judge({ slot = 13, cls = 2, sub = 7, stats = {}, dps = 10 }, st)
assert(v.slot == 16 and near(v.gain, Score.Pct(10, 40, 60)), "1H vs half a 2H")
assert(Score.Judge({ slot = 13, cls = 2, sub = 7, stats = {}, dps = 10 }, build("WARRIOR", "fury", 15, {})).slot == 16, "no dual wield before 20")
st = build("ROGUE", "combat", 30, { equipped = { [11] = { slot = 11, cls = 4, sub = 0, stats = { agi = 70 } }, [12] = { slot = 11, cls = 4, sub = 0, stats = { agi = 65 } } } })
v = Score.Judge({ slot = 11, cls = 4, sub = 0, stats = { agi = 78 } }, st)
assert(v.slot == 12 and near(v.gain, 20) and v.upgrade, "vs the weaker ring")
-- Threshold 3% and the display floor.
v = Score.Judge({ slot = 11, cls = 4, sub = 0, stats = { agi = 66 } }, st)
assert(v.gain > 0 and not v.upgrade)
assert(near(Score.Pct(10, 0, 30), 10 / (Score.FLOOR * 30) * 100) and near(Score.Pct(10, 100, 30), 10))
-- Dagger main hand for Assassination; slow two-hander for Arms; armor type at 40.
st = build("ROGUE", "assa", 60)
assert(near(Score.Value({ slot = 13, cls = 2, sub = 15, stats = {}, dps = 10 }, st, 16), 10 * 1.1 * 4.4))
st = build("WARRIOR", "arms", 60)
assert(near(Score.Value({ slot = 17, cls = 2, sub = 8, stats = {}, dps = 10, spd = 3.5 }, st, 16), 50 * 1.02))

-- Armor type (E1): steps below the heaviest type worn now, by role; cloaks, jewellery and mages untouched.
local function af(sub, class, level, role) return Score.ArmorFactor({ cls = 4, sub = sub, slot = 5 }, class, level, role) end
assert(af(4, "WARRIOR", 40, "melee") == 1 and af(3, "WARRIOR", 45, "melee") == 0.9 and af(3, "WARRIOR", 30, "melee") == 1, "plate at 40 makes mail 0.9")
assert(af(1, "PALADIN", 25, "melee") == 0.78 and af(2, "PALADIN", 25, "tank") == 0.8 and af(1, "PALADIN", 45, "melee") == 0.62)
assert(af(1, "HUNTER", 30, "ranged") == 0.95 and af(1, "HUNTER", 45, "ranged") == 0.85 and af(1, "MAGE", 30, "caster") == 1)
assert(af(2, "SHAMAN", 45, "healer") == 0.97 and af(0, "WARRIOR", 30, "melee") == 1 and af(6, "WARRIOR", 30, "tank") == 1)
assert(Score.ArmorFactor({ cls = 4, sub = 1, slot = 16 }, "WARRIOR", 50, "melee") == 1, "cloaks")
local ret = build("PALADIN", "ret", 25)
local mailChest, clothChest = { slot = 5, cls = 4, sub = 3, stats = { str = 10 } }, { slot = 5, cls = 4, sub = 1, stats = { str = 10 } }
assert(near(Score.Value(clothChest, ret, 5), 0.78 * Score.Value(mailChest, ret, 5)), "Ret 25: cloth at .78 of mail")
local protPal = build("PALADIN", "prot", 25)
assert(near(Score.Value({ slot = 8, cls = 4, sub = 2, stats = { sta = 10 } }, protPal, 8), 0.8 * Score.Value({ slot = 8, cls = 4, sub = 3, stats = { sta = 10 } }, protPal, 8)))
local mage25 = build("MAGE", "frost", 25)
assert(near(Score.Value({ slot = 5, cls = 4, sub = 1, stats = { sp = 10 } }, mage25, 5), 10), "mage unaffected")

-- Levelling physical roles (E2-E5): caster stats cut; hunter melee DPS small, ranged DPS large; survival floors.
local rw = Score.Resolve(Weights.PALADIN.ret, 25)
assert(near(rw.sp, 0.045) and near(rw.int, 0.36) and near(Score.Resolve(Weights.PALADIN.ret, 60).sp, 0.3))
assert(Score.Value({ slot = 2, cls = 4, sub = 0, stats = { sp = 10, int = 5 } }, ret, 2) < Score.Value({ slot = 2, cls = 4, sub = 0, stats = { str = 6 } }, ret, 2), "Ret 25: 6 str over 10 sp + 5 int")
local hunter20 = build("HUNTER", "bm", 20)
local polearm, staff = { slot = 17, cls = 2, sub = 6, stats = { agi = 8 }, dps = 9 }, { slot = 17, cls = 2, sub = 10, stats = { int = 10 }, dps = 12 }
assert(Score.Value(polearm, hunter20, 16) > Score.Value(staff, hunter20, 16), "hunter 20: agi polearm over higher-DPS Int staff")
assert(Score.CanUse(polearm, "DRUID", 20), "Forever druids can use polearms")
assert(near(hunter20.w.rdps, 5.5 * 1.25) and near(Score.Value({ slot = 15, cls = 2, sub = 2, stats = {}, dps = 10 }, hunter20, 18), 68.75), "rdps in use")
assert(near(mage25.w.sta, 0.35) and Score.Resolve(Weights.WARRIOR.prot, 25).sta == 1 and near(Score.Resolve(Weights.WARRIOR.prot, 25).hp5, 0.3))
assert(near(Score.Resolve(Weights.WARRIOR.prot, 25).armor, 0.06) and Score.Value({ slot = 11, cls = 4, sub = 0, stats = { hp5 = 4 } }, mage25, 11) > 0, "hp5 ring counts")

-- Armor tier: mail/plate from 40.
local plate, mail = { cls = 4, sub = 4, rl = 40 }, { cls = 4, sub = 3, rl = 20 }
assert(not Score.CanUse(plate, "WARRIOR", 39) and Score.CanUse(plate, "WARRIOR", 40) and Score.CanUse(plate, "PALADIN", 40))
assert(Score.CanUse(mail, "WARRIOR", 20) and not Score.CanUse(mail, "HUNTER", 39) and Score.CanUse(mail, "HUNTER", 40))
assert(Score.CanUse({ cls = 4, sub = 3, rl = 40 }, "SHAMAN", 40) and not Score.CanUse(mail, "ROGUE", 60) and not Score.CanUse(plate, "HUNTER", 60))
assert(Score.CanUse({ cls = 4, sub = 1 }, "MAGE", 1) and not Score.CanUse({ cls = 4, sub = 2 }, "PRIEST", 60))
-- Shields, relics, wands, weapon skills, class mask, required level.
local shield, wand = { cls = 4, sub = 6 }, { cls = 2, sub = 19 }
assert(Score.CanUse(shield, "SHAMAN", 10) and not Score.CanUse(shield, "ROGUE", 10) and not Score.CanUse(shield, "DRUID", 10))
assert(Score.CanUse({ cls = 4, sub = 7 }, "PALADIN", 10) and not Score.CanUse({ cls = 4, sub = 8 }, "PALADIN", 10) and Score.CanUse({ cls = 4, sub = 8 }, "DRUID", 10))
assert(Score.CanUse(wand, "MAGE", 5) and not Score.CanUse(wand, "WARRIOR", 5))
assert(Score.CanUse({ cls = 2, sub = 8 }, "WARRIOR", 5) and not Score.CanUse({ cls = 2, sub = 8 }, "ROGUE", 5) and not Score.CanUse({ cls = 2, sub = 7 }, "PRIEST", 5))
assert(Score.CanUse({ cls = 4, sub = 0 }, "MAGE", 1), "rings, necks, trinkets")
assert(not Score.CanUse({ cls = 4, sub = 1, rl = 21 }, "MAGE", 20))
local mageOnly = { cls = 4, sub = 1, allow = 128 }
assert(Score.CanUse(mageOnly, "MAGE", 60) and not Score.CanUse(mageOnly, "PRIEST", 60) and Score.CanUse({ cls = 4, sub = 1, allow = -1 }, "PRIEST", 60))
assert(not Score.CanUse({ cls = 4, sub = 1 }, "DEATHKNIGHT", 60), "no such class here")

-- Slots: rings both fingers, one-handers in the off hand only for dual wielders.
assert(#Score.SlotsFor(11) == 2 and Score.SlotsFor(20)[1] == 5 and Score.SlotsFor(26)[1] == 18 and Score.SlotsFor(18) == nil)
assert(#Score.SlotsFor(13, "ROGUE") == 2 and #Score.SlotsFor(13, "PALADIN") == 1)

-- Hands rules: twoHand and offhand.
local prot, fury, mage, enh = Weights.WARRIOR.prot, Weights.WARRIOR.fury, Weights.MAGE.frost, Weights.SHAMAN.enh
assert(not Score.Fits(17, 16, prot) and Score.Fits(17, 16, arms) and not Score.Fits(13, 16, arms) and Score.Fits(15, 18, arms))
assert(Score.Fits(14, 17, prot) and not Score.Fits(13, 17, prot) and not Score.Fits(23, 17, prot) and Score.Fits(13, 16, prot))
assert(Score.Fits(13, 17, fury) and not Score.Fits(14, 17, fury) and Score.Fits(23, 17, mage) and not Score.Fits(14, 17, mage))
assert(Score.Fits(14, 17, enh) and Score.Fits(23, 17, Weights.PALADIN.holy) and Score.Fits(14, 17, Weights.PALADIN.holy))

-- Judge: reasons, the level an item becomes usable, notes.
st = build("HUNTER", "mm", 30, { equipped = { [5] = { slot = 5, cls = 4, sub = 2, stats = { agi = 70 } } } })
v = Score.Judge({ cls = 4, sub = 3, rl = 25, slot = 5, stats = { agi = 20 } }, st)
assert(v.canUse == false and v.reason == "level" and v.fromLevel == 40, "mail at 40")
v = Score.Judge({ cls = 4, sub = 2, rl = 33, slot = 5, stats = { agi = 20 } }, st)
assert(v.canUse == false and v.fromLevel == 33)
v = Score.Judge({ cls = 4, sub = 4, rl = 10, slot = 5, stats = {} }, st)
assert(v.canUse == false and v.reason == "class" and v.fromLevel == nil)
v = Score.Judge({ cls = 4, sub = 0, rl = 1, slot = 24, stats = {} }, st)
assert(v.canUse and v.reason == "slot" and v.gain == nil, "ammo has no slot of ours")
v = Score.Judge({ cls = 2, sub = 5, slot = 17, stats = { str = 9 } }, build("WARRIOR", "prot", 30))
assert(v.canUse and v.reason == "spec" and v.gain == nil, "prot: no 2H")
assert(Score.Judge({ cls = 4, sub = 2, slot = 5, fx = true, stats = { agi = 80 } }, st).reason == "effects")
assert(Score.Judge({ cls = 4, sub = 2, slot = 5, rs = true, stats = { agi = 80 } }, st).reason == "random")
assert(Score.Judge({ cls = 4, sub = 2, slot = 5, stats = { agi = 80 } }, st).reason == nil)
-- Equip profession gate: missing or below rank is "skill", never an upgrade; an itemID finds the gate in ns.Items.
local goggles = { cls = 4, sub = 2, slot = 1, skill = { 202, 140 }, stats = { agi = 30 } }
v = Score.Judge(goggles, st)
assert(v.canUse == false and v.reason == "skill" and v.skill[1] == 202 and v.skill[2] == 140 and not v.upgrade, "no engineering")
assert(Score.Judge(goggles, build("HUNTER", "mm", 30, { skills = { [202] = 120 } })).reason == "skill", "rank too low")
v = Score.Judge(goggles, build("HUNTER", "mm", 30, { skills = { [202] = 140 } }))
assert(v.canUse and v.upgrade, "engineer")
assert(Score.Judge({ cls = 4, sub = 4, slot = 1, skill = { 202, 140 }, stats = {} }, st).reason == "class", "class first")
assert(not Score.CanUse(goggles, "HUNTER", 30, {}) and Score.CanUse(goggles, "HUNTER", 30, { [202] = 150 }) and Score.CanUse(goggles, "HUNTER", 30))
local ns = W.ns
ns.Items = ns.Items or {}
ns.Items[990001] = { slot = 12, cls = 4, sub = 0, skill = { 202, 140 }, stats = {} }
assert(Score.Judge({ itemID = 990001, slot = 12, cls = 4, sub = 0, stats = { agi = 5 } }, st).reason == "skill", "live item: gate from ns.Items")
ns.Items[990001] = nil

-- Live stats: GetItemStats keys mapped (spell hit/crit onto hit/crit), unknown and secret values skipped.
C_Item = { GetItemStats = function() return { ITEM_MOD_STRENGTH_SHORT = 5, RESISTANCE0_NAME = 100, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 12.5, ITEM_MOD_STAMINA_SHORT = "secret", ITEM_MOD_HIT_SPELL_RATING_SHORT = 7, ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = 6, WEIRD = 1 } end }
issecretvalue = function(x) return x == "secret" end
local stats, dps = Score.LinkStats("|Hitem:1|h")
assert(stats.str == 5 and stats.armor == 100 and stats.sta == nil and stats.hit == 7 and stats.sp_shadow == 6 and dps == 12.5, "live school damage reads like the data (list and tooltip agree)")
issecretvalue, C_Item = nil, nil

-- Why: rows sum to Value - Base; over lists what goes; half a 2H for a 1H; capped hit carries the capped value.
local function sum(why)
	local t = 0
	for _, r in ipairs(why.rows) do t = t + r.value end
	return t
end
local function rowOf(why, key)
	for _, r in ipairs(why.rows) do if r.key == key then return r end end
end
local chest20 = { slot = 5, cls = 4, sub = 3, stats = { str = 4, sta = 6 } }
st = build("PALADIN", "ret", 25, { equipped = { [5] = chest20 } })
local leather = { slot = 5, cls = 4, sub = 2, stats = { str = 10, sta = 6, int = 3 } }
local why = Score.Why(leather, st, 5)
assert(near(sum(why), Score.Value(leather, st, 5) - Score.Base(5, 5, st)) and why.over[1] == chest20 and #why.over == 1 and why.factor == 0.9)
assert(rowOf(why, "str").amount == 6 and not rowOf(why, "nope") and math.abs(why.rows[1].value) >= math.abs(why.rows[#why.rows].value))
local m1, o1 = { slot = 13, cls = 2, sub = 7, stats = { str = 3 }, dps = 10 }, { slot = 13, cls = 2, sub = 7, stats = { sta = 4 }, dps = 8 }
st = build("WARRIOR", "fury", 30, { equipped = { [16] = m1, [17] = o1 } })
local great = { slot = 17, cls = 2, sub = 8, stats = { str = 12 }, dps = 20, spd = 3.6 }
why = Score.Why(great, st, 16)
assert(#why.over == 2 and why.over[1] == m1 and why.over[2] == o1 and near(sum(why), Score.Value(great, st, 16) - Score.Base(17, 16, st)), "2H over the pair")
st = build("WARRIOR", "fury", 30, { equipped = { [16] = great } })
why = Score.Why(m1, st, 17)
assert(#why.over == 1 and why.over[1] == great and near(sum(why), Score.Value(m1, st, 17) - Score.Base(13, 17, st)) and near(rowOf(why, "str").amount, 3 - 6), "1H over half a 2H")
st = build("WARRIOR", "arms", 60, { totals = { hit = 70 } })
why = Score.Why(hitRing, st, 11)
assert(#why.over == 0 and near(rowOf(why, "hit").value, 10 * 1.1) and rowOf(why, "hit").amount == 30, "capped hit: capped value, raw amount")
assert(Score.Why({ slot = 5, cls = 4, sub = 2, fx = true, rs = true, stats = { agi = 1 } }, build("ROGUE", "combat", 20), 5).notes.effects)

-- Judge: empty on an empty slot; a not-yet-wearable item still has gain and slot.
st = build("HUNTER", "mm", 30, { equipped = { [5] = { slot = 5, cls = 4, sub = 2, stats = { agi = 10 } } } })
assert(Score.Judge({ slot = 1, cls = 4, sub = 2, stats = { agi = 5 } }, st).empty == true and not Score.Judge({ slot = 5, cls = 4, sub = 2, stats = { agi = 50 } }, st).empty)
local tiny = Score.Judge({ slot = 2, cls = 4, sub = 0, stats = { sta = 1 } }, st)
assert(tiny.empty and tiny.gain < Score.THRESHOLD and tiny.upgrade, "any gain on an empty slot is an upgrade")
assert(not Score.Judge({ slot = 5, cls = 4, sub = 2, stats = { agi = 10, sta = 1 } }, st).upgrade, "a worn slot still needs the threshold")
v = Score.Judge({ slot = 5, cls = 4, sub = 2, rl = 33, stats = { agi = 50 } }, st)
assert(v.reason == "level" and v.canUse == false and v.slot == 5 and v.gain > 0 and v.upgrade and v.empty == false)

-- Client weapon skills (SkillLineAbility): paladins train one-handed axes, warriors daggers. A class-locked item
-- (ItemSparse AllowableClass) stays unusable, neck and trinket too: Maelstrom's Tendril is rogue-only.
assert(Score.CanUse({ cls = 2, sub = 0 }, "PALADIN", 10) and Score.CanUse({ cls = 2, sub = 15 }, "WARRIOR", 10))
assert(not Score.CanUse({ cls = 2, sub = 15, allow = 8 }, "WARRIOR", 10) and not Score.CanUse({ cls = 4, sub = 0, allow = 4 }, "WARLOCK", 60))

-- Without dual wield a main-hand 1H leaves the off hand empty: it replaces the whole worn 2H (Shadowblade vs a 2H, enh).
local twoH = { slot = 17, cls = 2, sub = 1, stats = {}, dps = 41.86, spd = 3.5 }
local enh = build("SHAMAN", "enh", 40, { equipped = { [16] = twoH } })
local dagger = { slot = 13, cls = 2, sub = 15, stats = {}, dps = 38.89, spd = 1.8 }
assert(near(Score.Base(13, 16, enh), enh.wornValue[16]) and Score.Judge(dagger, enh).gain < 0, "enh: lower-DPS 1H loses to the 2H")
assert(near(Score.Base(14, 17, enh), enh.wornValue[16] / 2), "a shield still takes half")
local why = Score.Why(dagger, enh, 16)
assert(near(why.rows[1].amount, 38.89 - 41.86), "Why: the whole 2H's DPS goes")
local fury = build("WARRIOR", "fury", 40, { equipped = { [16] = twoH } })
assert(near(Score.Base(13, 16, fury), fury.wornValue[16] / 2), "dual wield: the other half is the off hand")

-- Damage-only spell power (spdmg): a spell power point for damage specs, a school share of one for healers.
local healer, caster = build("PRIEST", "holy", 60), build("MAGE", "fire", 60)
local function neck(stats) return { slot = 2, cls = 4, sub = 0, stats = stats } end
assert(Score.Value(neck({ heal = 20, spdmg = 7 }), healer, 2) < Score.Value(neck({ heal = 20, sp = 7 }), healer, 2) - 0.8 * 7 * healer.w.sp, "healer: spdmg far below sp")
assert(near(Score.Value(neck({ spdmg = 7 }), caster, 2), Score.Value(neck({ sp = 7 }), caster, 2)), "caster: spdmg = sp")

-- Weight profiles in Build: a store's profile picks the stat table (a bracket below 60), its level mods still apply;
-- leveling is the default; easygear has its own cache entry; a multiplier edited in place counts after EG_WEIGHTS_CHANGED.
local SW = W.ns.StatWeights
W.ns.WeightProfiles.leveling = { WARRIOR = { arms = { max = Weights.WARRIOR.arms.max, brackets = { { upTo = 39, stats = { str = 2, agi = 0 } } } } } }
local function arms(level, weights) return Score.Build({ class = "WARRIOR", spec = "arms", level = level, weights = weights, equipped = {}, totals = {}, skills = {} }) end
local lev, eg = arms(30, { profile = "leveling" }), arms(30, { profile = "easygear" })
assert(lev.profile == "leveling" and eg.profile == "easygear" and lev.w ~= eg.w)
assert(lev.w.str == 2 and lev.w.agi == 0 and lev.w.sta == W.ns.LevelMods.sta, "bracket stats with the leveling floors")
assert(arms(45, { profile = "leveling" }).w.str == arms(45, { profile = "easygear" }).w.str, "past the brackets: max")
assert(arms(30).w == lev.w and SW.For(nil, "arms") == "leveling", "default leveling")
local store = { profile = "custom", base = "leveling", mult = { arms = { str = 1.5 } } }
assert(arms(30, store).w.str == 3)
store.mult.arms.str = 2
assert(arms(30, store).w.str == 3, "cached until the message")
W.ns.Fire("EG_WEIGHTS_CHANGED")
assert(arms(30, store).w.str == 4, "re-resolved after EG_WEIGHTS_CHANGED")

-- A fitted bracket (Data/WeightsLeveling.lua) is the weights in use: no leveling floors or wand override; solo still adds.
local fitted = W.ns.WeightProfiles.leveling
W.ns.WeightProfiles.leveling = { WARRIOR = { arms = { max = Weights.WARRIOR.arms.max, fitted = true, brackets = { { upTo = 39, stats = { str = 2, agi = 0 } } } } } }
local fw = arms(30, { profile = "leveling" }).w
assert(fw.str == 2 and fw.sta == nil and fw.armor == nil and fw.hp5 == nil, "fitted: no leveling floors")
local solo = Score.Build({ class = "WARRIOR", spec = "arms", level = 30, solo = true, weights = { profile = "leveling" }, equipped = {}, totals = {}, skills = {} })
assert(near(solo.w.sta, W.ns.SoloMods.sta), "fitted: solo adds")
assert(arms(45, { profile = "leveling" }).w.str == arms(45, { profile = "easygear" }).w.str, "fitted: past the brackets, max with the floors")

-- A profile spec with suffix = "best": an unrolled random-suffix row (rsMean) scores its base stats plus the pool's best
-- suffix for the spec; without it (Gear Herald) the mean; a link (no rsMean) keeps its own roll. Roll = floor(share × rsb / 10000 + 0.5).
local function best(s) return setmetatable({ suffix = "best" }, { __index = s }) end
W.ns.WeightProfiles.leveling = { WARRIOR = { arms = best(Weights.WARRIOR.arms) }, MAGE = { frost = best(Weights.MAGE.frost) } }
local items, pools, suffixes = ns.Items, ns.SuffixPools, ns.Suffixes
ns.Items = { [990002] = { slot = 5, cls = 4, sub = 1, stats = { armor = 20 }, rs = true, rsp = 1, rsb = 10, rsMean = { armor = 20, str = 3.5, sta = 3.5, int = 3.5, spi = 3.5 } } }
ns.SuffixPools = { [1] = { 11, 12 } }
ns.Suffixes = { [11] = { n = "of the Bear", stats = { str = 6666, sta = 6666 } }, [12] = { n = "of the Owl", stats = { int = 6666, spi = 6666 } } }
local robe = { itemID = 990002, slot = 5, cls = 4, sub = 1, rs = true, rsMean = ns.Items[990002].rsMean, stats = ns.Items[990002].rsMean }
local function as(stats) return { slot = 5, cls = 4, sub = 1, stats = stats } end
local function spec(class, key, profile) return Score.Build({ class = class, spec = key, level = 30, weights = { profile = profile }, equipped = {}, totals = {}, skills = {} }) end
local warrior, mage = spec("WARRIOR", "arms", "leveling"), spec("MAGE", "frost", "leveling")
assert(near(Score.Value(robe, warrior, 5), Score.Value(as({ armor = 20, str = 7, sta = 7 }), warrior, 5)), "warrior: of the Bear")
assert(near(Score.Value(robe, mage, 5), Score.Value(as({ armor = 20, int = 7, spi = 7 }), mage, 5)), "mage: of the Owl")
local egWarrior = spec("WARRIOR", "arms", "easygear")
assert(near(Score.Value(robe, egWarrior, 5), Score.Value(as(robe.rsMean), egWarrior, 5)), "easygear: the mean")
local ret = spec("PALADIN", "ret", "leveling")
assert(not ret.bestSuffix and near(Score.Value(robe, ret, 5), Score.Value(as(robe.rsMean), ret, 5)), "leveling spec without the flag: the mean")
local link = { itemID = 990002, slot = 5, cls = 4, sub = 1, stats = { armor = 20, int = 7, spi = 7 } }
assert(near(Score.Value(link, warrior, 5), Score.Value(as(link.stats), warrior, 5)), "a link keeps its roll")
ns.Items, ns.SuffixPools, ns.Suffixes = items, pools, suffixes
W.ns.WeightProfiles.leveling = fitted

io.stdout:write("score_spec: all checks passed\n")
