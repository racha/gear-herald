-- Fit target: Forever Leveling BiS's picks, through tools/lbisbench/lbis.lua (our rebuild of its Best in slot ranking
-- from its Data/*.lua, loaded in a sandbox; none of its code runs). Only its picks are read, never its weights.
--   target.name
--   target.load(dir, opts)      dir = the ForeverLevelingBiS folder; opts.mean: their random-suffix items at the pool
--                               mean instead of the best suffix for the spec.
--   target.cases(specs, levels, slots)  { { class, spec, level, slot, slotName, want = their ids best first, pool = { [id] = true } } }
--                               for specs = { { CLASS, ourKey } }, levels, slots = { { name, slot id } }; a case they
--                               have no pick for is left out.
--   target.filter(case, id)     pool rule: true when their rules let the character have id now (fit.lua applies it
--                               only in pool mode).
--   target.score(caseResults)   fitness, higher is better: per case 1 when their #1 is in our top 3, else a falling
--                               0.9 / place down to our 10th row (so a step toward the top 3 counts); mean over cases.
--   target.agree(caseResults)   the bench headline: share of cases whose #1 is in our top 3 (lbisbench Th1inOur3).
--   caseResults = { { case, ranked = our item ids best first (at least the first 10) } }; a case with nothing ranked
--   is not counted, as in the bench.
local HERE = arg[0]:match("^(.*)[/\\]") or "."
local lbis = dofile(HERE .. "/../lbisbench/lbis.lua")

local M = { name = "Forever Leveling BiS picks (lbisbench)" }

-- Our spec keys to theirs (as tools/lbisbench/bench.lua).
local THEIRS = {
	WARRIOR = { arms = "arms", fury = "fury", prot = "protection" }, PALADIN = { holy = "holy", prot = "protection", ret = "retribution" },
	HUNTER = { bm = "beastmastery", mm = "marksmanship", sv = "survival" }, ROGUE = { assa = "assassination", combat = "combat", sub = "subtlety" },
	PRIEST = { disc = "discipline", holy = "holy", shadow = "shadow" }, SHAMAN = { ele = "elemental", enh = "enhancement", resto = "restoration" },
	MAGE = { arcane = "arcane", fire = "fire", frost = "frost" }, WARLOCK = { affl = "affliction", demo = "demonology", destro = "destruction" },
	DRUID = { balance = "balance", feralcat = "feral", feralbear = "bear", resto = "restoration" },
}

function M.load(dir, opts)
	lbis.load(assert(dir, "ForeverLevelingBiS dir"))
	lbis.suffix = opts and opts.mean and "mean" or "best"
end

function M.cases(specs, levels, slots)
	local out = {}
	for _, s in ipairs(specs) do
		local class, spec = s[1], s[2]
		for _, L in ipairs(levels) do
			for _, sl in ipairs(slots) do
				local picks = lbis.picks(class, THEIRS[class][spec], L, sl[1])
				if picks[1] then
					local want, pool = {}, {}
					for i, p in ipairs(picks) do want[i], pool[p.id] = p.id, true end
					out[#out + 1] = { class = class, spec = spec, level = L, slotName = sl[1], slot = sl[2], want = want, pool = pool }
				end
			end
		end
	end
	return out
end

function M.filter(case, id) return case.pool[id] == true end

local function place(r)
	local want = r.case.want[1]
	for i, id in ipairs(r.ranked) do if id == want then return i end end
end

function M.score(results)
	local sum, n = 0, 0
	for _, r in ipairs(results) do
		if r.ranked[1] then
			local p = place(r)
			n = n + 1
			sum = sum + (p and (p <= 3 and 1 or p <= 10 and 0.9 / p) or 0)
		end
	end
	return n > 0 and sum / n or 0
end

function M.agree(results)
	local hit, n = 0, 0
	for _, r in ipairs(results) do
		if r.ranked[1] then
			local p = place(r)
			n = n + 1
			if p and p <= 3 then hit = hit + 1 end
		end
	end
	return n > 0 and hit / n or 0, n
end

return M
