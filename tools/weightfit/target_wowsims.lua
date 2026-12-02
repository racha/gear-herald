-- Fit target at level 60: the wowsims/forever re-sims (tools/simval backend=wowsims, out/cases/wowsims/*.lua) as truth,
-- plus the guards fit.lua --level 60 needs (refbench sources at L55 and the AI-test top-1 at L55-60).
--   target.load(args, opts)   args = a refbench args file (as target_refbench.lua); its sim= names the simval out dir.
--                             opts.repo; opts.hasFx(id) = the item has an effect or a set (proc rule below).
--   target.cases(class, spec) one case per simmed slot: { slot, slotId, clear, w (1 clear, 0.5 not), d = { [id] = ΔDPS },
--                             ideal = { {id, d} } best first, excluded = { {id, d, sgw} }, nodb = { [id] = sgw Δ }, row }
--   target.ndcg(case, ranked) nDCG@3 of our ids (simmed ones only) against the sim ΔDPS, gains max(Δ, 0); nil without a gain.
--   target.score(results)     case-weighted mean nDCG@3; results = { { case, ranked } }.
--   target.ours(results)      share of clear cases whose sim #1 is in our top 3, and the hit count and case count.
--   target.guard(hook, specs) refbench at L55 ({ [source] = #1-in-our-top-3 share }) and the AI-test top-1 over the
--                             spec's L55-60 cases (%), under hook(ns, class).
-- An item whose sim gain is mostly a proc, an on-use effect or a set bonus (has an effect or set, and the sim gain
-- beats sgw's stat-only gain by more than half of the sim gain) is dropped from the case: weights cannot chase it.
local HERE = arg[0]:match("^(.*)[/\\]") or "."
local TR = dofile(HERE .. "/target_refbench.lua")
local RB = dofile(HERE .. "/../refbench/refbench.lua")

local M = { name = "wowsims/forever L60 re-sims" }
-- tools/simval/sim.lua: a #1 is clear when it beats the #2 by Z SE and by REL of its gain, and gains MIN of the baseline.
local Z, REL, MIN, PROC = 2, 0.02, 0.005, 0.5
local DISC = RB.DISC
local dir, opt, repo, hasFx, std

function M.load(args, opts)
	opt = TR.parse(args)
	dir = assert(opt.sim, "the args file needs sim=<tools/simval/out>")
	repo, hasFx = opts.repo, opts.hasFx or function() return false end
end

function M.has(class, spec) return io.open(dir .. "/cases/wowsims/" .. class .. "_" .. spec .. ".lua", "rb") ~= nil end

local function caseOf(row, fx)
	local d, sgw, se = {}, {}, {}
	for i, e in ipairs(row.top) do d[e.id], sgw[e.id], se[e.id], fx[e.id] = e.d, e.sgw, i > 1 and e.se or 0, fx[e.id] or e.fx or e.set end
	for _, list in ipairs({ row.ours, row.oursV }) do
		for _, e in ipairs(list) do
			if e.d then d[e.id], fx[e.id] = d[e.id] or e.d, fx[e.id] or e.fx end
		end
	end
	local nodb = {}
	for _, e in ipairs(row.sgw) do
		sgw[e.id] = sgw[e.id] or e.d
		if e.ws then d[e.id] = d[e.id] or e.ws else nodb[e.id] = e.d end
	end
	for _, list in ipairs({ row.ours, row.oursV }) do
		for _, e in ipairs(list) do if not d[e.id] and not nodb[e.id] then nodb[e.id] = false end end
	end
	local excluded = {}
	for id, x in pairs(d) do
		local s = sgw[id]
		if x > 0 and s and (fx[id] or hasFx(id)) and x - s > PROC * x then excluded[#excluded + 1], d[id] = { id = id, d = x, sgw = s }, nil end
	end
	table.sort(excluded, function(a, b) return a.d > b.d end)
	local ideal = {}
	for id, x in pairs(d) do ideal[#ideal + 1] = { id = id, d = x } end
	table.sort(ideal, function(a, b) if a.d ~= b.d then return a.d > b.d end return a.id < b.id end)
	local clear = row.clear
	if #excluded > 0 then
		local a, b = ideal[1], ideal[2]
		local gap = a and b and a.d - b.d
		clear = a and a.d > 0 and a.d >= MIN * row.bv and (not b or (gap > Z * math.max(se[b.id] or 0, 0.6) and gap > REL * a.d)) or false
	end
	return { slot = row.slot, slotId = RB.SLOT[row.slot], clear = clear, w = clear and 1 or 0.5, d = d, ideal = ideal, excluded = excluded, nodb = nodb, row = row }
end

function M.cases(class, spec)
	local t = dofile(dir .. "/cases/wowsims/" .. class .. "_" .. spec .. ".lua")
	local out = {}
	for _, row in ipairs(t.rows) do
		local c = caseOf(row, {})
		if c.ideal[1] and c.ideal[1].d > 0 then out[#out + 1] = c end
	end
	return out
end

function M.ndcg(c, ranked)
	local got, best, i = 0, 0, 0
	for _, id in ipairs(ranked) do
		if c.d[id] and i < 3 then
			i = i + 1
			got = got + math.max(c.d[id], 0) * DISC[i]
		end
	end
	for k = 1, 3 do if c.ideal[k] then best = best + math.max(c.ideal[k].d, 0) * DISC[k] end end
	return best > 0 and got / best or nil
end

function M.score(results)
	local sum, n = 0, 0
	for _, r in ipairs(results) do
		local v = M.ndcg(r.case, r.ranked)
		if v then sum, n = sum + v * r.case.w, n + r.case.w end
	end
	return n > 0 and sum / n or 0
end

-- In our top 3 among simmed items (raw = our top 3 rows as listed, unsimmed items included).
function M.hit(c, ranked, raw)
	local i = 0
	for _, id in ipairs(ranked) do
		if raw or c.d[id] then
			i = i + 1
			if i > 3 then return false end
			if id == c.ideal[1].id then return true end
		end
	end
	return false
end

function M.ours(results, raw)
	local hit, n = 0, 0
	for _, r in ipairs(results) do
		if r.case.clear then n, hit = n + 1, hit + (M.hit(r.case, r.ranked, raw) and 1 or 0) end
	end
	return n > 0 and hit / n or 0, hit, n
end

-- refbench at L55 with the AI cases cut to L55-60, loaded once.
function M.guard(hook, specs)
	if not std then
		local keep = RB.LEVELS
		RB.LEVELS = { 55 }
		std = RB.load({ repo = repo, sources = TR.sources(opt), ai = opt.ai })
		RB.LEVELS = keep
		if std.ai then
			local kept = {}
			for _, c in ipairs(std.ai.cases) do if c.level >= 55 then kept[#kept + 1] = c end end
			std.ai.cases = kept
		end
	end
	local r = RB.evaluate(std, hook, { specs = specs })
	local g, out = r.groups.ALL or {}, { sources = {} }
	for _, S in ipairs(std.sources) do
		local n = g["n_" .. S.name] or 0
		if n > 0 then out.sources[S.name] = g["in3_" .. S.name] / n end
	end
	if std.ai and r.ai then out.ai, out.aiN = std.ai.adapter.subset(r.ai, specs) end
	return out
end

return M
