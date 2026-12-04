-- Builds GearHerald/Data/Effects.lua (layer 1 formulas + approved AI estimates) and the AI queue for tools/fxai.
-- Usage (Lua 5.4, repo root): lua tools/build-effects.lua <wago-hotfix dir> <wago dir> [tools/fxai/approved.json] [--strict]
-- Spec: tools/fx/README.md and plan sections 3.2, 5.2, 6.2, 6.6.
local fmt, concat, sort, floor = string.format, table.concat, table.sort, math.floor

local args, strict = {}, false
for _, a in ipairs(arg) do if a == "--strict" then strict = true else args[#args + 1] = a end end
local HOTFIX, WAGO, APPROVED = args[1], args[2], args[3] or "tools/fxai/approved.json"
if not HOTFIX or not WAGO then error("usage: lua tools/build-effects.lua <wago-hotfix dir> <wago dir> [approved.json] [--strict]", 0) end

local T = dofile("tools/fx/tables.lua")
local P = dofile("tools/fx/parse.lua")
local F = dofile("tools/fx/formulas.lua")
local OVERRIDES = dofile("tools/fx/overrides.lua")

-- JSON (sorted keys, so outputs are byte-stable) ---------------------------------------------------------------------

local J = { null = setmetatable({}, { __tostring = function() return "null" end }) }

local function jsonString(s)
	return '"' .. s:gsub('[%c"\\]', function(c)
		if c == '"' then return '\\"' end
		if c == "\\" then return "\\\\" end
		return fmt("\\u%04x", c:byte())
	end) .. '"'
end

function J.encode(v, indent)
	indent = indent or ""
	local t = type(v)
	if v == J.null or v == nil then return "null" end
	if t == "number" then
		if v == floor(v) and math.abs(v) < 1e15 then return fmt("%d", v) end
		return (fmt("%.4f", v):gsub("0+$", ""):gsub("%.$", ""))
	end
	if t == "boolean" then return tostring(v) end
	if t == "string" then return jsonString(v) end
	local inner = indent .. " "
	local n = 0
	for _ in pairs(v) do n = n + 1 end
	if n == #v then
		if n == 0 then return "[]" end
		local parts = {}
		for i, x in ipairs(v) do parts[i] = inner .. J.encode(x, inner) end
		return "[\n" .. concat(parts, ",\n") .. "\n" .. indent .. "]"
	end
	local keys = {}
	for k in pairs(v) do keys[#keys + 1] = tostring(k) end
	sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do
		local x = v[k]
		if x == nil then x = v[tonumber(k)] end
		parts[#parts + 1] = inner .. jsonString(k) .. ": " .. J.encode(x, inner)
	end
	return "{\n" .. concat(parts, ",\n") .. "\n" .. indent .. "}"
end

function J.decode(s)
	local i = 1
	local function ws() i = s:find("[^ \t\r\n]", i) or #s + 1 end
	local value
	local function str()
		local out = {}
		i = i + 1
		while true do
			local c = s:sub(i, i)
			if c == '"' then i = i + 1 break end
			if c == "\\" then
				local n = s:sub(i + 1, i + 1)
				if n == "u" then
					out[#out + 1] = utf8.char(tonumber(s:sub(i + 2, i + 5), 16))
					i = i + 6
				else
					out[#out + 1] = ({ n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" })[n] or n
					i = i + 2
				end
			else
				out[#out + 1] = c
				i = i + 1
			end
		end
		return concat(out)
	end
	function value()
		ws()
		local c = s:sub(i, i)
		if c == "{" then
			local o = {}
			i = i + 1
			ws()
			if s:sub(i, i) == "}" then i = i + 1 return o end
			while true do
				ws()
				local k = str()
				ws()
				i = i + 1
				o[k] = value()
				ws()
				local d = s:sub(i, i)
				i = i + 1
				if d == "}" then return o end
			end
		elseif c == "[" then
			local a = {}
			i = i + 1
			ws()
			if s:sub(i, i) == "]" then i = i + 1 return a end
			while true do
				a[#a + 1] = value()
				ws()
				local d = s:sub(i, i)
				i = i + 1
				if d == "]" then return a end
			end
		elseif c == '"' then
			return str()
		elseif s:sub(i, i + 3) == "true" then i = i + 4 return true
		elseif s:sub(i, i + 4) == "false" then i = i + 5 return false
		elseif s:sub(i, i + 3) == "null" then i = i + 4 return nil
		end
		local n = s:match("^-?[%d%.eE+-]+", i)
		i = i + #n
		return tonumber(n)
	end
	return value()
end

F.const = T.const

-- The proc aura's client row over formulas.lua's reading: a mask with melee and ranged bits fires on any weapon hit, and
-- ProcCategoryRecovery is the internal cooldown of a chance proc too. A 0 mask leaves the row (or its AI estimate) alone.
-- An overrides.lua rate keeps the client trigger.
local MELEE_BITS, RANGED_BITS = 0x4 | 0x10, 0x40 | 0x100
-- ProcChance 100 with a sub-second recovery under a text that says "chance" states no rate: the server rolls one the client
-- never sees. The rates wowsims-forever fits to logs for this shape (Kindling Stave 1.85, Blade of Eternal Darkness 1.8,
-- Moonshadow Stave 1.6, Energetic Rod 2) sit near 1.8 per minute.
-- ponytail: one rate for every such proc; a fitted one goes into overrides.lua as a ppm row.
local CHANCE_PPM = 1.8
local formulaRate = F.rate
function F.rate(leaf, ctx)
	local r, c, used = formulaRate(leaf, ctx)
	local a = r and leaf.via and ctx.db.auraOpts[leaf.via.spell]
	local mask = a and a.ProcTypeMask_0 or 0
	if mask == 0 then return r, c, used end

	local rec = a.ProcCategoryRecovery or 0
	r.on = mask & MELEE_BITS ~= 0 and mask & RANGED_BITS ~= 0 and "hit" or r.on or F.onOf(mask)
	if ctx.override and ctx.override.ppm then return r, c, used end

	if r.pct == 100 and rec < 1000 and ctx.text:find("chance", 1, true) then r.pct, r.ppm, c = nil, CHANCE_PPM, F.CONF.guess end
	if not r.cd and rec > 0 then r.cd = rec / 1000 end
	r.src = "client"
	return r, c, used
end

local W = dofile("GearHerald/tests/wow.lua")("GearHerald", {})
local ns, Score = W.ns, W.ns.Score
assert(loadfile("GearHerald/Data/Items.lua"))("GearHerald", ns)

local D = T.load(HOTFIX, WAGO)
local hf, era = D.hf, D.era

local function readBuilds(dir)
	local out = {}
	local f = io.open(dir .. "/BUILDS", "r")
	if not f then return out end
	for line in f:lines() do
		local k, v = line:match("^(%w+)=(.+)$")
		if k then out[k] = v end
	end
	f:close()
	return out
end
local builds, eraBuilds = readBuilds(HOTFIX), readBuilds(WAGO)

local function sortedKeys(t)
	local out = {}
	for k in pairs(t) do out[#out + 1] = k end
	sort(out, function(a, b)
		if type(a) == type(b) then return a < b end
		return type(a) == "number"
	end)
	return out
end

local function cut(s, n) return #s <= n and s or s:sub(1, n - 3) .. "..." end

for key, o in pairs(OVERRIDES) do
	assert(o.why and o.why ~= "", "tools/fx/overrides.lua: " .. tostring(key) .. " has no why")
	local w = o.why:lower()
	if w:find("measured", 1, true) or w:find("in%-game") then o.c = 1 end
end

local TYPE_LABEL = { ap = "Attack Power", rap = "Ranged Attack Power", sp = "Spell damage" }
local function typeLabel(entry)
	if entry.k == "skill" then return "Weapon skill" end
	return TYPE_LABEL[entry.s] .. " vs " .. entry.cond:gsub("^%l", string.upper)
end

-- Collect ------------------------------------------------------------------------------------------------------------

local itemIds = sortedKeys(ns.Items)
local queue, approvedUse = {}, {}
local counts = { leaves = {}, unknown = {}, unknownTokens = 0 }
local out = { items = {}, sets = {} }
local effects, setEffects, fxLeft = {}, {}, {}
local itemReport = {}

local function countLeaf(class) counts.leaves[class] = (counts.leaves[class] or 0) + 1 end

local function itemName(id)
	local r = hf.sparse[id] or era.sparse[id]
	return r and tostring(r.Display_lang) or ("item " .. id)
end

local tokenSeen = {}
local function spellBlock(db, src, res)
	local a = db.auraOpts[src.spell]
	local unknown = { n = 0 }
	local text = P.text(db, src.spell, unknown)
	if not tokenSeen[src.spell] then counts.unknownTokens, tokenSeen[src.spell] = counts.unknownTokens + unknown.n, true end
	local list, seen = {}, {}
	local function add(spell, depth)
		if seen[spell] or depth > 2 then return end
		seen[spell] = true
		for _, e in ipairs(P.effects(db, spell)) do
			if e.effect ~= 0 then
				list[#list + 1] = { spell = spell, effect = e.effect, aura = P.AURA_EFFECT[e.effect] and e.aura or 0, points = e.pts, misc = e.misc, trigger = e.trigger, period = e.period }
				if e.trigger > 0 then add(e.trigger, depth + 1) end
			end
		end
	end
	add(src.spell, 0)
	local dur = P.duration(db, src.spell)
	local m = db.misc[src.spell]
	return {
		id = src.spell, name = P.name(db, src.spell), text = text, effects = list,
		proc = { chance = a and a.ProcChance or 0, ppm = J.null, mask = a and a.ProcTypeMask_0 or 0 },
		duration = dur > 0 and dur or J.null, cooldown = (src.cd or 0) > 0 and src.cd or J.null, school = m and m.SchoolMask or 0,
	}
end

local function enqueue(key, kind, reason, spell, carrier, l1)
	local q = queue[key]
	if not q then
		q = { key = key, kind = kind, reason = reason, spell = spell, carriers = {}, l1 = l1 }
		queue[key] = q
	end
	q.carriers[#q.carriers + 1] = carrier
end

-- Own effects of every item.
for _, id in ipairs(itemIds) do
	local it = ns.Items[id]
	local db = it.era and era or hf
	local rep = { sources = {} }
	local entries, left, has = {}, false, { valued = false, ai = false, zero = false }
	for _, src in ipairs(P.itemSources(db, id)) do
		local override = OVERRIDES[id] or OVERRIDES["s" .. src.spell]
		local res = F.source({ db = db, src = src, override = override })
		if override and override.entries then res.entries, res.ai = override.entries, nil end
		-- Forever's tooltip shows ranged-only hit as an Equip line, not a stat, so the live harvest's stats (which replace the
		-- computed ones in Items.lua) drop it. Only a ranged spec shoots enough for it to matter.
		if not (it.stats or {}).hit and P.text(db, src.spell):find("hit with ranged weapons", 1, true) then
			for _, l in ipairs(res.leaves) do
				if l.class == "stat" and l.aura == 54 then
					l.class = "valued"
					res.entries[#res.entries + 1] = { k = "stat", s = "hit", by = { ranged = l.pts * F.const.PCT_RATING.hit } }
				end
			end
		end
		local name = cut(P.name(db, src.spell), 40)
		for _, entry in ipairs(res.entries) do entry.n = entry.n or name end
		for _, l in ipairs(res.leaves) do countLeaf(l.class) end
		for _, u in ipairs(res.unknown) do counts.unknown[u] = (counts.unknown[u] or 0) + 1 end
		local key = "s" .. src.spell
		if res.ai then
			has.ai = true
			enqueue(key, src.kind, res.ai, spellBlock(db, src, res), { id = id }, #res.entries > 0 and res.entries or nil)
			if not approvedUse[key] then approvedUse[key] = { items = {}, sets = {} } end
			approvedUse[key].items[#approvedUse[key].items + 1] = id
		end
		if #res.entries > 0 then has.valued = true end
		if #res.zero > 0 and not res.ai and #res.entries == 0 then has.zero = true end
		rep.sources[#rep.sources + 1] = { kind = src.kind, spell = src.spell, name = P.name(db, src.spell), text = P.text(db, src.spell), cd = src.cd, leaves = res.leaves, entries = res.entries, ai = res.ai, zero = res.zero }
		entries[#entries + 1] = { key = key, list = res.entries, ai = res.ai }
	end
	local row = not it.era and hf.sparse[id]
	if row then
		local st = F.statTypes(row, F.amount(row, D.rpp))
		for _, entry in ipairs(st.entries) do
			entry.n = typeLabel(entry)
			countLeaf("valued")
		end
		if #st.entries > 0 then
			has.valued = true
			entries[#entries + 1] = { key = "types", list = st.entries }
		end
		for _, z in ipairs(st.zero) do countLeaf("zero") has.zero = true end
		for _, a in ipairs(st.ai) do
			countLeaf("ai")
			has.ai = true
			local key = "t" .. a.type
			enqueue(key, "equip", a.reason, { id = 0, name = "Stat type " .. a.type, text = "Forever item stat type " .. a.type .. " with no proven meaning; each carrier lists its amount.", effects = {}, proc = { chance = 0, ppm = J.null, mask = 0 }, duration = J.null, cooldown = J.null, school = 0 }, { id = id, amount = a.v })
			approvedUse[key] = approvedUse[key] or { items = {}, sets = {} }
			approvedUse[key].items[#approvedUse[key].items + 1] = id
			entries[#entries + 1] = { key = key, list = {}, ai = a.reason }
		end
		if #st.entries + #st.ai + #st.zero > 0 then rep.types = st end
	end
	if #rep.sources > 0 or rep.types then itemReport[id] = rep end
	if has.valued or has.ai or has.zero then
		counts.withEffect = (counts.withEffect or 0) + 1
		if has.ai then counts.aiItems = (counts.aiItems or 0) + 1
		elseif has.valued then counts.l1Items = (counts.l1Items or 0) + 1
		else counts.zeroItems = (counts.zeroItems or 0) + 1 end
	end
	effects[id] = entries
end

-- Set bonuses.
local setIds = {}
for _, id in ipairs(itemIds) do
	local s = ns.Items[id].set
	if s then setIds[s] = setIds[s] or {} table.insert(setIds[s], id) end
end
for _, setId in ipairs(sortedKeys(setIds)) do
	local db = hf.setSpells[setId] and hf or era
	local tiers, rep = {}, {}
	for _, src in ipairs(P.setSources(db, setId)) do
		local override = OVERRIDES["s" .. src.spell]
		local res = F.source({ db = db, src = src, override = override })
		if override and override.entries then res.entries, res.ai = override.entries, nil end
		local name = cut("Set (" .. src.at .. "): " .. P.name(db, src.spell), 40)
		for _, entry in ipairs(res.entries) do entry.n = entry.n or name end
		for _, l in ipairs(res.leaves) do countLeaf(l.class) end
		for _, u in ipairs(res.unknown) do counts.unknown[u] = (counts.unknown[u] or 0) + 1 end
		local key = "s" .. src.spell
		if res.ai then
			for _, carrier in ipairs(setIds[setId]) do enqueue(key, "set", res.ai, spellBlock(db, src, res), { id = carrier, set = setId, at = src.at }, #res.entries > 0 and res.entries or nil) end
			approvedUse[key] = approvedUse[key] or { items = {}, sets = {} }
			approvedUse[key].sets[#approvedUse[key].sets + 1] = { set = setId, at = src.at }
		end
		tiers[#tiers + 1] = { at = src.at, key = key, list = res.entries, ai = res.ai }
		rep[#rep + 1] = { at = src.at, spell = src.spell, name = P.name(db, src.spell), text = P.text(db, src.spell), leaves = res.leaves, entries = res.entries, ai = res.ai, zero = res.zero }
	end
	setEffects[setId] = { n = P.setSize(db, setId), tiers = tiers, items = setIds[setId] }
	if #rep > 0 then out.sets[setId] = { n = setEffects[setId].n, name = db.sets[setId] and tostring(db.sets[setId].Name_lang), bonuses = rep } end
end

local parsed = 0
for _, n in pairs(counts.leaves) do parsed = parsed + n end
local cl = counts.leaves
assert(parsed == (cl.valued or 0) + (cl.zero or 0) + (cl.ai or 0) + (cl.stat or 0) + (cl.marker or 0), "an effect was dropped: leaf classes do not add up")

-- Approved AI estimates (plan 6.6) ------------------------------------------------------------------------------------

local roleOf, classSpecs = {}, {}
for class, specs in pairs(ns.Weights) do
	classSpecs[class] = {}
	for key, spec in pairs(specs) do
		roleOf[class .. "." .. key] = spec.role
		classSpecs[class][#classSpecs[class] + 1] = class .. "." .. key
	end
	sort(classSpecs[class])
end

local UNIT_KIND = { dps = "dmg", hps = "heal", stat = "stat", ep = "ep" }

local function r2(v) return floor(v * 100 + 0.5) / 100 end

-- per_spec rows -> entries grouped by (unit, stat); a role key replaces its specs when every spec of that role agrees.
local function fromApproved(a, label)
	local groups, order = {}, {}
	local all = {}
	for _, row in ipairs(a.per_spec or {}) do all[row.spec] = row end
	for _, row in ipairs(a.per_spec or {}) do
		local k = UNIT_KIND[row.unit]
		if k and ((row.at_low or 0) ~= 0 or (row.at_60 or 0) ~= 0) then
			local g = k .. ":" .. tostring(row.stat)
			if not groups[g] then groups[g] = { k = k, s = k == "stat" and row.stat or nil, rows = {} } order[#order + 1] = g end
			groups[g].rows[#groups[g].rows + 1] = row
		end
	end
	sort(order)
	local entries, minC = {}, 1
	for _, row in ipairs(a.per_spec or {}) do if UNIT_KIND[row.unit] and row.confidence then minC = math.min(minC, row.confidence) end end
	for _, g in ipairs(order) do
		local grp = groups[g]
		local by, byRole = {}, {}
		for _, row in ipairs(grp.rows) do
			local lo, hi = r2(row.at_low or 0), r2(row.at_60 or 0)
			by[row.spec] = lo == hi and hi or { lo, hi }
		end
		local function same(x, y)
			if type(x) ~= type(y) then return false end
			if type(x) == "number" then return x == y end
			return x[1] == y[1] and x[2] == y[2]
		end
		local roles = {}
		for spec in pairs(all) do
			local role = roleOf[spec] or spec
			roles[role] = roles[role] or {}
			table.insert(roles[role], spec)
		end
		for role, specs in pairs(roles) do
			local v, ok = by[specs[1]], #specs > 1
			for _, s in ipairs(specs) do if not by[s] or not same(by[s], v) then ok = false end end
			if ok then
				byRole[role] = v
				for _, s in ipairs(specs) do by[s] = nil end
			end
		end
		for role, v in pairs(byRole) do by[role] = v end
		entries[#entries + 1] = { k = grp.k, s = grp.s, by = by, c = minC < 1 and r2(minC) or nil, est = true, n = label }
	end
	return entries
end

local approved, stale = {}, {}
do
	local f = io.open(APPROVED, "r")
	if f then
		approved = J.decode(f:read("a"))
		f:close()
	end
end

-- Stale check: fxai.py's content_hash recomputed here (PROMPT_VERSION, the queue record as fxai.py reads it from
-- ai_queue.json, and the spec weights export_weights.lua gives it), so it never depends on a file fxai.py may not have written.
-- ponytail: a port of fxai.py's canonical(), fingerprint() and spec_ep_per(); a change there shows up as every entry stale.
local PROMPT_VERSION = "2"

local SHA_K, SHA_H = {}, {}
do
	local n, p = 0, 2
	while n < 64 do
		local prime = true
		for d = 2, floor(math.sqrt(p)) do if p % d == 0 then prime = false break end end
		if prime then
			n = n + 1
			SHA_K[n] = floor((p ^ (1 / 3) % 1) * 2 ^ 32)
			if n <= 8 then SHA_H[n] = floor((math.sqrt(p) % 1) * 2 ^ 32) end
		end
		p = p + 1
	end
end

local function sha256(msg)
	local M = 0xffffffff
	local function rr(x, n) return ((x >> n) | (x << (32 - n))) & M end
	local len = #msg
	msg = msg .. "\128" .. string.rep("\0", (55 - len) % 64) .. string.pack(">I8", len * 8)
	local h = { table.unpack(SHA_H) }
	for i = 1, #msg, 64 do
		local w = { string.unpack(">" .. string.rep("I4", 16), msg, i) }
		for j = 17, 64 do
			local a, b = w[j - 15], w[j - 2]
			w[j] = (w[j - 16] + (rr(a, 7) ~ rr(a, 18) ~ (a >> 3)) + w[j - 7] + (rr(b, 17) ~ rr(b, 19) ~ (b >> 10))) & M
		end
		local a, b, c, d, e, f, g, k = table.unpack(h)
		for j = 1, 64 do
			local t1 = (k + (rr(e, 6) ~ rr(e, 11) ~ rr(e, 25)) + ((e & f) ~ (~e & g)) + SHA_K[j] + w[j]) & M
			local t2 = ((rr(a, 2) ~ rr(a, 13) ~ rr(a, 22)) + ((a & b) ~ (a & c) ~ (b & c))) & M
			k, g, f, e, d, c, b, a = g, f, e, (d + t1) & M, c, b, a, (t1 + t2) & M
		end
		for j, v in ipairs({ a, b, c, d, e, f, g, k }) do h[j] = (h[j] + v) & M end
	end
	return fmt(string.rep("%08x", 8), table.unpack(h))
end
assert(sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 self-check")

-- Python's float repr: the shortest digits that read back, fixed notation from 1e-4 up to 1e16.
local function pyFloat(x)
	local p = 1
	while tonumber(fmt("%." .. p .. "g", x)) ~= x do p = p + 1 end
	local e = tonumber(fmt("%." .. (p - 1) .. "e", x):match("e(.+)$"))
	if e < -4 or e >= 16 then return (fmt("%." .. (p - 1) .. "e", x):gsub("%.?0*e([-+])0?(%d%d)$", "e%1%2")) end
	local s = fmt("%." .. math.max(p - 1 - e, 0) .. "f", x)
	return s:find(".", 1, true) and s or s .. ".0"
end

local PY_ESC = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t", ["\b"] = "\\b", ["\f"] = "\\f" }

-- json.dumps(sort_keys, compact, ensure_ascii=False) of what fxai.py loads: numbers go through J.encode first (an integral
-- float is written as an int) unless exact, where a Lua integer is a Python int and a float a float.
local function canonical(v, exact)
	if v == J.null or v == nil then return "null" end
	local t = type(v)
	if t == "boolean" then return tostring(v) end
	if t == "number" then
		if not exact then v = tonumber(J.encode(v)) end
		return math.type(v) == "integer" and tostring(v) or pyFloat(v)
	end
	if t == "string" then return '"' .. v:gsub('[%z\1-\31"\\]', function(c) return PY_ESC[c] or fmt("\\u%04x", c:byte()) end) .. '"' end
	local n = 0
	for _ in pairs(v) do n = n + 1 end
	local parts = {}
	if n == #v then
		for i, x in ipairs(v) do parts[i] = canonical(x, exact) end
		return "[" .. concat(parts, ",") .. "]"
	end
	local keys = {}
	for k in pairs(v) do keys[#keys + 1] = tostring(k) end
	sort(keys)
	for _, k in ipairs(keys) do
		local x = v[k]
		if x == nil then x = v[tonumber(k)] end
		parts[#parts + 1] = canonical(k) .. ":" .. canonical(x, exact)
	end
	return "{" .. concat(parts, ",") .. "}"
end

local function pyNum(v) return tonumber(J.encode(v)) end
local function round3(v) return math.type(v) == "integer" and v or tonumber(fmt("%.3f", v)) end
local function truthy(v) return v and v ~= 0 and v or nil end

local FXN = {}
for _, k in ipairs({ "AP_PER_DPS", "SP_PER_DPS", "HEAL_PER_HPS", "STA_PER_HPS" }) do FXN[k] = pyNum(ns.Fx[k]) end

local BANDS = { low = 30, mid = 50, max = 60 }
local specBands = {}
local function bandsOf(spec)
	if specBands[spec] then return specBands[spec] end
	local class, key = spec:match("^(%u+)%.(.+)$")
	local def = ns.Weights[class][key]
	local out = { role = def.role }
	for b, level in pairs(BANDS) do
		local w = {}
		for k, v in pairs(ns.Score.Resolve(def, level)) do w[k] = pyNum(v) end
		out[b] = w
	end
	specBands[spec] = out
	return out
end

-- fxai.py spec_ep_per (int/float types follow Python's: Lua 5.4 integers stand for Python ints).
local function epPer(role, w)
	local dps
	if role == "caster" or role == "healer" then dps = FXN.SP_PER_DPS * (w.sp or 0)
	elseif role == "ranged" then dps = FXN.AP_PER_DPS * (truthy(w.rap) or truthy(w.ap) or 0.5 * (w.agi or 0))
	else dps = FXN.AP_PER_DPS * (truthy(w.ap) or 0.5 * (w.str or 0)) end
	local hps = role == "healer" and FXN.HEAL_PER_HPS * (w.heal or 0) or FXN.STA_PER_HPS * (w.sta or 0)
	return { dps = round3(dps), hps = round3(hps) }
end

local function bandOf(level) return level < 40 and "low" or level < 60 and "mid" or "max" end

local function contentHash(rec)
	local bands = { bandOf(pyNum(rec.level_band.lo or 1)), "max" }
	local block = {}
	for _, s in ipairs(rec.specs) do
		local info = bandsOf(s)
		local w, ep = {}, {}
		for _, b in ipairs(bands) do
			local rounded = {}
			for k, v in pairs(info[b]) do rounded[k] = round3(v) end
			w[b], ep[b] = rounded, epPer(info.role, info[b])
		end
		block[s] = { role = info.role, w = w, ep_per = ep }
	end
	return sha256(PROMPT_VERSION .. "\n" .. '{"r":' .. canonical(rec) .. ',"w":' .. canonical(block, true) .. "}")
end

local approvedCount, approvedUsed = 0, 0
local aiEntries = {}
for key, a in pairs(approved) do
	if type(a) == "table" and a.per_spec then
		approvedCount = approvedCount + 1
		if approvedUse[key] then
			approvedUsed = approvedUsed + 1
			aiEntries[key] = a
		end
	end
end

local function labelFor(key, set)
	local q = queue[key]
	local name = q and q.spell.name or key
	if set then return cut("Set (" .. set.at .. "): " .. name, 40) end
	return cut(name, 40)
end

-- Output ------------------------------------------------------------------------------------------------------------

local FIELDS = { "k", "s", "v", "ppm", "pct", "cd", "up", "on", "dur", "sub", "cond", "by", "c", "est", "src", "n" }

local function num(v) return P.num(r2(v)) end

local function value(v)
	if type(v) == "number" then return num(v) end
	if type(v) == "boolean" then return tostring(v) end
	if type(v) == "string" then return fmt("%q", v) end
	if v[1] ~= nil then return "{" .. num(v[1]) .. "," .. num(v[2]) .. "}" end
	local parts = {}
	for _, k in ipairs(sortedKeys(v)) do parts[#parts + 1] = (k:match("^[%a_][%w_]*$") and k or fmt("[%q]", k)) .. "=" .. value(v[k]) end
	return "{" .. concat(parts, ",") .. "}"
end

local function entryText(e)
	local parts = {}
	for _, f in ipairs(FIELDS) do
		if e[f] ~= nil then parts[#parts + 1] = f .. "=" .. value(e[f]) end
	end
	return "{" .. concat(parts, ",") .. "}"
end

local function itemEntries(id)
	local list, left = {}, false
	for _, group in ipairs(effects[id]) do
		local a = group.ai and aiEntries[group.key]
		if a then
			for _, e in ipairs(fromApproved(a, labelFor(group.key))) do list[#list + 1] = e end
		else
			for _, e in ipairs(group.list) do list[#list + 1] = e end
			if group.ai then left = true end
		end
	end
	return list, left
end

local lines, aiLines = {}, 0
local header = fmt("-- GENERATED by tools/build-effects.lua from wago.tools wowf %s hotfix %s (Era %s) and %s (%d approved AI estimates). Do not edit.\n",
	builds.wowf or "?", builds.hotfix or "?", eraBuilds.era or "?", APPROVED:match("[^/]+$"), approvedUsed)
lines[1] = header
lines[2] = "-- Entry fields: plan section 3.2 (k kind, s stat, v amount, ppm/pct/cd/up rate, on trigger, dur, sub, cond, by AI per spec, c confidence, est AI, src client proc data, n label).\n"
lines[3] = "local _, ns = ...\n"
lines[4] = "ns.Effects = {\n"
local itemCount, entryCount = 0, 0
for _, id in ipairs(itemIds) do
	local list, left = itemEntries(id)
	if left then fxLeft[id] = true end
	if #list > 0 then
		local parts = {}
		for _, e in ipairs(list) do
			parts[#parts + 1] = entryText(e)
			if e.est then aiLines = aiLines + 1 end
		end
		lines[#lines + 1] = fmt("[%d]={%s},\n", id, concat(parts, ","))
		itemCount, entryCount = itemCount + 1, entryCount + #list
	end
end
lines[#lines + 1] = "}\nns.SetEffects = {\n"
local setCount = 0
for _, setId in ipairs(sortedKeys(setEffects)) do
	local s = setEffects[setId]
	local tiers = {}
	for _, tier in ipairs(s.tiers) do
		local list = tier.list
		local a = tier.ai and aiEntries[tier.key]
		if a then list = fromApproved(a, labelFor(tier.key, tier)) end
		if #list > 0 then
			local parts = { "at=" .. tier.at }
			for _, e in ipairs(list) do parts[#parts + 1] = entryText(e) end
			tiers[#tiers + 1] = "{" .. concat(parts, ",") .. "}"
		end
	end
	if #tiers > 0 then
		lines[#lines + 1] = fmt("[%d]={n=%d,%s},\n", setId, s.n, concat(tiers, ","))
		setCount = setCount + 1
	end
end
lines[#lines + 1] = "}\nns.FxLeft = {\n"
local leftIds = sortedKeys(fxLeft)
for i = 1, #leftIds, 20 do
	local parts = {}
	for j = i, math.min(i + 19, #leftIds) do parts[#parts + 1] = fmt("[%d]=true", leftIds[j]) end
	lines[#lines + 1] = concat(parts, ",") .. ",\n"
end
lines[#lines + 1] = "}\n"

local function writeFile(path, body)
	local f = assert(io.open(path, "wb"))
	f:write(body)
	f:close()
	return #body
end

os.execute("mkdir -p tools/fx/out")
local size = writeFile("GearHerald/Data/Effects.lua", concat(lines))

-- AI queue (plan 6.2): one record per unique effect, carriers capped at 8 (lowest rl first).
local records = {}
for _, key in ipairs(sortedKeys(queue)) do
	local q = queue[key]
	local seen, rows, classes = {}, {}, {}
	for _, c in ipairs(q.carriers) do
		if not seen[c.id] then
			seen[c.id] = true
			local it = ns.Items[c.id]
			local cls = {}
			for _, class in ipairs(sortedKeys(ns.Weights)) do
				if Score.CanUse(it, class, 60) then cls[#cls + 1] = class classes[class] = true end
			end
			local stats = {}
			for k, v in pairs(it.stats or {}) do if k ~= "armor" then stats[k] = v end end
			local row = { id = c.id, name = itemName(c.id), q = it.q, slot = it.slot, sub = it.sub, rl = it.rl, il = it.il, spd = it.spd or J.null, dps = it.dps or J.null, stats = stats, classes = cls, amount = c.amount }
			if c.set then
				local db = hf.sets[c.set] and hf or era
				row.set = { id = c.set, name = db.sets[c.set] and tostring(db.sets[c.set].Name_lang) or "", at = c.at, of = setEffects[c.set].n }
			end
			rows[#rows + 1] = row
		end
	end
	sort(rows, function(a, b)
		if a.rl ~= b.rl then return a.rl < b.rl end
		if a.il ~= b.il then return a.il < b.il end
		return a.id < b.id
	end)
	local specs = {}
	for class in pairs(classes) do for _, s in ipairs(classSpecs[class] or {}) do specs[#specs + 1] = s end end
	sort(specs)
	local lo = 60
	for _, r in ipairs(rows) do lo = math.min(lo, math.max(r.rl or 1, 1)) end
	local capped = {}
	for i = 1, math.min(8, #rows) do capped[i] = rows[i] end
	local rec = { key = key, kind = q.kind, reason = q.reason, spell = q.spell, carriers = capped, more = math.max(#rows - 8, 0), specs = specs, level_band = { lo = lo, hi = 60 } }
	if q.l1 then
		local l1 = {}
		for i, e in ipairs(q.l1) do l1[i] = entryText(e) end
		rec.valued_by_formula = l1
	end
	if #specs > 0 then records[#records + 1] = rec else counts.noSpec = (counts.noSpec or 0) + 1 end
end
for _, rec in ipairs(records) do
	local a = aiEntries[rec.key]
	if a and a.hash ~= contentHash(rec) then stale[#stale + 1] = rec.key end
end
writeFile("tools/fx/out/ai_queue.json", J.encode(records) .. "\n")
out.items = itemReport
writeFile("tools/fx/out/effects.json", J.encode(out) .. "\n")

-- Report ------------------------------------------------------------------------------------------------------------

-- The addon harness stubs print, so the report goes straight to stdout.
local function say(s) io.write(s, "\n") end
local function pct(a, b) return b > 0 and fmt("%.1f%%", 100 * a / b) or "-" end
local w = counts.withEffect or 0
say(fmt("Effects.lua %d bytes (%d AI entries): %d items with %d entries, %d sets, %d items in FxLeft", size, aiLines, itemCount, entryCount, setCount, #leftIds))
say(fmt("items with an own effect: %d; formula-complete %d (%s), waiting for AI %d (%s), zero-only %d (%s)",
	w, counts.l1Items or 0, pct(counts.l1Items or 0, w), counts.aiItems or 0, pct(counts.aiItems or 0, w), counts.zeroItems or 0, pct(counts.zeroItems or 0, w)))
say(fmt("leaf effects parsed %d = valued %d + zero %d + queued %d + already stats %d + dummy markers %d", parsed, cl.valued or 0, cl.zero or 0, cl.ai or 0, cl.stat or 0, cl.marker or 0))
say(fmt("AI queue: %d unique effects (%d without a spec that can use them, dropped from the queue); approved.json %d entries, %d used, stale %d",
	#records, counts.noSpec or 0, approvedCount, approvedUsed, #stale))
if #stale > 0 then say("stale: " .. concat(stale, ", ")) end
say(fmt("description tokens left unresolved in queued effects: %d", counts.unknownTokens))
local unk = sortedKeys(counts.unknown)
sort(unk, function(a, b)
	if counts.unknown[a] ~= counts.unknown[b] then return counts.unknown[a] > counts.unknown[b] end
	return a < b
end)
local parts = {}
for _, k in ipairs(unk) do parts[#parts + 1] = k .. " x" .. counts.unknown[k] end
say("unknown aura / effect ids: " .. (#parts > 0 and concat(parts, ", ") or "none"))
if strict and #stale > 0 then error("--strict: " .. #stale .. " stale approved entries", 0) end
