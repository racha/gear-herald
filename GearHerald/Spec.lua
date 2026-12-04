-- Gear Herald spec: which ns.Weights spec the character plays. Auto = the classic tree with the most spent ranks (with
-- none, or when the talent API can't be read, the class default); an override is stored in ns.Char().spec. A Feral lead
-- is bear when its bear-only ranks outnumber its cat-only ranks, else cat (also when the talent spells can't be read).
--   Spec.List(class)    spec keys of a class, in classic talent-tab order.
--   Spec.Points()       { tab1, tab2, tab3 } ranks spent per classic tree, or nil when unreadable; second value
--                       { [spellID] = ranks } of the middle tree's bought talents whose spell could be read.
--   Spec.Auto(class)    the auto spec.
--   Spec.Current()      the override when it is valid for the class, else Spec.Auto.
--   Spec.Set(key)       key or "auto"; false for an unknown key.
--   EG_SPEC_CHANGED(key) fires when Current() changes (talents, level, override).
local _, ns = ...
local Spec = {}
ns.Spec = Spec

local LIST = {
	WARRIOR = { "arms", "fury", "prot" }, PALADIN = { "holy", "prot", "ret" }, HUNTER = { "bm", "mm", "sv" },
	ROGUE = { "assa", "combat", "sub" }, PRIEST = { "disc", "holy", "shadow" }, SHAMAN = { "ele", "enh", "resto" },
	MAGE = { "arcane", "fire", "frost" }, WARLOCK = { "affl", "demo", "destro" }, DRUID = { "balance", "feralcat", "feralbear", "resto" },
}
-- Classic tree -> spec where it differs from LIST (Feral is one tree; Spec.Auto splits it with FERAL).
local TABS = { DRUID = { "balance", "feralcat", "resto" } }
-- Feral talents only one form uses, by talent spell id (every Forever rank shares the talent's id): 1 bear, -1 cat.
-- Bear: Feral Instinct (Swipe), Thick Hide (armor), Lacerate, Primal Bite (bear-only threat spells), Natural Reaction
-- (dodge, rage on dodge). Cat: Blood Frenzy, Predatory Discipline (Ferocious Bite), Shifting Power (Energy). Talents
-- both forms use count for neither. Source: wowsims-forever proto/druid.proto and sim/druid/talents_feral_combat.go,
-- client Spell.csv and SpellShapeshift.csv, 2026-12-03.
local FERAL = { [16947] = 1, [16929] = 1, [1328617] = 1, [407995] = 1, [417051] = 1, [16958] = -1, [1328613] = -1, [1322605] = -1 }
-- Before talents: the spec most players level as.
local DEFAULT = { WARRIOR = "arms", PALADIN = "ret", HUNTER = "bm", ROGUE = "combat", PRIEST = "shadow", SHAMAN = "enh", MAGE = "frost", WARLOCK = "affl", DRUID = "feralcat" }

function Spec.List(class) return LIST[class] or {} end

local function spellOf(config, node)
	local entry = node.activeEntry and node.activeEntry.entryID
	if not entry or ns.Secret(entry) then return nil end

	local def = (C_Traits.GetEntryInfo(config, entry) or {}).definitionID
	if not def or ns.Secret(def) then return nil end

	local spell = (C_Traits.GetDefinitionInfo(def) or {}).spellID
	if not ns.Secret(spell) and type(spell) == "number" then return spell end
end

-- Forever has no talent tabs: one C_Traits tree per class holds the three classic trees side by side, and neither
-- subTreeID nor group ids tell them apart. So the posX range is cut into thirds, left to right in tab order.
local function read()
	local config = C_ClassTalents.GetActiveConfigID()
	local info = config and C_Traits.GetConfigInfo(config)
	local tree = info and info.treeIDs and info.treeIDs[1]
	if not tree then return nil end

	local nodes, lo, hi = {}, math.huge, -math.huge
	for _, id in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
		local node = C_Traits.GetNodeInfo(config, id)
		local x, n = node and node.posX, node and node.ranksPurchased
		if not ns.Secret(x) and not ns.Secret(n) and type(x) == "number" and type(n) == "number" then
			nodes[#nodes + 1] = { x, n, node }
			lo, hi = math.min(lo, x), math.max(hi, x)
		end
	end
	if hi <= lo then return nil end

	local thirds, spells = { 0, 0, 0 }, {}
	for _, node in ipairs(nodes) do
		local x, n = node[1], node[2]
		local i = math.min(3, math.floor((x - lo) / (hi - lo) * 3) + 1)
		thirds[i] = thirds[i] + n
		if i == 2 and n > 0 then
			local ok, spell = pcall(spellOf, config, node[3])
			if ok and spell then spells[spell] = (spells[spell] or 0) + n end
		end
	end
	return thirds, spells
end

function Spec.Points()
	if not (C_ClassTalents and C_Traits) then return nil end
	local ok, thirds, spells = pcall(read)
	if not ok then return nil end
	return thirds, spells
end

function Spec.Auto(class)
	local default = DEFAULT[class]
	if not default then return end
	local thirds, spells = Spec.Points()
	if not thirds then return default end

	local tabs, best, most = TABS[class] or LIST[class], nil, 0
	for i, key in ipairs(tabs) do
		if thirds[i] > most then best, most = key, thirds[i] end
	end
	if best ~= "feralcat" then return best or default end

	local lead = 0
	for spell, n in pairs(spells) do lead = lead + n * (FERAL[spell] or 0) end
	return lead > 0 and "feralbear" or "feralcat"
end

local function playerClass()
	local _, class = UnitClass("player")
	return class
end

local function valid(class, key)
	for _, k in ipairs(Spec.List(class)) do if k == key then return true end end
	return false
end

function Spec.Current()
	local class, char = playerClass(), ns.Char()
	local override = char and char.spec
	if override and valid(class, override) then return override end
	return Spec.Auto(class)
end

local last

local function check()
	local now = Spec.Current()
	if now == last then return end

	last = now
	ns.Fire("EG_SPEC_CHANGED", now)
end

function Spec.Set(key)
	local char = ns.Char()
	if not char or (key ~= "auto" and not valid(playerClass(), key)) then return false end

	char.spec = key
	check()
	return true
end

for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED", "PLAYER_LEVEL_UP" }) do
	ns.On(event, check)
end
