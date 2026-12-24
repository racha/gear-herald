-- Gear Herald item tooltip lines: a few lines at the end of Forever's own item tooltip (GameTooltip and
-- ItemRefTooltip only), between blank lines under a grey "Gear Herald" header, through TooltipDataProcessor's post call. Nothing is written on a Blizzard frame.
--   Tooltip.Lines(link, env)  pure: { { left, right?, color }, ... } (colour = a global colour name, read when drawn).
--                             env = { verdict(link), top(slot, n), wornLink(slot), level, ahead?,
--                             specLabel?, slotsFor(link) -> slots, equipLoc, offer?(link) -> ns.AHCache entry, now?,
--                             coins?(copper), fx?(link, slot) -> row, total (the item's largest effect row of Score.Fx and its whole
--                             value), fxText?(row) -> "≈ +0.8 DPS", off?(link) -> OffSpec.ForLink verdict,
--                             ignored?(link) -> hidden by the player, inventory? (what is known of the hovered piece: the slot it is worn
--                             in, false = not worn, true = shown from a slot not known, nil = not known),
--                             lasting?(link, v) -> "good until ~L33" / "good for 12+ levels" / nil (Tips.LastingOf, detailed) }.
--                             Every item the class can wear gets one line: upgrade, New, "-6% vs equipped" or "About the same as
--                             equipped"; a level-gated one adds "at level 27" / "from level 27" within the look-ahead window, also when its
--                             sources are all set to Never (reason "source", Arrows.Counts), as the arrow and the roll label.
--                             Nothing for an empty slot the item adds nothing to (a statless shirt or tabard, gain 0).
--                             A usable one compared with two worn items (verdict other: rings, trinkets, one-handers) names both,
--                             best slot first: "+12% vs Demon Band", then "-8% vs Seal of Sylvanas" or "About the same as ..."
--                             (green from the threshold up, else grey); one line as above when a worn name is missing.
--                             One the player lacks the profession for (verdict reason "skill") gets a grey "Needs Engineering 140".
--                             An unrolled random-suffix link (verdict lo/hi that round apart) reads "-8% to +31% by roll · Neck"
--                             instead, green when the best roll is an upgrade, else grey ("… by roll at level 27", orange or grey).
--                             ahead = the look-ahead pref; above 0 it replaces the 10 levels a level-gated line reaches.
--                             A line under an upgrade, New or level line: "Includes Blazewind Blast (≈ +0.8 DPS)", grey, " est." for an AI
--                             value, when that effect is at least a tenth of the item's value and no AH offer line is there.
--                             A green upgrade, New or green roll-range line then gets env.lasting's text in grey: "Good until ~L33" /
--                             "Good for 12+ levels"; nothing when it gives nil (58+) or env.lasting is missing.
--                             A worn item is the piece in the slot itself (env.inventory, from the tooltip's guid); a second copy
--                             is scored like any other item. Without a guid the links are compared: for a tooltip without a
--                             hyperlink (inventory true), or an item that fits a single slot. One in
--                             Suggest.Ignored (env.ignored) that is not worn gets "Hidden in Gear Herald" in grey and nothing else.
--                             A worn item (paperdoll slots, our slot headers) also gets the enchant lines when env.enchant?(slot)
--                             (Enchant.Best) has one: "Enchant: Minor Agility (+3 Agility)" in green, then in grey how to get it:
--                             "You know it" (env.knows?(spell)), "Enchanting 115 · ask an enchanter", or "<kit> · <first source>"
--                             (names from env.npcs?, env.quests?, env.objects?). Nothing when the current enchant is the best.
--                             A usable item that is an off-spec upgrade or New (env.off) gets one more line after those:
--                             "+12% upgrade · Chest · vs Resto" / "New: fills your empty Neck slot · vs best you own", the
--                             off-spec's label on the right (a roll range when its best roll is an upgrade); nothing for a worse
--                             or same off-spec verdict.
--   Tooltip.ByRoll(v)         pure: "-8% to +31% by roll" for a verdict whose lo and hi round apart, else nil.
--   ns.tipSkip                set by our own UI around a tooltip it fills itself: no line is added then.
local _, ns = ...
local Tooltip = {}
ns.Tooltip = Tooltip

local NONE = {}
-- A level-gated item is only worth a line when it is this close (or as close as the look-ahead setting reaches).
local SOON = 10
-- An effect gets its line when it is at least this share of the item's value.
local FX_SHARE = 0.1

local function whole(n) return math.floor(n + 0.5) end

local function slotWord(slot, equipLoc)
	return (slot == 16 and MAINHANDSLOT) or (slot == 17 and SECONDARYHANDSLOT) or (equipLoc and _G[equipLoc]) or nil
end

local function at(word) return word and " · " .. word or "" end

-- An unrolled random-suffix link: its worst and best roll differ by at least a whole %.
local function ranged(v) return v.hi and whole(v.lo) ~= whole(v.hi) end
local function span(v) return string.format("%+d%% to %+d%% by roll", whole(v.lo), whole(v.hi)) end
function Tooltip.ByRoll(v) return v and ranged(v) and span(v) or nil end

-- An upgrade or "New" line gets the cached AH offer under it: "On the AH: 12g 40s · 3 h ago".
local function withOffer(out, link, env)
	local offer = env.offer and env.offer(link)
	if offer then out[2] = { left = "On the AH: " .. env.coins(offer.price) .. " · " .. ns.Ago(env.now - offer.seen), color = "HIGHLIGHT_FONT_COLOR" } end
	return out
end

local function withFx(out, link, slot, env)
	if out[2] or not (env.fx and env.fxText) then return out end

	local row, total = env.fx(link, slot)
	if not row or not total or math.abs(row.value) < FX_SHARE * math.abs(total) then return out end

	out[2] = { left = "Includes " .. row.label .. " (" .. env.fxText(row) .. ")" .. (row.est and " est." or ""), color = "GRAY_FONT_COLOR" }
	return out
end

local function withLasting(out, link, v, env)
	local text = env.lasting and env.lasting(link, v)
	if type(text) == "string" then out[#out + 1] = { left = (text:gsub("^%l", string.upper)), color = "GRAY_FONT_COLOR" } end
	return out
end

local function wornSlot(link, slots, env)
	for _, slot in ipairs(slots or NONE) do if env.wornLink(slot) == link then return slot end end
end

-- Enchant stats in the data's order, as "+3 Agility, +2 Weapon Damage"; the client's own stat names when it has them.
local ENCHANT_STATS = {
	{ "str", "ITEM_MOD_STRENGTH_SHORT", "Strength" }, { "agi", "ITEM_MOD_AGILITY_SHORT", "Agility" }, { "sta", "ITEM_MOD_STAMINA_SHORT", "Stamina" },
	{ "int", "ITEM_MOD_INTELLECT_SHORT", "Intellect" }, { "spi", "ITEM_MOD_SPIRIT_SHORT", "Spirit" }, { "ap", "ITEM_MOD_ATTACK_POWER_SHORT", "Attack Power" },
	{ "rap", "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", "Ranged Attack Power" }, { "sp", "ITEM_MOD_SPELL_POWER_SHORT", "Spell Power" },
	{ "heal", "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "Healing" }, { "hit", "ITEM_MOD_HIT_RATING_SHORT", "Hit Rating" },
	{ "crit", "ITEM_MOD_CRIT_RATING_SHORT", "Critical Strike Rating" }, { "def", "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "Defense Rating" },
	{ "dodge", "ITEM_MOD_DODGE_RATING_SHORT", "Dodge Rating" }, { "parry", "ITEM_MOD_PARRY_RATING_SHORT", "Parry Rating" },
	{ "block", "ITEM_MOD_BLOCK_RATING_SHORT", "Block Rating" }, { "mp5", "ITEM_MOD_MANA_REGENERATION_SHORT", "Mana per 5 sec." },
	{ "hp5", "ITEM_MOD_HEALTH_REGENERATION_SHORT", "Health per 5 sec." }, { "armor", "ARMOR", "Armor" },
	{ "haste", "ITEM_MOD_HASTE_RATING_SHORT", "Haste Rating" }, { "expertise", "ITEM_MOD_EXPERTISE_RATING_SHORT", "Expertise Rating" },
	{ "blockvalue", "ITEM_MOD_BLOCK_VALUE_SHORT", "Block Value" }, { "sp_fire", nil, "Fire Spell Damage" }, { "sp_frost", nil, "Frost Spell Damage" },
	{ "sp_arcane", nil, "Arcane Spell Damage" }, { "sp_nature", nil, "Nature Spell Damage" }, { "sp_shadow", nil, "Shadow Spell Damage" },
	{ "sp_holy", nil, "Holy Spell Damage" },
}
local PROF = {
	[129] = "First Aid", [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [182] = "Herbalism", [185] = "Cooking",
	[186] = "Mining", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting", [356] = "Fishing", [393] = "Skinning",
}

local function amount(n) return n == math.floor(n) and string.format("+%d", n) or string.format("+%.1f", n) end

local function enchantStats(effect)
	local parts, stats = {}, effect.stats or NONE
	for _, s in ipairs(ENCHANT_STATS) do
		local key, global, word = s[1], s[2], s[3]
		if stats[key] then parts[#parts + 1] = amount(stats[key]) .. " " .. (global and _G[global] or word) end
	end
	if effect.wdmg then parts[#parts + 1] = amount(effect.wdmg) .. " Weapon Damage" end
	return #parts > 0 and " (" .. table.concat(parts, ", ") .. ")" or ""
end

local function sourceText(src, env)
	local t, id = src.t, src.id
	local npc = ((env.npcs or NONE)[id] or NONE).n
	if t == "vendor" then return "sold by " .. (npc or "a vendor") end
	if t == "drop" then return "drops from " .. (npc or "creatures") end
	local quest = t == "quest" and ((env.quests or NONE)[id] or NONE).n
	if t == "quest" then return "quest reward" .. (quest and ": " .. quest or "") end
	if t == "object" then return "found in " .. ((env.objects or NONE)[id] or "a chest") end
	if t == "craft" then return "crafted" .. (PROF[src.prof] and " by " .. PROF[src.prof] or "") .. (src.skill and " " .. src.skill or "") end
	return "world drop"
end

local function howText(way, env)
	if way.spell and env.knows and env.knows(way.spell) then return "You know it" end
	if way.skill then return string.format("Enchanting %d · ask an enchanter", way.skill) end
	return way.n .. " · " .. sourceText((way.src or NONE)[1] or NONE, env)
end

local function withEnchant(out, slot, env)
	local best = env.enchant and env.enchant(slot)
	if not best then return out end

	local way = best.enchant
	out[#out + 1] = { left = "Enchant: " .. way.n:gsub("^Enchant .- %- ", "") .. enchantStats(best.effect), color = "GREEN_FONT_COLOR" }
	out[#out + 1] = { left = howText(way, env), color = "GRAY_FONT_COLOR" }
	return out
end

local function withOff(out, link, equipLoc, env)
	local o = env.off and env.off(link)
	if not (o and o.canUse and o.gain and (not o.empty or o.gain > 0) and (o.empty or o.upgrade or (o.hi or 0) >= ns.Score.THRESHOLD)) then return out end

	local word = slotWord(o.slot, equipLoc)
	local text = o.empty and "New: fills your empty " .. (word or "gear") .. " slot" or ranged(o) and span(o) .. at(word) or string.format("+%d%% upgrade%s", whole(o.gain), at(word))
	out[#out + 1] = { left = text .. " · " .. o.label, right = o.specLabel, color = "GREEN_FONT_COLOR" }
	return out
end

local function usable(v, link, word, env)
	local spec, threshold = env.specLabel, ns.Score.THRESHOLD
	if not v.gain then return {} end

	-- Verdicts without an empty flag: an unworn target slot counts.
	local empty = v.empty
	if empty == nil then empty = v.slot ~= nil and not env.wornLink(v.slot) end
	if empty and v.gain <= 0 then return {} end
	if empty then return withLasting(withFx(withOffer({ { left = "New: fills your empty " .. (word or "gear") .. " slot", right = spec, color = "GREEN_FONT_COLOR" } }, link, env), link, v.slot, env), link, v, env) end
	if ranged(v) and v.hi >= threshold then return withLasting(withFx(withOffer({ { left = span(v) .. at(word), right = spec, color = "GREEN_FONT_COLOR" } }, link, env), link, v.slot, env), link, v, env) end
	if ranged(v) then return withFx({ { left = span(v) .. at(word), right = spec, color = "GRAY_FONT_COLOR" } }, link, v.slot, env) end

	if v.gain >= threshold then return withLasting(withFx(withOffer({ { left = string.format("+%d%% upgrade%s", whole(v.gain), at(word)), right = spec, color = "GREEN_FONT_COLOR" } }, link, env), link, v.slot, env), link, v, env) end
	if v.gain <= -threshold then return withFx({ { left = string.format("%d%% vs equipped%s", whole(v.gain), at(word)), right = spec, color = "GRAY_FONT_COLOR" } }, link, v.slot, env) end
	return withFx({ { left = "About the same as equipped" .. at(word), right = spec, color = "GRAY_FONT_COLOR" } }, link, v.slot, env)
end

local function wornName(slot, env) return (env.wornLink(slot) or ""):match("%[(.+)%]") end

local function versus(gain, name)
	local threshold = ns.Score.THRESHOLD
	if gain >= threshold then return { left = string.format("+%d%% vs %s", whole(gain), name), color = "GREEN_FONT_COLOR" } end
	if gain <= -threshold then return { left = string.format("%d%% vs %s", whole(gain), name), color = "GRAY_FONT_COLOR" } end
	return { left = "About the same as " .. name, color = "GRAY_FONT_COLOR" }
end

-- Runs after withOffer and withFx, which read out[2].
local function withOther(out, v, env)
	local other = v.other
	if not other or not out[1] or v.empty or ranged(v) then return out end

	local name, otherName = wornName(v.slot, env), wornName(other.slot, env)
	if not (name and otherName) then return out end

	out[1].left = versus(v.gain, name).left
	table.insert(out, 2, versus(other.gain, otherName))
	return out
end

function Tooltip.Lines(link, env)
	local v = env.verdict(link)
	if not v then return {} end

	local spec = env.specLabel
	local slots, equipLoc = env.slotsFor(link)
	local slot = env.inventory
	if slot == true or (slot == nil and #(slots or NONE) == 1) then slot = wornSlot(link, slots, env) end
	if slot then
		local out, best = {}, env.top(slot, 1)[1]
		if best then out[1] = { left = "Upgrades available: best +" .. whole(best.gain) .. "%", right = spec, color = "GREEN_FONT_COLOR" } end
		return withEnchant(out, slot, env)
	end
	if env.ignored and env.ignored(link) then return { { left = "Hidden in Gear Herald", color = "GRAY_FONT_COLOR" } } end

	local word = slotWord(v.slot, equipLoc)
	local window = (env.ahead or 0) > 0 and env.ahead or SOON
	local threshold = ns.Score.THRESHOLD
	if not v.canUse then
		local skill = v.reason == "skill" and v.skill
		if skill then return { { left = string.format("Needs %s %d", PROF[skill[1]] or "a profession", skill[2]), color = "GRAY_FONT_COLOR" } } end
		if (v.reason ~= "level" and v.reason ~= "source") or not v.gain or (v.empty and v.gain <= 0) or not v.fromLevel or v.fromLevel - env.level > window then return {} end

		if ranged(v) then return withFx({ { left = string.format("%s at level %d%s", span(v), v.fromLevel, at(word)), right = spec, color = v.hi >= threshold and "ORANGE_FONT_COLOR" or "GRAY_FONT_COLOR" } }, link, v.slot, env) end
		if ns.Arrows.Counts(v) then return withFx({ { left = string.format("+%d%% upgrade at level %d%s", whole(v.gain), v.fromLevel, at(word)), right = spec, color = "ORANGE_FONT_COLOR" } }, link, v.slot, env) end
		if v.gain <= -threshold then return withFx({ { left = string.format("%d%% vs equipped from level %d%s", whole(v.gain), v.fromLevel, at(word)), right = spec, color = "GRAY_FONT_COLOR" } }, link, v.slot, env) end
		if v.gain < threshold then return withFx({ { left = string.format("About the same as equipped from level %d%s", v.fromLevel, at(word)), right = spec, color = "GRAY_FONT_COLOR" } }, link, v.slot, env) end
		return {}
	end
	return withOff(withOther(usable(v, link, word, env), v, env), link, equipLoc, env)
end

---------------------------------------------------------------------------------------------------------------------
-- Hook

local function rgb(name)
	local color = _G[name]
	if color then return color:GetRGB() end
	return 1, 1, 1
end

local function wornLink(slot)
	local link = GetInventoryItemLink("player", slot)
	if type(link) ~= "string" or ns.Secret(link) then return nil end
	return link
end

local function top(slot, n)
	local Suggest = ns.Suggest
	if Suggest.Top then return Suggest.Top(slot, n) end

	local out = {}
	for _, row in ipairs(Suggest.For(slot, Suggest.Context())) do
		if row.slot == slot and #out < n then out[#out + 1] = row end
	end
	return out
end

-- Built once, not per tooltip refresh; cleared when anything it holds changes. now and inventory are set per tooltip.
local cached
local function clear() cached = nil end
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "EG_SPEC_CHANGED", "PLAYER_LEVEL_UP", "EG_PREFS_CHANGED", "EG_ITEMS_LOADED" }) do ns.On(event, clear) end

local function environment()
	if cached then return cached end

	local level, _, class = UnitLevel("player"), UnitClass("player")
	if ns.Secret(level) or ns.Secret(class) then return nil end

	local weights = ns.Weights[class]
	local spec = weights and weights[ns.Spec.Current()]
	local Score = ns.Score
	cached = {
		verdict = Score.ForLink, off = ns.OffSpec and ns.OffSpec.ForLink, top = top, wornLink = wornLink, level = level,
		ahead = ns.db.prefs.ahead, specLabel = spec and spec.label, coins = GetMoneyString,
		offer = function(link)
			local id = tonumber(link:match("item:(%d+)"))
			return id and (ns.AHCache or NONE)[id]
		end,
		ignored = function(link)
			local id = tonumber(link:match("item:(%d+)"))
			return id ~= nil and ns.Suggest.Ignored()[id] == true
		end,
		fxText = ns.CharDetail and ns.CharDetail.FxAmount,
		-- Tips' own per-item cache, shared with the Tips view: one Until on an item's first hover, none after.
		lasting = function(link, v)
			local id = tonumber(link:match("item:(%d+)"))
			if not (ns.Tips and id) then return nil end

			local ok, text = pcall(ns.Tips.LastingOf, { itemID = id, link = link, slot = v.slot, rl = v.rl }, "detailed", true)
			return ok and text or nil
		end,
		enchant = function(slot) return ns.Enchant and ns.Enchant.Best(slot) end, npcs = ns.Npcs, quests = ns.Quests, objects = ns.Objects,
		knows = function(spell)
			local ok, known = pcall(IsPlayerSpell, spell)
			return ok and not ns.Secret(known) and known == true
		end,
		fx = function(link, slot)
			if not Score.Fx then return nil end

			local item, st = Score.FromLink(link), Score.Current()
			if not (item and st) then return nil end

			local _, rows = Score.Fx(item, st, slot)
			return rows and rows[1], Score.Value(item, st, slot)
		end,
		slotsFor = function(link)
			local ok, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, link)
			if not ok or type(equipLoc) ~= "string" or ns.Secret(equipLoc) then return nil end

			local invType = Score.INVTYPE[equipLoc]
			return invType and Score.SlotsFor(invType, class), equipLoc
		end,
	}
	return cached
end

-- The link whose lines a tooltip already holds: a second post call without a clear in between adds nothing.
-- false once cleared, so the hook is set once per tooltip.
local shown = setmetatable({}, { __mode = "k" })

-- env.inventory for a tooltip: its guid against the pieces worn in the link's slots. A bag tooltip may carry a guid and no
-- hyperlink too, so a missing hyperlink says "worn" only when there is no guid, or a worn piece's own can't be read.
local function inventory(data, slots)
	local guid = data.guid
	local unknown = not data.hyperlink or nil
	if ns.Secret(guid) or type(guid) ~= "string" then return unknown end

	local unread = false
	for _, slot in ipairs(slots or NONE) do
		local ok, own = pcall(function()
			local at = ItemLocation:CreateFromEquipmentSlot(slot)
			return C_Item.DoesItemExist(at) and C_Item.GetItemGUID(at)
		end)
		if not ok or ns.Secret(own) then unread = true elseif own == guid then return slot end
	end
	if unread then return unknown end
	return false
end

local function onItem(tooltip, data)
	if InCombatLockdown() then return end
	if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
	if shown[tooltip] == nil then
		tooltip:HookScript("OnTooltipCleared", function() shown[tooltip] = false end)
		shown[tooltip] = false
	end
	if not ns.db or ns.db.prefs.tooltip == false or ns.tipSkip == true then return end
	if type(data) ~= "table" or ns.Secret(data) then return end

	-- A tooltip without a hyperlink (our slot headers, the character slots): the tooltip's own item has the full link.
	local link, id = data.hyperlink, data.id
	if not link and tooltip.GetItem then
		local ok, _, own = pcall(tooltip.GetItem, tooltip)
		if ok and type(own) == "string" and not ns.Secret(own) then link = own end
	end
	if not link and id and not ns.Secret(id) then link = "item:" .. id end
	if type(link) ~= "string" or ns.Secret(link) or shown[tooltip] == link then return end

	local env = environment()
	if not env then return end
	env.now, env.inventory = time(), inventory(data, (env.slotsFor(link)))
	shown[tooltip] = link

	local lines = Tooltip.Lines(link, env)
	if not lines[1] then return end

	-- Our lines grouped: a blank line, a grey "Gear Herald" header, our lines, a blank line, so they read apart from the item's and
	-- from other addons' lines. Grey, not smaller: a smaller font means writing on Blizzard's pooled tooltip lines.
	local dr, dg, db = rgb("DISABLED_FONT_COLOR")
	tooltip:AddLine(" ")
	tooltip:AddLine("Gear Herald", dr, dg, db)
	for _, line in ipairs(lines) do
		local r, g, b = rgb(line.color)
		if line.right then tooltip:AddDoubleLine(line.left, line.right, r, g, b, dr, dg, db) else tooltip:AddLine(line.left, r, g, b) end
	end
	tooltip:AddLine(" ")
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(...)
		local ok, err = pcall(onItem, ...)
		if not ok then ns.debug("tooltip: %s", tostring(err)) end
	end)
end
