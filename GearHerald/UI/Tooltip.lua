-- Gear Herald item tooltip lines: one or two lines at the end of Forever's own item tooltip (GameTooltip and
-- ItemRefTooltip only), through TooltipDataProcessor's post call. Nothing is written on a Blizzard frame.
--   Tooltip.Lines(link, env)  pure: { { left, right?, color }, ... } (colour = a global colour name, read when drawn).
--                             env = { verdict(link), top(slot, n), wornLink(slot), level, ahead?,
--                             specLabel?, slotsFor(link) -> slots, equipLoc, offer?(link) -> ns.AHCache entry, now?,
--                             coins?(copper), fx?(link, slot) -> row, total (the item's largest effect row of Score.Fx and its whole
--                             value), fxText?(row) -> "≈ +0.8 DPS", off?(link) -> OffSpec.ForLink verdict }.
--                             Every item the class can wear gets one line: upgrade, New, "-6% vs equipped" or "About the same as
--                             equipped"; a level-gated one adds "at level 27" / "from level 27" within the look-ahead window.
--                             One the player lacks the profession for (verdict reason "skill") gets a grey "Needs Engineering 140".
--                             ahead = the look-ahead pref; above 0 it replaces the 10 levels a level-gated line reaches.
--                             A line under an upgrade, New or level line: "Includes Blazewind Blast (≈ +0.8 DPS)", grey, " est." for an AI
--                             value, when that effect is at least a tenth of the item's value and no AH offer line is there.
--                             A worn item (paperdoll slots, our slot headers) also gets the enchant lines when env.enchant?(slot)
--                             (Enchant.Best) has one: "Enchant: Minor Agility (+3 Agility)" in green, then in grey how to get it:
--                             "You know it" (env.knows?(spell)), "Enchanting 115 · ask an enchanter", or "<kit> · <first source>"
--                             (names from env.npcs?, env.quests?, env.objects?). Nothing when the current enchant is the best.
--                             A usable item that is an off-spec upgrade or New (env.off) gets one more line after those:
--                             "+12% upgrade · Chest · vs Resto" / "New: fills your empty Neck slot · vs best you own", the
--                             off-spec's label on the right; nothing for a worse or same off-spec verdict.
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
	if not (o and o.canUse and o.gain and (o.empty or o.upgrade)) then return out end

	local word = slotWord(o.slot, equipLoc)
	local text = o.empty and "New: fills your empty " .. (word or "gear") .. " slot" or string.format("+%d%% upgrade%s", whole(o.gain), at(word))
	out[#out + 1] = { left = text .. " · " .. o.label, right = o.specLabel, color = "GREEN_FONT_COLOR" }
	return out
end

local function usable(v, link, word, env)
	local spec, threshold = env.specLabel, ns.Score.THRESHOLD
	if not v.gain then return {} end

	-- Verdicts without an empty flag: an unworn target slot counts.
	local empty = v.empty
	if empty == nil then empty = v.slot ~= nil and not env.wornLink(v.slot) end
	if empty then return withFx(withOffer({ { left = "New: fills your empty " .. (word or "gear") .. " slot", right = spec, color = "GREEN_FONT_COLOR" } }, link, env), link, v.slot, env) end

	if v.gain >= threshold then return withFx(withOffer({ { left = string.format("+%d%% upgrade%s", whole(v.gain), at(word)), right = spec, color = "GREEN_FONT_COLOR" } }, link, env), link, v.slot, env) end
	if v.gain <= -threshold then return withFx({ { left = string.format("%d%% vs equipped%s", whole(v.gain), at(word)), right = spec, color = "GRAY_FONT_COLOR" } }, link, v.slot, env) end
	return withFx({ { left = "About the same as equipped" .. at(word), right = spec, color = "GRAY_FONT_COLOR" } }, link, v.slot, env)
end

function Tooltip.Lines(link, env)
	local v = env.verdict(link)
	if not v then return {} end

	local spec = env.specLabel
	local slots, equipLoc = env.slotsFor(link)
	local slot = wornSlot(link, slots, env)
	if slot then
		local out, best = {}, env.top(slot, 1)[1]
		if best then out[1] = { left = "Upgrades available: best +" .. whole(best.gain) .. "%", right = spec, color = "GREEN_FONT_COLOR" } end
		return withEnchant(out, slot, env)
	end

	local word = slotWord(v.slot, equipLoc)
	local window = (env.ahead or 0) > 0 and env.ahead or SOON
	local threshold = ns.Score.THRESHOLD
	if not v.canUse then
		local skill = v.reason == "skill" and v.skill
		if skill then return { { left = string.format("Needs %s %d", PROF[skill[1]] or "a profession", skill[2]), color = "GRAY_FONT_COLOR" } } end
		if v.reason ~= "level" or not v.gain or not v.fromLevel or v.fromLevel - env.level > window then return {} end

		if v.upgrade then return withFx({ { left = string.format("+%d%% upgrade at level %d%s", whole(v.gain), v.fromLevel, at(word)), right = spec, color = "ORANGE_FONT_COLOR" } }, link, v.slot, env) end
		if v.gain <= -threshold then return withFx({ { left = string.format("%d%% vs equipped from level %d%s", whole(v.gain), v.fromLevel, at(word)), right = spec, color = "GRAY_FONT_COLOR" } }, link, v.slot, env) end
		if v.gain < threshold then return withFx({ { left = string.format("About the same as equipped from level %d%s", v.fromLevel, at(word)), right = spec, color = "GRAY_FONT_COLOR" } }, link, v.slot, env) end
		return {}
	end
	return withOff(usable(v, link, word, env), link, equipLoc, env)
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

-- Built once, not per tooltip refresh; cleared when anything it holds changes. now is set per tooltip.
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
		fxText = ns.CharDetail and ns.CharDetail.FxAmount,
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

local function onItem(tooltip, data)
	if InCombatLockdown() then return end
	if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
	if shown[tooltip] == nil then
		tooltip:HookScript("OnTooltipCleared", function() shown[tooltip] = false end)
		shown[tooltip] = false
	end
	if not ns.db or ns.db.prefs.tooltip == false or ns.tipSkip == true then return end
	if type(data) ~= "table" or ns.Secret(data) then return end

	-- Inventory tooltips (our slot headers, the character slots) carry no hyperlink; the tooltip's own item has the full one.
	local link, id = data.hyperlink, data.id
	if not link and tooltip.GetItem then
		local ok, _, own = pcall(tooltip.GetItem, tooltip)
		if ok and type(own) == "string" and not ns.Secret(own) then link = own end
	end
	if not link and id and not ns.Secret(id) then link = "item:" .. id end
	if type(link) ~= "string" or ns.Secret(link) or shown[tooltip] == link then return end

	local env = environment()
	if not env then return end
	env.now = time()
	shown[tooltip] = link

	local dr, dg, db = rgb("DISABLED_FONT_COLOR")
	for _, line in ipairs(Tooltip.Lines(link, env)) do
		local r, g, b = rgb(line.color)
		if line.right then tooltip:AddDoubleLine(line.left, line.right, r, g, b, dr, dg, db) else tooltip:AddLine(line.left, r, g, b) end
	end
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(...)
		local ok, err = pcall(onItem, ...)
		if not ok then ns.debug("tooltip: %s", tostring(err)) end
	end)
end
