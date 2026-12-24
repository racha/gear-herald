-- Gear Herald upgrade detail: why an upgrade is better and how to get it, in the character page's right pane (or the
-- list area while the frame is collapsed). Native side-pane metrics (CharacterFrameSidePaneTemplate); every part has a
-- hover. Our own frames on the page panel only.
--   CharDetail.Source(src, row, env)  pure: { kind, label, effort = "Easy"|"Moderate"|"Hard"?, title?, badge = { text,
--                            color }?, lines = { { text, color?, label? } }, target = { map, x, y, text }? }; color is
--                            "gold" | "green" | "red" | "grey". title is the block's headline (instance, NPC, vendor,
--                            quest, profession), badge its level ("Lv 25–38"); a line with a label reads "<label>  <text>".
--                            env = { level, money, now?, bind?, ctx?, quests?, npcs?, objects?, recipes?, zones?,
--                            where(src), target(src), coins(copper), done(id), onQuest(id), standing(f) -> name,
--                            reaction, skill(prof) -> rank | false (not learned) | nil (unknown), title(id), lastScan?, ahHidden?,
--                            itemName(id)?, count(id)?, itemFrom(id)?, faction?, currency(id)?, currencyName(id)? }.
--                            A vendor's src.pay = { { c = currencyID | i = itemID, n = count? } } reads "Costs 1g + 30 <token>",
--                            red with a grey "You have 12" while short (env.ctx.currency / ctx.count first). A quest source with need / rep / prof gets
--                            "Needs: <item>" (with where the item comes from, itemFrom) and "Requires ..." lines, red when not
--                            met; one with from = "dungeon" | "raid" a "Starts: with an item from <instance>" line; a source
--                            with evt gets a grey "Seasonal event" line. A quest's giver and taker are q.byA / q.toA (Alliance)
--                            or q.byH / q.toH (Horde) when the data has them for env.faction, else q.by / q.to.
--   CharDetail.Check(row, env)  pure: the extra "Auction House" block (effort "Check") for a bind-on-equip upgrade
--                            without a cached offer, else nil; env.lastScan = AH.LastScan(), ahHidden = AH sources set to
--                            Never.
--   CharDetail.Steps(src, row, env)  pure: { kind, label, src, owned, equipped, steps = { { text, title, lines, done,
--                            state = "done"|"current"|"pending", target?, quest? } } }, the quest-style steps to get the item:
--                            text is the step in short (the next thing to do), title and lines = { { text, color?, done? } }
--                            are the Guide's (who, where, levels, live objectives); one step per quest of a chain, and before
--                            a quest an item starts (q.by = { t = "item", id, from? }) a "Get <item>" step at where it drops;
--                            row = { itemID, slot, rl? }; env as for Source plus count(id), equipped(id), objectives(quest),
--                            ready(quest), knows(recipeItem), atAH.
--   CharDetail.Env(row, ctx) -> env   the live env (client lookups) for Source and Steps.
--   CharDetail.FxAmount(r)    pure: "≈ +0.8 DPS" for an effect row of Score.Why's fx (unit dps | hps | stat | ep).
--   CharDetail.FxLine(r)      pure: { text, color = "red"? } the "Why it's better" line of an effect row: "Label: ≈ +0.8 DPS",
--                            " (Undead only)" for its cond, grey " est." for an AI value, "Loses Label: ..." (red) when negative.
--   CharDetail.FxTip(r, o)    pure: the hover lines of an effect row; o = { spec, level, capped? }.
--   CharDetail.FxNotes(row, why)  pure: the effect sentences of the notes line (not counted / "One effect is not counted." /
--                            "est. = estimated, not measured.").
--   CharDetail.Trust(row, o)  pure: { label = "Sim-checked"|"Estimated"|"Your weights", lines } for the "Why it's better"
--                            row; o = { key = "CLASS/spec", spec = label, role, level, custom = profile name?, fx = the item's
--                            Score.Fx rows, value = Score.Value }. Sim-checked: ns.SimChecked[key][bracket] (bracket =
--                            min(60, max(level, row.rl)) floored to 30/40/50/60, none under 30) and AI-estimated effects
--                            under a tenth of the value.
--   CharDetail.GAIN_HELP     the gain line's hover text.
--   CharDetail.GainLine(row, why, worn)  "+12% over <worn>", "New: ..." for an empty slot, or for an unrolled random suffix
--                            "+12% on average over <worn>" and under it, grey, the range by roll (Tooltip.ByRoll).
--   CharDetail.Build(panel, onBack, onIgnore) -> frame   once; Back calls onBack (collapsed frame only); the Ignore
--                            button hides the item (Suggest.Ignore), says so in chat, then calls onIgnore(itemID).
--   CharDetail.Place(host, compact)   inside RightPaneHost's side-pane insets, or over the list area with Back.
--   CharDetail.Show(row), CharDetail.Clear(text?), CharDetail.Help(title, text)
--   CharDetail.PadNodes()    the pad nodes (UI/Pad.lua) while an upgrade shows: icon, Get Item, the eye, each "Show on
--                            map"; {} before Build. The Back button is frame.back of Build's frame.
--   CharDetail.Confirm()     the hide-confirm box (its own modal pad layer: Hide, Cancel; B = Cancel), nil before Build.
local _, ns = ...
local CharDetail = {}
ns.CharDetail = CharDetail

