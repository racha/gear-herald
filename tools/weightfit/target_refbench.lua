-- Fit target: tools/refbench's quality-weighted consensus of six sources (FLBiS is one of them), its fitness and its
-- per-source agreement. See tools/refbench/README.md.
--   target.load(args, opts)     args = a file holding refbench's run arguments (the `key=value` words of a
--                               `lua tools/refbench/run.lua GearHerald ...` line, quotes allowed); opts.levels = the
--                               levels to build cases at (refbench's own are 10, 15 … 55).
--   target.cases(specs, levels, slots)  refbench cases at those levels as fit cases (class, spec, level, slot id,
--                               slotName, rb = the refbench case).
--   target.score(caseResults)   mean nDCG@3 of our first three against the consensus over our pool (refbench's FITNESS
--                               per case, before the per-spec mean and the AI term).
--   target.agree(caseResults)   share of cases whose consensus #1 is in our top 3 (refbench "cons").
--   target.guards(caseResults)  { [source] = share of cases whose #1 is in our top 3 }: a fit move may not drop any by more
--                               than fit.lua's --guard points.
--   target.real(hook, specs)    the real engine on refbench's own cases under hook(ns, class): { fitness, consensus, aiLoss,
--                               ai = top-1 % over specs, sources = { [name] = share }, cons, perSpec = { [key] = nDCG x100 } };
--                               specs = { ["CLASS/spec"] = true }.
local HERE = arg[0]:match("^(.*)[/\\]") or "."
local RB = dofile(HERE .. "/../refbench/refbench.lua")

local M = { name = "refbench consensus (six sources)" }
local ORDER = { "sim", "flbis", "gq", "simgear", "pawn", "wowsims", "pathwise" }
local SLOT = RB.SLOT
local repo, srcs, aiDir, byKey, std = nil, nil, nil, {}, nil

local function parse(file)
	local f = assert(io.open(file, "rb"))
	local text = f:read("a")
	f:close()
	local opt = {}
	for k, q, v in text:gmatch('([%w%.]+)=(["\']?)(.-)%2[%s\n]') do opt[k] = v end
	for k, v in text:gmatch('([%w%.]+)=([^%s"\']+)$') do opt[k] = v end
	return opt
end

-- As tools/refbench/run.lua: sim= weighs itself per cell by its trust level (src/sim.lua priorFor), and SimGear, whose
-- sim weights it is built from, leaves the consensus unless prior.simgear is given.
local function sources(opt)
	local out = {}
	if opt.sim and not opt["prior.simgear"] then opt["prior.simgear"] = "0" end
	for _, n in ipairs(ORDER) do if opt[n] then out[#out + 1] = { n, opt[n], prior = tonumber(opt["prior." .. n]) } end end
	return out
end

M.parse, M.sources = parse, sources

function M.load(args, opts)
	local opt = parse(args)
	repo = (opts and opts.repo) or "GearHerald"
	srcs, aiDir = sources(opt), opt.ai
	local keep = RB.LEVELS
	if opts and opts.levels then RB.LEVELS = opts.levels end
	local T = RB.load({ repo = repo, sources = srcs })
	RB.LEVELS = keep
	for _, c in ipairs(T.cases) do byKey[c.key .. "|" .. c.level .. "|" .. c.slot] = c end
	M.sourceNames = {}
	for _, S in ipairs(T.sources) do M.sourceNames[#M.sourceNames + 1] = S.name end
end

function M.cases(specs, levels, slots)
	local out = {}
	for _, s in ipairs(specs) do
		for _, L in ipairs(levels) do
			for _, sl in ipairs(slots) do
				local c = byKey[s[1] .. "/" .. s[2] .. "|" .. L .. "|" .. sl[1]]
				if c and (c.consPool[1] or next(c.lists)) then
					out[#out + 1] = { class = s[1], spec = s[2], level = L, slotName = sl[1], slot = SLOT[sl[1]], rb = c }
				end
			end
		end
	end
	return out
end

function M.filter() return true end

local function ndcg(ranked, c)
	local got, best = 0, 0
	for i = 1, 3 do
		if ranked[i] then got = got + (c.consValue[ranked[i]] or 0) * RB.DISC[i] end
		if c.consPool[i] then best = best + c.consPool[i].v * RB.DISC[i] end
	end
	return best > 0 and got / best or nil
end

local function top3(ranked)
	local t = {}
	for i = 1, math.min(3, #ranked) do t[ranked[i]] = true end
	return t
end

function M.score(results)
	local sum, n = 0, 0
	for _, r in ipairs(results) do
		local v = r.ranked[1] and ndcg(r.ranked, r.case.rb)
		if v then sum, n = sum + v, n + 1 end
	end
	return n > 0 and sum / n or 0
end

function M.agree(results)
	local hit, n = 0, 0
	for _, r in ipairs(results) do
		local c = r.case.rb
		if r.ranked[1] and c.cons[1] then
			n = n + 1
			if top3(r.ranked)[c.cons[1].id] then hit = hit + 1 end
		end
	end
	return n > 0 and hit / n or 0, n
end

function M.guards(results)
	local hit, n = {}, {}
	for _, r in ipairs(results) do
		if r.ranked[1] then
			local t = top3(r.ranked)
			for name, list in pairs(r.case.rb.lists) do
				n[name] = (n[name] or 0) + 1
				if t[list[1]] then hit[name] = (hit[name] or 0) + 1 end
			end
		end
	end
	local out = {}
	for name, k in pairs(n) do out[name] = (hit[name] or 0) / k end
	return out
end

-- refbench at its own levels, loaded on first use with the AI cases; its baseline is the engine as shipped (Gear Herald).
function M.real(hook, specs)
	std = std or RB.load({ repo = repo, sources = srcs, ai = aiDir })
	local r = RB.evaluate(std, hook, { specs = specs })
	local out = { fitness = r.fitness, consensus = r.consensus, aiLoss = r.aiLoss or 0, sources = {}, perSpec = {} }
	for key, p in pairs(r.perSpec) do out.perSpec[key] = 100 * p.s / p.n end
	local g = r.groups.ALL or {}
	out.cons = (g.n_cons or 0) > 0 and g.in3_cons / g.n_cons or 0
	for _, S in ipairs(std.sources) do
		local n = g["n_" .. S.name] or 0
		out.sources[S.name] = n > 0 and g["in3_" .. S.name] / n or 0
	end
	if std.ai and r.ai then out.ai = std.ai.adapter.subset(r.ai, specs) end
	return out
end

return M
