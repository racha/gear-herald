-- Item and set effects -> flat leaf effects with their trigger context, plus the spell description resolver.
-- A db is one client's tables from tools/fx/tables.lua (or a spec fixture of the same shape).
local P = {}

local fmt, floor = string.format, math.floor

local TRIGGER = { [0] = "use", [1] = "equip", [2] = "proc" }
-- Auras that cast another spell on an event (42, 231) or on a timer (23, 227).
local PROC_AURA, TICK_AURA = { [42] = true, [231] = true }, { [23] = true, [227] = true }
-- Effects that only cast EffectTriggerSpell (trigger spell, dummy-with-trigger, script variants).
local CAST_EFFECT = { [64] = true, [151] = true, [140] = true, [142] = true, [3] = true }
local AURA_EFFECT = { [6] = true, [35] = true, [27] = true, [65] = true, [119] = true }
local MAX_DEPTH = 2

P.AURA_EFFECT = AURA_EFFECT

function P.num(v)
	if v == floor(v) then return fmt("%d", v) end
	return (fmt("%.2f", v):gsub("0+$", ""):gsub("%.$", ""))
end

function P.duration(db, spell)
	local m = db.misc[spell]
	local d = m and db.durations[m.DurationIndex]
	return d and d.Duration > 0 and d.Duration / 1000 or 0
end

function P.cooldown(db, spell, row)
	local c, cd = db.cooldowns[spell], 0
	if row then cd = math.max(row.CoolDownMSec or 0, row.CategoryCoolDownMSec or 0) end
	if c then cd = math.max(cd, c.RecoveryTime or 0, c.CategoryRecoveryTime or 0) end
	return cd / 1000
end

function P.name(db, spell)
	local r = db.names[spell]
	return r and tostring(r.Name_lang) or ""
end

function P.effects(db, spell) return db.effects[spell] or {} end

