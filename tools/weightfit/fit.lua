-- Fits Gear Herald's "Leveling" weight profile against a target and writes GearHerald/Data/WeightsLeveling.lua.
--   lua tools/weightfit/fit.lua <GearHerald dir> <target source> [fit|compare|check] [options]
--   fit   per class, spec and bracket (10-14 … 55-59; 60 keeps Gear Herald's): start from Gear Herald's weights in use at that
--         level, try the survey leads, then coordinate-descend each stat to maximise target.score on the training cases,
--         with an L2 pull toward the start; a move that drops any target guard (a source's agreement) by more than --guard
--         points is refused. 20% of the cases (fixed seed) are held out and reported. A target with real() then checks each
--         spec on its own cases and reverts brackets until fitness rises, no source drops past the guard and the AI-test
--         top-1 does not fall. Writes the data file and out/fit.txt.
--   compare  Gear Herald vs the Leveling profile on the real engine: target.real (refbench fitness, sources, AI), else the
--         lbisbench modes raw, pool, solo, mean and pool mean at levels 10, 15 … 55; writes out/compare.txt.
--   check the fast model against the real engine (Leveling profile) at levels 10, 15 … 55.
--   fit --level 60  per spec with wowsims L60 sims (target_wowsims.lua, the args file's sim=): start from Gear Herald's
--         level 60 table, coordinate-descend on the real engine (Score.Judge under the Leveling profile with the candidate
--         as the spec's upTo = 60 bracket; caps and sets included) to maximise nDCG@3 against the sim ΔDPS; leave-one-slot-out
--         CV decides; accepted specs get the 60 bracket appended in the data file. Writes out/fit60.txt.
-- Options: --target <file> (default target_refbench.lua; target_flbis.lua for FLBiS alone), --objective raw|pool (default
--   raw; pool ranks only the items the target's rules allow), --lambda <x> (L2 strength, default 2), --guard <points>
--   (default 3), --only CLASS/spec[,CLASS/spec…] (fit: the other specs keep their lines in the data file; compare: those
--   specs only), --start easygear|leveling (default easygear; leveling starts and anchors each bracket at the shipped
--   Leveling bracket with its suffix rule, Gear Herald's where the spec has none), --dry (no data file), --tag <s> (out/fit<s>.txt).
--   fit --target target_sim.lua  sim-direct: per spec with validated wowsims cells, fit every bracket (10-14 … 55-59, 60)
--         to those cells, with an L2 pull between adjacent brackets (--smooth, default 1) and the shipped bracket as the
--         prior only where a bracket has no cell; frozen, level (fit without L40, score L40) and L60 leave-one-slot-out
--         holdouts; a spec is adopted only when the holdouts' in3 rises, keep does not fall and golden gets no new failure.
--         --agree <refbench args file> adds the refbench agreement (info only). Writes out/fitsim<tag>.txt.
-- The fit reads the targets' picks only; the numbers it writes come from our optimiser, starting from our own weights.
local HERE = arg[0]:match("^(.*)[/\\]") or "."
local REPO = assert(arg[1], "usage: lua " .. arg[0] .. " <GearHerald dir> <target source dir> [fit|compare|check] [options]")
local SOURCE = assert(arg[2], "target source dir")
local CMD = arg[3] or "fit"
local OPT = {}
do
	local i = 4
	while arg[i] do
		local k = arg[i]:match("^%-%-(.+)$")
		if k == "dry" then OPT.dry, i = true, i + 1 else OPT[k], i = arg[i + 1], i + 2 end
	end
end
local OBJECTIVE = OPT.objective or "raw"
local LAMBDA = tonumber(OPT.lambda or 2)
local GUARD = tonumber(OPT.guard or 3) / 100
local L60 = OPT.level == "60"
local target = dofile(OPT.target or (HERE .. (L60 and "/target_wowsims.lua" or "/target_refbench.lua")))
local OUT = HERE .. "/out/"
os.execute('mkdir -p "' .. OUT .. '"')

local raw, zones = {}, {}
assert(loadfile(REPO .. "/Data/Items.lua"))("GearHerald", raw)
assert(loadfile(REPO .. "/Data/Zones.lua"))("GearHerald", zones)
local items = raw.Items

local SPECS = {
	{ "WARRIOR", "arms" }, { "WARRIOR", "fury" }, { "WARRIOR", "prot" }, { "PALADIN", "holy" }, { "PALADIN", "prot" }, { "PALADIN", "ret" },
	{ "HUNTER", "bm" }, { "HUNTER", "mm" }, { "HUNTER", "sv" }, { "ROGUE", "assa" }, { "ROGUE", "combat" }, { "ROGUE", "sub" },
	{ "PRIEST", "disc" }, { "PRIEST", "holy" }, { "PRIEST", "shadow" }, { "SHAMAN", "ele" }, { "SHAMAN", "enh" }, { "SHAMAN", "resto" },
	{ "MAGE", "arcane" }, { "MAGE", "fire" }, { "MAGE", "frost" }, { "WARLOCK", "affl" }, { "WARLOCK", "demo" }, { "WARLOCK", "destro" },
	{ "DRUID", "balance" }, { "DRUID", "feralcat" }, { "DRUID", "feralbear" }, { "DRUID", "resto" },
}
local ALL_SPECS = SPECS
if OPT.only then
	local keep = {}
	for _, s in ipairs(SPECS) do
		for want in OPT.only:gmatch("[^,]+") do if (s[1] .. "/" .. s[2]):find(want, 1, true) then keep[#keep + 1] = s break end end
	end
	SPECS = keep
end
local SLOTS = {
	{ "Head", 1 }, { "Neck", 2 }, { "Shoulder", 3 }, { "Back", 15 }, { "Chest", 5 }, { "Wrist", 9 }, { "Hands", 10 }, { "Waist", 6 },
	{ "Legs", 7 }, { "Feet", 8 }, { "Finger", 11 }, { "Trinket", 13 }, { "MainHand", 16 }, { "SecondaryHand", 17 }, { "Ranged", 18 },
}
local BENCH_LEVELS = { 10, 15, 20, 25, 30, 35, 40, 45, 50, 55 }
-- Brackets: upTo and the levels fitted for it (10-14 … 55-59).
local BRACKETS = {}
for upTo = 14, 59, 5 do BRACKETS[#BRACKETS + 1] = { upTo = upTo, levels = { upTo - 4, upTo - 2, upTo } } end
-- No 60 bracket: the pick model leaves out the level 60 hit caps and set bonuses, so 60 keeps Gear Herald's table.
local FIT_LEVELS = {}
for _, b in ipairs(BRACKETS) do for _, L in ipairs(b.levels) do FIT_LEVELS[#FIT_LEVELS + 1] = L end end
local fxData = {}
if L60 or target.direct then assert(loadfile(REPO .. "/Data/Effects.lua"))("GearHerald", fxData) end
local function hasFx(id) return items[id] and (items[id].set or items[id].fx) or (fxData.Effects or {})[id] ~= nil end
target.load(SOURCE, { levels = FIT_LEVELS, repo = REPO, hasFx = hasFx })
-- Every weight key the engine reads; spdmg and sp_<school> are derived from sp (Score.lua weightOf), so not keys here.
local KEYS = { "str", "agi", "sta", "int", "spi", "ap", "rap", "sp", "heal", "hit", "crit", "haste", "expertise", "def", "dodge", "parry",
	"block", "blockvalue", "mp5", "hp5", "armor", "dps", "rdps", "wand" }
local ONES = {}
for _, k in ipairs(KEYS) do ONES[k] = 1 end
local ATTR = { str = true, agi = true, sta = true, int = true, spi = true }
local SECONDARY = { hit = true, crit = true, haste = true, expertise = true, def = true, dodge = true, parry = true, block = true, blockvalue = true, ap = true, rap = true, mp5 = true, hp5 = true }
local TOP = 10
local FERAL = { feralcat = true, feralbear = true }
local HYBRID = { ["PALADIN/ret"] = true, ["PALADIN/prot"] = true, ["SHAMAN/enh"] = true }
local guardSpec
local NO_MANA = { WARRIOR = true, ROGUE = true }
-- Tank stats: only tanks fit them.
local AVOID = { def = true, dodge = true, parry = true, block = true, blockvalue = true }
local OFF = {
	caster = { str = true, agi = true, ap = true, rap = true, dps = true, rdps = true, expertise = true, def = true, dodge = true, parry = true, block = true, blockvalue = true },
	nomana = { int = true, spi = true, sp = true, heal = true, mp5 = true },
	-- Hunter shots and stings carry no spell power coefficient in the sim (Arcane Shot, Serpent Sting: RAP only).
	hunter = { sp = true, heal = true },
}
local function offKeys(class, spec)
	if spec.role == "caster" or spec.role == "healer" then return OFF.caster end
	return NO_MANA[class] and OFF.nomana or class == "HUNTER" and OFF.hunter or {}
end
-- tests/wow.lua replaces print with a line collector.
local function say(s) io.write(s, "\n") end

---------------------------------------------------------------------------------------------------------------------
-- Engine

local engines = {}
local function engine(class)
	if engines[class] then return engines[class] end

	local W = dofile(REPO .. "/tests/wow.lua")(REPO, { items = items, zones = zones, class = class, level = 20, effects = true })
	W.login()
	W.ns.SuffixPools, W.ns.Suffixes = raw.SuffixPools, raw.Suffixes
	engines[class] = W.ns
	return W.ns
end

local PREFS = { src = {}, maxEffort = 5, onlyZone = false }
local function ctxFor(class, spec, L, solo)
	return { class = class, spec = spec, level = L, playerLevel = L, faction = "Alliance", money = 1e9, prefs = PREFS, solo = solo or false, equipped = {}, bags = {}, bank = {}, totals = {} }
end

local function mapKey(k) return (k == "spdmg" or k:match("^sp_")) and "sp" or k end

-- Per-key value of entry in slot with every weight 1 (armor and slow-2H factors included), from Score.Why.
local function coefs(ns, entry, st, slot)
	local c = {}
	for _, row in ipairs(ns.Score.Why(entry, st, slot).rows) do
		local k = mapKey(row.key)
		if ONES[k] then c[k] = (c[k] or 0) + row.value end
	end
	return c
end

local function copy(t, over)
	local o = {}
	for k, v in pairs(t) do o[k] = v end
	for k, v in pairs(over) do o[k] = v end
	return o
end

-- Every row Suggest.For would list for the case with no gain threshold, as linear value models:
-- value = fx + Σ c[k]·w[k] (+ the best suffix's Σ s[k]·w[k] for an unrolled random-suffix item, the Leveling rule).
local function collect(case)
	local ns = engine(case.class)
	local Score = ns.Score
	local seen, judge, threshold = {}, Score.Judge, Score.THRESHOLD
	-- A data row is scored as the ns.Items entry itself (no itemID), a copy otherwise (Suggest.lua view).
	Score.Judge = function(item, st, only)
		if item.itemID then seen[item.itemID] = item end
		return judge(item, st, only)
	end
	Score.THRESHOLD = -math.huge
	local ctx = ctxFor(case.class, case.spec, case.level)
	local ok, rows = pcall(ns.Suggest.For, case.slot, ctx)
	Score.Judge, Score.THRESHOLD = judge, threshold
	assert(ok, rows)
	if OPT.verbose == "3" then say(("collect %s/%s %d %d: %d rows, lines %d"):format(case.class, case.spec, case.level, case.slot, #rows, #(ns.lines or {}))) end

	local st = Score.Build({ class = case.class, spec = case.spec, level = case.level, solo = false, equipped = {}, totals = {}, weights = { profile = "easygear" } })
	local w0 = st.w
	local cands = {}
	for _, row in ipairs(rows) do
		local item, data = seen[row.itemID] or items[row.itemID], items[row.itemID]
		local pool = item.rsMean and data and data.rsb and ns.SuffixPools[data.rsp]
		st.w = w0
		local fx = Score.Fx(item, st, row.slot)
		st.w = ONES
		local base = pool and copy(item, { stats = data.stats, rsMean = false }) or item
		local cand = { id = row.itemID, eff = row.effort, rl = row.rl, fx = fx, c = coefs(ns, base, st, row.slot), inPool = target.filter(case, row.itemID) }
		if pool then
			cand.sBest, cand.cBest, cand.cMean = {}, cand.c, coefs(ns, item, st, row.slot)
			for _, sid in ipairs(pool) do
				local roll = {}
				for k, share in pairs(ns.Suffixes[sid] and ns.Suffixes[sid].stats or {}) do roll[k] = math.floor(share * data.rsb / 10000 + 0.5) end
				local bare = { slot = item.slot, cls = item.cls, sub = item.sub, spd = item.spd, stats = roll }
				cand.sBest[#cand.sBest + 1] = coefs(ns, bare, st, row.slot)
			end
			cand.s = cand.sBest
		end
		cands[#cands + 1] = cand
	end
	case.cands = cands
end

---------------------------------------------------------------------------------------------------------------------
-- Fast model

-- Random-suffix rows: best = base stats plus the best suffix (suffix = "best"), else the pool mean (rsMean).
local function variant(cases, best)
	for _, case in ipairs(cases) do
		for _, c in ipairs(case.cands) do
			if c.cMean then c.c, c.s = best and c.cBest or c.cMean, best and c.sBest or nil end
		end
	end
end

local function dot(c, w)
	local v = 0
	for k, x in pairs(c) do v = v + x * (w[k] or 0) end
	return v
end

-- Cached per candidate: b = fx + base stats, sv[s] = each suffix; value = b + max sv.
local function prime(cases, w)
	for _, case in ipairs(cases) do
		for _, c in ipairs(case.cands) do
			c.b = c.fx + dot(c.c, w)
			if c.s then
				c.sv = {}
				for i, s in ipairs(c.s) do c.sv[i] = dot(s, w) end
			end
		end
	end
end

local function valueOf(c, k, d)
	local v = c.b + (k and d * (c.c[k] or 0) or 0)
	if not c.s then return v end

	local best = -math.huge
	for i, s in ipairs(c.s) do
		local x = c.sv[i] + (k and d * (s[k] or 0) or 0)
		if x > best then best = x end
	end
	return v + best
end

local function before(a, ra, b, rb)
	if ra ~= rb then return ra > rb end
	if a.eff ~= b.eff then return a.eff < b.eff end
	if a.rl ~= b.rl then return a.rl < b.rl end
	return a.id < b.id
end

-- Our first TOP ids for the case with weight k moved by d (nil: the primed weights).
local function ranked(case, k, d, pool)
	local top, ranks = {}, {}
	for _, c in ipairs(case.cands) do
		if not pool or c.inPool then
			local v = valueOf(c, k, d)
			if v > 0 then
				local r = v
				local n = #top
				if n < TOP or before(c, r, top[n], ranks[n]) then
					local i = math.min(n, TOP - 1) + 1
					while i > 1 and before(c, r, top[i - 1], ranks[i - 1]) do
						top[i], ranks[i] = top[i - 1], ranks[i - 1]
						i = i - 1
					end
					top[i], ranks[i] = c, r
				end
			end
		end
	end
	local ids = {}
	for i, c in ipairs(top) do ids[i] = c.id end
	return ids
end

local function results(cases, k, d, pool)
	local out = {}
	for i, case in ipairs(cases) do out[i] = { case = case, ranked = ranked(case, k, d, pool) } end
	return out
end

---------------------------------------------------------------------------------------------------------------------
-- Fit

local seed = 20261125
local function rand()
	seed = (seed * 1103515245 + 12345) % 2147483648
	return seed / 2147483648
end

local function round(x) return math.floor(x * 1000 + 0.5) / 1000 end

-- The spec's main stat: its largest attribute or spell power weight in Gear Herald's level 60 table.
local function mainOf(spec)
	local best, bw = nil, -1
	for _, k in ipairs({ "str", "agi", "sta", "int", "sp", "heal" }) do
		if (spec.max[k] or 0) > bw then best, bw = k, spec.max[k] or 0 end
	end
	return best
end

-- Survey leads (tools/refbench weights.txt LEAN): starting directions, each kept only where the fit gains from it.
local LEADS = {
	{ "hybrid sp/int up", function(o, s, m) if s.hybrid then o.sp, o.int = math.max(o.sp or 0, 0.5 * m), math.max(o.int or 0, 0.5 * m) end end },
	{ "caster int down, spi up", function(o, s) if s.role == "caster" or s.role == "healer" then o.int, o.spi = (o.int or 0) * 0.7, (o.spi or 0) * 1.3 end end },
	{ "mp5 1.0", function(o, s, m) if s.role == "caster" or s.role == "healer" or s.class == "HUNTER" or s.key == "ret" then o.mp5 = m end end },
	{ "tank def up", function(o, s) if s.tank and (o.def or 0) > 0 then o.def = o.def * 2 end end },
	{ "bear str down", function(o, s) if s.key == "feralbear" then o.str = (o.str or 0) * 0.7 end end },
	{ "dps sta/armor floors /3", function(o, s) if s.role == "melee" or s.role == "ranged" or s.role == "caster" then o.sta, o.armor = (o.sta or 0) / 3, (o.armor or 0) / 3 end end },
	{ "hunter ap up", function(o, s) if s.class == "HUNTER" then o.ap = (o.ap or 0) * 2 end end },
}

local function fitBracket(spec, b, train, w0, keys, pool, log, leads)
	local main = mainOf(spec)
	local scale = math.max(w0[main] or 0, 0.1)
	local floor = {}
	for k in pairs(ATTR) do if k == main or (w0[k] or 0) >= 0.5 * (w0[main] or 0) then floor[k] = (k == main and 0.5 or 0.25) * (w0[k] or 0) end end
	local cap = 3 * scale
	local w = {}
	for k, v in pairs(w0) do w[k] = v end
	local n = #train
	local function penalty(k, v)
		local p = 0
		for _, key in ipairs(keys) do
			local x = key == k and v or (w[key] or 0)
			p = p + ((x - (w0[key] or 0)) / scale) ^ 2
		end
		return LAMBDA * p / math.max(n, 1)
	end
	local inKeys = {}
	for _, k in ipairs(keys) do inKeys[k] = true end
	-- A move may not drop any guard (a source's agreement) by more than GUARD below the start.
	prime(train, w)
	local g0 =target.guards and target.guards(results(train, nil, nil, pool))
	local function fitness(res)
		if g0 then
			local g = target.guards(res)
			for name, v in pairs(g0) do if (g[name] or 0) < v - GUARD then return -math.huge end end
		end
		return target.score(res)
	end
	local function penaltyOf(t)
		local p = 0
		for _, key in ipairs(keys) do p = p + (((t[key] or 0) - (w0[key] or 0)) / scale) ^ 2 end
		return LAMBDA * p / math.max(n, 1)
	end
	prime(train, w)
	local J = fitness(results(train, nil, nil, pool)) - penalty()
	for _, lead in ipairs(LEADS) do
		local t = copy(w, {})
		lead[2](t, spec, w0[main] or 1)
		local changed = false
		for k, v in pairs(t) do
			if not inKeys[k] then t[k] = w[k] elseif math.abs(v - (w[k] or 0)) > 1e-9 then changed = true end
		end
		if changed then
			prime(train, t)
			local j = fitness(results(train, nil, nil, pool)) - penaltyOf(t)
			local kept = j > J + 1e-9
			if kept then w, J = t, j end
			leads[lead[1]] = leads[lead[1]] or { tried = 0, kept = 0 }
			leads[lead[1]].tried, leads[lead[1]].kept = leads[lead[1]].tried + 1, leads[lead[1]].kept + (kept and 1 or 0)
			prime(train, w)
		end
	end
	for _ = 1, 4 do
		local moved = false
		for _, k in ipairs(keys) do
			local c = w[k] or 0
			local tries = { c * 0.5, c * 0.75, c * 1.25, c * 1.5, c * 2, c + 0.1 * scale, c - 0.1 * scale, c + 0.3 * scale, 0 }
			local bestJ, bestV = J, nil
			for _, v in ipairs(tries) do
				v = math.max(floor[k] or 0, math.min(cap, v))
				if math.abs(v - c) > 1e-9 then
					local j = fitness(results(train, k, v - c, pool)) - penalty(k, v)
					if j > bestJ + 1e-9 then bestJ, bestV = j, v end
				end
			end
			if bestV then
				w[k], J, moved = bestV, bestJ, true
				prime(train, w)
			end
		end
		if not moved then break end
	end

	-- Main stat at least each secondary stat unless keeping the lead is worth 2+ training cases (reported).
	local m = w[main] or 0
	for _, k in ipairs(keys) do
		if SECONDARY[k] and (w[k] or 0) > m then
			local now = target.agree(results(train, nil, nil, pool))
			local clamped = target.agree(results(train, k, m - w[k], pool))
			local cost = (now - clamped) * n
			if cost >= 2 then
				log[#log + 1] = ("%s/%s %d: %s %.2f > %s %.2f kept (clamping costs %.0f training cases)"):format(spec.class, spec.key, b.upTo, k, w[k], main, m, cost)
			else
				log[#log + 1] = ("%s/%s %d: %s %.2f > %s %.2f clamped to %.2f (costs %.0f)"):format(spec.class, spec.key, b.upTo, k, w[k], main, m, m, cost)
				w[k] = m
				prime(train, w)
			end
		end
	end
	for k, v in pairs(w) do w[k] = round(v) end
	return w
end

local function agreeOn(cases, w, pool)
	prime(cases, w)
	local res = results(cases, nil, nil, pool)
	return target.agree(res), target.score(res)
end

local function serialize(t)
	local keys = {}
	for k, v in pairs(t) do if v ~= 0 then keys[#keys + 1] = k end end
	table.sort(keys)
	for i, k in ipairs(keys) do keys[i] = ("%s=%s"):format(k, (("%.3f"):format(t[k]):gsub("0+$", ""):gsub("%.$", ""))) end
	return "{" .. table.concat(keys, ",") .. "}"
end

local function line1(name, l)
	local function p(a, n) return 100 * a / math.max(n, 1) end
	return ("%-18s train %5.1f%% -> %5.1f%% (score %5.1f -> %5.1f)   held out %5.1f%% -> %5.1f%% (score %5.1f -> %5.1f)   (%d / %d cases)"):format(name,
		p(l.trainA, l.nT), p(l.trainB, l.nT), p(l.trainSA, l.nT), p(l.trainSB, l.nT), p(l.holdA, l.nH), p(l.holdB, l.nH), p(l.holdSA, l.nH), p(l.holdSB, l.nH), l.nT, l.nH)
end

-- The fitted profile as Weights.lua builds it (fitted brackets over Gear Herald's specs), with the suffix pools the
-- best-suffix rule needs, made the default: a refbench hook.
local function profileHook(data)
	return function(ns)
		ns.SuffixPools, ns.Suffixes = raw.SuffixPools, raw.Suffixes
		local prof = {}
		for class, specs in pairs(ns.Weights) do
			prof[class] = {}
			for key, s in pairs(specs) do
				local f = data and data[class] and data[class][key]
				prof[class][key] = f and setmetatable({ max = s.max, brackets = f.brackets, fitted = true, suffix = f.suffix }, { __index = s }) or s
			end
		end
		ns.WeightProfiles.leveling = prof
		ns.DEFAULT_WEIGHTS = "leveling"
	end
end

local function violates(base, now)
	if now.fitness <= base.fitness + 1e-9 then return "fitness " .. ("%.2f -> %.2f"):format(base.fitness, now.fitness) end
	for name, v in pairs(base.sources) do
		if (now.sources[name] or 0) < v - GUARD then return ("%s %.1f%% -> %.1f%%"):format(name, 100 * v, 100 * now.sources[name]) end
	end
	if base.ai and now.ai and now.ai < base.ai then return ("AI top-1 %.1f%% -> %.1f%%"):format(base.ai, now.ai) end
end

-- The spec on refbench's own cases, Gear Herald vs the fit: while a rule fails, the bracket whose revert to its start
-- (Gear Herald's weights in use, still under the Leveling rules) helps most goes back; all back = the spec stays Gear Herald's.
guardSpec = function(class, key, data, entry, starts)
	local only = { [class .. "/" .. key] = true }
	local base = target.real(nil, only)
	data[class][key] = entry
	local now = target.real(profileHook(data), only)
	local why = violates(base, now)
	local reverted = 0
	while why do
		local bestI, bestR, bestBad
		for i, b in ipairs(entry.brackets) do
			if b.stats ~= starts[i].stats then
				local keep = b.stats
				b.stats = starts[i].stats
				local r = target.real(profileHook(data), only)
				b.stats = keep
				local bad = violates(base, r) and 1 or 0
				if not bestR or bad < bestBad or (bad == bestBad and r.fitness > bestR.fitness) then bestI, bestR, bestBad = i, r, bad end
			end
		end
		data[class][key] = nil
		if not bestI then return { base = base, why = why } end
		entry.brackets[bestI].stats = starts[bestI].stats
		data[class][key] = entry
		reverted, now = reverted + 1, bestR
		why = violates(base, now)
	end
	data[class][key] = nil
	return { base = base, now = now, reverted = reverted, entry = entry }
end

-- --start leveling: the shipped Leveling bracket (weights in use, no floors added) is the start and the L2 anchor.
local function shipped(ns, class, key) return OPT.start == "leveling" and (ns.WeightsLeveling[class] or {})[key] or nil end
local function shippedBracket(ns, class, key, upTo)
	for _, b in ipairs((shipped(ns, class, key) or {}).brackets or {}) do if b.upTo == upTo then return b.stats end end
end

local function fit()
	local pool = OBJECTIVE == "pool"
	local rep, log, data, leads, guardLog = {}, {}, {}, {}, {}
	local sums = { trainA = 0, trainB = 0, holdA = 0, holdB = 0, nT = 0, nH = 0, trainSA = 0, trainSB = 0, holdSA = 0, holdSB = 0 }
	local t0 = os.clock()
	for _, s in ipairs(SPECS) do
		local class, key = s[1], s[2]
		local ns = engine(class)
		local spec = copy(ns.Weights[class][key], { class = class, key = key, hybrid = HYBRID[class .. "/" .. key] })
		local sets = {}
		for _, b in ipairs(BRACKETS) do
			local cases = target.cases({ { class, key } }, b.levels, SLOTS)
			local set = { b = b, cases = cases, train = {}, hold = {} }
			for _, case in ipairs(cases) do
				collect(case)
				if rand() < 0.2 then set.hold[#set.hold + 1] = case else set.train[#set.train + 1] = case end
			end
			local start = {}
			for k, v in pairs(shippedBracket(ns, class, key, b.upTo) or ns.Score.Resolve(ns.Weights[class][key], b.levels[1], false)) do start[k] = v end
			local used = {}
			for k, v in pairs(start) do if v ~= 0 then used[k] = true end end
			for _, case in ipairs(cases) do
				for _, c in ipairs(case.cands) do
					for _, t in ipairs({ c.c, c.cMean or {} }) do for k in pairs(t) do used[k] = true end end
					for _, sv in ipairs(c.sBest or {}) do for k in pairs(sv) do used[k] = true end end
				end
			end
			-- Our rules stay: a stat Gear Herald sets to 0 stays 0, forms ignore weapon DPS, casters and healers get nothing
			-- from melee stats or a melee weapon (wand only), specs without mana nothing from spell stats, non-tanks nothing from tank stats.
			for k, v in pairs(spec.max) do if v == 0 then used[k] = nil end end
			if FERAL[key] then used.dps = nil end
			local off = offKeys(class, spec)
			for k in pairs(off) do used[k] = nil end
			if not spec.tank then for k in pairs(AVOID) do used[k] = nil end end
			set.keys, set.start = {}, start
			for _, k in ipairs(KEYS) do if used[k] then set.keys[#set.keys + 1] = k end end
			sets[#sets + 1] = set
		end

		-- Both suffix rules are fitted; the real-engine check (or, without one, the training score) picks.
		local tried = {}
		local from = shipped(ns, class, key)
		for _, best in ipairs(from and { from.suffix == "best" } or { false, true }) do
			local v = { best = best, out = { brackets = {}, suffix = best and "best" or nil }, starts = {}, log = {}, leads = {},
				line = { trainA = 0, trainB = 0, holdA = 0, holdB = 0, nT = 0, nH = 0, trainSA = 0, trainSB = 0, holdSA = 0, holdSB = 0 } }
			local line = v.line
			for _, set in ipairs(sets) do
				local train, hold, start = set.train, set.hold, set.start
				variant(set.cases, best)
				local w = fitBracket(spec, set.b, train, start, set.keys, pool, v.log, v.leads)
				local tA, tSA = agreeOn(train, start, pool)
				local tB, tSB = agreeOn(train, w, pool)
				local hA, hSA = agreeOn(hold, start, pool)
				local hB, hSB = agreeOn(hold, w, pool)
				line.trainA, line.trainB, line.nT = line.trainA + tA * #train, line.trainB + tB * #train, line.nT + #train
				line.holdA, line.holdB, line.nH = line.holdA + hA * #hold, line.holdB + hB * #hold, line.nH + #hold
				line.trainSA, line.trainSB = line.trainSA + tSA * #train, line.trainSB + tSB * #train
				line.holdSA, line.holdSB = line.holdSA + hSA * #hold, line.holdSB + hSB * #hold
				v.out.brackets[#v.out.brackets + 1] = { upTo = set.b.upTo, stats = w }
				v.starts[#v.starts + 1] = { upTo = set.b.upTo, stats = start }
			end
			data[class] = data[class] or {}
			if target.real then v.real = guardSpec(class, key, data, v.out, v.starts) end
			tried[#tried + 1] = v
		end
		for _, set in ipairs(sets) do for _, case in ipairs(set.cases) do case.cands = nil end end
		local pick, pickScore
		for _, v in ipairs(tried) do
			local score = not target.real and v.line.trainSB or v.real.entry and v.real.now.fitness
			if score and (not pick or score > pickScore) then pick, pickScore = v, score end
		end
		for _, v in ipairs(tried) do
			local name = v.best and "best suffix" or "suffix mean"
			local rr = v.real
			if rr then
				guardLog[#guardLog + 1] = rr.entry and ("%s/%s %s: fitness %.2f -> %.2f, AI top-1 %.1f%% -> %.1f%%%s%s"):format(class, key, name, rr.base.fitness, rr.now.fitness,
					rr.base.ai or 0, rr.now.ai or 0, rr.reverted > 0 and (", " .. rr.reverted .. " bracket(s) reverted") or "", pick == v and "  <- kept" or "")
					or ("%s/%s %s: %s with every bracket at its start; not kept"):format(class, key, name, rr.why)
			end
		end
		data[class][key] = pick and pick.out or nil
		if not pick then guardLog[#guardLog + 1] = ("%s/%s: neither rule passes; the spec keeps Gear Herald's weights"):format(class, key) end
		local v = pick or tried[1]
		for _, l in ipairs(v.log) do log[#log + 1] = l end
		for name, l in pairs(v.leads) do
			leads[name] = leads[name] or { tried = 0, kept = 0 }
			leads[name].tried, leads[name].kept = leads[name].tried + l.tried, leads[name].kept + l.kept
		end
		local line = v.line
		for k, x in pairs(line) do sums[k] = sums[k] + x end
		rep[#rep + 1] = line1(class .. "/" .. key, line)
		io.write(rep[#rep], ("  %.0fs\n"):format(os.clock() - t0))
	end
	local all = line1("ALL", sums)

	-- Sanity: negatives, primaries, main vs secondary.
	local sanity = {}
	for _, s in ipairs(SPECS) do
		local class, key = s[1], s[2]
		local spec = engine(class).Weights[class][key]
		local main = mainOf(spec)
		local f = data[class][key]
		local tables = {}
		for _, b in ipairs(f and f.brackets or {}) do tables[#tables + 1] = { b.upTo, b.stats } end
		for _, t in ipairs(tables) do
			for k, v in pairs(t[2]) do if v < 0 then sanity[#sanity + 1] = ("%s/%s %d: %s negative %.3f"):format(class, key, t[1], k, v) end end
			if (t[2][main] or 0) <= 0 then sanity[#sanity + 1] = ("%s/%s %d: main stat %s is 0"):format(class, key, t[1], main) end
		end
	end

	local report = { ("Weight fit against %s, objective %s, lambda %s, %d specs, %.0f s."):format(target.name, OBJECTIVE, LAMBDA, #SPECS, os.clock() - t0),
		"On the fit levels, fast model, Gear Herald start -> fitted: agreement (the target's #1 in our top 3) and target score (x100;",
		"for refbench mean nDCG@3 against the consensus). Train cases fit the weights; held-out cases never do.", all }
	for _, l in ipairs(rep) do report[#report + 1] = l end
	report[#report + 1] = "\nSurvey leads (brackets where the lead was tried / kept):"
	for _, lead in ipairs(LEADS) do
		local l = leads[lead[1]]
		if l then report[#report + 1] = ("  %-26s %3d / %3d"):format(lead[1], l.tried, l.kept) end
	end
	if #guardLog > 0 then
		report[#report + 1] = "\nReal-engine spec guard (fitness up, no source down more than " .. GUARD * 100 .. " points, AI top-1 not down):"
		for _, l in ipairs(guardLog) do report[#report + 1] = "  " .. l end
	end
	report[#report + 1] = "\nMain stat vs secondary stats:"
	for _, l in ipairs(log) do report[#report + 1] = "  " .. l end
	report[#report + 1] = ("\nSanity: %d problems (negative weights, main stat at 0)."):format(#sanity)
	for _, l in ipairs(sanity) do report[#report + 1] = "  " .. l end
	local f = assert(io.open(OUT .. "fit" .. (OPT.tag or "") .. ".txt", "w"))
	f:write(table.concat(report, "\n"), "\n")
	f:close()
	say(all)
	if OPT.dry then return end

	-- With --only, every spec not fitted (or not kept) keeps its line, and the header stays, byte for byte.
	local old, oldHead = {}, {}
	if OPT.only then
		local class
		for l in io.lines(REPO .. "/Data/WeightsLeveling.lua") do
			local c, sp = l:match("^(%u+) = {$"), l:match("^\t(%w+)={")
			if c then class = c elseif sp and class then old[class .. "/" .. sp] = l elseif not class and #oldHead < 3 then oldHead[#oldHead + 1] = l end
		end
	end
	local lines = {
		"-- GENERATED by tools/weightfit/fit.lua. Do not edit; rerun the fit (tools/weightfit/README.md).",
		("-- Leveling profile: per class and spec, the weights in use per level bracket (upTo; 60 is Gear Herald's unless fit --level 60 added one), fitted to %s"):format(target.name),
		"-- (objective " .. OBJECTIVE .. ", lambda " .. LAMBDA .. "), starting from Gear Herald's weights at each level. Our optimiser's numbers; no target's table is copied.",
		"local _, ns = ...",
		"ns.WeightsLeveling = {",
	}
	if OPT.only then for i = 1, 3 do lines[i] = oldHead[i] end end
	local classes, done = {}, {}
	for _, s in ipairs(ALL_SPECS) do if not done[s[1]] then classes[#classes + 1], done[s[1]] = s[1], true end end
	for _, class in ipairs(classes) do
		lines[#lines + 1] = class .. " = {"
		for _, s in ipairs(ALL_SPECS) do
			local d = s[1] == class and (data[class] or {})[s[2]]
			if d then
				local bs = {}
				for i, b in ipairs(d.brackets) do bs[i] = ("{upTo=%d,stats=%s}"):format(b.upTo, serialize(b.stats)) end
				local kept = ((engine(class).WeightsLeveling[class] or {})[s[2]] or {}).brackets or {}
				if kept[#kept] and kept[#kept].upTo == 60 then bs[#bs + 1] = ("{upTo=60,stats=%s}"):format(serialize(kept[#kept].stats)) end
				lines[#lines + 1] = ("\t%s={%sbrackets={%s}},"):format(s[2], d.suffix and ('suffix="' .. d.suffix .. '",') or "", table.concat(bs, ","))
			elseif s[1] == class and old[class .. "/" .. s[2]] then
				lines[#lines + 1] = old[class .. "/" .. s[2]]
			end
		end
		lines[#lines + 1] = "},"
	end
	lines[#lines + 1] = "}"
	local out = assert(io.open(REPO .. "/Data/WeightsLeveling.lua", "w"))
	out:write(table.concat(lines, "\n"), "\n")
	out:close()
end

---------------------------------------------------------------------------------------------------------------------
-- Compare: the real engine

-- A target with real(): its own measure on its own cases, Gear Herald (as shipped) vs the Leveling profile as the default.
local function compareReal()
	local only
	if OPT.only then
		only = {}
		for _, s in ipairs(SPECS) do only[s[1] .. "/" .. s[2]] = true end
	end
	local base = target.real(nil, only)
	local now = target.real(function(ns)
		ns.SuffixPools, ns.Suffixes = raw.SuffixPools, raw.Suffixes
		ns.DEFAULT_WEIGHTS = "leveling"
	end, only)
	local lines = { ("%s, real engine, Gear Herald -> Leveling."):format(target.name),
		("FITNESS     %6.2f -> %6.2f"):format(base.fitness, now.fitness),
		("consensus   %6.2f -> %6.2f   (mean nDCG@3 over specs)"):format(base.consensus, now.consensus),
		("cons #1 in our top 3  %5.1f%% -> %5.1f%%"):format(100 * base.cons, 100 * now.cons),
		("AI top-1    %5.1f%% -> %5.1f%%   (AI loss %.2f)"):format(base.ai or 0, now.ai or 0, now.aiLoss),
		"Per source (its #1 in our top 3):" }
	local names = {}
	for name in pairs(base.sources) do names[#names + 1] = name end
	table.sort(names)
	local worst = 0
	for _, name in ipairs(names) do
		local a, b = base.sources[name], now.sources[name] or 0
		worst = math.min(worst, b - a)
		lines[#lines + 1] = ("  %-10s %5.1f%% -> %5.1f%%"):format(name, 100 * a, 100 * b)
	end
	lines[#lines + 1] = "Per spec (nDCG@3 x100):"
	for _, s in ipairs(SPECS) do
		local k = s[1] .. "/" .. s[2]
		lines[#lines + 1] = ("  %-18s %5.1f -> %5.1f"):format(k, base.perSpec[k] or 0, now.perSpec[k] or 0)
	end
	local pass = now.fitness > base.fitness and worst >= -GUARD and (now.ai or 0) >= (base.ai or 0)
	lines[#lines + 1] = ("Gate (fitness up, no source down more than %d points, AI top-1 not down; held-out: see out/fit.txt): %s"):format(GUARD * 100, pass and "PASS" or "FAIL")
	for _, l in ipairs(lines) do say(l) end
	local f = assert(io.open(OUT .. "compare.txt", "w"))
	f:write(table.concat(lines, "\n"), "\n")
	f:close()
end

local function compare()
	if target.real then return compareReal() end

	local modes = { { "raw" }, { "pool", pool = true }, { "solo", solo = true }, { "mean", mean = true }, { "pool mean", pool = true, mean = true } }
	local lines, perSpec = {}, {}
	for _, m in ipairs(modes) do
		target.load(SOURCE, { mean = m.mean })
		local row = { m[1] }
		for _, profile in ipairs({ "easygear", "leveling" }) do
			local all = {}
			for _, s in ipairs(SPECS) do
				local class, key = s[1], s[2]
				local ns = engine(class)
				ns.StatWeights.SetProfile(profile)
				local res = {}
				for _, case in ipairs(target.cases({ s }, BENCH_LEVELS, SLOTS)) do
					local ids = {}
					for _, r in ipairs(ns.Suggest.For(case.slot, ctxFor(class, key, case.level, m.solo))) do
						if not m.pool or target.filter(case, r.itemID) then ids[#ids + 1] = r.itemID end
					end
					res[#res + 1] = { case = case, ranked = ids }
					all[#all + 1] = res[#res]
				end
				local k = class .. "/" .. key
				perSpec[k] = perSpec[k] or {}
				perSpec[k][m[1] .. " " .. profile] = target.agree(res)
			end
			local a, n = target.agree(all)
			row[#row + 1] = ("%5.1f%% (n %d)"):format(100 * a, n)
		end
		lines[#lines + 1] = ("%-10s Gear Herald %s   Leveling %s"):format(row[1], row[2], row[3])
		say(lines[#lines])
	end
	lines[#lines + 1] = "\nPer spec (their #1 in our top 3), Gear Herald / Leveling:"
	lines[#lines + 1] = ("%-18s %15s %15s %15s %15s"):format("spec", "raw", "pool", "solo", "mean")
	for _, s in ipairs(SPECS) do
		local k = s[1] .. "/" .. s[2]
		local p, cells = perSpec[k], {}
		for _, m in ipairs({ "raw", "pool", "solo", "mean" }) do cells[#cells + 1] = ("%5.1f / %5.1f"):format(100 * p[m .. " easygear"], 100 * p[m .. " leveling"]) end
		lines[#lines + 1] = ("%-18s %15s %15s %15s %15s"):format(k, table.unpack(cells))
	end
	local f = assert(io.open(OUT .. "compare.txt", "w"))
	f:write(("Real engine at levels 10-55, %s. Modes as tools/lbisbench (raw, pool, solo, mean).\n"):format(target.name), table.concat(lines, "\n"), "\n")
	f:close()
end

-- Check: the fast model against the real engine (Leveling profile, pool rule) at the bench levels; their #1-in-top-3
-- verdicts must agree on nearly every case, or the fit optimises the wrong thing.
local function check()
	local same, n, fastHit, realHit = 0, 0, 0, 0
	for _, s in ipairs(SPECS) do
		local class, key = s[1], s[2]
		local ns = engine(class)
		ns.StatWeights.SetProfile("leveling")
		local f = (ns.WeightsLeveling[class] or {})[key]
		for _, case in ipairs(target.cases({ s }, BENCH_LEVELS, SLOTS)) do
			collect(case)
			variant({ case }, f and f.suffix == "best")
			local w = ns.Score.Build({ class = class, spec = key, level = case.level, solo = false, equipped = {}, totals = {} }).w
			prime({ case }, w)
			local fast = { case = case, ranked = ranked(case, nil, nil, true) }
			local ids = {}
			for _, r in ipairs(ns.Suggest.For(case.slot, ctxFor(class, key, case.level))) do
				if target.filter(case, r.itemID) then ids[#ids + 1] = r.itemID end
			end
			local real = { case = case, ranked = ids }
			if OPT.verbose == "2" then
				for _, c in ipairs(case.cands) do
					if c.id == ids[1] then
						local cs = {}
						for k, v in pairs(c.c) do cs[#cs + 1] = k .. "=" .. v end
						say(("  %d: n %d value %s inPool %s fx %s c {%s} s %d w.sp %s"):format(c.id, #case.cands, valueOf(c), tostring(c.inPool), c.fx, table.concat(cs, ","), c.s and #c.s or 0, tostring(w.sp)))
					end
				end
			end
			case.cands = nil
			if ids[1] then
				local a, b = target.agree({ fast }), target.agree({ real })
				n, fastHit, realHit = n + 1, fastHit + a, realHit + b
				if a == b then same = same + 1 elseif OPT.verbose then
					say(("%s/%s %d %s want %d: fast %s real %s"):format(class, key, case.level, case.slotName, case.want[1], table.concat(fast.ranked, ",", 1, math.min(3, #fast.ranked)), table.concat(ids, ",", 1, math.min(3, #ids))))
				end
			end
		end
	end
	say(("check: %d cases, verdicts agree on %.1f%%; fast %.1f%%, real %.1f%%"):format(n, 100 * same / n, 100 * fastHit / n, 100 * realHit / n))
	assert(same / n > 0.97, "fast model drifted from the engine")
end

---------------------------------------------------------------------------------------------------------------------
-- Level 60: the real engine against the wowsims/forever sims

local PAIRED_INV = { [11] = true, [12] = true }

-- The spec's Leveling entry as Weights.lua builds it, with w as its upTo = 60 bracket (nil: none, so 60 is Gear Herald's).
local function inject(ns, class, key, w)
	local s, f = ns.Weights[class][key], (ns.WeightsLeveling[class] or {})[key]
	local bs = {}
	for _, b in ipairs(f and f.brackets or {}) do if b.upTo < 60 then bs[#bs + 1] = b end end
	if w then bs[#bs + 1] = { upTo = 60, stats = w } end
	ns.WeightProfiles.leveling[class][key] = setmetatable({ max = s.max, brackets = bs, fitted = f and true or nil, suffix = f and f.suffix }, { __index = s })
	-- Score.Resolve caches by table address, and a collected candidate's address comes back for the next one.
	ns.Fire("EG_WEIGHTS_CHANGED")
end

local function hook60(class, key, w)
	return function(ns, c)
		ns.SuffixPools, ns.Suffixes = raw.SuffixPools, raw.Suffixes
		if c == class then inject(ns, class, key, w) end
	end
end

-- Our rows for the case's simmed items: the scored entry, its Judge slot, effort and level, as Suggest.For lists them.
local function collect60(ns, class, key, case)
	local Score = ns.Score
	local seen, judge, threshold = {}, Score.Judge, Score.THRESHOLD
	Score.Judge = function(item, st, only)
		if item.itemID then seen[item.itemID] = item end
		return judge(item, st, only)
	end
	Score.THRESHOLD = -math.huge
	local ok, rows = pcall(ns.Suggest.For, case.slotId, ctxFor(class, key, 60))
	Score.Judge, Score.THRESHOLD = judge, threshold
	assert(ok, rows)
	case.cands = {}
	for _, row in ipairs(rows) do
		if case.d[row.itemID] then
			local item = seen[row.itemID] or items[row.itemID]
			case.cands[#case.cands + 1] = { id = row.itemID, item = item, only = not PAIRED_INV[item.slot] and case.slotId or nil, effort = row.effort, rl = row.rl }
		end
	end
end

local function better60(a, b)
	if a.r ~= b.r then return a.r > b.r end
	if a.effort ~= b.effort then return a.effort < b.effort end
	if a.rl ~= b.rl then return a.rl < b.rl end
	return a.id < b.id
end

-- The real engine's ranking of each case's simmed items with w as the 60 bracket: Score.Judge gain, Suggest's order.
local function rank60(ns, class, key, cases, w)
	inject(ns, class, key, w)
	local Score = ns.Score
	local st = Score.Build({ class = class, spec = key, level = 60, solo = false, equipped = {}, totals = {} })
	local out = {}
	for i, case in ipairs(cases) do
		local rows = {}
		for _, c in ipairs(case.cands) do
			local v = Score.Judge(c.item, st, c.only)
			if v.canUse and v.upgrade then rows[#rows + 1] = { id = c.id, r = v.gain, effort = c.effort, rl = c.rl } end
		end
		table.sort(rows, better60)
		local ids = {}
		for j, r in ipairs(rows) do ids[j] = r.id end
		out[i] = { case = case, ranked = ids }
	end
	return out
end

-- Suggest.For itself (every row, unsimmed items too) with w as the 60 bracket.
local function full60(ns, class, key, cases, w)
	inject(ns, class, key, w)
	local out = {}
	for i, case in ipairs(cases) do
		local ids = {}
		for j, r in ipairs(ns.Suggest.For(case.slotId, ctxFor(class, key, 60))) do ids[j] = r.itemID end
		out[i] = { case = case, ranked = ids }
	end
	return out
end

-- Coordinate descent from w0 on train (fit's step set, floors, cap and L2 pull).
local function descend60(ns, spec, train, w0, keys, log)
	local class, key, main = spec.class, spec.key, mainOf(spec)
	local scale = math.max(w0[main] or 0, 0.1)
	local floor, cap, n = {}, 3 * scale, 0
	for k in pairs(ATTR) do if k == main or (w0[k] or 0) >= 0.5 * (w0[main] or 0) then floor[k] = (k == main and 0.5 or 0.25) * (w0[k] or 0) end end
	for _, c in ipairs(train) do n = n + c.w end
	local function J(t)
		local pen = 0
		for _, k in ipairs(keys) do pen = pen + (((t[k] or 0) - (w0[k] or 0)) / scale) ^ 2 end
		return target.score(rank60(ns, class, key, train, t)) - LAMBDA * pen / math.max(n, 1)
	end
	local w = copy(w0, {})
	local best = J(w)
	for _ = 1, 4 do
		local moved = false
		for _, k in ipairs(keys) do
			local c = w[k] or 0
			local bestV
			for _, v in ipairs({ c * 0.5, c * 0.75, c * 1.25, c * 1.5, c * 2, c + 0.1 * scale, c - 0.1 * scale, c + 0.3 * scale, 0 }) do
				v = math.max(floor[k] or 0, math.min(cap, v))
				if math.abs(v - c) > 1e-9 then
					local j = J(copy(w, { [k] = v }))
					if j > best + 1e-9 then best, bestV = j, v end
				end
			end
			if bestV then w[k], moved = bestV, true end
		end
		if not moved then break end
	end
	-- No main-vs-secondary clamp here: Gear Herald's own 60 table puts hit and expertise above Ret's Strength, and with ~14
	-- cases a 2-case rule is a seventh of the spec; the leave-one-slot-out CV judges the result. Listed in the report.
	local m = w[main] or 0
	for _, k in ipairs(keys) do
		if log and SECONDARY[k] and (w[k] or 0) > m then log[#log + 1] = ("%s/%s 60: %s %.3g above %s %.3g (start %.3g, %.3g)"):format(class, key, k, w[k], main, m, w0[k] or 0, w0[main] or 0) end
	end
	for k, v in pairs(w) do w[k] = round(v) end
	return w
end

-- Top-3 mismatches between the fast ranking and Suggest.For's on the simmed items.
local function drift60(cases, fast, full)
	local n = 0
	for i, c in ipairs(cases) do
		local a, b = {}, {}
		for _, id in ipairs(fast[i].ranked) do if #a < 3 then a[#a + 1] = id end end
		for _, id in ipairs(full[i].ranked) do if c.d[id] and #b < 3 then b[#b + 1] = id end end
		if table.concat(a, ",") ~= table.concat(b, ",") then n = n + 1 end
	end
	return n
end

local function fit60()
	local t0 = os.clock()
	local report, log, accepted = {}, {}, {}
	local function p(x) return 100 * x end
	for _, s in ipairs(SPECS) do
		local class, key = s[1], s[2]
		local ns = engine(class)
		local spec = copy(ns.Weights[class][key], { class = class, key = key })
		local cases = target.cases(class, key)
		for _, c in ipairs(cases) do collect60(ns, class, key, c) end
		local w0 = copy(spec.max, {})
		local used = {}
		for k, v in pairs(w0) do if v ~= 0 then used[k] = true end end
		inject(ns, class, key, nil)
		local st = ns.Score.Build({ class = class, spec = key, level = 60, solo = false, equipped = {}, totals = {} })
		st.w = ONES
		for _, c in ipairs(cases) do
			for _, cand in ipairs(c.cands) do for k in pairs(coefs(ns, cand.item, st, cand.only or c.slotId)) do used[k] = true end end
		end
		-- As fit: zeros stay zero, forms ignore weapon DPS, role rules; the wand weight at 60 is Score.Resolve's own.
		for k, v in pairs(spec.max) do if v == 0 then used[k] = nil end end
		if FERAL[key] then used.dps = nil end
		local off = offKeys(class, spec)
		for k in pairs(off) do used[k] = nil end
		if not spec.tank then for k in pairs(AVOID) do used[k] = nil end end
		used.wand = nil
		local keys = {}
		for _, k in ipairs(KEYS) do if used[k] then keys[#keys + 1] = k end end

		-- Leave one slot out: fit on the others, score the held-out slot.
		local cvSum, cvN, cvHit, cvClear = 0, 0, 0, 0
		for i, c in ipairs(cases) do
			local train = {}
			for j, o in ipairs(cases) do if j ~= i then train[#train + 1] = o end end
			local r = rank60(ns, class, key, { c }, descend60(ns, spec, train, w0, keys))[1]
			local v = target.ndcg(c, r.ranked)
			if v then cvSum, cvN = cvSum + v * c.w, cvN + c.w end
			if c.clear then cvClear, cvHit = cvClear + 1, cvHit + (target.hit(c, r.ranked) and 1 or 0) end
		end
		local cv = cvN > 0 and cvSum / cvN or 0
		local w = descend60(ns, spec, cases, w0, keys, log)
		local fastA, fastB = rank60(ns, class, key, cases, w0), rank60(ns, class, key, cases, w)
		local fullA, fullB = full60(ns, class, key, cases, nil), full60(ns, class, key, cases, w)
		local drift = drift60(cases, fastA, fullA) + drift60(cases, fastB, fullB)
		if OPT.verbose then
			for i, c in ipairs(cases) do
				local eff, a, b, sim = {}, {}, {}, {}
				for _, x in ipairs(c.cands) do eff[x.id] = x.effort end
				for j = 1, 4 do if c.ideal[j] then sim[#sim + 1] = ('%d:%.1f/e%s'):format(c.ideal[j].id, c.ideal[j].d, tostring(eff[c.ideal[j].id])) end end
				for j = 1, 4 do local id = fastA[i].ranked[j] if id then a[#a + 1] = ('%d:%.1f'):format(id, c.d[id]) end end
				for j = 1, 4 do local id = fastB[i].ranked[j] if id then b[#b + 1] = ('%d:%.1f'):format(id, c.d[id]) end end
				say(('  %-13s %s sim %s | start %s | fit %s'):format(c.slot, c.clear and 'C' or '-', table.concat(sim, ' '), table.concat(a, ' '), table.concat(b, ' ')))
			end
		end
		local score0, scoreF = target.score(fastA), target.score(fastB)
		local oA, hA, nA = target.ours(fullA)
		local oB, hB = target.ours(fullB)
		local rA, rhA = target.ours(fullA, true)
		local rB, rhB = target.ours(fullB, true)
		inject(ns, class, key, nil)
		local only = { [class .. "/" .. key] = true }
		local gA, gB = target.guard(hook60(class, key, nil), only), target.guard(hook60(class, key, w), only)
		local worst, worstName, nSrc = math.huge, nil, 0
		for name, v in pairs(gA.sources) do
			local d = (gB.sources[name] or 0) - v
			nSrc = nSrc + 1
			if d < worst then worst, worstName = d, name end
		end
		if not worstName then worst = 0 end
		local why
		if cv < score0 + 0.02 then why = ("CV %.1f -> %.1f, under +2"):format(p(score0), p(cv)) end
		if not why and hB <= hA then why = ("ours %d -> %d of %d clear cases, not up"):format(hA, hB, nA) end
		if not why and gA.ai and gB.ai and gB.ai < gA.ai then why = ("AI top-1 %.1f%% -> %.1f%%"):format(gA.ai, gB.ai) end
		if not why and worst < -GUARD then why = ("L55 %s down %.1f points"):format(worstName, -p(worst)) end
		if not why then accepted[class .. "/" .. key] = w end

		local lines = { ("%s/%s  %d cases (%d clear)  %s"):format(class, key, #cases, nA, why and ("rejected: " .. why) or "ACCEPTED"),
			("  CV nDCG@3 %5.1f -> %5.1f   in-sample %5.1f -> %5.1f   CV ours %d/%d"):format(p(score0), p(cv), p(score0), p(scoreF), cvHit, cvClear),
			("  ours (simmed) %5.1f%% -> %5.1f%% (%d -> %d of %d)   ours (raw, unsimmed rows too) %5.1f%% -> %5.1f%% (%d -> %d)"):format(p(oA), p(oB), hA, hB, nA, p(rA), p(rB), rhA, rhB),
			("  AI top-1 L55-60 %.1f%% -> %.1f%% (n %d)   L55 sources (%d): worst %s %+.1f   fast vs Suggest.For top-3 mismatches %d of %d"):format(gA.ai or 0, gB.ai or 0, gA.aiN or 0, nSrc, worstName or "-", p(worst), drift, 2 * #cases) }
		local moved = {}
		for _, k in ipairs(KEYS) do
			if math.abs((w[k] or 0) - (w0[k] or 0)) > 1e-9 then moved[#moved + 1] = ("%s %.3g -> %.3g"):format(k, w0[k] or 0, w[k] or 0) end
		end
		lines[#lines + 1] = "  weights moved: " .. (#moved > 0 and table.concat(moved, ", ") or "none")
		local nodbAbove, sgwAbove = 0, 0
		for i, c in ipairs(cases) do
			if c.clear then
				local top, topSgw = c.ideal[1].id, nil
				for _, id in ipairs(fullA[i].ranked) do
					if id == top then break end
					if c.nodb[id] ~= nil then nodbAbove = nodbAbove + 1 break end
				end
				for _, e in ipairs(c.row.sgw) do if e.id == top then topSgw = e.d end end
				for _, x in pairs(c.nodb) do if x and topSgw and x > topSgw then sgwAbove = sgwAbove + 1 break end end
			end
			for _, e in ipairs(c.excluded) do lines[#lines + 1] = ("  proc lead: %s [%d] wowsims %+.1f  sgw %+.1f"):format(c.slot, e.id, e.d, e.sgw) end
		end
		lines[#lines + 1] = ("  unsimmed (nodb): %d clear cases with one listed above the sim #1, %d where sgw rates one above it"):format(nodbAbove, sgwAbove)
		for _, l in ipairs(lines) do report[#report + 1] = l; say(l) end
		say(("  %.0fs"):format(os.clock() - t0))
		for _, c in ipairs(cases) do c.cands = nil end
	end

	local head = { ("Level 60 fit against %s, real engine (Leveling profile, fresh character), lambda %s, %.0f s."):format(target.name, LAMBDA, os.clock() - t0),
		"Score: case-weighted nDCG@3 of our ranking of the simmed items against the sim ΔDPS (clear #1 weight 1, else 0.5); CV = leave one",
		"slot out. ours = sim #1 in our top 3 on clear cases. Accept: CV +2, ours up, AI top-1 L55-60 not down, no L55 source down past the guard.", "" }
	for _, l in ipairs(report) do head[#head + 1] = l end
	head[#head + 1] = "\nMain stat vs secondary stats:"
	for _, l in ipairs(log) do head[#head + 1] = "  " .. l end
	local f = assert(io.open(OUT .. "fit60" .. (OPT.tag or "") .. ".txt", "w"))
	f:write(table.concat(head, "\n"), "\n")
	f:close()
	if OPT.dry or not next(accepted) then return end

	local lines, class = {}, nil
	for l in io.lines(REPO .. "/Data/WeightsLeveling.lua") do
		class = l:match("^(%u+) = {$") or class
		local sp = l:match("^\t(%w+)={")
		local w = sp and class and accepted[class .. "/" .. sp]
		if w then l = l:gsub(",{upTo=60,stats=%b{}}", ""):sub(1, -4) .. (",{upTo=60,stats=%s}}},"):format(serialize(w)) end
		if #lines == 1 then l = l:gsub("%(upTo; 60 keeps Gear Herald's%)", "(upTo; 60 is Gear Herald's unless fit --level 60 added one)") end
		lines[#lines + 1] = l
	end
	local out = assert(io.open(REPO .. "/Data/WeightsLeveling.lua", "w"))
	out:write(table.concat(lines, "\n"), "\n")
	out:close()
end

---------------------------------------------------------------------------------------------------------------------
-- Sim-direct: the validated wowsims cells as the target (target_sim.lua)

local SMOOTH = tonumber(OPT.smooth or 1)
local LEVEL_HOLD = 40
-- Solo DPS sims see no survival: these keep the prior (consensus, leveling floors), or a no-cell bracket's blend.
local SIM_FIXED = { sta = true, armor = true, hp5 = true }
local SIM_BRACKETS = { { upTo = 60, levels = { 60 } } }
for i, b in ipairs(BRACKETS) do table.insert(SIM_BRACKETS, i, b) end

local function steps(c, scale) return { c * 0.5, c * 0.75, c * 1.25, c * 1.5, c * 2, c + 0.1 * scale, c - 0.1 * scale, c + 0.3 * scale, 0 } end

-- Score.Resolve's survival floors on a fitted bracket below 60, so the fast model ranks as the engine does.
local function floored(spec, w, upTo)
	if upTo >= 60 then return w end
	local m, tank = engine(spec.class).LevelMods, spec.tank
	return copy(w, { sta = math.max(w.sta or 0, m.sta), hp5 = math.max(w.hp5 or 0, tank and m.tankHp5 or m.hp5), armor = math.max(w.armor or 0, tank and m.tankArmor or spec.role == "healer" and m.healerArmor or m.armor) })
end

-- One bracket on its sim cells, from w: fit's step set, floors (from the prior) and cap, with an L2 pull toward each
-- adjacent bracket (smoothness) instead of the prior. Below 60, fit's main-vs-secondary clamp.
local function descendSim(spec, cells, w, prior, nbs, keys, log, upTo)
	local main = mainOf(spec)
	local scale = math.max(prior[main] or 0, 0.1)
	local floor, cap, n = {}, 3 * scale, #cells
	for k in pairs(ATTR) do if k == main or (prior[k] or 0) >= 0.5 * (prior[main] or 0) then floor[k] = (k == main and 0.5 or 0.25) * (prior[k] or 0) end end
	w = copy(w, {})
	local function pen(k, v)
		local p = 0
		for _, nb in ipairs(nbs) do
			for _, key in ipairs(keys) do p = p + (((key == k and v or w[key] or 0) - (nb[key] or 0)) / scale) ^ 2 end
		end
		return SMOOTH * p / math.max(n, 1)
	end
	prime(cells, floored(spec, w, upTo))
	local J = target.score(results(cells)) - pen()
	for _ = 1, 4 do
		local moved = false
		for _, k in ipairs(keys) do
			local c = w[k] or 0
			local bestJ, bestV = J, nil
			for _, v in ipairs(steps(c, scale)) do
				v = math.max(floor[k] or 0, math.min(cap, v))
				if math.abs(v - c) > 1e-9 then
					local j = target.score(results(cells, k, v - c)) - pen(k, v)
					if j > bestJ + 1e-9 then bestJ, bestV = j, v end
				end
			end
			if bestV then
				w[k], J, moved = bestV, bestJ, true
				prime(cells, floored(spec, w, upTo))
			end
		end
		if not moved then break end
	end
	local m = w[main] or 0
	for _, k in ipairs(upTo < 60 and keys or {}) do
		if SECONDARY[k] and (w[k] or 0) > m then
			local cost = (target.agree(results(cells)) - target.agree(results(cells, k, m - w[k]))) * n
			if log then log[#log + 1] = ("%s/%s %d: %s %.2f > %s %.2f %s (clamping costs %.0f cells)"):format(spec.class, spec.key, upTo, k, w[k], main, m, cost >= 2 and "kept" or "clamped", cost) end
			if cost < 2 then
				w[k] = m
				prime(cells, floored(spec, w, upTo))
			end
		end
	end
	for k, v in pairs(w) do w[k] = round(v) end
	return w
end

-- A bracket with no cell: the minimum of the prior pull (lambda) plus the pulls toward its neighbours (smooth).
local function blend(prior, nbs)
	local w, keys = {}, {}
	for k in pairs(prior) do keys[k] = true end
	for _, nb in ipairs(nbs) do for k in pairs(nb) do keys[k] = true end end
	for k in pairs(keys) do
		local s = LAMBDA * (prior[k] or 0)
		for _, nb in ipairs(nbs) do s = s + SMOOTH * (nb[k] or 0) end
		w[k] = round(s / (LAMBDA + SMOOTH * #nbs))
	end
	return w
end

-- Every bracket of the spec on the training cells (Gauss-Seidel, 3 sweeps): w[i] per bracket of sb.
local function chain(spec, sb, train, log)
	local w, mine = {}, {}
	for i, b in ipairs(sb) do w[i], mine[i] = b.prior, {} end
	for _, c in ipairs(train) do table.insert(mine[c.bi], c) end
	for sweep = 1, 3 do
		for i, b in ipairs(sb) do
			local nbs = {}
			if w[i - 1] then nbs[#nbs + 1] = w[i - 1] end
			if w[i + 1] then nbs[#nbs + 1] = w[i + 1] end
			w[i] = #mine[i] > 0 and descendSim(spec, mine[i], w[i], b.prior, nbs, b.keys, sweep == 3 and log, b.upTo) or blend(b.prior, nbs)
		end
	end
	return w
end

-- The spec's Leveling entry swapped for entry (nil: as shipped) while fn runs.
local function withEntry(ns, class, key, entry, fn)
	local prof, s = ns.WeightProfiles.leveling[class], ns.Weights[class][key]
	local keep = prof[key]
	if entry then prof[key] = setmetatable({ max = s.max, brackets = entry.brackets, fitted = true, suffix = entry.suffix }, { __index = s }) end
	ns.Fire("EG_WEIGHTS_CHANGED")
	local ok, r = pcall(fn)
	prof[key] = keep
	ns.Fire("EG_WEIGHTS_CHANGED")
	assert(ok, r)
	return r
end

-- Suggest.For on each cell (fresh character), as target.eval rows.
local function realEval(ns, class, key, cells, entry)
	return withEntry(ns, class, key, entry, function()
		local out = {}
		for i, c in ipairs(cells) do
			local ids = {}
			for j, r in ipairs(ns.Suggest.For(c.slot, ctxFor(class, key, c.level))) do ids[j] = r.itemID end
			out[i] = target.eval(c, ids)
		end
		return out
	end)
end

-- Golden cases of the spec that fail under entry and are not known failures (tests/golden_spec.lua; no suffix pools there).
local GOLDEN, SLOT_ID = nil, {}
for _, s in ipairs(SLOTS) do SLOT_ID[s[1]] = s[2] end
local function goldenBroken(ns, class, key, entry)
	GOLDEN = GOLDEN or dofile(REPO .. "/tests/golden/cases.lua").cases
	local pools, sfx = ns.SuffixPools, ns.Suffixes
	ns.SuffixPools, ns.Suffixes = nil, nil
	local n = 0
	local broken = withEntry(ns, class, key, entry, function()
		local out = {}
		for _, g in ipairs(GOLDEN) do
			if g[1] == class and g[2] == key and not g.known then
				n = n + 1
				local rows, ok = ns.Suggest.For(SLOT_ID[g[4]], ctxFor(class, key, g[3])), false
				for i = 1, math.min(3, #rows) do if rows[i].itemID == g[5] then ok = true end end
				if not ok then out[("L%d %s %d"):format(g[3], g[4], g[5])] = true end
			end
		end
		return out
	end)
	ns.SuffixPools, ns.Suffixes = pools, sfx
	return broken, n
end

local function sum(evals)
	local s = { n = #evals, top1 = 0, in3 = 0, keep = 0 }
	for _, e in ipairs(evals) do s.top1, s.in3, s.keep = s.top1 + e.top1, s.in3 + e.in3, s.keep + e.keep end
	return s
end

local function fitSim()
	local t0 = os.clock()
	local report, log, adopted = {}, {}, {}
	local agree = OPT.agree and dofile(HERE .. "/target_refbench.lua")
	if agree then agree.load(OPT.agree, { repo = REPO }) end
	local function pct(s, k) return s.n > 0 and ("%5.1f"):format(100 * s[k] / s.n) or "    -" end
	for _, s in ipairs(SPECS) do
		local class, key = s[1], s[2]
		local cells = target.cells(class, key)
		local drop = target.dropped[class .. "/" .. key]
		if #cells == 0 then
			report[#report + 1] = ("%s/%s  no validated sim cell (mob-type #1 dropped %d); keeps its shipped line"):format(class, key, drop.mob)
		else
			local ns = engine(class)
			local spec = copy(ns.Weights[class][key], { class = class, key = key })
			local shippedEntry = (ns.WeightsLeveling[class] or {})[key]
			local best = shippedEntry and shippedEntry.suffix == "best"
			local shippedAt = {}
			for _, b in ipairs(shippedEntry and shippedEntry.brackets or {}) do shippedAt[b.upTo] = b.stats end
			local has = {}
			for _, c in ipairs(cells) do
				collect(c)
				local kept = {}
				for _, x in ipairs(c.cands) do if c.d[x.id] then kept[#kept + 1] = x end end
				c.cands = kept
				variant({ c }, best)
				has[c.level >= 60 and 60 or 0] = true
			end
			-- The 60 bracket takes part only when shipped or simmed; without it, 60 stays Gear Herald's table.
			local sb = {}
			for _, b in ipairs(SIM_BRACKETS) do
				if b.upTo < 60 or shippedAt[60] or has[60] then
					sb[#sb + 1] = { upTo = b.upTo, prior = copy(shippedAt[b.upTo] or (b.upTo == 60 and spec.max or ns.Score.Resolve(spec, b.levels[1], false)), {}) }
				end
			end
			for _, c in ipairs(cells) do
				for i, b in ipairs(sb) do if not c.bi and c.level <= b.upTo then c.bi = i end end
			end
			for i, b in ipairs(sb) do
				local used = {}
				for k, v in pairs(b.prior) do if v ~= 0 then used[k] = true end end
				for _, c in ipairs(cells) do
					if c.bi == i then for _, x in ipairs(c.cands) do for k in pairs(x.c) do used[k] = true end end end
				end
				-- fit's rules, except that a feral form may weigh weapon DPS (the engine prices the cat paw on it), from 0.
				for k, v in pairs(spec.max) do if v == 0 then used[k] = nil end end
				local off = offKeys(class, spec)
				for k in pairs(off) do used[k] = nil end
				if not spec.tank then for k in pairs(AVOID) do used[k] = nil end end
				used.wand = nil
				for k in pairs(SIM_FIXED) do used[k] = nil end
				b.keys = {}
				for _, k in ipairs(KEYS) do if used[k] then b.keys[#b.keys + 1] = k end end
			end
			local function entryOf(w)
				local e = { suffix = shippedEntry and shippedEntry.suffix, brackets = {} }
				for i, b in ipairs(sb) do e.brackets[i] = { upTo = b.upTo, stats = w[i] } end
				return e
			end

			local train, hold, lvTrain, lvCells, train60 = {}, {}, {}, {}, {}
			for _, c in ipairs(cells) do
				if c.held then hold[#hold + 1] = c else train[#train + 1] = c end
				if c.level == LEVEL_HOLD and not c.held then lvCells[#lvCells + 1] = c elseif not c.held then lvTrain[#lvTrain + 1] = c end
				if c.level == 60 and not c.held then train60[#train60 + 1] = c end
			end
			local w = chain(spec, sb, train, log)
			local fitted = entryOf(w)
			local wLv = #lvCells > 0 and chain(spec, sb, lvTrain) or nil

			-- At 60, leave one slot out: the 60 bracket refitted without the slot's cell, the other brackets as fitted.
			local loso = {}
			if #train60 > 1 then
				local i60, e = #sb, copy(fitted, {})
				for j, c in ipairs(train60) do
					local rest = {}
					for q, o in ipairs(train60) do if q ~= j then rest[#rest + 1] = o end end
					local bs = copy(fitted.brackets, {})
					bs[i60] = { upTo = 60, stats = descendSim(spec, rest, w[i60], sb[i60].prior, { w[i60 - 1] }, sb[i60].keys, nil, 60) }
					e.brackets = bs
					loso[j] = realEval(ns, class, key, { c }, e)[1]
				end
			end

			local A = { train = sum(realEval(ns, class, key, train)), hold = sum(realEval(ns, class, key, hold)), lv = sum(realEval(ns, class, key, lvCells)), loso = sum(realEval(ns, class, key, #loso > 0 and train60 or {})) }
			local B = { train = sum(realEval(ns, class, key, train, fitted)), hold = sum(realEval(ns, class, key, hold, fitted)), lv = sum(wLv and realEval(ns, class, key, lvCells, entryOf(wLv)) or {}), loso = sum(loso) }
			for _, X in ipairs({ A, B }) do
				X.pool = { n = 0, top1 = 0, in3 = 0, keep = 0 }
				for _, part in ipairs({ "hold", "lv", "loso" }) do for k, v in pairs(X[part]) do X.pool[k] = X.pool[k] + v end end
			end
			local brokenA = goldenBroken(ns, class, key, nil)
			local brokenB, nGolden = goldenBroken(ns, class, key, fitted)
			local new = {}
			for k in pairs(brokenB) do if not brokenA[k] then new[#new + 1] = k end end
			table.sort(new)

			-- The fast model against Suggest.For on the fitted weights: top-3 (simmed items) mismatches.
			local drift = 0
			withEntry(ns, class, key, fitted, function()
				for _, c in ipairs(cells) do
					prime({ c }, floored(spec, w[c.bi], sb[c.bi].upTo))
					local fast, real = {}, {}
					for _, id in ipairs(ranked(c)) do if #fast < 3 then fast[#fast + 1] = id end end
					for _, r in ipairs(ns.Suggest.For(c.slot, ctxFor(class, key, c.level))) do if c.d[r.itemID] and #real < 3 then real[#real + 1] = r.itemID end end
					if table.concat(fast, ",") ~= table.concat(real, ",") then
						drift = drift + 1
						if OPT.verbose then say(("  drift %s: fast %s real %s"):format(c.key, table.concat(fast, ","), table.concat(real, ","))) end
						if OPT.verbose == "2" then
							for _, x in ipairs(c.cands) do say(("    cand %d v %.2f eff %s fx %.2f"):format(x.id, valueOf(x), tostring(x.eff), x.fx)) end
							for _, r in ipairs(ns.Suggest.For(c.slot, ctxFor(class, key, c.level))) do if c.d[r.itemID] then say(("    real %d gain %.2f effort %s"):format(r.itemID, r.gain or -1, tostring(r.effort))) end end
						end
					end
				end
			end)

			local why
			if A.pool.n == 0 then why = "no holdout cell"
			elseif B.pool.in3 <= A.pool.in3 then why = ("holdout in3 %d -> %d of %d, not up"):format(A.pool.in3, B.pool.in3, A.pool.n)
			elseif B.pool.keep < A.pool.keep - 1e-9 then why = ("holdout keep %.1f -> %.1f, down"):format(100 * A.pool.keep / A.pool.n, 100 * B.pool.keep / B.pool.n)
			elseif #new > 0 then why = ("golden: %d new failure(s): %s"):format(#new, table.concat(new, ", "))
			elseif not shippedEntry then why = "no shipped line to replace" end
			if not why then adopted[class .. "/" .. key] = fitted end

			local missing = 0
			for _, c in ipairs(cells) do
				local found = false
				for _, x in ipairs(c.cands) do found = found or x.id == c.best end
				if not found then missing = missing + 1 end
			end
			local lines = { ("%s/%s  %d cells: train %d, frozen holdout %d, level holdout L%d %d, L60 LOSO %d; dropped mob-type #1 %d; effect #1 %d (kept); sim #1 not in our rows %d  %s"):format(
				class, key, #cells, #train, #hold, LEVEL_HOLD, #lvCells, #loso, drop.mob, drop.fx, missing, why and ("keep shipped: " .. why) or "ADOPT") }
			lines[#lines + 1] = ("  %-6s %-17s %-17s %-17s %-17s %-17s"):format("", "training", "frozen holdout", "level holdout", "L60 LOSO", "holdouts pooled")
			for _, m in ipairs({ "in3", "keep", "top1" }) do
				local cols = {}
				for _, part in ipairs({ "train", "hold", "lv", "loso", "pool" }) do cols[#cols + 1] = ("%s -> %s"):format(pct(A[part], m), pct(B[part], m)) end
				lines[#lines + 1] = ("  %-6s %-17s %-17s %-17s %-17s %-17s"):format(m, table.unpack(cols))
			end
			local gA = 0
			for _ in pairs(brokenA) do gA = gA + 1 end
			local gB = 0
			for _ in pairs(brokenB) do gB = gB + 1 end
			lines[#lines + 1] = ("  golden (%d cases of the spec, not known): failing %d -> %d, new %d   fast vs Suggest.For top-3 mismatches %d of %d"):format(nGolden, gA, gB, #new, drift, #cells)
			if agree then
				local only = { [class .. "/" .. key] = true }
				local a, b = agree.real(nil, only), agree.real(profileHook({ [class] = { [key] = fitted } }), only)
				lines[#lines + 1] = ("  agreement (info only): refbench nDCG@3 %.1f -> %.1f, consensus #1 in our top 3 %.1f%% -> %.1f%%"):format(a.perSpec[class .. "/" .. key] or 0, b.perSpec[class .. "/" .. key] or 0, 100 * a.cons, 100 * b.cons)
			end
			for i, b in ipairs(sb) do
				local moved = {}
				for _, k in ipairs(KEYS) do
					local x, y = b.prior[k] or 0, w[i][k] or 0
					if math.abs(x - y) > 1e-9 then moved[#moved + 1] = ("%s %.3g->%.3g"):format(k, x, y) end
				end
				if #moved > 0 then lines[#lines + 1] = ("  %2d: %s"):format(b.upTo, table.concat(moved, ", ")) end
			end
			for _, l in ipairs(lines) do report[#report + 1] = l; say(l) end
			say(("  %.0fs"):format(os.clock() - t0))
			for _, c in ipairs(cells) do c.cands = nil end
		end
	end

	local head = { ("Sim-direct fit against %s, smooth %s, lambda %s (prior, brackets with no cell), %.0f s."):format(target.name, SMOOTH, LAMBDA, os.clock() - t0),
		"Real engine (Suggest.For, fresh character, simmed items only), shipped -> fit. in3 = sim #1 in our top 3, keep = share of the sim #1's",
		"gain our #1 delivers, top1 = our #1 is the sim #1. Adopt: pooled holdout in3 up, keep not down, no new golden failure.", "" }
	for _, l in ipairs(report) do head[#head + 1] = l end
	head[#head + 1] = "\nMain stat vs secondary stats:"
	for _, l in ipairs(log) do head[#head + 1] = "  " .. l end
	local f = assert(io.open(OUT .. "fitsim" .. (OPT.tag or "") .. ".txt", "w"))
	f:write(table.concat(head, "\n"), "\n")
	f:close()
	if OPT.dry or not next(adopted) then return end

	-- Only adopted specs' lines change; every other line stays byte for byte.
	local lines, class = {}, nil
	for l in io.lines(REPO .. "/Data/WeightsLeveling.lua") do
		class = l:match("^(%u+) = {$") or class
		local sp = l:match("^\t(%w+)={")
		local e = sp and class and adopted[class .. "/" .. sp]
		if e then
			local bs = {}
			for i, b in ipairs(e.brackets) do bs[i] = ("{upTo=%d,stats=%s}"):format(b.upTo, serialize(b.stats)) end
			l = ("\t%s={%sbrackets={%s}},"):format(sp, e.suffix and ('suffix="' .. e.suffix .. '",') or "", table.concat(bs, ","))
		end
		lines[#lines + 1] = l
	end
	local out = assert(io.open(REPO .. "/Data/WeightsLeveling.lua", "w"))
	out:write(table.concat(lines, "\n"), "\n")
	out:close()
end

if target.direct then
	assert(CMD == "fit", "the sim-direct target runs fit only")
	fitSim()
elseif L60 then
	assert(CMD == "fit", "--level 60 runs fit only")
	local keep = {}
	for _, s in ipairs(SPECS) do if target.has(s[1], s[2]) then keep[#keep + 1] = s end end
	SPECS = keep
	fit60()
elseif CMD == "compare" then compare() elseif CMD == "check" then check() else fit() end
