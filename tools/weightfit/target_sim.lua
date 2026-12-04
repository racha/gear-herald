-- Fit target for fit.lua's sim-direct mode (target.direct): the validated wowsims cells of tools/simval/out/truth.lua as
-- truth. truth.lua holds wowsims cells at 60 and, below 60, only the spec and level that out/levelcheck.lua passed.
--   target.load(source, opts)  source = the simval out dir, or a refbench args file whose sim= names it; opts.repo,
--                              opts.hasFx(id) = the item has an effect or a set.
--   target.cells(class, spec)  { { class, spec, level, slot, slotName, key, d = { [id] = gain }, best = sim #1 id, held } };
--                              held = in the frozen holdout (tools/simval/holdout.lua). Clear cells only, robust unless
--                              the cell says robust = false; a cell whose #1 has a mob-type bonus is left out. Counted in
--                              target.dropped[class/spec] = { mob = cells left out, fx = cells kept whose #1 has an effect or set }.
--   target.eval(cell, ranked)  { top1, in3, keep } of our ranking, simmed items only: our #1 is the sim #1, the sim #1 is
--                              in our top 3, keep = the share of the sim #1's gain our #1 delivers (-1..1, simval's keep).
--   target.score(results)      mean of (top1 + in3 + keep) / 3; results = { { case = cell, ranked } }.
--   target.agree(results)      in3 share and the case count.
local HERE = arg[0]:match("^(.*)[/\\]") or "."
local TR = dofile(HERE .. "/target_refbench.lua")
local RB = dofile(HERE .. "/../refbench/refbench.lua")
local HO = dofile(HERE .. "/../simval/holdout.lua")

local M = { name = "validated wowsims cells (truth.lua)", direct = true, dropped = {} }
local truth, mob, hasFx

-- The engine's mobTypeStats items, for a truth.lua merged without wowsims= (no mobtype field on its cells).
local function mobIds(repo)
	local p = io.popen(('git -C "%s" rev-parse --path-format=absolute --git-common-dir 2>/dev/null'):format(repo))
	local common = p and p:read("l")
	if p then p:close() end
	local clone = common and common:gsub("[/\\]%.git$", "") .. "/reference/repos/wowsims-forever"
	if not clone or not io.open(clone .. "/assets/database/db.json", "rb") then return {} end
	return select(2, dofile(HERE .. "/../simval/wowsims.lua").dbIds(clone))
end

function M.load(source, opts)
	local dir = io.open(source .. "/truth.lua", "rb") and source or assert(TR.parse(source).sim, "the args file needs sim=<tools/simval/out>")
	truth = dofile(dir .. "/truth.lua").cases
	mob, hasFx = mobIds(opts.repo), opts.hasFx or function() return false end
end

function M.cells(class, spec)
	local out, drop, key = {}, { mob = 0, fx = 0 }, class .. "/" .. spec
	for k, c in pairs(truth) do
		local L, slot = k:match("^" .. key:gsub("%p", "%%%0") .. "/(%d+)/(%a+)$")
		local top1 = c.top[1]
		if L and c.backend == "wowsims" and c.clear and c.robust ~= false and top1 and top1[2] > 0 then
			-- ponytail: a #1 with an effect or set stays in, priced by our Effects data at the start weights, so the fit may
			-- move stats to chase a proc we underprice; truth.lua keeps no stat-only gain per item for target_wowsims.lua's
			-- half-gain rule. Carry sgw into truth.lua to drop proc-led cells instead.
			if c.mobtype or mob[top1[1]] then drop.mob = drop.mob + 1
			else
				if top1[4] or hasFx(top1[1]) then drop.fx = drop.fx + 1 end
				local d = {}
				for _, e in ipairs(c.top) do d[e[1]] = e[2] end
				out[#out + 1] = { class = class, spec = spec, level = tonumber(L), slot = RB.SLOT[slot], slotName = slot, key = k, d = d, best = top1[1], held = HO.set[k] or false }
			end
		end
	end
	table.sort(out, function(a, b) return a.key < b.key end)
	M.dropped[key] = drop
	return out
end

function M.filter() return true end

function M.eval(c, ranked)
	local d, best, r = c.d, c.best, {}
	for _, id in ipairs(ranked) do if d[id] and #r < 3 then r[#r + 1] = id end end
	if not r[1] then return { top1 = 0, in3 = 0, keep = -1 } end
	local in3 = (r[1] == best or r[2] == best or r[3] == best) and 1 or 0
	return { top1 = r[1] == best and 1 or 0, in3 = in3, keep = math.max(-1, math.min(1, d[r[1]] / d[best])) }
end

function M.score(results)
	local sum = 0
	for _, x in ipairs(results) do
		local e = M.eval(x.case, x.ranked)
		sum = sum + (e.top1 + e.in3 + e.keep) / 3
	end
	return #results > 0 and sum / #results or 0
end

function M.agree(results)
	local hit = 0
	for _, x in ipairs(results) do hit = hit + M.eval(x.case, x.ranked).in3 end
	return #results > 0 and hit / #results or 0, #results
end

return M