-- Sources of one item: its own effect rows (use, equip, chance on hit) in table order.
function P.itemSources(db, itemId)
	local out = {}
	for _, row in ipairs(db.byItem[itemId] or {}) do
		local kind = TRIGGER[row.TriggerType]
		if kind and (row.SpellID or 0) > 0 then out[#out + 1] = { kind = kind, spell = row.SpellID, cd = kind == "use" and P.cooldown(db, row.SpellID, row) or 0 } end
	end
	return out
end

-- Set bonuses: { at, spell } ascending by threshold, then spell.
function P.setSources(db, setId)
	local out = {}
	for _, r in ipairs(db.setSpells[setId] or {}) do out[#out + 1] = { kind = "set", spell = r.SpellID, at = r.Threshold } end
	table.sort(out, function(a, b)
		if a.at ~= b.at then return a.at < b.at end
		return a.spell < b.spell
	end)
	return out
end

function P.setSize(db, setId)
	local s, n = db.sets[setId], 0
	if not s then return 0 end
	for k = 0, 16 do if (s["ItemID_" .. k] or 0) > 0 then n = n + 1 end end
	return n
end

-- Leaves of one source. Each leaf: { e = effect row, spell = spell holding it, depth, via = proc aura row and its
-- spell (equip procs), tick = timer period (aura 23/227), dur = duration of the spell that applies the aura }.
function P.leaves(db, src)
	local out = {}
	local function walk(spell, depth, ctx)
		for _, e in ipairs(P.effects(db, spell)) do
			if e.effect ~= 0 then
				local t, aura = e.trigger, AURA_EFFECT[e.effect] and e.aura or 0
				if t > 0 and depth < MAX_DEPTH and PROC_AURA[aura] and not ctx.via and not ctx.tick then
					walk(t, depth + 1, { via = { e = e, spell = spell } })
				elseif t > 0 and depth < MAX_DEPTH and TICK_AURA[aura] and not ctx.via and not ctx.tick then
					walk(t, depth + 1, { tick = e.period })
				elseif t > 0 and depth < MAX_DEPTH and CAST_EFFECT[e.effect] and aura == 0 then
					walk(t, depth + 1, ctx)
				else
					out[#out + 1] = { e = e, spell = spell, depth = depth, via = ctx.via, tick = ctx.tick, dur = P.duration(db, spell) }
				end
			end
		end
	end
	walk(src.spell, 0, {})
	return out
end

-- Description resolver ---------------------------------------------------------------------------------------------

local function effectAt(db, spell, i)
	for _, e in ipairs(P.effects(db, spell)) do if e.index == i - 1 then return e end end
	return nil
end

local function points(e)
	if not e then return nil end
	return e.lo, e.hi, e.pts
end

local function shown(lo, hi)
	lo, hi = math.abs(lo), math.abs(hi)
	if lo == hi then return P.num(lo) end
	return P.num(math.min(lo, hi)) .. " to " .. P.num(math.max(lo, hi))
end

local function seconds(s)
	if s >= 60 and s % 60 == 0 then return P.num(s / 60) .. " min" end
	return P.num(s) .. " sec"
end

-- Value of one $token as a number (for ${expr}) and as text. nil when unknown.
local function token(db, spell, tag, i)
	tag = tag:lower()
	if not i and (tag == "s" or tag == "m" or tag == "o" or tag == "t") then i = 1 end
	local e = i and effectAt(db, spell, i)
	if tag == "s" or tag == "m" then
		local lo, hi, mean = points(e)
		if not lo then return nil end
		return math.abs(mean), tag == "s" and shown(lo, hi) or P.num(math.abs(mean))
	end
	if tag == "o" then
		if not e or e.period <= 0 then return nil end
		local ticks = floor(P.duration(db, spell) / e.period + 1e-9)
		return math.abs(e.pts) * ticks, P.num(math.abs(e.pts) * ticks)
	end
	if tag == "t" then
		if not e or e.period <= 0 then return nil end
		return e.period, P.num(e.period)
	end
	if tag == "d" then
		local d = P.duration(db, spell)
		if d <= 0 then return nil end
		return d, seconds(d)
	end
	local a = db.auraOpts[spell]
	if tag == "h" and a then return a.ProcChance, P.num(a.ProcChance) end
	if tag == "u" and a and (a.CumulativeAura or 0) > 0 then return a.CumulativeAura, P.num(a.CumulativeAura) end
	if tag == "n" and a and (a.ProcCharges or 0) > 0 then return a.ProcCharges, P.num(a.ProcCharges) end
	if tag == "x" and e and e.chain > 0 then return e.chain, P.num(e.chain) end
	return nil
end

-- $proccooldown (seconds), before the one-letter tokens see its "p".
local function named(db, spell, text)
	return (text:gsub("%$proccooldown", function()
		local a = db.auraOpts[spell]
		if not a or (a.ProcCategoryRecovery or 0) <= 0 then return nil end
		return P.num(a.ProcCategoryRecovery / 1000)
	end))
end

-- ${$h/3} style arithmetic: tokens become numbers, then only digits and + - * / ( ) . are evaluated.
local function arithmetic(db, spell, body)
	local bad = false
	local expr = named(db, spell, body):gsub("%$(%d*)(%a)(%d?)", function(id, tag, i)
		local v = token(db, id ~= "" and tonumber(id) or spell, tag, tonumber(i))
		if not v then bad = true return "" end
		return tostring(v)
	end)
	if bad or not expr:match("^[%d%.%+%-%*/%(%) ]+$") then return nil end
	local fn = load("return " .. expr, "=expr", "t", {})
	local ok, v = pcall(fn or error)
	if not ok or type(v) ~= "number" or v ~= v or v == math.huge then return nil end
	return P.num(math.abs(v))
end

-- Resolves $s1..3 $m1..3 $o1..3 $t1..3 $d $h $u $n $x1 $<id>s1 $/N;s1 ${expr} $@spelldesc<id> $proccooldown, and the
-- grammar forms $lsingular:plural; (plural) and $gmale:female; (first); unknown tokens stay, counted in unknown.n.
-- A failed ${expr} keeps its braces; its inner tokens still resolve, so the leftover "${" is what gets counted.
function P.resolve(db, spell, text, unknown, depth)
	unknown = unknown or { n = 0 }
	text = text or ""
	depth = depth or 0
	text = text:gsub("%$@spelldesc(%d+)", function(id)
		local s = tonumber(id)
		if depth >= 2 then return "" end
		local row = db.spells[s]
		return P.resolve(db, s, row and row.Description_lang, { n = 0 }, depth + 1)
	end)
	text = text:gsub("%$[lL]([^:;]*):([^;]*);", "%2"):gsub("%$[gG]([^:;]*):([^;]*);", "%1")
	text = text:gsub("%${([^}]*)}", function(body) return arithmetic(db, spell, body) end)
	text = named(db, spell, text)
	text = text:gsub("%$/(%d+);(%d*)([smotSMOT])(%d?)", function(div, id, tag, i)
		local v = token(db, id ~= "" and tonumber(id) or spell, tag, tonumber(i))
		return v and P.num(v / tonumber(div)) or nil
	end)
	text = text:gsub("%$(%d*)([smotdhunxSMOTDHUNX])(%d?)", function(id, tag, i)
		local _, s = token(db, id ~= "" and tonumber(id) or spell, tag, tonumber(i))
		return s
	end)
	for _ in text:gmatch("%$%d*[%a@{/]") do unknown.n = unknown.n + 1 end
	return (text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

function P.text(db, spell, unknown)
	local row = db.spells[spell]
	if not row then return "" end
	local d = row.Description_lang
	if d == nil or d == "" then d = row.AuraDescription_lang end
	return P.resolve(db, spell, d, unknown)
end

return P
