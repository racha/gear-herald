-- Gear Herald spec: which ns.Weights spec the character plays. Auto = the classic tree with the most spent ranks (with
-- none, or when the talent API can't be read, the class default); an override is stored in ns.Char().spec.
--   Spec.List(class)    spec keys of a class, in classic talent-tab order.
--   Spec.Points()       { tab1, tab2, tab3 } ranks spent per classic tree, or nil when unreadable.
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
-- Classic tree -> spec where it differs from LIST (Feral is one tree; ranks there mean cat until overridden).
local TABS = { DRUID = { "balance", "feralcat", "resto" } }
-- Before talents: the spec most players level as.
local DEFAULT = { WARRIOR = "arms", PALADIN = "ret", HUNTER = "bm", ROGUE = "combat", PRIEST = "shadow", SHAMAN = "enh", MAGE = "frost", WARLOCK = "affl", DRUID = "feralcat" }

function Spec.List(class) return LIST[class] or {} end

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
			nodes[#nodes + 1] = { x, n }
			lo, hi = math.min(lo, x), math.max(hi, x)
		end
	end
	if hi <= lo then return nil end

	local thirds = { 0, 0, 0 }
	for _, node in ipairs(nodes) do
		local i = math.min(3, math.floor((node[1] - lo) / (hi - lo) * 3) + 1)
		thirds[i] = thirds[i] + node[2]
	end
	return thirds
end

function Spec.Points()
	if not (C_ClassTalents and C_Traits) then return nil end
	local ok, thirds = pcall(read)
	return ok and thirds or nil
end

function Spec.Auto(class)
	local default = DEFAULT[class]
	local thirds = default and Spec.Points()
	if not thirds then return default end

	local tabs, best, most = TABS[class] or LIST[class], nil, 0
	for i, key in ipairs(tabs) do
		if thirds[i] > most then best, most = key, thirds[i] end
	end
	return best or default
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