local NONE = {}
local MINUS = "\226\136\146"
local LABEL = {
	quest = "Quest", vendor = "Vendor", rep = "Reputation vendor", pvp = "PvP vendor", world = "Drop", rare = "Rare drop",
	dungeon = "Dungeon", raid = "Raid", craft = "Crafted", ah = "Auction House", bag = "In your bags", bank = "In your bank", unknown = "Source not known",
}
local PROF = {
	[164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [197] = "Tailoring", [202] = "Engineering",
	[333] = "Enchanting", [186] = "Mining", [182] = "Herbalism", [393] = "Skinning",
}
local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
local BIND_ON_EQUIP = 2

local function grey(text) return GRAY_FONT_COLOR and GRAY_FONT_COLOR:WrapTextInColorCode(text) or text end

local function standingWord(n) return _G["FACTION_STANDING_LABEL" .. n] or STANDING[n] or tostring(n) end

-- Effort.Kind knows rep and pvp vendors since the engine's build 2; the check here only covers an older Effort.lua.
local function kindOf(src, env)
	-- A quest stays a quest block here even when the engine rates an unmet reputation gate as "rep" effort: the block
	-- shows the gate as a red "Requires …" line instead.
	if src.t == "quest" and not src.evt then return "quest" end
	local kind = ns.Effort.Kind(src, env.ctx)
	if kind ~= "vendor" then return kind end
	if src.pvp then return "pvp" end

	local rep = src.rep
	if rep and (select(2, env.standing(rep.f)) or 0) < rep.s then return "rep" end
	return "vendor"
end

local function aim(src, env)
	local map, x, y = env.target(src)
	if map then return { map = map, x = x, y = y, text = env.where(src) } end
end

-- "Westfall 42.5, 71.7": the zone outside an instance and its entrance.
local function entrance(zone, env)
	local ent = zone.ent
	local outside = (env.zones or NONE)[ent[1]]
	return string.format("%s %.1f, %.1f", outside and outside.name or tostring(ent[1]), ent[2], ent[3])
end

-- "The Deadmines (Westfall 42.5, 71.7)": an instance reads as its name with the entrance's place.
local function at(src, env)
	local zone = (env.zones or NONE)[src.zone]
	if not (zone and zone.ent) then return env.where(src) end
	return string.format("%s (%s)", zone.name, entrance(zone, env))
end

-- "25–38", or "60" when both ends agree.
local function range(lo, hi) return (hi and hi ~= lo) and lo .. "–" .. hi or tostring(lo) end

-- An instance's level range against yours: red under it, green in it, grey once you are past it.
local function rangeColor(zone, level)
	if level < zone.min then return "red" end
	return level > (zone.max or zone.min) and "grey" or "green"
end

-- A creature's or quest's level badge, red while it is above you.
local function levelBadge(lo, hi, level) return lo and { text = "Lv " .. range(lo, hi), color = lo > level and "red" or "grey" } or nil end

local function questName(id, env) return ((env.quests or NONE)[id] or NONE).n or env.title(id) or "Quest #" .. id end

local function npcName(id, env) return ((env.npcs or NONE)[id] or NONE).n end

local function zoneName(src, env) return ((env.zones or NONE)[src.zone] or NONE).name end

local function percent(src) return src.chance and string.format("%.1f", src.chance):gsub("%.0$", "") .. "%" end

local function chance(src) return src.chance and "Drop chance " .. percent(src) end

-- "Gryan Stoutmantle, Westfall 56.3, 47.5" after "Starts at"; an object giver reads "a Wanted Poster".
local function startsAt(giver, env)
	local name = giver.t == "npc" and npcName(giver.id, env)
	local object = giver.t == "object" and (env.objects or NONE)[giver.id]
	if object then name = "a " .. object end
	local parts = {}
	parts[#parts + 1] = name or nil
	parts[#parts + 1] = env.where(giver)
	if not parts[1] then return nil end
	return table.concat(parts, ", ")
end

local function itemName(id, env) return env.itemName and env.itemName(id) or "item #" .. id end

local function itemFrom(id, env) return env.itemFrom and env.itemFrom(id) end

local function owns(id, env) return not not (env.count and env.count(id) > 0) end

-- What a vendor takes besides copper: a currency (p.c) or an item (p.i), n of it (nil when the count is not known).
local function tokenName(p, env)
	if not p.c then return itemName(p.i, env) end
	return env.currencyName and env.currencyName(p.c) or "currency"
end

-- The engine's ctx.currency / ctx.count first (an item's count includes the bank there), else the env's own lookups.
local function have(p, env)
	local ctx, c = env.ctx or NONE, p.c
	if c then return ctx.currency and ctx.currency(c) or env.currency and env.currency(c) or 0 end
	return ctx.count and ctx.count(p.i) or env.count and env.count(p.i) or 0
end

-- "1g 50s + 30 Tarnished Undermine Real": the copper and tokens a vendor takes, and whether you are short of any.
local function price(src, env)
	local parts, short = {}, (src.cost or 0) > env.money
	if src.cost then parts[1] = env.coins(src.cost) end
	for _, p in ipairs(src.pay or NONE) do
		local n = p.n
		parts[#parts + 1] = (n and n .. " " or "") .. tokenName(p, env)
		if n and have(p, env) < n then short = true end
	end
	return parts[1] and table.concat(parts, " + "), short
end

local SIDE = { Alliance = "A", Horde = "H" }

-- A quest open to both factions keeps a giver and a taker per faction (byA / byH, toA / toH).
local function sided(q, key, env) return q[key .. (SIDE[env.faction] or "")] or q[key] end

-- "from Relic Guardian, Excavation Site: Wetlands": where an item comes from, in short.
local function fromPlace(from, env)
	if from.t == "quest" then return "from " .. questName(from.id, env) end

	local who = from.t == "object" and (env.objects or NONE)[from.id] or npcName(from.id, env)
	local zone = zoneName(from, env)
	local text = who and zone and who .. ", " .. zone or who or zone
	return text and "from " .. text
end

-- The instance a chain's starting item (or needed item) drops in; "a dungeon" / "a raid" when the data has no place.
local function startInstance(src, env)
	local quests, zones = env.quests or NONE, env.zones or NONE
	local function inst(from)
		local zone = from and zones[from.zone]
		return zone and zone.inst and zone.name
	end
	local q = quests[src.id] or NONE
	for _, x in ipairs(q.pre or NONE) do
		local name = inst((sided(quests[x] or NONE, "by", env) or NONE).from)
		if name then return name end
	end
	return inst((sided(q, "by", env) or NONE).from) or inst(src.need and itemFrom(src.need, env)) or (src.from == "raid" and "a raid" or "a dungeon")
end

-- Quest gates from the data: an item that starts it, a reputation, a profession rank. Unknown standing or skill stays plain.
local function requirements(src, env, add)
	local need, gate = src.need, src.rep
	local from = need and itemFrom(need, env)
	local place = from and fromPlace(from, env)
	if need then add(itemName(need, env) .. (place and " " .. place or ""), not owns(need, env) and "red" or nil, "Needs") end
	if gate then
		local name, reaction = env.standing(gate.f)
		add(name and string.format("%s with %s", standingWord(gate.s), name) or string.format("%s reputation", standingWord(gate.s)), (reaction or 0) < gate.s and "red" or nil, "Requires")
	end

	local prof = src.prof
	if not prof then return end

	local have, word = env.skill(prof), PROF[prof] or "a profession"
	add(src.skill and string.format("%s (%d)", word, src.skill) or word, (have == false or (have and have < (src.skill or 0))) and "red" or nil, "Requires")
end

local function quest(src, row, env, add, out)
	local quests, id, need = env.quests or NONE, src.id, src.need
	local q = quests[id] or NONE
	out.title, out.badge = questName(id, env), levelBadge(q.lvl, nil, env.level)
	if env.onQuest(id) then add("In your quest log", "green") end
	if (q.req or 0) > env.level then add("Available at level " .. q.req, "red") end
	requirements(src, env, add)
	if src.from then add("with an item from " .. startInstance(src, env), nil, "Starts") end
	local nextID, done = id, 0
	for _, pre in ipairs(q.pre or NONE) do
		if env.done(pre) then
			done = done + 1
		elseif nextID == id then
			nextID = pre
		end
	end
	if q.pre then add(string.format("%d of %d quests done", done, #q.pre + 1), nil, "Quest chain") end
	if (src.qlvl or 0) > env.level + 3 then add("Chain reaches level " .. src.qlvl) end
	if nextID ~= id then add(questName(nextID, env), nil, "Next") end
	-- The data's own quest source carries the giver's place when Names.lua has no starter for it.
	local giver = sided(quests[nextID] or NONE, "by", env) or (nextID == id and src.zone and src) or nil
	if giver then add(startsAt(giver, env), nil, "Starts at") end
	if q.obj then add(q.obj, "grey") end
	-- A needed item not in the bags is the first thing to get; an item-started quest aims at where its item drops.
	local needFrom = need and not owns(need, env) and itemFrom(need, env)
	if needFrom then return aim(needFrom, env) end
	return giver and aim(giver.t == "item" and giver.from or giver, env)
end

local function vendorLines(src, env, add, out, withCost)
	local npc = (env.npcs or NONE)[src.id]
	out.title = npc and npc.n
	if npc and npc.sub then add("<" .. npc.sub .. ">", "grey") end
	add(env.where(src), nil, "Where")
	if not withCost then return end

	local cost, short = price(src, env)
	if cost then add("Costs " .. cost, short and "red" or nil) end
	for _, p in ipairs(src.pay or NONE) do
		local got = have(p, env)
		if p.n and got < p.n then add("You have " .. got .. (src.pay[2] and " " .. tokenName(p, env) or ""), "grey") end
	end
end

local function vendor(src, _, env, add, out)
	vendorLines(src, env, add, out, true)
	return aim(src, env)
end

local function rep(src, _, env, add, out)
	vendorLines(src, env, add, out, true)
	local need = src.rep
	if not need then return aim(src, env) end

	local name, reaction = env.standing(need.f)
	add(name and string.format("Requires %s with %s", standingWord(need.s), name) or string.format("Requires %s reputation", standingWord(need.s)))
	if reaction and reaction < need.s then add("You are " .. standingWord(reaction), "red") end
	return aim(src, env)
end

local function pvp(src, _, env, add, out)
	vendorLines(src, env, add, out, false)
	if (src.pvp or 0) > 0 then add("Requires PvP rank " .. src.pvp, "red") else add("Costs honor") end
	return aim(src, env)
end

local function mob(src, env, suffix)
	local npc = (env.npcs or NONE)[src.id]
	if not npc then return nil end

	local text = npc.n
	if npc.lo then text = text .. " (level " .. npc.lo .. (npc.hi and "–" .. npc.hi or "") .. ")" end
	if npc.elite then text = text .. " (elite)" end
	return text .. (suffix or "")
end

local function randomDrop(row, env, add)
	local rl = row.rl or 0
	add(string.format("Random drop from creatures around level %d–%d", rl, rl + 8))
	if env.bind == BIND_ON_EQUIP then add("Often on the Auction House.") end
end

-- A mob drop: the NPC as the headline (", elite" when it is) with its level badge, then where and how often.
local function creature(src, env, add, out, suffix)
	local npc = (env.npcs or NONE)[src.id]
	if npc then out.title, out.badge = npc.n .. (npc.elite and ", elite" or "") .. (suffix or ""), levelBadge(npc.lo, npc.hi, env.level) end
	add(env.where(src), nil, "Where")
	add(percent(src), nil, "Drop chance")
	return aim(src, env)
end

-- Kind "world" covers open-world mob drops, chests and objects, and the data's sourceless bind-on-equip items.
local function world(src, row, env, add, out)
	if src.t == "object" then
		out.label, out.title = "Chest or object", (env.objects or NONE)[src.id]
		add(env.where(src), nil, "Where")
		return aim(src, env)
	end
	if src.t == "world" then
		out.label = "World drop"
		return randomDrop(row, env, add)
	end
	return creature(src, env, add, out)
end

local function rare(src, _, env, add, out) return creature(src, env, add, out, " (rare)") end

-- The instance is the headline and its level range the badge; the boss (or other mob), the entrance, the chance below.
local function instance(src, _, env, add, out)
	local zone, npc = (env.zones or NONE)[src.zone], (env.npcs or NONE)[src.id]
	out.title = zone and zone.name
	if zone and zone.min then out.badge = { text = "Lv " .. range(zone.min, zone.max), color = rangeColor(zone, env.level) } end
	if npc then add(npc.n .. (not src.boss and npc.elite and ", elite" or ""), nil, src.boss and "Boss" or "Drops from") end
	if zone and zone.ent then add(entrance(zone, env), nil, "Entrance") else add(env.where(src), nil, "Where") end
	add(percent(src), nil, "Drop chance")
	return aim(src, env)
end

-- One line for a recipe's first source: "Sold by Wenna Silkbeard, Wetlands 25.7, 25.8 · 5s" and the like.
local function recipeSource(rs, env)
	local t = rs.t
	if t == "vendor" then
		local text = "Sold by " .. (npcName(rs.id, env) or "a vendor")
		local place = env.where(rs)
		if place then text = text .. ", " .. place end
		if rs.cost then text = text .. " · " .. env.coins(rs.cost) end
		return text
	end
	if t == "drop" then
		local zone = zoneName(rs, env)
		return "Drops from " .. (npcName(rs.id, env) or "creatures") .. (zone and ", " .. zone or "")
	end
	if t == "quest" then return "Reward from " .. questName(rs.id, env) end
	if t == "object" then
		local zone = zoneName(rs, env)
		return "Found in " .. ((env.objects or NONE)[rs.id] or "a chest") .. (zone and ", " .. zone or "")
	end
	return "Random world drop"
end

local function craft(src, row, env, add, out)
	local prof = PROF[src.prof] or "Profession"
	out.title = src.skill and string.format("%s (%d)", prof, src.skill) or prof
	local have = env.skill(src.prof)
	if have == false then add("You don't have " .. prof, "red") end
	if have then add(tostring(have), have >= (src.skill or 0) and "green" or "red", "Your skill") end
	local recipe, spot = (env.recipes or NONE)[row.itemID], nil
	if recipe and recipe.trainer then add("Taught by " .. prof .. " trainers") end
	if recipe and not recipe.trainer then
		add(recipe.n or "unknown", nil, "Recipe")
		local first = (recipe.src or NONE)[1]
		if first then
			add(recipeSource(first, env))
			spot = aim(first, env)
		end
	end
	if env.bind == BIND_ON_EQUIP then add("Crafters sell it on the Auction House.") end
	return spot
end

local function ah(src, _, env, add)
	if src.cost then add("Cheapest seen: " .. env.coins(src.cost), src.cost > env.money and "red" or nil) end
	if src.seen and env.now then add("Seen " .. ns.Ago(env.now - src.seen), "grey") end
	add("Open the Auction House, Upgrades tab, then Search.")
end

local function bag(_, _, _, add) add("You already carry it. Right-click it in your bags to equip.") end

local function bank(_, _, _, add) add("It is in your bank. Take it out, then right-click it in your bags to equip.") end

local function unknown(_, _, env, add)
	add("Gear Herald has no source for this item yet.")
	if env.bind == BIND_ON_EQUIP then add("Check the Auction House.") end
end

local KINDS = { quest = quest, vendor = vendor, rep = rep, pvp = pvp, world = world, rare = rare, dungeon = instance, raid = instance, craft = craft, ah = ah, bag = bag, bank = bank, unknown = unknown }

---------------------------------------------------------------------------------------------------------------------
-- Steps: the same sources as quest-style steps. add(text, done, target, quest) skips a nil text and returns the step;
-- a builder then sets the Guide's title and lines on it. A phrase whose token is missing is dropped, never printed as nil.

-- More quests than this in a chain: the finished ones fold into one step.
local LONG_CHAIN = 6

local function lower(text) return text:sub(1, 1):lower() .. text:sub(2) end

-- text plus fmt filled with value; text alone when the value is missing.
local function with(text, value, fmt) return value and text .. fmt:format(value) or text end

local function dropChance(src) return src.chance and " · " .. string.format("%.1f", src.chance):gsub("%.0$", "") .. "% drop" or "" end

-- Who hands out or takes in a quest: an NPC's name, an object as "a Wanted Poster"; the data's own quest source has none.
local function giverName(giver, env)
	local object = (env.objects or NONE)[giver.id]
	if giver.t == "object" then return object and "a " .. object end
	return giver.t == "npc" and npcName(giver.id, env) or nil
end

local function repStep(gate, env, add)
	local name, reaction = env.standing(gate.f)
	local want = standingWord(gate.s)
	local text = name and string.format("Reach %s with %s", want, name) or string.format("Reach %s reputation", want)
	if name and reaction and reaction < gate.s then text = text .. string.format(" (you are %s)", standingWord(reaction)) end
	add(text, (reaction or 0) >= gate.s)
end

-- The quest's own gates, before its first step: a starting item, a reputation, a profession rank.
local function gateSteps(src, env, add)
	local need = src.need
	local from = need and itemFrom(need, env)
	if need then add(with("Get " .. itemName(need, env), from and fromPlace(from, env), " %s"), env.count(need) > 0, from and aim(from, env)) end
	if src.rep then repStep(src.rep, env, add) end
	if not (src.prof and src.skill) then return end

	local have = env.skill(src.prof)
	local text = string.format("Reach %s %d", PROF[src.prof] or "the profession", src.skill)
	if type(have) == "number" and have < src.skill then text = text .. string.format(" (you have %d)", have) end
	add(text, not not (have and have >= src.skill))
end

-- One Guide line: { text, color = "grey"|"red"|"green"?, done? }; a nil text adds nothing.
local function line(lines, text, color, done) if text then lines[#lines + 1] = { text = text, color = color, done = done } end end

local function detail(step, title, lines)
	if not step then return end
	step.title, step.lines = title, lines
end

-- "<Weapon Merchant> · Level 28–29 · Elite": what an NPC's own line adds under its name; a quest giver's level says nothing.
local function npcInfo(id, env, titleOnly)
	local npc = (env.npcs or NONE)[id]
	if not npc then return nil end

	local parts = {}
	if npc.sub then parts[#parts + 1] = "<" .. npc.sub .. ">" end
	if npc.lo and not titleOnly then parts[#parts + 1] = "Level " .. npc.lo .. ((npc.hi and npc.hi ~= npc.lo) and "–" .. npc.hi or "") end
	if npc.elite then parts[#parts + 1] = "Elite" end
	return parts[1] and table.concat(parts, " · ") or nil
end

-- Where a source is: an instance's name first, who (when the title doesn't say it), the NPC's title or levels, the place
-- (an instance's entrance), the instance's level range (red under it, green in it, grey past it), the drop chance.
local function sourceLines(src, env, who)
	local lines, zone = {}, (env.zones or NONE)[src.zone]
	local inst = zone and zone.inst and zone
	if inst then line(lines, inst.name) end
	line(lines, who)
	line(lines, npcInfo(src.id, env), "grey")
	line(lines, inst and inst.ent and "Entrance " .. entrance(inst, env) or env.where(src), "grey")
	if inst and inst.min then line(lines, "Levels " .. range(inst.min, inst.max), rangeColor(inst, env.level)) end
	line(lines, chance(src), "grey")
	return lines
end

-- Each chain quest by its own name; a name the chain shares ("The Corrupter" five times) gets its part number.
local function chainNames(chain, target, env)
	local names, count, part = {}, {}, {}
	for i, x in ipairs(chain) do
		local name = ((env.quests or NONE)[x] or NONE).n or env.title(x)
		names[i] = name or (x == target and "Quest #" .. x or "Earlier quest in the chain (#" .. x .. ")")
		count[names[i]] = (count[names[i]] or 0) + 1
	end
	for i, name in ipairs(names) do
		if count[name] > 1 then
			part[name] = (part[name] or 0) + 1
			names[i] = name .. " (part " .. part[name] .. ")"
		end
	end
	return names
end

-- Where a quest's starting item comes from: a drop as a kill's lines with its boss or mob, an object, a vendor, a reward.
local function fromLines(from, env)
	local t, id = from.t, from.id
	if t == "drop" then
		local npc = npcName(id, env)
		return sourceLines(from, env, npc and (from.boss and "Boss " or "Drops from ") .. npc)
	end

	local lines = {}
	if t == "object" then line(lines, "Open " .. ((env.objects or NONE)[id] or "a chest")) end
	if t == "vendor" then line(lines, "Sold by " .. (npcName(id, env) or "a vendor")) end
	if t == "quest" then line(lines, "Reward from " .. questName(id, env)) end
	line(lines, env.where(from), "grey")
	return lines
end

-- A quest an item starts: get the item where it drops (done once it is in the bags or the quest in the log).
local function itemStep(item, x, name, env, add)
	local id, from = item.id, item.from
	local get = "Get " .. itemName(id, env)
	local lines = from and fromLines(from, env) or { { text = "Where it drops is not known", color = "grey" } }
	line(lines, "Use it to start " .. name)
	detail(add(get, env.count(id) > 0 or env.onQuest(x), from and aim(from, env)), get, lines)
end

-- One chain quest: pick up from its giver (or use the item that starts it), its objectives (live from the log while on
-- it), turn in to its taker. The short text is the next thing to do on it; upcoming quests read their name.
local function questStep(c, env, add)
	local x, name, last, current = c.id, c.name, c.last, c.current
	local q = ((env.quests or NONE)[x]) or NONE
	-- The data's own quest source carries the giver's place when Names.lua has no starter for it.
	local giver = sided(q, "by", env) or (last and c.src.zone and c.src) or nil
	local to, on = sided(q, "to", env), current and env.onQuest(x)
	local from, taker = giver and giverName(giver, env), to and giverName(to, env)
	local take = last and " and take this item" or ""
	local item = giver and giver.t == "item" and giver
	local use = item and "Use " .. itemName(item.id, env)
	if item then itemStep(item, x, name, env, add) end

	local lines = {}
	line(lines, use and use .. " to start it" or from and "Pick up from " .. from or "Pick up the quest", nil, on)
	line(lines, giver and giver.t == "npc" and npcInfo(giver.id, env, true), "grey")
	line(lines, giver and env.where(giver), "grey")
	local objectives = on and env.objectives(x) or NONE
	for _, o in ipairs(objectives) do line(lines, o.text, nil, o.finished) end
	if not objectives[1] then line(lines, q.obj or "Do the objectives of " .. name, "grey", on and env.ready(x)) end
	line(lines, (taker and "Turn in to " .. taker or "Turn in") .. take)
	line(lines, to and to.t == "npc" and npcInfo(to.id, env, true), "grey")
	line(lines, to and env.where(to), "grey")
	if q.lvl then line(lines, (q.lvl > env.level and "Recommended level " or "Quest level ") .. q.lvl, q.lvl > env.level and "red" or "grey") end

	local text, target = name, use and to and aim(to, env) or giver and aim(giver, env)
	if current and not on then text = use and use .. " to start " .. name or with(with("Pick up " .. name, from, " from %s"), giver and zoneName(giver, env), " in %s") end
	if on then
		local open
		for _, o in ipairs(objectives) do if not o.finished and not open then open = o.text end end
		text = with(with("Turn in " .. name, taker, " to %s"), to and zoneName(to, env), " in %s") .. take
		if not env.ready(x) then text = open or q.obj or "Do the objectives of " .. name end
		target = to and aim(to, env) or target
	end
	detail(add(text, false, target, x), name, lines)
end

local function questSteps(src, row, env, add)
	local quests, id = env.quests or NONE, src.id
	local chain = {}
	for i, x in ipairs((quests[id] or NONE).pre or NONE) do chain[i] = x end
	chain[#chain + 1] = id

	local names, first = chainNames(chain, id, env), nil
	for i, x in ipairs(chain) do if not first and not env.done(x) then first = i end end
	first = first or #chain

	local from = 1
	if #chain > LONG_CHAIN and first > 2 then
		add(string.format("%d earlier quests done", first - 1), true)
		from = first
	end
	for i = from, #chain do
		local x = chain[i]
		local req = (quests[x] or NONE).req or 0
		if i < first then
			detail(add(names[i], true, nil, x), names[i], {})
		else
			if i == first and req > env.level then add(string.format("Reach level %d", req), false) end
			if i == first and i == #chain then gateSteps(src, env, add) end
			questStep({ id = x, name = names[i], last = i == #chain, current = i == first, src = src }, env, add)
		end
	end
end

local function worldSteps(src, row, env, add)
	local t, place = src.t, at(src, env)
	local here = with("", place, " in %s")
	if t == "object" then
		local object = (env.objects or NONE)[src.id]
		local step = add(object and "Open " .. object .. here or "Open a chest" .. here, false, aim(src, env))
		local lines = {}
		line(lines, env.where(src), "grey")
		return detail(step, object and "Open " .. object or "Open a chest", lines)
	end
	if t == "world" then
		local rl = row.rl or 0
		add(string.format("Random drop from creatures around level %d–%d", rl, rl + 8), false)
		if env.bind == BIND_ON_EQUIP then add("Or check the Auction House", false) end
		return
	end
	local name = npcName(src.id, env)
	local step = add((mob(src, env) and "Kill " .. mob(src, env) or "Kill creatures") .. here .. dropChance(src), false, aim(src, env))
	detail(step, name and "Kill " .. name or "Kill creatures", sourceLines(src, env))
end

local function rareSteps(src, row, env, add)
	local name, npc = mob(src, env), npcName(src.id, env)
	local step = add("Find and kill " .. (name and name .. " (rare)" or "a rare creature") .. with("", at(src, env), " in %s") .. dropChance(src), false, aim(src, env))
	detail(step, npc and "Find and kill " .. npc .. " (rare)" or "Find and kill a rare creature", sourceLines(src, env))
end

local function instanceSteps(src, row, env, add)
	local zone = (env.zones or NONE)[src.zone] or NONE
	if (zone.min or 0) > env.level then add(string.format("Reach level %d for %s", zone.min, zone.name or "the dungeon"), false) end

	local name, place = npcName(src.id, env), with("", at(src, env), " in %s")
	local step = add((name and "Kill " .. name .. place or "Loot it" .. place) .. dropChance(src), false, aim(src, env))
	detail(step, name and "Kill " .. name or "Loot it", sourceLines(src, env))
end

-- Buy steps: the vendor's title, the place, and the price (red while you can't pay).
local function buyLines(src, env)
	local lines = {}
	line(lines, npcInfo(src.id, env), "grey")
	line(lines, env.where(src), "grey")
	local cost, short = price(src, env)
	line(lines, cost and "Costs " .. cost, short and "red" or "grey")
	return lines
end

-- A vendor's token: "Collect 30 Tarnished Undermine Real (12/30)", done once you have them all; an item token shows
-- where it drops (a currency has no place in the data).
local function collectStep(p, env, add)
	local n = p.n
	local got, name, from = have(p, env), tokenName(p, env), p.i and itemFrom(p.i, env)
	local lines = from and fromLines(from, env) or {}
	if p.i and not from then line(lines, "Where it drops is not known", "grey") end
	local text = "Collect " .. (n and n .. " " or "") .. name .. (n and string.format(" (%d/%d)", got, n) or "")
	detail(add(text, n and got >= n, from and aim(from, env)), "Collect " .. name, lines)
end

local function vendorSteps(src, row, env, add)
	if src.rep then repStep(src.rep, env, add) end
	if (src.cost or 0) > env.money then add("Save up " .. env.coins(src.cost), false) end
	for _, p in ipairs(src.pay or NONE) do collectStep(p, env, add) end

	local name, place = npcName(src.id, env), at(src, env)
	local text = (name and "Buy from " .. name or "Buy from a vendor") .. with("", place, " in %s")
	detail(add(with(text, (price(src, env)), " · %s"), false, aim(src, env)), name and "Buy from " .. name or "Buy from a vendor", buyLines(src, env))
end

local function pvpSteps(src, row, env, add)
	add((src.pvp or 0) > 0 and "Reach PvP rank " .. src.pvp or "Earn honor", false)

	local name, place = npcName(src.id, env), with("", at(src, env), " in %s")
	detail(add((name and "Buy from " .. name or "Buy from a vendor") .. place, false, aim(src, env)), name and "Buy from " .. name or "Buy from a vendor", buyLines(src, env))
end

local function craftSteps(src, row, env, add)
	local prof, have = PROF[src.prof] or "Profession", env.skill(src.prof)
	if have == false then add("Learn " .. prof, false) end

	local recipe = (env.recipes or NONE)[row.itemID]
	if recipe and recipe.trainer then
		add("Learn the recipe from a " .. prof .. " trainer", not not (have and have >= (src.skill or 0)))
	elseif recipe and recipe.item then
		local first = (recipe.src or NONE)[1]
		local bags = env.count(recipe.item) > 0
		local text = bags and "Learn " .. (recipe.n or "the recipe") .. " (in your bags)" or "Learn " .. (recipe.n or "the recipe")
		if not bags and first then text = text .. ": " .. lower(recipeSource(first, env)) end
		local lines = {}
		line(lines, bags and "In your bags: right-click it to learn it" or first and recipeSource(first, env), "grey")
		detail(add(text, env.knows(recipe.item) == true, first and aim(first, env)), "Learn " .. (recipe.n or "the recipe"), lines)
	end

	if src.skill then
		local text = string.format("Reach %s %d", prof, src.skill)
		if type(have) == "number" and have < src.skill then text = text .. string.format(" (you have %d)", have) end
		local lines = {}
		line(lines, type(have) == "number" and "Your skill: " .. have, have and have >= src.skill and "green" or "red")
		detail(add(text, not not (have and have >= src.skill)), string.format("Reach %s %d", prof, src.skill), lines)
	end
	add(env.bind == BIND_ON_EQUIP and "Craft it, or buy it from a crafter" or "Craft it", false)
end

local function ahSteps(src, row, env, add)
	if (src.cost or 0) > env.money then add("Save up " .. env.coins(src.cost), false) end
	add("Go to the Auction House", not not env.atAH)
	local lines = {}
	if src.cost then line(lines, "Cheapest seen: " .. env.coins(src.cost), src.cost > env.money and "red" or "grey") end
	if src.seen and env.now then line(lines, "Seen " .. ns.Ago(env.now - src.seen), "grey") end
	detail(add(with("Buy it on the Upgrades tab", src.cost and env.coins(src.cost), " · %s"), false), "Buy it on the Upgrades tab", lines)
end

local function unknownSteps(src, row, env, add)
	detail(add("No source known yet", false), "No source known yet", { { text = "Gear Herald has no source for this item yet.", color = "grey" } })
	if env.bind == BIND_ON_EQUIP then add("Check the Auction House", false) end
end

local STEP_KINDS = {
	quest = questSteps, world = worldSteps, rare = rareSteps, dungeon = instanceSteps, raid = instanceSteps, vendor = vendorSteps,
	rep = vendorSteps, pvp = pvpSteps, craft = craftSteps, ah = ahSteps, bag = function() end, unknown = unknownSteps,
	bank = function(_, _, _, add) add("Take it out of your bank", false) end,
}

-- Everything before the tail is done once the item is in the bags; the first step not done is the current one.
function CharDetail.Steps(src, row, env)
	local kind, steps = kindOf(src, env), {}
	local label = LABEL[kind] or kind
	if kind == "world" then label = src.t == "object" and "Chest or object" or src.t == "world" and "World drop" or label end

	local owned, equipped = env.count(row.itemID) > 0, env.equipped(row.itemID)
	local function add(text, done, target, quest)
		if not text then return nil end

		local step = { text = text, done = not not done, target = target, quest = quest }
		steps[#steps + 1] = step
		return step
	end
	local build = STEP_KINDS[kind] or unknownSteps
	build(src, row, env, add)
	if owned then for _, step in ipairs(steps) do step.done = true end end

	if (row.rl or 0) > env.level then add(string.format("Reach level %d to equip it", row.rl), false) end
	add(owned and "Equip it (in your bags)" or "Equip it", equipped)
	if equipped then for _, step in ipairs(steps) do step.done = true end end

	local current
	for _, step in ipairs(steps) do
		step.title, step.lines = step.title or step.text, step.lines or {}
		if step.done then
			step.state = "done"
		elseif not current then
			current, step.state = step, "current"
		else
			step.state = "pending"
		end
	end
	return { kind = kind, label = label, src = src, owned = owned, equipped = equipped, steps = steps }
end

function CharDetail.Source(src, row, env)
	local kind, lines = kindOf(src, env), {}
	local function add(text, color, label) if text then lines[#lines + 1] = { text = text, color = color, label = label } end end
	local effort = src.effort or (src == row.src and row.effort) or ns.Effort.Of(src, env.ctx or { level = env.level }, nil, ((ns.Items or NONE)[row.itemID] or NONE).il)
	local out = { kind = kind, src = src, label = LABEL[kind] or kind, effort = effort and ns.Effort.Word(effort) or nil, lines = lines }
	out.target = (KINDS[kind] or unknown)(src, row, env, add, out)
	if src.evt then table.insert(lines, math.min(2, #lines + 1), { text = "Seasonal event", color = "grey" }) end
	return out
end

function CharDetail.Check(row, env)
	if env.bind ~= BIND_ON_EQUIP or env.ahHidden or row.src.t == "bag" or ns.CharPage.Offer(row) then return nil end

	local lines = { { text = "Not seen on the Auction House yet." }, { text = "Scan on the AH Upgrades tab to see its price." } }
	if env.lastScan then lines[1].text = string.format("Last scan didn't find it (%s).", ns.Ago(env.now - env.lastScan)) end
	return { kind = "ah", label = LABEL.ah, effort = "Check", lines = lines }
end

---------------------------------------------------------------------------------------------------------------------
-- Frames

local COLOR = { gold = "NORMAL_FONT_COLOR", green = "GREEN_FONT_COLOR", red = "RED_FONT_COLOR", grey = "GRAY_FONT_COLOR" }
local BAND = { Easy = "GREEN_FONT_COLOR", Moderate = "YELLOW_FONT_COLOR", Hard = "RED_FONT_COLOR" }
local STAT = {
	str = ITEM_MOD_STRENGTH_SHORT, agi = ITEM_MOD_AGILITY_SHORT, sta = ITEM_MOD_STAMINA_SHORT, int = ITEM_MOD_INTELLECT_SHORT,
	spi = ITEM_MOD_SPIRIT_SHORT, ap = ITEM_MOD_ATTACK_POWER_SHORT, rap = ITEM_MOD_RANGED_ATTACK_POWER_SHORT, sp = ITEM_MOD_SPELL_POWER_SHORT,
	heal = ITEM_MOD_SPELL_HEALING_DONE_SHORT, hit = ITEM_MOD_HIT_RATING_SHORT, crit = ITEM_MOD_CRIT_RATING_SHORT,
	haste = ITEM_MOD_HASTE_RATING_SHORT, expertise = ITEM_MOD_EXPERTISE_RATING_SHORT, def = ITEM_MOD_DEFENSE_SKILL_RATING_SHORT,
	dodge = ITEM_MOD_DODGE_RATING_SHORT, parry = ITEM_MOD_PARRY_RATING_SHORT, block = ITEM_MOD_BLOCK_RATING_SHORT,
	mp5 = ITEM_MOD_MANA_REGENERATION_SHORT, hp5 = ITEM_MOD_HEALTH_REGENERATION_SHORT, armor = ARMOR, dps = "Weapon DPS",
	rdps = "Ranged DPS", wand = "Wand DPS",
}
local DPS_KEYS = { dps = true, rdps = true, wand = true }
local ARMOR_NAMES = { "Cloth", "Leather", "Mail", "Plate" }
-- Up to 3 sources plus the Auction House check block.
local STATS, BLOCKS, ARMOR_CLASS = 5, 4, 4
-- Effect rows follow the stat rows in the same pool; under 0.5 EP an effect is noise.
local FX_ROWS, FX_MIN, SMALL_FX = 3, 0.5, 3
local COND = {
	undead = "Undead only", beast = "Beasts only", demon = "Demons only", dragonkin = "Dragonkin only", humanoid = "Humanoids only",
	elemental = "Elementals only", giant = "Giants only", behind = "From behind only", form = "In form only", pvp = "PvP only",
}

function CharDetail.FxAmount(r)
	local unit, n, sign = r.unit, math.abs(r.amount or 0), r.value < 0 and "-" or "+"
	if unit == "dps" then return string.format("≈ %s%.1f DPS", sign, n) end
	if unit == "hps" then return string.format("≈ %s%.1f healing per second", sign, n) end
	if unit == "stat" then return string.format("≈ %s%d %s on average", sign, math.floor(n + 0.5), STAT[r.stat] or r.stat or "stats") end
	return math.abs(r.value) < SMALL_FX and "small bonus" or "bonus"
end

function CharDetail.FxLine(r)
	local lost = r.value < 0
	local text = (lost and "Loses " or "") .. r.label .. ": " .. CharDetail.FxAmount(r)
	if COND[r.cond] then text = text .. " (" .. COND[r.cond] .. ")" end
	if r.est then text = text .. grey(" est.") end
	return { text = text, color = lost and "red" or nil }
end

function CharDetail.FxTip(r, o)
	local lines = { r.label, string.format("Counted as %+.1f for %s at level %d.", r.value, o.spec or "your spec", o.level or 0) }
	if r.note then lines[#lines + 1] = r.note end
	if r.est then
		lines[#lines + 1] = "Estimated offline by AI from the item text; not measured in game."
	elseif (r.c or 1) <= 0.5 then
		lines[#lines + 1] = "Assumes 1 proc per minute: the game data has no rate."
	end
	if (r.c or 1) < 1 then lines[#lines + 1] = string.format("Confidence: %d%%.", math.floor(r.c * 100 + 0.5)) end
	if o.capped then lines[#lines + 1] = string.format("Capped: effects count at most %d%% of the item's stats.", math.floor(((ns.Fx or NONE).CAP or 0.6) * 100 + 0.5)) end
	return lines
end

-- A scored effect leaves "One effect is not counted."; none scored leaves the old sentence.
function CharDetail.FxNotes(row, why)
	local out, fx = {}, (why and why.fx) or NONE
	if (why and why.notes or NONE).effects or row.reason == "effects" then out[#out + 1] = fx[1] and "One effect is not counted." or "Procs and on-use effects are not counted." end
	for _, r in ipairs(fx) do
		if r.est then
			out[#out + 1] = "est. = estimated, not measured."
			break
		end
	end
	return out
end

CharDetail.GAIN_HELP = "Gain % is how much more this item is worth than the one you wear in that slot, scored with your spec's stat weights at your level. +12% means 12% more for that slot. It is not a DPS increase, and it is not Pawn's number."

-- An AI-valued effect counts against Sim-checked from this share of the item's value (Tooltip.lua's FX_SHARE).
local EST_SHARE = 0.1

-- Sim-checked level L covers L to L+9; under 30 nothing is simulated.
local function bracket(level, rl)
	local l = math.min(60, math.max(level or 0, rl or 0))
	return l >= 30 and math.floor(l / 10) * 10 or nil
end

function CharDetail.Trust(row, o)
	local at, spec, role, lines = bracket(o.level, row.rl), o.spec or "your spec", o.role, {}
	local checked = at and ((ns.SimChecked or NONE)[o.key] or NONE)[at]
	local levels = at == 60 and "level 60" or at and string.format("levels %d–%d", at, at + 9)
	if o.custom then
		lines[1] = string.format("Scored with your own stat weights (%s), not Gear Herald's checked ones.", o.custom)
	elseif checked then
		lines[1] = string.format("Stat weights for %s at %s were checked against wowsims combat sims.", spec, levels)
	elseif not at then
		lines[1] = "Levels under 30 aren't simulated."
	elseif role == "tank" or role == "healer" then
		lines[1] = "Tank and healer gear isn't simulated; weights come from guides and gear lists."
	else
		lines[1] = string.format("Stat weights for %s at %s aren't confirmed by wowsims combat sims yet.", spec, levels)
	end

	local est, top = 0, nil
	for _, r in ipairs(o.fx or NONE) do
		if r.est then est, top = est + math.abs(r.value), top or r end
	end
	local heavy = top and est >= EST_SHARE * math.abs(o.value or 0)
	if heavy then lines[#lines + 1] = "Includes " .. top.label .. ", valued by AI from the item text, not measured." end
	local label = o.custom and "Your weights" or (checked and not heavy) and "Sim-checked" or "Estimated"
	return { label = label, lines = lines }
end

-- First source block shows up to 6 lines (its headline counts as one), the others 2 body lines under theirs.
local BODY_LINES = { 6, 2, 2, 2 }
-- Body top under the label row, the headline's top, the headline row (GameFontHighlight 12 + 2).
local BODY_Y, TITLE_Y, TITLE_H = 19, 17, 14

local trust, gainHover
local frame, back, content, helpBox, empty, icon, title, subtitle, divider, gain, whyLabel, notes, howLabel, getButton, ignoreDone, confirm, ignore
-- Get Item is the pane's main button, pinned under the content.
local GET_W, GET_H, GET_GAP = 180, 26, 8
local stats, blocks = {}, {}
local current
local width = 195

-- A labelled line reads "<grey label>  <value>".
local function colored(line)
	local c, label = COLOR[line.color], line.label
	local text = c and _G[c]:WrapTextInColorCode(line.text) or line.text
	return label and grey(label) .. "  " .. text or text
end

local function textHeight(fs, maxLines)
	local _, size = fs:GetFont()
	return math.min(fs:GetStringHeight(), maxLines * ((size or 12) + fs:GetSpacing()))
end

local function ask(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b = pcall(fn, ...)
	if not ok or ns.Secret(a) or ns.Secret(b) then return nil end
	return a, b
end

-- ctx.done / ctx.onQuest are the engine's lazy lookups; an older Suggest.Context has none, so ask the client.
local function lookup(t, fallback)
	return function(id)
		local v = t and t[id]
		if v == nil then v = ask(fallback, id) end
		return not not v
	end
end

-- Recipe known: the client has no check from an item id, the recipe item's own tooltip says "Already known".
local function recipeKnown(id)
	local data = ask(C_TooltipInfo and C_TooltipInfo.GetItemByID, id)
	if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end

	for _, line in ipairs(data.lines) do
		local text = line.leftText
		if not ns.Secret(text) and text == ITEM_SPELL_KNOWN then return true end
	end
	return false
end

local function objectives(id)
	local list, out = ask(C_QuestLog and C_QuestLog.GetQuestObjectives, id), {}
	if type(list) ~= "table" then return out end

	for _, o in ipairs(list) do
		local text, finished = o.text, o.finished
		if not ns.Secret(text) and not ns.Secret(finished) and text and text ~= "" then out[#out + 1] = { text = text, finished = not not finished } end
	end
	return out
end

local function currencyInfo(id)
	local info = ask(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, id)
	return type(info) == "table" and info or NONE
end

local function liveEnv(row, ctx)
	local quests = C_QuestLog or NONE
	return {
		count = function(id) return ask(C_Item.GetItemCount, id) or 0 end,
		currency = function(id)
			local n = currencyInfo(id).quantity
			return not ns.Secret(n) and type(n) == "number" and n or 0
		end,
		currencyName = function(id)
			local name = currencyInfo(id).name
			return (ns.CurrencyNames or NONE)[id] or not ns.Secret(name) and name or nil
		end,
		equipped = function(id) return not not ask(C_Item.IsEquippedItem, id) end,
		objectives = objectives, knows = recipeKnown,
		itemName = function(id) return (ns.ItemNames or NONE)[id] or ask(C_Item.GetItemNameByID, id) end,
		ready = function(id) return not not (ask(quests.ReadyForTurnIn, id) or ask(quests.IsComplete, id)) end,
		atAH = not not ask(function() return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() end),
		level = ctx.playerLevel or ctx.level, money = GetMoney(), now = time(), bind = ns.CharPage.Bind(row.itemID), ctx = ctx,
		lastScan = ns.AH and ns.AH.LastScan(), ahHidden = (ns.db.prefs.src or NONE).ah == "never",
		quests = ns.Quests, npcs = ns.Npcs, objects = ns.Objects, recipes = ns.Recipes, zones = ns.Zones,
		itemFrom = function(id) return (ns.ItemFrom or NONE)[id] end, faction = ctx.faction or ask(UnitFactionGroup, "player"),
		where = ns.CharPage.Where, target = ns.CharPage.Target, coins = GetMoneyString,
		done = lookup(ctx.done, quests.IsQuestFlaggedCompleted), onQuest = lookup(ctx.onQuest, quests.IsOnQuest),
		title = function(id) return ask(quests.GetTitleForQuestID, id) end,
		skill = function(prof)
			if not ctx.skills then return nil end
			return ctx.skills[prof] or false
		end,
		standing = function(f)
			local data = ask(C_Reputation and C_Reputation.GetFactionDataByID, f)
			if type(data) ~= "table" or ns.Secret(data.name) or ns.Secret(data.reaction) then return nil end
			return data.name, data.reaction
		end,
	}
end

CharDetail.Env = liveEnv

local function linkName(link) return link and link:match("%[(.-)%]") end

local function subName(sub)
	local get = C_Item.GetItemSubClassInfo or GetItemSubClassInfo
	return (get and ask(get, ARMOR_CLASS, sub)) or ARMOR_NAMES[sub] or tostring(sub)
end

-- The heaviest armor type the class wears now, for the armor-factor note.
local function heaviest(item, st)
	for sub = 4, item.sub + 1, -1 do
		if ns.Score.CanUse({ cls = ARMOR_CLASS, sub = sub, slot = item.slot }, st.class, st.level) then return sub end
	end
	return item.sub
end

local function amountText(r)
	local n = math.abs(r.amount)
	return (r.amount < 0 and MINUS or "+") .. (DPS_KEYS[r.key] and string.format("%.1f", n) or tostring(math.floor(n + 0.5)))
end

local function specLabel(st)
	local spec = st and st.spec
	return spec and spec.label or ""
end

-- text is a string, or a list of lines (the first is the title).
local function showTip(owner, text)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local lines = type(text) == "table" and text or { text }
	GameTooltip:SetText(lines[1], 1, 1, 1, 1, true)
	for i = 2, #lines do GameTooltip:AddLine(lines[i], 0.8, 0.8, 0.8, true) end
	GameTooltip:Show()
end

local function hideTip(owner) if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end end

local function blockEnter(b)
	local info = b.info
	if not info then return end

	local title, badge = info.title, info.badge
	GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
	-- A quest shows Blizzard's own quest tooltip (title, description, objectives), then where it starts.
	local id = info.kind == "quest" and info.src.id
	if id then pcall(GameTooltip.SetHyperlink, GameTooltip, string.format("quest:%d:%d", id, ((ns.Quests or {})[id] or {}).lvl or -1)) end
	if GameTooltip:NumLines() == 0 then
		GameTooltip:SetText(info.label)
		if title then GameTooltip:AddDoubleLine(title, badge and colored(badge) or "", 1, 1, 1, 1, 1, 1) end
	end
	for _, line in ipairs(info.lines) do GameTooltip:AddLine(colored(line), 1, 1, 1, true) end
	GameTooltip:Show()
end

-- The user wants the place behind an explicit button, not a click anywhere on the block.
local function showOnMap(button)
	local spot = button:GetParent().info.target
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	ns.CharPage.Waypoint(spot.map, spot.x, spot.y, spot.text)
end

local hovering = false

-- Get Item / Tracking (hover: Untrack) for the spec the page shows; hidden without the tracker store, and for an item
-- in the bags or bank unless it is tracked.
local function updateGet()
	if not getButton then return end

	local tracked = current and ns.Track and ns.Track.Has(current.itemID)
	local t = current and (current.src or NONE).t
	local show = current and ns.Track and (tracked or not (t == "bag" or t == "bank"))
	getButton:SetShown(not not show)
	if not show then return end

	local text = "Get Item"
	if tracked then text = hovering and "Untrack" or "|A:ui-questtracker-tracker-check:14:14|a Tracking" end
	getButton:SetText(text)
end

-- The layout leaves room for the button, so it runs again when the button comes or goes.
local function refreshGet()
	local was = getButton:IsShown()
	updateGet()
	if getButton:IsShown() ~= was then CharDetail.Show(current) end
end

local function getTip()
	if ns.Track.Has(current.itemID) then return "Click to stop tracking." end
	return "Tracks this item: its steps show on the Tracking tab."
end

local function getClick()
	if not (current and ns.Track) then return end

	local id = current.itemID
	if ns.Track.Has(id) then
		ns.Track.Remove(id, ns.Spec.Current())
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
	elseif ns.Track.Add(current) then
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	end
	refreshGet()
	if hovering and getButton:IsShown() then showTip(getButton, getTip()) end
end

local function itemLabel(id)
	local ok, name, link = pcall(C_Item.GetItemInfo, id)
	if not ok or ns.Secret(link) or ns.Secret(name) then return nil end
	return link, name
end

-- Hides the item from every suggestion; the page then moves the selection on.
local function ignoreItem()
	confirm:Hide()
	local row = current
	if not row then return end

	local id = row.itemID
	local link, name = itemLabel(id)
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
	ns.Suggest.Ignore(id, true)
	ns.log("hidden " .. (row.link or link or name or "item " .. id) .. ". Undo in settings.")
	ignoreDone(id)
end

local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local function strataAbove(f)
	local now = f:GetFrameStrata()
	for i, name in ipairs(STRATA) do if name == now then return STRATA[math.min(i + 1, #STRATA)] end end
	return "HIGH"
end

-- The user asked for a confirm step; our own small box (StaticPopup taints), closed by Cancel, another item or the page.
-- The page's layer() sets its strata on every show, which reaches this box too and left it among some 20 HIGH siblings
-- at its own level (could not be clicked, in game 1.0.1); so strata and level are set here, as it opens.
local function ignoreClick(button)
	if not current then return end

	local _, name = itemLabel(current.itemID)
	confirm.text:SetText(string.format("Hide %s from Gear Herald suggestions?", name or "this item"))
	confirm:SetHeight(78)
	confirm:ClearAllPoints()
	confirm:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -4)
	confirm:SetFrameStrata(strataAbove(frame:GetParent()))
	confirm:SetFrameLevel(content:GetFrameLevel() + 20)
	confirm:Show()
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	if ns.Pad then ns.Pad.Push(confirm.layer) end
end

local function buildConfirm(parent)
	local box = CreateFrame("Frame", nil, parent, "NineSlicePanelTemplate")
	box:SetWidth(190)
	box:EnableMouse(true)
	box:Hide()
	if NineSliceUtil then NineSliceUtil.ApplyLayoutByName(box, "TooltipDefaultLayout") end
	local bg = box:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetPoint("TOPLEFT", 3, -3)
	bg:SetPoint("BOTTOMRIGHT", -3, 3)
	bg:SetColorTexture(0, 0, 0, 0.9)
	box.text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	box.text:SetPoint("TOPLEFT", 10, -10)
	box.text:SetPoint("TOPRIGHT", -10, -10)
	box.text:SetJustifyH("LEFT")
	local yes = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
	yes:SetSize(80, 20)
	yes:SetPoint("BOTTOMLEFT", 10, 8)
	yes:SetText("Hide")
	yes:SetScript("OnClick", ignoreItem)
	local no = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
	no:SetSize(80, 20)
	no:SetPoint("BOTTOMRIGHT", -10, 8)
	no:SetText(CANCEL or "Cancel")
	no:SetScript("OnClick", function() box:Hide() end)
	box.layer = {
		owner = box,
		modal = true,
		nodes = function() return { { region = yes, key = "hide" }, { region = no, key = "cancel" } } end,
		first = function(nodes) return nodes[2] end,
		keys = { PAD2 = function() box:Hide() end },
	}
	return box
end

local function makeBlock(i)
	local b = CreateFrame("Frame", nil, content)
	b.index = i
	b:EnableMouse(true)
	b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	b.label:SetPoint("TOPLEFT", 8, -3)
	b.effort = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.effort:SetPoint("TOPRIGHT", -6, -3)
	b.badge = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	b.badge:SetPoint("TOPRIGHT", -6, -TITLE_Y - 2)
	b.title = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.title:SetPoint("TOPLEFT", 8, -TITLE_Y)
	b.title:SetPoint("TOPRIGHT", b.badge, "TOPLEFT", -6, 2)
	b.title:SetJustifyH("LEFT")
	b.title:SetWordWrap(false)
	b.map = CreateFrame("Button", nil, b, "UIPanelButtonTemplate")
	b.map:SetSize(100, 20)
	b.map:SetPoint("BOTTOMLEFT", 6, 4)
	b.map:SetText("Show on map")
	b.map:SetScript("OnClick", showOnMap)
	b.body = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.body:SetJustifyH("LEFT")
	b.body:SetWordWrap(true)
	b.body:SetSpacing(2)
	b:SetScript("OnEnter", blockEnter)
	b:SetScript("OnLeave", hideTip)
	return b
end

-- An effect row's text runs the full width (its amount is part of the sentence); a stat row keeps the value on the right.
local function setWide(s, wide)
	s.label:ClearAllPoints()
	s.label:SetPoint("LEFT", 8, 0)
	if wide then s.label:SetPoint("RIGHT", -8, 0) end
	s.label:SetJustifyH("LEFT")
	s.label:SetWordWrap(not wide)
end

local function makeStat(i)
	local s = CreateFrame("Button", nil, content)
	s:SetHeight(15)
	if i % 2 == 0 then
		local bounce = s:CreateTexture(nil, "BACKGROUND")
		bounce:SetAtlas("ui-character-info-line-bounce")
		bounce:SetAllPoints()
		bounce:SetAlpha(0.3)
	end
	s.label = s:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	s.label:SetPoint("LEFT", 8, 0)
	s.value = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	s.value:SetPoint("RIGHT", -8, 0)
	s:SetScript("OnEnter", function(self) if self.tip then showTip(self, self.tip) end end)
	s:SetScript("OnLeave", hideTip)
	return s
end

local function newText(layer, font, justify, maxLines)
	local fs = content:CreateFontString(nil, layer, font)
	fs:SetJustifyH(justify)
	if maxLines then fs:SetMaxLines(maxLines) end
	return fs
end

function CharDetail.Build(panel, onBack, onIgnore)
	ignoreDone = onIgnore or function() end
	frame = CreateFrame("Frame", nil, panel)
	frame:EnableMouse(true)
	frame:Hide()
	back = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	back:SetSize(70, 22)
	back:SetPoint("TOPLEFT")
	back:SetText(BACK or "Back")
	back:SetScript("OnClick", onBack)
	frame.back = back

	content = CreateFrame("Frame", nil, frame)
	content:SetAllPoints()
	icon = CreateFrame("Button", nil, content)
	icon:SetSize(36, 36)
	local slotArt = icon:CreateTexture(nil, "BACKGROUND")
	slotArt:SetAtlas("UI-Character-Info-GearSlot", true)
	slotArt:SetPoint("CENTER")
	icon.texture = icon:CreateTexture(nil, "ARTWORK")
	icon.texture:SetAllPoints()
	icon.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	icon:SetScript("OnEnter", function(self)
		if not current then return end

		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetHyperlink(current.link or "item:" .. current.itemID)
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", hideTip)
	icon:SetScript("OnClick", function() if current then ns.ItemClick(current.itemID, current.link) end end)
	title = newText("ARTWORK", "GameFontNormalMed3", "CENTER", 2)
	subtitle = newText("ARTWORK", "GameFontHighlightSmall", "CENTER", 1)
	divider = content:CreateTexture(nil, "ARTWORK")
	divider:SetAtlas("UI-Character-Info-ScrollLine", true)
	gain = newText("ARTWORK", "GameFontHighlight", "CENTER", 3)
	whyLabel = newText("ARTWORK", "GameFontNormal", "LEFT", 1)
	whyLabel:SetText("Why it's better")
	gainHover = CreateFrame("Frame", nil, content)
	gainHover:SetAllPoints(gain)
	gainHover:EnableMouse(true)
	gainHover:SetScript("OnEnter", function(self) showTip(self, { "Gain %", CharDetail.GAIN_HELP }) end)
	gainHover:SetScript("OnLeave", hideTip)
	-- The trust label: small grey text on the right of the "Why it's better" row, its reasons on hover.
	trust = CreateFrame("Frame", nil, content)
	trust:SetHeight(14)
	trust:SetPoint("RIGHT", whyLabel, "RIGHT", 0, 0)
	trust:EnableMouse(true)
	trust.text = trust:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	trust.text:SetPoint("RIGHT")
	trust:SetScript("OnEnter", function(self) if self.tip then showTip(self, self.tip) end end)
	trust:SetScript("OnLeave", hideTip)
	for i = 1, STATS + FX_ROWS do stats[i] = makeStat(i) end
	notes = newText("ARTWORK", "GameFontDisableSmall", "LEFT", 3)
	howLabel = newText("ARTWORK", "GameFontNormal", "LEFT", 1)
	howLabel:SetText("How to get it")
	getButton = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
	getButton:SetSize(GET_W, GET_H)
	getButton:SetPoint("BOTTOM")
	getButton:SetMotionScriptsWhileDisabled(true)
	getButton:SetScript("OnClick", getClick)
	getButton:SetScript("OnEnter", function(self)
		hovering = true
		updateGet()
		if current and ns.Track then showTip(self, getTip()) end
	end)
	getButton:SetScript("OnLeave", function(self)
		hovering = false
		hideTip(self)
		updateGet()
	end)
	-- The AH search bar's clear button (auctionhouse-ui-filter-redx), top right beside the icon.
	ignore = CreateFrame("Button", nil, content)
	ignore:SetSize(20, 20)
	ignore:SetPoint("TOPRIGHT")
	ignore:SetNormalAtlas("transmog-icon-hidden")
	ignore:SetHighlightAtlas("transmog-icon-hidden", "ADD")
	ignore:GetHighlightTexture():SetAlpha(0.4)
	ignore:SetScript("OnClick", ignoreClick)
	ignore:SetScript("OnEnter", function(self) showTip(self, "Hide this item from Gear Herald suggestions") end)
	confirm = buildConfirm(content)
	ignore:SetScript("OnLeave", hideTip)
	for i = 1, BLOCKS do blocks[i] = makeBlock(i) end

	helpBox = CreateFrame("Frame", nil, frame)
	helpBox:SetAllPoints()
	helpBox.title = helpBox:CreateFontString(nil, "ARTWORK", "GameFontNormalMed3")
	helpBox.title:SetPoint("TOP")
	helpBox.divider = helpBox:CreateTexture(nil, "ARTWORK")
	helpBox.divider:SetAtlas("UI-Character-Info-ScrollLine", true)
	helpBox.divider:SetPoint("TOP", helpBox.title, "BOTTOM", 0, -4)
	helpBox.body = helpBox:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	helpBox.body:SetJustifyH("LEFT")
	helpBox.body:SetPoint("TOP", helpBox.divider, "BOTTOM", 0, -8)

	empty = frame:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	empty:SetWidth(170)
	empty:SetPoint("CENTER", 0, 30)
	return frame
end

-- Right pane: SkillsFrame's side-pane insets, a 195 column. Collapsed frame: the list area, Back on top, a 300 column.
function CharDetail.Place(host, compact)
	frame:ClearAllPoints()
	-- Collapsed, it fills the list area right under the tabs; 8 px keeps Back and the icon off the tab edge.
	if compact then
		frame:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -8)
		frame:SetPoint("BOTTOMRIGHT", host)
	else
		frame:SetPoint("TOPLEFT", host, "TOPLEFT", 16, -14)
		frame:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -12, 14)
	end
	width = compact and 300 or 195
	back:SetShown(compact)
	icon:ClearAllPoints()
	icon:SetPoint("TOP", 0, compact and -4 or 0)
	for _, fs in ipairs({ title, subtitle, gain, whyLabel, notes, howLabel, helpBox.title, helpBox.body }) do fs:SetWidth(width) end
	for _, s in ipairs(stats) do s:SetWidth(width + 10) end
	for _, b in ipairs(blocks) do
		b:SetWidth(width + 10)
		b.body:SetWidth(width - 6)
	end
end

-- A block without a headline skips its row. The headline row is one body line taller (12 px), so the first block gives up
-- one of its six body lines for it and never grows; the others keep two body lines and grow 12 px.
local function fillBlock(b, info)
	local title, badge, effort, target, index = info.title, info.badge, info.effort, info.target, b.index
	b.info = info
	b.label:SetText(info.label)
	local band = effort and _G[BAND[effort]]
	b.effort:SetText(band and band:WrapTextInColorCode(effort) or effort or "")
	b.title:SetText(title or "")
	b.badge:SetText(title and badge and colored(badge) or "")
	b.map:SetShown(target ~= nil)
	local out = {}
	for i, line in ipairs(info.lines) do out[i] = colored(line) end
	local top, cap = title and TITLE_Y + TITLE_H or BODY_Y, BODY_LINES[index] - ((title and index == 1) and 1 or 0)
	b.body:ClearAllPoints()
	b.body:SetPoint("TOPLEFT", 8, -top)
	b.body:SetMaxLines(cap)
	b.body:SetText(table.concat(out, "\n"))
	b:SetHeight(top + textHeight(b.body, cap) + 5 + (target and 26 or 0))
end

-- Stacks the visible parts top to bottom from their measured heights, then drops source blocks from the end while
-- they reach past the bottom. ponytail: fixed line caps instead of a scroll frame; add a ScrollFrame if real items
-- overflow.
local function layout(statCount, blockCount, hasNotes)
	local y, bottoms = 0, {}
	local function put(region, height, gap)
		y = y + gap
		region:ClearAllPoints()
		region:SetPoint("TOP", content, "TOP", 0, -y)
		region:Show()
		y = y + height
	end

	put(icon, 36, back:IsShown() and 4 or 0)
	put(title, textHeight(title, 2), 6)
	put(subtitle, textHeight(subtitle, 1), 3)
	put(divider, divider:GetHeight(), 4)
	put(gain, textHeight(gain, 3), 8)
	whyLabel:SetShown(statCount > 0)
	trust:SetShown(statCount > 0 and trust.tip ~= nil)
	if statCount > 0 then put(whyLabel, textHeight(whyLabel, 1), 10) end
	for i, s in ipairs(stats) do
		s:SetShown(i <= statCount)
		if i <= statCount then put(s, 15, 2) end
	end
	notes:SetShown(hasNotes)
	if hasNotes then put(notes, textHeight(notes, 3), 4) end
	howLabel:SetShown(blockCount > 0)
	if blockCount > 0 then put(howLabel, textHeight(howLabel, 1), 10) end
	for i, b in ipairs(blocks) do
		b:SetShown(i <= blockCount)
		if i <= blockCount then
			put(b, b:GetHeight(), i == 1 and 2 or 4)
			bottoms[i] = y
		end
	end

	updateGet()
	-- Blocks that would run under the Get Item button are left out.
	local limit = content:GetHeight()
	if not limit or limit <= 0 then limit = 456 end
	if getButton:IsShown() then limit = limit - GET_H - GET_GAP end
	for i = blockCount, 2, -1 do
		if bottoms[i] <= limit then return end
		blocks[i]:Hide()
	end
end

function CharDetail.GainLine(row, why, worn)
	local green = GREEN_FONT_COLOR
	if row.empty then return green:WrapTextInColorCode("New: your " .. ns.CharPage.SlotName(row.slot) .. " slot is empty") end

	local over = why and why.over or { worn[row.slot] }
	local rest = ""
	if over[2] then rest = " over your main and off hand" end
	if over[1] and not over[2] then rest = " over " .. (linkName(over[1].link) or "what you wear") end
	local text = green:WrapTextInColorCode(ns.CharPage.GainText(row))
	local byRoll = ns.Tooltip and ns.Tooltip.ByRoll(ask(ns.Score.ForLink, row.link or "item:" .. row.itemID))
	if byRoll then return text .. " on average" .. rest .. "\n" .. grey(byRoll) end
	return text .. rest
end

local function notesText(row, why, item, st)
	local out, factor = {}, why and why.factor or 1
	if factor < 1 and item and item.sub and st then
		out[#out + 1] = string.format("%s instead of %s counts %d%% less.", subName(item.sub), subName(heaviest(item, st)), math.floor((1 - factor) * 100 + 0.5))
	end
	for _, text in ipairs(CharDetail.FxNotes(row, why)) do out[#out + 1] = text end
	local flags = why and why.notes or NONE
	if flags.random or row.reason == "random" then out[#out + 1] = "Random enchant: scored without its roll." end
	return table.concat(out, " ")
end

function CharDetail.Show(row)
	if row ~= current and confirm then confirm:Hide() end
	current = row
	frame:Show()
	helpBox:Hide()
	empty:Hide()
	content:Show()

	local Score, ctx = ns.Score, ns.Suggest.Context()
	local level, st = ctx.playerLevel or ctx.level, Score.State()
	icon.texture:SetTexture(C_Item.GetItemIconByID(row.itemID))
	ns.CharPage.SetName(title, row.itemID, function() if current == row and content:IsShown() then CharDetail.Show(row) end end)
	local _, _, _, equipLoc = C_Item.GetItemInfoInstant(row.itemID)
	local rl = row.rl or 0
	local req = "Requires level " .. rl
	if row.future then
		req = ORANGE_FONT_COLOR:WrapTextInColorCode("Required level " .. rl)
	elseif rl > level then
		req = RED_FONT_COLOR:WrapTextInColorCode(req)
	end
	subtitle:SetText((equipLoc and _G[equipLoc] or ns.CharPage.SlotName(row.slot)) .. " · " .. req)

	-- Live stats when the client has the item (era items carry stale ones in the data), else the data's own.
	local item = Score.FromLink(row.link or "item:" .. row.itemID) or (ns.Items or NONE)[row.itemID]
	local why = Score.Why and st and item and ask(Score.Why, item, st, row.slot) or nil
	gain:SetText(CharDetail.GainLine(row, why, st and st.worn or NONE))
	gainHover:SetShown(not row.empty)

	trust.tip = nil
	if st and item then
		local specKey, spec = st.specKey, st.spec or NONE
		local using = ns.StatWeights and ns.StatWeights.Using(specKey) or "default"
		local _, fx = ask(Score.Fx, item, st, row.slot)
		local verdict = CharDetail.Trust(row, {
			key = st.class .. "/" .. specKey, spec = spec.label, role = spec.role, level = level, custom = using ~= "default" and using or nil,
			fx = fx, value = ask(Score.Value, item, st, row.slot),
		})
		local label = verdict.label
		trust.text:SetText(label)
		trust:SetWidth(trust.text:GetStringWidth())
		trust.tip = { label, unpack(verdict.lines) }
	end

	local rows = why and why.rows or NONE
	local count = math.min(#rows, STATS)
	for i = 1, count do
		local r, s = rows[i], stats[i]
		local name = STAT[r.key] or r.key
		setWide(s, false)
		s.label:SetText(name)
		s.value:SetText(amountText(r))
		s.value:SetTextColor((r.value > 0 and GREEN_FONT_COLOR or RED_FONT_COLOR):GetRGB())
		s.tip = string.format("%s: %.2f per point for %s at level %d.", name, r.weight or 0, specLabel(st), level)
	end
	local total = count
	for _, r in ipairs(why and why.fx or NONE) do
		if total - count >= FX_ROWS then break end
		if math.abs(r.value) >= FX_MIN then
			total = total + 1
			local s = stats[total]
			setWide(s, true)
			s.label:SetText(colored(CharDetail.FxLine(r)))
			s.value:SetText("")
			s.tip = CharDetail.FxTip(r, { spec = specLabel(st), level = level, capped = why.fxCapped })
		end
	end
	count = total

	local note = notesText(row, why, item, st)
	notes:SetText(note)

	local env, srcs = liveEnv(row, ctx), row.srcs or { row.src }
	local n = math.min(#srcs, BLOCKS - 1)
	for i = 1, n do fillBlock(blocks[i], CharDetail.Source(srcs[i], row, env)) end
	local check = CharDetail.Check(row, env)
	if check then
		n = n + 1
		fillBlock(blocks[n], check)
	end
	layout(count, n, note ~= "")
end

function CharDetail.PadNodes()
	local out = {}
	if not (content and content:IsVisible()) then return out end

	out = { { region = icon, key = "detail:icon" }, { region = getButton, key = "detail:get" }, { region = ignore, key = "detail:ignore" } }
	for i, b in ipairs(blocks) do out[#out + 1] = { region = b.map, key = "detail:map" .. i } end
	return out
end

function CharDetail.Confirm() return confirm end

function CharDetail.Clear(message)
	current = nil
	frame:Show()
	content:Hide()
	helpBox:Hide()
	empty:SetText(message or "")
	empty:Show()
end

function CharDetail.Help(heading, body)
	frame:Show()
	content:Hide()
	empty:Hide()
	helpBox.title:SetText(heading)
	helpBox.body:SetText(body)
	helpBox:Show()
end

for _, event in ipairs({ "EG_TRACK_CHANGED", "EG_SPEC_CHANGED" }) do ns.On(event, function() if current and content and content:IsShown() then refreshGet() end end) end
