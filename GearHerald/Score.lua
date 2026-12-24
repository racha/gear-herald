-- Gear Herald scoring: capped EP with weapon-set comparison (docs/scoring-research.md section 4), who can wear what,
-- and the cached per-link verdict for tooltips and bag arrows.
--   Score.Resolve(spec, level, solo, stats?, mult?, fitted?)  the flat weight table in use: stats (default spec.max; a
--                         profile's bracket from ns.StatWeights.Get); below 60 the doc's leveling modifiers (ns.LevelMods)
--                         and the wand weight by level; a fitted bracket (already the weights in use) gets only the doc's
--                         sta, hp5 and armor floors (a healer's armor floor is half; dps roles only in solo mode, else
--                         the armorTie floor);
--                         ns.SoloMods in solo mode; a healer's sp at least its heal and Spirit at most spec.spiInt × Int;
--                         then each weight × mult[stat] (a 1.0.x custom store passed by code).
--   Score.WeightsFor(class, specKey, level, solo, weights?)  w, profile: the custom profile the weights store uses for
--                         the spec as written (profile "custom"), else Resolve with its base (ns.StatWeights.For; default
--                         the player's store); cleared on EG_WEIGHTS_CHANGED.
--   Score.Caps(spec, level, dw, totals?)  caps = { [stat] = { {upTo rating, factor}, ... } } (the dual-wield hit segment
--                         counts only for a non-ranged spec whose scored set holds an off-hand weapon) and the player's totals
--                         { [stat] = rating } (live GetCombatRating plus talent hit, else totals or 0); rates are ns.Ratings.
--   Score.Build(o)        st for o = { class, level, spec (key), solo, weights?, equipped?, totals?, skills? }: { class, level,
--                         spec, specKey, school, w, profile, bestSuffix, caps, totals, dw, solo (leveling only), worn, sets = { [setID] =
--                         worn pieces }, wornValue, skills }; w from Score.WeightsFor (weights defaults to the player's
--                         store), equipped to Score.Equipped(), skills ({ [skillLine] = rank | false }) to a lazy read of
--                         the client's skill lines.
--   Score.Value(item, st, slot)  Σ w·stat (capped stats only for the part between the player's total without that
--                         slot and the cap; when the profile's spec says suffix = "best", an unrolled random-suffix row
--                         (rsMean, a data row; links carry their real roll) counts its base stats plus its pool's best
--                         suffix for w, else rsMean) + weapon DPS·w (off-hand ×0.5, dagger bonus) × main-hand speed (slow specs) × armor-type
--                         factor, + Score.Fx. item = ns.Items-shaped { itemID?, slot = invType, cls, sub, stats, dps, spd,
--                         set? }. A one-school spell damage stat (sp_<school>) weighs w.sp × ns.SchoolShare; damage-only spell power
--                         (spdmg) w.sp, for healers × their largest school share.
--   Score.Fx(item, st, slot)  total, rows: the item's own effects (ns.Effects[itemID]) and its set marginal (the
--                         ns.SetEffects threshold it completes, from st.sets without the piece in slot), each part capped
--                         at max(Fx.CAP · stat value, Fx.FLOOR · level). A proc fires at most as often as its trigger (spell casts none
--                         for warriors, rogues, hunters; melee swings none from held items, relics or a ranged spec's off
--                         hand, a tenth from a ranged spec's main-hand weapon; hits taken for tanks and solo melee only) and once a cooldown (under 1 s = none). rows = { { label, kind, unit = "dps"|"hps"|
--                         "stat"|"ep", amount, stat?, value, est?, cond?, c, set? } }, value descending, zero rows
--                         dropped. 0, {} without itemID or without Data/Effects.lua.
--   Score.Why(item, st, slot)  { rows = { { key, amount, weight, value } }, fx, fxCapped, over, factor, notes }: what the
--                         item adds over what it replaces in slot (over: 0-2 worn entries; Score.Base's share of a worn 2H for a 1H), per
--                         stat, |value| descending, zero rows dropped; fx = Score.Fx rows of the item minus those of what
--                         it replaces, merged by label and stat; Σ value + Σ fx value = Value - Base. Weapon DPS keys:
--                         dps, rdps, wand. notes.effects = an effect with no value yet (ns.FxLeft, else item.fx).
--   Score.ArmorFactor(item, class, level, role, solo)  ns.ArmorSteps[role] by steps below the heaviest type the class
--                         wears; melee only in solo mode.
--   Score.Pct(delta, base, level)  display % = delta / max(base, FLOOR · level).
--   Score.Base(invType, slot, st)  the worn value a candidate for slot is measured against (weapon sets; a main-hand 1H
--                         without dual wield replaces a whole worn 2H, with it half).
--   Score.Range(itemID, st, only?)  lo, hi: the display % of the worst and best roll in the ns.Items entry's random-suffix
--                         pool (its best slot of Score.SlotsFor, or only); nil without a pool, rsb or a fitting slot.
--   Score.Judge(item, st, only)  { canUse, reason, fromLevel, gain, slot, upgrade, empty, skill, lo, hi, other }. reason: "class" | "level" |
--                         "skill" (st.skills lacks the profession or rank of item.skill = { skillLine, rank }, or of the
--                         ns.Items entry of item.itemID; skill is that pair) | "slot" | "spec" when not judged ("level" still has gain, slot, upgrade, empty as if wearable
--                         now, at st.level; Score.ForLink and Suggest.For re-judge at fromLevel); "effects" (an effect without
--                         a value yet) or "random" (unrolled suffix scored on base stats) as a note. upgrade = gain ≥
--                         Score.THRESHOLD, or any gain on an empty slot; empty = the slot holds nothing worth anything. lo, hi
--                         (Score.Range) only for an unrolled random-suffix link (item.link and item.rsMean) with a gain;
--                         gain and upgrade stay on the pool mean. other = { slot, gain }: the second slot compared, only on a
--                         usable verdict without lo, hi and when both slots hold an item.
--   Score.ReqLevel(item)  effective required level 0..60: rl when > 1, else the lowest quest src lvl (vanilla quest
--                         rewards carry rl 0 or 1; the quest gates them), else il - 5.
--   Score.CanUse(item, class, level, skills?)  false also when skills is given and lacks the item's profession or rank.
--   Score.SlotsFor(invType, class), Score.Fits(invType, slot, spec, dw)  (a ranged spec never fits a thrown weapon: hunter
--                         shots need a bow, gun or crossbow; a worn thrown weapon gives it no rdps).
--   Score.State(level)    Build for the player now. Score.ForLink(link)  Judge for the player plus best (no carried
--                         item gains more there; an ignored item is never best nor counted as carried); a level-gated
--                         item (reason "level") keeps canUse, reason and fromLevel, with gain, slot, upgrade, empty, lo and hi from
--                         Judge at Score.State(fromLevel), the level it is worn at, as Suggest.For scores it; an item not
--                         worn, carried, banked or on the AH whose ns.Items sources are all out of reach (Effort.Best
--                         with the player's source kinds, no zone or effort limit) is no upgrade, reason "source";
--                         cached, cleared on gear, spec, level, bag, rating, prefs, weights changes, AH scans and loaded items; a
--                         verdict on an item the client has not loaded is not cached. Score.Current()  the State ForLink
--                         scores with, built once per cache generation.
--   Score.LinkStats(link, cls), Score.FromLink(link), Score.Equipped()  live item readers (C_Item.GetItemStats; a
--                         rolled random suffix comes back with its real stats, a link without one scores the data's rsMean;
--                         weapon DPS and speed from the tooltip). FromLink's second value: the client has loaded the item.
local _, ns = ...
local Score = {}
ns.Score = Score

local NONE = {}
local ARMOR, WEAPON = 4, 2
local SHIELD, LIBRAM, IDOL, TOTEM = 6, 7, 8, 9
local TWO_HAND, ONE_HAND, FINGER, TRINKET = 17, 13, 11, 12
local WAND, DAGGER = 19, 15
local THROWN = 25
-- A hunter's melee weapon: procs fire this share of the full rate (the hunter mostly shoots), and its DPS weight stays at
-- most RANGED_DPS, so stats decide and DPS only breaks near-ties.
local RANGED_MELEE, RANGED_DPS = 0.1, 0.05

Score.THRESHOLD = 3
-- The % is measured against the worn item (as RestedXP does); FLOOR EP per level only stands in for a near-empty slot, so a gray
-- or missing piece reads +150%, not +8000%. It was 2, which at level 14 divided by 28 EP instead of a 7 EP chest and showed a third.
Score.FLOOR = 0.5

---------------------------------------------------------------------------------------------------------------------
-- Weights

local resolved = {}

-- Keyed by the stat and mult tables; mult is edited in place, so EG_WEIGHTS_CHANGED empties the cache.
function Score.Resolve(spec, level, solo, stats, mult, fitted)
	local leveling = level < 60
	solo = solo and leveling
	stats = stats or spec.max
	fitted = fitted and leveling
	local wandLow = level < ns.WAND.until_
	local key = tostring(spec) .. tostring(stats) .. tostring(mult) .. (leveling and "L" or "M") .. (solo and "S" or "") .. (wandLow and "W" or "") .. (fitted and "F" or "")
	if resolved[key] then return resolved[key] end

	local w, role = {}, spec.role
	for k, v in pairs(stats) do w[k] = v end
	local caster, healer = role == "caster", role == "healer"
	if (caster or healer) and not fitted then w.wand = wandLow and ns.WAND.low or ns.WAND.high end
	if leveling then
		local mods, tank = ns.LevelMods, spec.tank
		local hp5 = tank and mods.tankHp5 or mods.hp5
		if not fitted then
			for k, m in pairs(mods.mult) do if w[k] then w[k] = w[k] * m end end
			if role == "melee" or role == "ranged" or tank then
				for k, m in pairs(mods.physical) do if w[k] then w[k] = w[k] * m end end
			end
			w.hp5 = hp5
			if caster then
				w.int = math.max(w.int or 0, mods.casterInt)
				w.spi = math.max(w.spi or 0, spec.wlock and mods.warlockSpi or mods.casterSpi)
			end
			if healer then for k, v in pairs(mods.healer) do w[k] = v end end
		end
		-- Survival floors hold for fitted brackets too: the fit drops armor or sta in some (shadow upTo 14, prot 20-24).
		-- Dps roles get them only with Extra survival: the dps sims give sta and armor no value.
		if solo or tank or healer then
			w.sta = math.max(w.sta or 0, mods.sta)
			w.hp5 = math.max(w.hp5 or 0, hp5)
		end
		w.armor = math.max(w.armor or 0, tank and mods.tankArmor or healer and mods.healerArmor or solo and mods.armor or mods.armorTie)
	end
	if solo then
		local mods = ns.SoloMods
		w.sta, w.armor = (w.sta or 0) + mods.sta, (w.armor or 0) + mods.armor
		if caster or healer then
			w.int, w.spi, w.mp5 = (w.int or 0) + mods.casterInt, (w.spi or 0) + mods.casterSpi, (w.mp5 or 0) + mods.casterMp5
		end
	end
	-- Spell power heals point for point; fitted brackets that weigh it below healing undervalue it.
	if healer then w.sp = math.max(w.sp or 0, w.heal or 0) end
	if spec.spiInt and w.spi then w.spi = math.min(w.spi, (w.int or 0) * spec.spiInt) end
	-- Last, so ×M scales the weight in use: the healer table and the floors above would overwrite an earlier one.
	for k, m in pairs(mult or NONE) do if w[k] then w[k] = w[k] * m end end
	resolved[key] = w
	return w
end
ns.On("EG_WEIGHTS_CHANGED", function() resolved = {} end)

-- w, profile for class/specKey at level from the weights store (default the player's, ns.StatWeights.Store()): a custom
-- profile's stats as written (profile "custom"; no level modifiers or floors, the hit caps still apply in Value), else
-- Default's base resolved. nil for an unknown spec.
function Score.WeightsFor(class, specKey, level, solo, weights)
	local spec = ns.Weights[class] and ns.Weights[class][specKey]
	if not spec then return nil end

	local SW = ns.StatWeights
	local profile, mult, custom = SW.For(weights or SW.Store(), specKey)
	if custom then return custom, "custom" end

	local stats, fitted = SW.Get(class, specKey, level, profile)
	return Score.Resolve(spec, level, solo, stats, mult, fitted), profile
end

---------------------------------------------------------------------------------------------------------------------
-- Caps

local CR = { hit = { melee = CR_HIT_MELEE or 6, spell = CR_HIT_SPELL or 8 }, expertise = CR_EXPERTISE or 24, def = CR_DEFENSE_SKILL or 2 }

local function number(fn, ...)
	if not fn then return nil end
	local ok, v = pcall(fn, ...)
	if not ok or ns.Secret(v) or type(v) ~= "number" then return nil end
	return v
end

-- Rating per 1% (per defense point) and the rating the player has. The probe found Forever's rates flat at every
-- level, so the table is the rate; only the player's rating is read live.
local function live(stat, index, extraPct)
	local per = ns.Ratings[stat]
	return per, (number(GetCombatRating, index) or 0) + (extraPct or 0) * per
end

function Score.Caps(spec, level, dw, totals)
	local C, caps, have = ns.Caps, {}, {}
	local mode = level < 60 and C.leveling or C.max
	local talentHit = spec.hit == "spell" and number(GetSpellHitModifier) or number(GetHitModifier)

	local per, total = live("hit", CR.hit[spec.hit], talentHit)
	caps.hit, have.hit = { { mode[spec.hit] * per, 1 } }, total
	if dw then caps.hit[2] = { mode.dw * per, ns.DW_HIT_SHARE } end

	per, total = live("expertise", CR.expertise)
	caps.expertise, have.expertise = { { C.expertise * per, 1 } }, total
	if spec.tank then caps.expertise[2] = { C.tankExpertise * per, ns.PARRY_EXPERTISE_SHARE } end

	if spec.tank then
		per, total = live("def", CR.def)
		caps.def, have.def = { { C.def * per, 1 } }, total
	end
	return caps, totals or have
end

-- The weighted share of x rating added on top of from, across the first n cap segments; nothing past the last one.
local function capped(x, from, segments, n)
	local sum, lo = 0, 0
	for i = 1, n do
		local seg = segments[i]
		local a, b = math.max(from, lo), math.min(from + x, seg[1])
		if b > a then sum = sum + (b - a) * seg[2] end
		lo = seg[1]
	end
	return sum
end

---------------------------------------------------------------------------------------------------------------------
-- Value

local RANGED_SLOT, OFF_HAND = 18, 17

-- Cap segments in use: the dual-wield hit segment only while the scored set holds an off-hand weapon, never for a
-- ranged spec. An enchant (no invType) rides the worn off hand.
local function segmentCount(key, segments, item, slot, st)
	if key ~= "hit" or not segments[2] then return #segments end
	if st.spec.role == "ranged" or slot == 16 and item.slot == TWO_HAND then return 1 end
	local off = slot == OFF_HAND and item.slot and item or (st.worn or NONE)[OFF_HAND]
	return off and off.cls == WEAPON and #segments or 1
end

-- Damage-only spell power: a spell power point for damage specs; healers count only their largest school share of it.
local function spellDamage(st)
	local sp = st.w.sp or 0
	if st.spec.role ~= "healer" then return sp end

	local share = 0
	for school, n in pairs(st.school or NONE) do if school ~= "under40" and n > share then share = n end end
	return sp * share
end

-- A one-school spell damage point is worth the spec's share of that school of a spell power point.
local function weightOf(key, st)
	local w = st.w[key]
	if w then return w end
	if key == "spdmg" then return spellDamage(st) end

	local school = key:match("^sp_(%a+)$")
	if not school then return nil end
	local share = st.school or NONE
	return (share[school] or st.level < 40 and share.under40 or 0) * (st.w.sp or 0)
end

-- The stats suffix id adds to an item of suffix base rsb.
local function rollStats(id, rsb)
	local roll = {}
	for key, share in pairs(((ns.Suffixes or NONE)[id] or NONE).stats or NONE) do roll[key] = math.floor(share * rsb / 10000 + 0.5) end
	return roll
end

-- A profile spec with suffix = "best" (as Forever Leveling BiS ranks): an unrolled random-suffix row scores as the roll a
-- player would hunt for, its base stats plus the pool's suffix worth most at w; otherwise the pool mean (rsMean). Per st.
local function suffixed(item, st)
	local data = st.bestSuffix and item.rsMean and item.itemID and (ns.Items or NONE)[item.itemID]
	local pool = data and data.rsb and (ns.SuffixPools or NONE)[data.rsp]
	if not pool then return item.stats end

	st.suffixed = st.suffixed or {}
	if st.suffixed[item.itemID] then return st.suffixed[item.itemID] end

	local best, bestValue = nil, -math.huge
	for _, id in ipairs(pool) do
		local roll, value = rollStats(id, data.rsb), 0
		for key, x in pairs(roll) do value = value + x * (weightOf(key, st) or 0) end
		if value > bestValue then best, bestValue = roll, value end
	end
	local stats = {}
	for key, x in pairs(data.stats or NONE) do stats[key] = x end
	for key, x in pairs(best or NONE) do stats[key] = (stats[key] or 0) + x end
	st.suffixed[item.itemID] = stats
	return stats
end

-- { [key] = { amount, weight, value } } before the item multiplier, and that multiplier (armor type × main-hand speed).
local function parts(item, st, slot)
	local w, caps, totals, spec = st.w, st.caps or NONE, st.totals or NONE, st.spec
	local own = st.worn and st.worn[slot]
	local ownStats = own and own.stats or NONE
	local out = {}
	for key, x in pairs(suffixed(item, st) or NONE) do
		local weight = weightOf(key, st)
		if weight then
			local segments, counted = caps[key], x
			if segments then counted = capped(x, math.max(0, (totals[key] or 0) - (ownStats[key] or 0)), segments, segmentCount(key, segments, item, slot, st)) end
			out[key] = { amount = x, weight = weight, value = counted * weight }
		end
	end

	local dps = item.dps or 0
	if dps > 0 then
		local key = item.sub == WAND and "wand" or slot == RANGED_SLOT and "rdps" or "dps"
		local counted, weight = dps, w[key] or 0
		-- Every hunter shot needs a bow, gun or crossbow; a worn thrown weapon shoots none.
		if spec.role == "ranged" then
			if key == "dps" then weight = math.min(weight, RANGED_DPS) end
			if key == "rdps" and item.slot == THROWN then weight = 0 end
		end
		if item.cls == WEAPON and slot == OFF_HAND then counted = counted * 0.5 end
		if spec.dagger and slot == 16 and item.sub == DAGGER then counted = counted * 1.1 end
		out[key] = { amount = dps, weight = weight, value = counted * weight }
	end

	local mult = Score.ArmorFactor(item, st.class, st.level, spec.role, st.solo)
	-- Classic: special attacks scale with weapon speed, so a slow spec's main hand gains or loses 12% per second from a
	-- typical 3.5 s two-hander or 2.4 s one-hander (the wowsims cells: arms, fury and ret took slow weapons; 4% past 3.0 on
	-- 2Hs alone missed). Two references keep a dual wielder's pair against a 2H where it was.
	local spd = item.cls == WEAPON and slot == 16 and spec.slow and item.spd
	if spd then mult = mult * (1 + 0.12 * (spd - (item.slot == TWO_HAND and 3.5 or 2.4))) end
	return out, mult
end

local function statValue(item, st, slot)
	local p, mult = parts(item, st, slot)
	local sum = 0
	for _, part in pairs(p) do sum = sum + part.value end
	return sum * mult
end

---------------------------------------------------------------------------------------------------------------------
-- Effects: Data/Effects.lua entries (physical units) to EP through the spec's weights (plan db_fx 3.2, 5.3-5.5)

local FERAL = { feralcat = true, feralbear = true }
local UNIT = { dmg = "dps", xatk = "dps", heal = "hps", stat = "stat", mana = "stat", skill = "stat", ep = "ep" }

local function setOf(entry) return entry.itemID and (entry.set or ((ns.Items or NONE)[entry.itemID] or NONE).set) end

local function lowHits(level)
	local at, mult = math.huge, 1
	for upTo, m in pairs(ns.Fx.LOW_HITS) do if level < upTo and upTo < at then at, mult = upTo, m end end
	return mult
end

-- The weapon in hand at: the candidate when it goes in that hand, else the worn one; a 2H candidate leaves no off hand.
local function weaponIn(at, item, slot, st)
	if at == OFF_HAND and slot == 16 and item.slot == TWO_HAND then return nil end

	local entry = slot == at and item or (st.worn or NONE)[at]
	if entry and entry.cls == WEAPON and (entry.spd or 0) > 0 then return entry end
end

-- Classes with no damaging or healing spells in their rotation: spell-cast procs never fire for them.
local NO_SPELLS = { WARRIOR = true, ROGUE = true, HUNTER = true }
local HELD, RELIC = 23, 28

-- Held off-hand items and relics never swing, nor does a ranged spec's off-hand weapon.
local function swings(item, slot, st)
	if item.slot == HELD or item.slot == RELIC then return false end
	return not (slot == OFF_HAND and item.cls == WEAPON and st.spec.role == "ranged")
end

-- Trigger events per minute. A weapon proc counts its own swings; anything else the hands it rides with. Being hit
-- counts for tanks, and for melee only while soloing. Any hit is the ranged shots plus the melee hits, a hunter's at
-- RANGED_MELEE: one shooting is not swinging. Ferals cast nothing in form.
local function events(on, item, slot, st)
	local F, role = ns.Fx, st.spec.role
	if on == "hit" then return events("ranged", item, slot, st) + (swings(item, slot, st) and events("melee", item, slot, st) * (role == "ranged" and RANGED_MELEE or 1) or 0) end
	if on == "spell" then return not NO_SPELLS[st.class] and not FERAL[st.specKey] and F.CASTS[role] or 0 end
	if on == "heal" then return role == "healer" and F.CASTS.healer or 0 end
	if on == "taken" then return (role == "tank" or role == "melee" and st.solo) and F.TAKEN[role] or 0 end
	if on == "ranged" then
		local bow = role == "ranged" and weaponIn(RANGED_SLOT, item, slot, st)
		-- A fresh or unarmed character still shoots and swings: assume an average weapon so procs on armour count.
		return role == "ranged" and 60 / (bow and bow.spd or 2.8) * F.RANGED_SHOTS or 0
	end

	local hits = (F.HITS[role] or 0) * lowHits(st.level)
	if item.cls == WEAPON and (slot == 16 or slot == OFF_HAND) then
		local own = weaponIn(slot, item, slot, st)
		return own and 60 / own.spd * (slot == 16 and hits or 1) or 0
	end
	local main, off = weaponIn(16, item, slot, st), st.dw and weaponIn(OFF_HAND, item, slot, st)
	if not main then return 60 / 2.4 * hits end
	return 60 / main.spd * hits + (off and 60 / off.spd or 0)
end

local function perMinute(e, item, slot, st)
	local on = e.on or "melee"
	if on == "melee" and not swings(item, slot, st) then return 0 end
	-- Only a hunter shoots the ranged slot; on anyone else a bow or gun is worn for its stats.
	if slot == RANGED_SLOT and item.cls == WEAPON and st.spec.role ~= "ranged" then return 0 end
	local share = on == "melee" and st.spec.role == "ranged" and item.cls == WEAPON and (slot == 16 or slot == OFF_HAND) and RANGED_MELEE or 1
	-- A PPM proc with a client trigger fires no more often than that trigger: a spell PPM never procs for a rogue.
	if e.ppm then return math.min(e.ppm * share, e.on and events(on, item, slot, st) or math.huge) end
	return e.pct and e.pct / 100 * events(on, item, slot, st) * share or 0
end

-- A cooldown under 1 s is a client proc-category artefact (10-100 ms), not a real limit: no cooldown.
local function cooldown(e) return e.cd and e.cd >= 1 and e.cd or nil end

-- Fires per second: a timer or on-use runs on its cooldown; a proc waits out its cooldown, then its trigger.
local function rate(e, procs)
	local cd = cooldown(e)
	if not cd then return procs / 60 end
	if not (e.pct or e.ppm) then return 1 / cd end
	return procs > 0 and 1 / (cd + 60 / procs) or 0
end

-- A proc with a cooldown waits out the cooldown, then its trigger: up dur of every max(cd, dur) + 60 / procs seconds.
local function uptime(e, procs)
	if e.up then return e.up end
	if not e.dur then return 0 end
	local cd = cooldown(e)
	if not cd then return 1 - math.exp(-procs * e.dur / 60) end
	if not (e.pct or e.ppm) then return math.min(1, e.dur / math.max(cd, e.dur)) end
	return procs > 0 and e.dur / (math.max(cd, e.dur) + 60 / procs) or 0
end

-- An AI estimate per spec: spec key qualified by class, bare spec key, role; a { atRl, at60 } pair runs linearly on
-- the player's level between the item's required level and 60.
local function estimate(by, item, st)
	local n = by[st.class .. "." .. st.specKey] or by[st.specKey] or by[st.spec.role] or 0
	if type(n) ~= "table" then return n end

	local rl = Score.ReqLevel(item)
	if rl >= 60 then return n[2] end
	local t = math.max(0, math.min(1, (st.level - rl) / (60 - rl)))
	return n[1] + (n[2] - n[1]) * t
end

-- DPS (dmg, xatk), HPS (heal), the average stat (stat), MP5 (mana), skill points or EP (ep) an entry gives.
local function quantity(e, item, slot, st)
	if e.by then return estimate(e.by, item, st) end

	local k, v, procs = e.k, e.v or 0, perMinute(e, item, slot, st)
	if k == "stat" then return v * uptime(e, procs) end
	if k == "skill" or k == "ep" then return v end
	local fires = rate(e, procs)
	if k == "mana" then return v * fires * 5 end
	if k ~= "xatk" then return v * fires end

	local hand = item.cls == WEAPON and (slot == 16 or slot == OFF_HAND) and weaponIn(slot, item, slot, st) or weaponIn(16, item, slot, st)
	if not hand or not hand.dps then return 0 end
	return v * fires * hand.dps * hand.spd
end

local function dpsEP(w, role)
	local F = ns.Fx
	if role == "ranged" then return F.AP_PER_DPS * (w.rap or w.ap or 0) end
	if role == "caster" then return F.SP_PER_DPS * (w.sp or 0) end
	if role == "healer" then return 0 end
	return F.AP_PER_DPS * (w.ap or (w.str or 0) / 2)
end

-- Stat EP of an average amount on top of the item's own stats; capped stats count only up to the cap.
local function statEP(key, avg, item, st, slot)
	local weight = weightOf(key, st)
	if not weight then return 0 end

	local segments = (st.caps or NONE)[key]
	if not segments then return avg * weight end
	local own = ((st.worn or NONE)[slot] or NONE).stats or NONE
	local from = math.max(0, ((st.totals or NONE)[key] or 0) - (own[key] or 0)) + ((item.stats or NONE)[key] or 0)
	return capped(avg, from, segments, segmentCount(key, segments, item, slot, st)) * weight
end

local function condShare(cond, st)
	if not cond then return 1 end
	if cond == "form" then return FERAL[st.specKey] and 1 or 0 end
	local F = ns.Fx
	return F.CREATURE[cond] or F.COND[cond] or 0
end

local function entryEP(e, item, slot, st)
	local main = e.sub and weaponIn(16, item, slot, st)
	if e.sub and (not main or main.sub ~= e.sub) then return 0, 0 end

	local F, w, k = ns.Fx, st.w, e.k
	local q = quantity(e, item, slot, st)
	if k == "stat" then return statEP(e.s, q, item, st, slot), q end
	if k == "dmg" or k == "xatk" then return q * dpsEP(w, st.spec.role), q end
	if k == "heal" then return q * F.STA_PER_HPS * (w.sta or 0), q end
	if k == "mana" then return q * (w.mp5 or 0), q end
	if k == "skill" then return q * (st.level >= 60 and F.SKILL.max or F.SKILL.leveling), q end
	return k == "ep" and q or 0, q
end

local function rowOf(e, item, slot, st, label)
	local F = ns.Fx
	local ep, amount = entryEP(e, item, slot, st)
	local value = ep * condShare(e.cond, st) * (F.CONF_FLOOR + (1 - F.CONF_FLOOR) * (e.c or 1))
	if value == 0 then return nil end
	return { label = label or e.n or e.k, kind = e.k, unit = UNIT[e.k] or "ep", amount = amount, stat = e.k == "stat" and e.s or e.k == "mana" and "mp5" or nil, value = value, est = e.est, cond = e.cond, c = e.c or 1 }
end

-- The set bonus the piece completes: thresholds at exactly the worn count without slot, plus this piece.
local function setRows(item, st, slot)
	local id = setOf(item)
	local bonus = id and ns.SetEffects and ns.SetEffects[id]
	if not bonus then return {} end

	local own = (st.worn or NONE)[slot]
	local n = ((st.sets or NONE)[id] or 0) - (own and setOf(own) == id and 1 or 0)
	local rows = {}
	for _, tier in ipairs(bonus) do
		if tier.at == n + 1 then
			for _, e in ipairs(tier) do
				local name = (e.n or e.k):gsub("^Set %(%d+%):%s*", "")
				local row = rowOf(e, item, slot, st, ("Set (%d of %d): %s"):format(tier.at, bonus.n or tier.at, name))
				if row then
					row.set = true
					rows[#rows + 1] = row
				end
			end
		end
	end
	return rows
end

-- One estimate must not win a slot outright: a part over max(CAP · stat value, FLOOR · level) scales down to it.
local function capRows(rows, base, level)
	local F, sum = ns.Fx, 0
	for _, row in ipairs(rows) do sum = sum + row.value end
	local cap = math.max(F.CAP * base, F.FLOOR * level)
	if sum <= cap then return sum, false end

	for _, row in ipairs(rows) do row.value = row.value * cap / sum end
	return cap, true
end

local function byValue(a, b)
	if a.value ~= b.value then return a.value > b.value end
	return a.label < b.label
end

local function effects(item, st, slot, base)
	local id = item.itemID
	if not id or not (ns.Effects or ns.SetEffects) then return 0, {}, false end

	local rows = {}
	for _, e in ipairs((ns.Effects or NONE)[id] or NONE) do
		local row = rowOf(e, item, slot, st)
		if row then rows[#rows + 1] = row end
	end
	local sets = setRows(item, st, slot)
	local own, ownCapped = capRows(rows, base, st.level)
	local bonus, setCapped = capRows(sets, base, st.level)
	for _, row in ipairs(sets) do rows[#rows + 1] = row end
	table.sort(rows, byValue)
	return own + bonus, rows, ownCapped or setCapped
end

function Score.Fx(item, st, slot)
	local total, rows = effects(item, st, slot, statValue(item, st, slot))
	return total, rows
end

-- Effects add after the armor-type and weapon-speed multiplier: neither scales a proc.
function Score.Value(item, st, slot)
	local base = statValue(item, st, slot)
	return base + (effects(item, st, slot, base))
end

-- An effect with no value yet: Effects.lua's FxLeft once it is loaded, else the data's own flag.
local function unscored(item)
	if ns.Effects and item.itemID then return (ns.FxLeft or NONE)[item.itemID] == true end
	return item.fx == true
end

function Score.Pct(delta, base, level) return delta / math.max(base, Score.FLOOR * level) * 100 end

---------------------------------------------------------------------------------------------------------------------
-- Can use

-- Heaviest armor (Cloth 1 … Plate 4) before and from level 40.
local ARMOR_MAX = { MAGE = { 1, 1 }, PRIEST = { 1, 1 }, WARLOCK = { 1, 1 }, ROGUE = { 2, 2 }, DRUID = { 2, 2 }, HUNTER = { 2, 3 }, SHAMAN = { 2, 3 }, WARRIOR = { 3, 4 }, PALADIN = { 3, 4 } }
local ARMOR_ONLY = { [SHIELD] = { WARRIOR = true, PALADIN = true, SHAMAN = true }, [LIBRAM] = { PALADIN = true }, [IDOL] = { DRUID = true }, [TOTEM] = { SHAMAN = true } }

-- Weapon skills a class can train (Enum.ItemWeaponSubclass). Misc (14) and fishing poles (20) are anyone's.
local function set(...)
	local s = { [14] = true, [20] = true }
	for _, v in ipairs({ ... }) do s[v] = true end
	return s
end
local WEAPONS = {
	WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18), PALADIN = set(0, 1, 4, 5, 6, 7, 8),
	HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
	-- Forever gave rogues one-hand axes (SkillLineAbility 1.60.1, Axes ClassMask 79; Era had none), not two-hand.
	ROGUE = set(0, 2, 3, 4, 7, 13, 15, 16, 18),
	PRIEST = set(4, 10, 15, 19), SHAMAN = set(0, 1, 4, 5, 10, 13, 15), MAGE = set(7, 10, 15, 19), WARLOCK = set(7, 10, 15, 19),
	-- Forever gave druids polearms (SkillLineAbility 1.60.1; Era had none).
	DRUID = set(4, 5, 6, 10, 13, 15),
}
local CLASS_ID = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }

-- Lua 5.1 has no bit operators in the game; the mask bit for class id n is 2^(n-1).
local function allowed(mask, class)
	if not mask or mask <= 0 or not CLASS_ID[class] then return true end
	return math.floor(mask / 2 ^ (CLASS_ID[class] - 1)) % 2 == 1
end
Score.ClassAllowed = allowed

function Score.ReqLevel(item)
	local quest
	for _, s in ipairs(item.src or NONE) do if s.t == "quest" and s.lvl and s.lvl < (quest or math.huge) then quest = s.lvl end end
	-- ponytail: il - 5 is a heuristic for items with no level data; replace it if the generator ever gets one.
	local at = (item.rl or 0) > 1 and item.rl or quest or (item.il or 0) - 5
	return math.max(0, math.min(at, 60))
end

-- The item's equip profession gate { skillLine, rank } when skills does not meet it. Live and copied items find theirs
-- in ns.Items by itemID.
local function missingSkill(item, skills)
	local need = item.skill or (item.itemID and ((ns.Items or NONE)[item.itemID] or NONE).skill)
	if need and skills and (skills[need[1]] or 0) < need[2] then return need end
end

function Score.CanUse(item, class, level, skills)
	if missingSkill(item, skills) then return false end
	if not ARMOR_MAX[class] or Score.ReqLevel(item) > level or not allowed(item.allow, class) then return false end

	local cls, sub = item.cls, item.sub
	if cls == ARMOR then
		if sub >= 1 and sub <= 4 then return sub <= ARMOR_MAX[class][level >= 40 and 2 or 1] end
		if ARMOR_ONLY[sub] then return ARMOR_ONLY[sub][class] == true end
		return sub == 0
	end
	return cls == WEAPON and WEAPONS[class][sub] == true
end


---------------------------------------------------------------------------------------------------------------------
-- Slots

local SLOTS = {
	[1] = { 1 }, [2] = { 2 }, [3] = { 3 }, [4] = { 4 }, [5] = { 5 }, [20] = { 5 }, [6] = { 6 }, [7] = { 7 }, [8] = { 8 },
	[9] = { 9 }, [10] = { 10 }, [FINGER] = { 11, 12 }, [TRINKET] = { 13, 14 }, [16] = { 15 }, [ONE_HAND] = { 16 },
	[TWO_HAND] = { 16 }, [21] = { 16 }, [22] = { 17 }, [14] = { 17 }, [23] = { 17 }, [15] = { 18 }, [25] = { 18 },
	[26] = { 18 }, [28] = { 18 }, [19] = { 19 },
}
-- The level each class trains Dual Wield (spell 674): Forever's SkillLineAbility teaches it to warriors, hunters and
-- rogues (ClassMask 13, trainer); the levels are Classic Era's.
local DUAL_WIELD, BOTH_HANDS = { WARRIOR = 20, ROGUE = 10, HUNTER = 20 }, { 16, 17 }
local OFF_WEAPON = 22

function Score.SlotsFor(invType, class)
	if invType == ONE_HAND and DUAL_WIELD[class] then return BOTH_HANDS end
	return SLOTS[invType]
end

-- Steps below the heaviest type the class wears at this level; cloaks (invType 16) are cloth for everyone. Melee pays
-- them only for Extra survival: the dps sims give armor type no value (plate arms, fury, ret took leather in the cells).
function Score.ArmorFactor(item, class, level, role, solo)
	local max, steps = ARMOR_MAX[class], ns.ArmorSteps[role]
	if not max or not steps or role == "melee" and not solo or item.cls ~= ARMOR or item.slot == 16 or item.sub < 1 or item.sub > 4 then return 1 end

	local n = max[level >= 40 and 2 or 1] - item.sub
	if n <= 0 then return 1 end
	return steps[math.min(n + 1, #steps)]
end

local OFFHAND_KIND = { [14] = "shield", [23] = "held" }

-- dw: dual wield learned. Before it, a dual-wield spec with twoHand "no" (Fury) still takes a two-hander.
function Score.Fits(invType, slot, spec, dw)
	if invType == THROWN and spec.role == "ranged" then return false end

	local hands = spec.twoHand
	if invType == TWO_HAND then return hands ~= "no" or spec.dw and not dw end
	if hands == "yes" and (slot == 16 or slot == 17) then return false end
	if slot ~= 17 or spec.offhand == "any" then return true end
	return (OFFHAND_KIND[invType] or "weapon") == spec.offhand
end

---------------------------------------------------------------------------------------------------------------------
-- Weapon sets and verdicts

-- The worn pieces a candidate for slot replaces, each with the share of it that goes: a 2H the whole MH + OH set; a
-- 1H or off-hand half a worn 2H (the other half is the piece it will be paired with), except a main hand without dual
-- wield, which leaves the off hand empty and so replaces the whole 2H; anything else the slot.
local function replaced(invType, slot, st)
	if invType == TWO_HAND then return { { 16, 1 }, { 17, 1 } } end

	local main = st.worn[16]
	if (slot == 16 or slot == 17) and main and main.slot == TWO_HAND then return { { 16, (slot == 16 and not st.dw) and 1 or 0.5 } } end
	return { { slot, 1 } }
end

-- What a candidate replaces, in value (replaced's split).
function Score.Base(invType, slot, st)
	local sum = 0
	for _, piece in ipairs(replaced(invType, slot, st)) do sum = sum + (st.wornValue[piece[1]] or 0) * piece[2] end
	return sum
end

function Score.Why(item, st, slot)
	local rows, by, over, fx, fxBy, fxCapped = {}, {}, {}, {}, {}, false
	local function add(entry, at, share)
		local p, mult = parts(entry, st, at)
		local base = 0
		for key, part in pairs(p) do
			local row = by[key]
			if not row then
				row = { key = key, amount = 0, weight = part.weight, value = 0 }
				by[key] = row
			end
			row.amount, row.value = row.amount + part.amount * share, row.value + part.value * mult * share
			base = base + part.value * mult
		end

		local _, list, cut = effects(entry, st, at, base)
		if share > 0 then fxCapped = cut end
		for _, r in ipairs(list) do
			local key = r.label .. "|" .. (r.stat or r.unit)
			local row = fxBy[key]
			if not row then
				row = {}
				for k, v in pairs(r) do row[k] = v end
				row.amount, row.value = 0, 0
				fxBy[key] = row
			end
			row.amount, row.value = row.amount + r.amount * share, row.value + r.value * share
		end
	end

	add(item, slot, 1)
	for _, piece in ipairs(replaced(item.slot, slot, st)) do
		local entry = st.worn[piece[1]]
		if entry then
			over[#over + 1] = entry
			add(entry, piece[1], -piece[2])
		end
	end
	for _, row in pairs(by) do if row.value ~= 0 then rows[#rows + 1] = row end end
	table.sort(rows, function(a, b)
		if math.abs(a.value) ~= math.abs(b.value) then return math.abs(a.value) > math.abs(b.value) end
		return a.key < b.key
	end)
	for _, row in pairs(fxBy) do if row.value ~= 0 then fx[#fx + 1] = row end end
	table.sort(fx, byValue)
	local notes = { effects = unscored(item) or nil, random = item.rs and not item.rsMean and true or nil }
	return { rows = rows, fx = fx, fxCapped = fxCapped, over = over, factor = Score.ArmorFactor(item, st.class, st.level, st.spec.role, st.solo), notes = notes }
end

-- By id, not by walking the list: lines under a collapsed header are not in it. A failing or secret read counts as false.
local function liveSkills()
	return setmetatable({}, { __index = function(t, id)
		local ok, line = pcall(C_SkillInfo.GetSkillLineInfoByID, id)
		local rank = ok and type(line) == "table" and not ns.Secret(line.rank) and line.rank or false
		rawset(t, id, rank)
		return rank
	end })
end

function Score.Build(o)
	local spec = ns.Weights[o.class] and ns.Weights[o.class][o.spec]
	if not spec then return nil end

	local level, school = o.level, (ns.SchoolShare or NONE)[o.class] or NONE
	local st = { class = o.class, level = level, spec = spec, specKey = o.spec, school = school[o.spec], dw = spec.dw and level >= (DUAL_WIELD[o.class] or math.huge), solo = o.solo and level < 60 or nil }
	st.w, st.profile = Score.WeightsFor(o.class, o.spec, level, o.solo, o.weights)
	local ps = (ns.WeightProfiles or NONE)[st.profile] or NONE
	st.bestSuffix = ps[o.class] and ps[o.class][o.spec] and ps[o.class][o.spec].suffix == "best" or nil
	st.caps, st.totals = Score.Caps(spec, level, st.dw, o.totals)
	st.skills = o.skills or liveSkills()
	st.worn, st.wornValue, st.sets = o.equipped or Score.Equipped(), {}, {}
	for _, entry in pairs(st.worn) do
		local id = setOf(entry)
		if id then st.sets[id] = (st.sets[id] or 0) + 1 end
	end
	for slot, entry in pairs(st.worn) do st.wornValue[slot] = Score.Value(entry, st, slot) end
	return st
end

-- The first level at which the class can use the item: its required level, or 40 for the armor tier.
local function firstLevel(item, class, level)
	local rl = Score.ReqLevel(item)
	for _, at in ipairs({ math.max(rl, level + 1), math.max(rl, 40) }) do
		if at > level and at <= 60 and Score.CanUse(item, class, at) then return at end
	end
end

-- The best slot of slots for item: gain, slot, whether that slot is empty (nothing worn, base 0) and the other slot
-- compared, { slot, gain }, when both hold an item.
local function bestSlot(item, st, slots)
	local best, target, empty, nextGain, nextSlot
	for _, slot in ipairs(slots) do
		local dwBlocked = slot == 17 and (item.slot == ONE_HAND or item.slot == OFF_WEAPON) and not st.dw
		if not dwBlocked and Score.Fits(item.slot, slot, st.spec, st.dw) then
			local base = Score.Base(item.slot, slot, st)
			local gain = Score.Pct(Score.Value(item, st, slot) - base, base, st.level)
			if not best or gain > best then
				best, target, empty, nextGain, nextSlot = gain, slot, not st.worn[slot] and base == 0, best, target
			else
				nextGain, nextSlot = gain, slot
			end
		end
	end
	local both = nextSlot and st.worn[target] and st.worn[nextSlot]
	return best, target, empty, both and { slot = nextSlot, gain = nextGain } or nil
end

function Score.Range(itemID, st, only)
	local data = (ns.Items or NONE)[itemID]
	local pool = data and data.rsb and (ns.SuffixPools or NONE)[data.rsp]
	if not pool then return nil end

	local slots = Score.SlotsFor(data.slot, st.class)
	if not slots then return nil end
	if only then slots = { only } end

	local lo, hi
	for _, id in ipairs(pool) do
		local stats = {}
		for key, x in pairs(data.stats or NONE) do stats[key] = x end
		for key, x in pairs(rollStats(id, data.rsb)) do stats[key] = (stats[key] or 0) + x end
		local roll = { itemID = itemID, slot = data.slot, cls = data.cls, sub = data.sub, spd = data.spd, dps = data.dps, fx = data.fx, set = data.set, allow = data.allow, stats = stats }
		local gain = bestSlot(roll, st, slots)
		if gain then lo, hi = math.min(lo or gain, gain), math.max(hi or gain, gain) end
	end
	return lo, hi
end

-- Anything beats an empty slot: a bare neck at level 10 has no 3% of anything to clear.
local function isUpgrade(gain, empty) return gain >= Score.THRESHOLD or (empty and gain > 0) end

function Score.Judge(item, st, only)
	local class, level = st.class, st.level
	local slots = Score.SlotsFor(item.slot, class)
	if slots and only then slots = { only } end
	local skill = missingSkill(item, st.skills)
	if not Score.CanUse(item, class, level) then
		local from = firstLevel(item, class, level)
		if not from then return { canUse = false, reason = "class" } end
		if skill then return { canUse = false, reason = "skill", skill = skill } end

		local gain, slot, empty = bestSlot(item, st, slots or NONE)
		local v = { canUse = false, reason = "level", fromLevel = from, gain = gain, slot = slot, upgrade = gain ~= nil and isUpgrade(gain, empty), empty = empty }
		if gain and item.link and item.rsMean then v.lo, v.hi = Score.Range(item.itemID, st, only) end
		return v
	end
	if skill then return { canUse = false, reason = "skill", skill = skill } end
	if not slots then return { canUse = true, reason = "slot" } end

	local best, target, empty, other = bestSlot(item, st, slots)
	if not best then return { canUse = true, reason = "spec" } end

	local note = unscored(item) and "effects" or item.rs and not item.rsMean and "random" or nil
	local v = { canUse = true, gain = best, slot = target, upgrade = isUpgrade(best, empty), reason = note, empty = empty }
	if item.link and item.rsMean then v.lo, v.hi = Score.Range(item.itemID, st, only) end
	if not v.lo then v.other = other end
	return v
end

function Score.State(level)
	local _, class = UnitClass("player")
	local own = UnitLevel("player")
	if ns.Secret(own) then return nil end

	local prefs = ns.db and ns.db.prefs or NONE
	return Score.Build({ class = class, level = level or own, spec = ns.Spec.Current(), solo = prefs.solo })
end

-- ponytail: wiped whole at LINK_CAP entries instead of LRU; tooltips rarely see that many links between changes.
local LINK_CAP = 300
local verdicts, count, state, later, bagBest, owned = {}, 0, nil, {}, nil, nil

local function reset() verdicts, count, state, later, bagBest, owned = {}, 0, nil, {}, nil, nil end
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "EG_SPEC_CHANGED", "PLAYER_LEVEL_UP", "COMBAT_RATING_UPDATE", "EG_PREFS_CHANGED", "EG_WEIGHTS_CHANGED", "SKILL_LINES_CHANGED", "EG_ITEMS_LOADED" }) do ns.On(event, reset) end
-- What is carried, banked or on the AH moves no weight or worn piece: the states stay, only the verdicts that read it go.
for _, event in ipairs({ "EG_BAGS_CHANGED", "EG_BANK_CHANGED", "EG_AH_SCANNED" }) do ns.On(event, function() verdicts, count, bagBest, owned = {}, 0, nil, nil end) end

function Score.Current()
	state = state or Score.State()
	return state
end

-- The best gain any carried item offers per slot, once per cache generation.
local function carriedBest(st)
	if bagBest then return bagBest end

	bagBest = {}
	local ignored = ns.Suggest and ns.Suggest.Ignored() or NONE
	for _, entry in ipairs(ns.Suggest and ns.Suggest.Bags() or NONE) do
		local v = not ignored[entry.itemID] and Score.Judge(entry, st) or NONE
		if v.canUse and v.gain and v.gain > (bagBest[v.slot] or 0) then bagBest[v.slot] = v.gain end
	end
	return bagBest
end

-- Item ids the player has: worn and carried (the bank is asked per id), once per cache generation.
local function has(id, st)
	if not owned then
		owned = {}
		for _, entry in pairs(st.worn or NONE) do if entry.itemID then owned[entry.itemID] = true end end
		for _, entry in ipairs(ns.Suggest and ns.Suggest.Bags() or NONE) do owned[entry.itemID] = true end
	end
	return owned[id] or ns.Suggest and ns.Suggest.InBank(id) or false
end

-- No source the player can reach: every one is the other faction's, another class's quest or a kind set to Never.
-- Zone and effort limits and the quest-level gate are left out (level = huge): they hide a source for now, they don't lock it.
local function unreachable(id, st)
	local item = (ns.Items or NONE)[id] or NONE
	local srcs = item.src
	if not srcs or not ns.Effort or has(id, st) or (ns.AHCache or NONE)[id] then return false end

	local prefs, live = ns.db and ns.db.prefs or NONE, ns.Suggest and ns.Suggest.Context and ns.Suggest.Context() or NONE
	local ctx = { class = st.class, level = math.huge, playerLevel = st.level, skills = live.skills, standing = live.standing, prefs = { src = prefs.src } }
	return ns.Effort.Best(srcs, ctx, UnitFactionGroup and UnitFactionGroup("player"), item.bind == 1, item.il) == nil
end

function Score.ForLink(link)
	if type(link) ~= "string" or ns.Secret(link) then return nil end
	if verdicts[link] then return verdicts[link] end

	local item, loaded
	if Score.Current() then item, loaded = Score.FromLink(link) end
	if not item then return nil end

	local v = Score.Judge(item, state)
	local from = v.reason == "level" and v.fromLevel
	local worn = from and (later[from] or Score.State(from))
	if worn then
		later[from] = worn
		local at = Score.Judge(item, worn)
		v.gain, v.slot, v.upgrade, v.empty, v.lo, v.hi = at.gain, at.slot, at.upgrade or false, at.empty, at.lo, at.hi
	end
	if v.upgrade and unreachable(item.itemID, state) then v.upgrade, v.reason = false, "source" end
	-- An item the player hid is never the best upgrade.
	v.best = v.canUse and v.upgrade == true and v.gain >= (carriedBest(state)[v.slot] or 0) and not (ns.Suggest and ns.Suggest.Ignored()[item.itemID])
	-- Not loaded yet: judged on partial data, asked again once EG_ITEMS_LOADED has it.
	if not loaded then return v end
	if count >= LINK_CAP then reset() end
	verdicts[link], count = v, count + 1
	return v
end

---------------------------------------------------------------------------------------------------------------------
-- Live items (key names unverified until the probe reads C_Item.GetItemStats on Forever)

local STAT_KEYS = {
	ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta", ITEM_MOD_INTELLECT_SHORT = "int",
	ITEM_MOD_SPIRIT_SHORT = "spi", ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
	ITEM_MOD_SPELL_POWER_SHORT = "sp", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "spdmg", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
	ITEM_MOD_HIT_RATING_SHORT = "hit", ITEM_MOD_CRIT_RATING_SHORT = "crit", ITEM_MOD_HIT_SPELL_RATING_SHORT = "hit",
	ITEM_MOD_CRIT_SPELL_RATING_SHORT = "crit", ITEM_MOD_EXPERTISE_RATING_SHORT = "expertise", ITEM_MOD_HASTE_RATING_SHORT = "haste",
	ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "def", ITEM_MOD_DODGE_RATING_SHORT = "dodge",
	ITEM_MOD_PARRY_RATING_SHORT = "parry", ITEM_MOD_BLOCK_RATING_SHORT = "block", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5",
	ITEM_MOD_POWER_REGEN0_SHORT = "mp5", ITEM_MOD_HEALTH_REGENERATION_SHORT = "hp5", ITEM_MOD_HEALTH_REGEN_SHORT = "hp5",
	RESISTANCE0_NAME = "armor", ITEM_MOD_MELEE_ATTACK_POWER_SHORT = "ap", ITEM_MOD_BLOCK_VALUE_SHORT = "blockvalue",
	ITEM_MOD_HOLY_DAMAGE_DONE_SHORT = "sp_holy", ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = "sp_fire", ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = "sp_nature",
	ITEM_MOD_FROST_DAMAGE_DONE_SHORT = "sp_frost", ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = "sp_shadow", ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = "sp_arcane",
	ITEM_MOD_SPELL_RESISTANCE_ALL_SCHOOLS_SHORT = "res_all",
}
local DPS_KEY = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT"

-- A localized template such as "(%s damage per second)" as a pattern capturing the number.
local function template(fmt)
	local a, b = fmt:match("^(.-)%%s(.*)$")
	if a then return a:gsub("%p", "%%%0") .. "([%d%.,]+)" .. b:gsub("%p", "%%%0") end
end

local function num(s) return s and tonumber((s:gsub(",", "."))) end

-- Forever's GetItemStats has no DPS key (probe round 1), so weapons read DPS and speed off the tooltip data.
local weaponTips = {}

local function tooltipWeapon(link)
	local tip = weaponTips[link]
	if tip then return tip.dps, tip.spd end

	local get, dpsAt = C_TooltipInfo and C_TooltipInfo.GetHyperlink, type(DPS_TEMPLATE) == "string" and template(DPS_TEMPLATE)
	if not get or not dpsAt then return nil end
	local ok, data = pcall(get, link)
	if not ok or type(data) ~= "table" or ns.Secret(data) or type(data.lines) ~= "table" then return nil end

	local spdAt = type(SPEED) == "string" and "^" .. SPEED:gsub("%p", "%%%0") .. "%s+([%d%.,]+)"
	local dps, spd
	local function scan(text)
		if type(text) ~= "string" or ns.Secret(text) then return end
		dps = dps or num(text:match(dpsAt))
		spd = spd or spdAt and num(text:match(spdAt))
	end
	for _, line in ipairs(data.lines) do
		if type(line) == "table" then scan(line.leftText) scan(line.rightText) end
	end
	-- Not cached without a DPS line: the client may not have loaded the tooltip yet.
	if dps then weaponTips[link] = { dps = dps, spd = spd } end
	return dps, spd
end

-- stats, dps, spd; cls (the item class) lets a weapon without a DPS stat key read DPS and speed off its tooltip.
function Score.LinkStats(link, cls)
	local get = C_Item and C_Item.GetItemStats
	if not link or not get then return nil end

	local ok, raw = pcall(get, link)
	if not ok or type(raw) ~= "table" then return nil end

	local stats, dps = {}, nil
	for key, value in pairs(raw) do
		if not ns.Secret(value) and type(value) == "number" then
			if key == DPS_KEY then dps = value end
			local ours = STAT_KEYS[key]
			if ours then stats[ours] = (stats[ours] or 0) + value end
		end
	end
	if dps or cls ~= WEAPON then return stats, dps end

	return stats, tooltipWeapon(link)
end

local INVTYPE = {
	INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4, INVTYPE_CHEST = 5, INVTYPE_WAIST = 6,
	INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11, INVTYPE_TRINKET = 12,
	INVTYPE_WEAPON = 13, INVTYPE_SHIELD = 14, INVTYPE_RANGED = 15, INVTYPE_CLOAK = 16, INVTYPE_2HWEAPON = 17,
	INVTYPE_TABARD = 19, INVTYPE_ROBE = 20, INVTYPE_WEAPONMAINHAND = 21, INVTYPE_WEAPONOFFHAND = 22, INVTYPE_HOLDABLE = 23,
	INVTYPE_THROWN = 25, INVTYPE_RANGEDRIGHT = 26, INVTYPE_RELIC = 28,
}
Score.INVTYPE = INVTYPE

-- Forever keeps the roll in the link's bonus ids (field 13 is their count), never in the old suffix field.
local BONUS = "item:%-?%d+" .. (":[^:|]*"):rep(11) .. ":(%d+):([%d:]+)"
local function rolled(link)
	local count, ids = link:match(BONUS)
	count = tonumber(count) or 0
	for id in (ids or ""):gmatch("%d+") do
		if count < 1 then return false end
		if (ns.Suffixes or NONE)[tonumber(id)] then return true end
		count = count - 1
	end
	return false
end

-- An item link as an ns.Items-shaped entry with live stats, and whether the client has loaded it (an item level or
-- required level); nil when the item isn't equippable or not cached. A link of a random-suffix row without a roll scores
-- like Suggest: the pool mean (rsMean), not the bare base stats the client reads.
function Score.FromLink(link)
	local ok, itemID, _, _, equipLoc, _, cls, sub = pcall(C_Item.GetItemInfoInstant, link)
	if not ok or not itemID or ns.Secret(itemID) then return nil end

	local invType, known = INVTYPE[equipLoc], ns.Items and ns.Items[itemID]
	if not invType then return nil end

	local unrolled = known and known.rsMean and not rolled(link)
	local stats, dps, spd = Score.LinkStats(link, cls)
	if unrolled then stats = known.rsMean elseif not stats and known then stats = known.stats end
	if not stats then return nil end
	dps, spd = dps or known and known.dps, spd or known and known.spd

	-- The client's own required level wins; our data can lag Forever's. Not loaded yet and unknown to the data = nil,
	-- so nothing reads as "25 levels behind" off a 0.
	local _, _, _, il, req = C_Item.GetItemInfo(link)
	req, il = tonumber(req), tonumber(il)
	local rl = (req and req > 1 and req) or (known and Score.ReqLevel(known)) or ((req or il) and Score.ReqLevel({ rl = req, il = il })) or nil
	if not (req or il) and ns.Suggest then ns.Suggest.Load(itemID) end
	local rs, rsMean = unrolled and known.rs or nil, unrolled and known.rsMean or nil
	return { itemID = itemID, link = link, slot = invType, cls = cls, sub = sub, rl = rl, allow = known and known.allow, spd = spd, fx = known and known.fx, rs = rs, rsMean = rsMean, stats = stats, dps = dps }, (req or il) and true or false
end

function Score.Equipped()
	local worn = {}
	for slot = 1, 19 do
		local link = GetInventoryItemLink("player", slot)
		if link and not ns.Secret(link) then worn[slot] = Score.FromLink(link) end
	end
	return worn
end
