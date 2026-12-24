-- Gear Herald off-spec: one optional tooltip line for a second spec (ns.Char().offspec, off by default), judged against
-- that spec's Equipment Manager set or the best gear the player owns, never against what is worn.
--   OffSpec.Key()          the off-spec key; nil when "none", the current spec or not a Spec.List key of the class.
--   OffSpec.Sets()         { { id, name } } of the Equipment Manager sets; {} without C_EquipmentSet or when the client
--                          can't use sets. Every call is pcall'd and secret results are skipped.
--   OffSpec.Baseline(key)  equipped ({ [slot] = Score.FromLink entry }), label: ns.Char().offspecSet's set when it exists,
--                          on "auto" the first set whose name holds the spec's label or key (any case), "vs <set name>";
--                          else the best items worn, carried or banked, "vs best you own".
--   OffSpec.State()        Score.Build for the off-spec at the player's level on that baseline, and its label; cached. Its
--                          capped ratings are the live ones with the worn gear's share swapped for the baseline's.
--   OffSpec.ForLink(link)  Score.Judge of the link against State() plus .label and .specLabel; nil without a key or state.
--                          Cached per link (a partly loaded item is not), cleared with the state on gear, spec, level,
--                          ratings, prefs, weights, skills, loaded items, bags, bank and equipment set changes.
local _, ns = ...
local OffSpec = {}
ns.OffSpec = OffSpec
local Score = ns.Score

local NONE = {}
local LINK_CAP = 300
-- GetItemLocations: -1 missing, 0 empty, 1 ignored (EQUIPMENT_SET_* in Constants.lua); anything higher is a place.
local IGNORED_SLOT = 1
local TWO_HAND, ONE_HAND, OFF_WEAPON = 17, 13, 22

local function player()
	local _, class = UnitClass("player")
	local level = UnitLevel("player")
	if ns.Secret(class) or ns.Secret(level) then return nil end
	return class, level
end

local function char() return ns.db and ns.Char() or NONE end

function OffSpec.Key()
	local key, class = char().offspec, player()
	if not key or key == "none" or key == ns.Spec.Current() then return nil end
	for _, k in ipairs(ns.Spec.List(class)) do if k == key then return key end end
end

-- One pcall'd client call; its first result, nil when it failed or is secret.
local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, value = pcall(fn, ...)
	if ok and not ns.Secret(value) then return value end
end

function OffSpec.Sets()
	local api, out = C_EquipmentSet, {}
	if not api or call(api.CanUseEquipmentSets) ~= true then return out end

	local ids = call(api.GetEquipmentSetIDs)
	for _, id in ipairs(type(ids) == "table" and ids or NONE) do
		local name = not ns.Secret(id) and call(api.GetEquipmentSetInfo, id)
		if type(name) == "string" then out[#out + 1] = { id = id, name = name } end
	end
	return out
end

local function bankLink(itemID)
	if type(itemID) ~= "number" or ns.Secret(itemID) then return nil end
	for _, entry in ipairs(ns.Suggest.Bank()) do if entry.itemID == itemID then return entry.link end end
	return "item:" .. itemID
end

-- A bag location carries the player bit too, so bags are asked first; bank and anything unreadable go to the saved bank.
local function linkAt(location, itemID)
	if type(location) ~= "number" or ns.Secret(location) or location <= IGNORED_SLOT then return nil end

	local ok, at = pcall(EquipmentManager_GetLocationData, location)
	at = ok and type(at) == "table" and at or NONE
	local link
	if at.isBags and not at.isBank then
		link = call((C_Container or NONE).GetContainerItemLink, at.bag, at.slot)
	elseif at.isPlayer and not at.isBank then
		link = call(GetInventoryItemLink, "player", at.slot)
	end
	return type(link) == "string" and link or bankLink(itemID)
end

local function setItems(id)
	local api, out = C_EquipmentSet, {}
	local locations, ids = call(api.GetItemLocations, id), call(api.GetItemIDs, id)
	if type(locations) ~= "table" then return out end

	ids = type(ids) == "table" and ids or NONE
	-- A slot the set ignores keeps what is worn there when the set goes on, so the worn item is its baseline.
	local worn = Score.Equipped()
	for slot = 1, 18 do
		local link = locations[slot] ~= IGNORED_SLOT and linkAt(locations[slot], ids[slot])
		out[slot] = locations[slot] == IGNORED_SLOT and worn[slot] or link and Score.FromLink(link) or nil
	end
	return out
end

local function chosenSet(key, label)
	local want = char().offspecSet or "auto"
	for _, set in ipairs(OffSpec.Sets()) do
		if set.id == want then return set end
		local name = set.name:lower()
		if want == "auto" and (name:find(label:lower(), 1, true) or name:find(key:lower(), 1, true)) then return set end
	end
end

-- Score.Judge's slot rules: entry's inventory type goes in slot, the spec allows it there, and an off hand weapon needs
-- dual wield.
local function fits(entry, slot, st)
	local invType = entry.slot
	if slot == 17 and (invType == ONE_HAND or invType == OFF_WEAPON) and not st.dw then return false end
	for _, s in ipairs(Score.SlotsFor(invType, st.class) or NONE) do
		if s == slot then return Score.Fits(invType, slot, st.spec, st.dw) end
	end
	return false
end

-- The highest-valued unused entry of pool for slot; twoHand true or false keeps only two-handers or only the others.
local function bestFor(slot, pool, st, used, twoHand)
	local best, top
	for _, entry in ipairs(pool) do
		if not used[entry] and (twoHand == nil or (entry.slot == TWO_HAND) == twoHand) and fits(entry, slot, st) then
			local v = Score.Value(entry, st, slot)
			if not top or v > top then best, top = entry, v end
		end
	end
	return best, top or 0
end

-- ponytail: greedy per slot, no full-set optimisation; enough for a baseline.
local function bestOwned(st)
	local Suggest, pool = ns.Suggest, {}
	local ignored = Suggest.Ignored()
	local function add(entry)
		if Score.CanUse(entry, st.class, st.level, st.skills) and not ignored[entry.itemID] then pool[#pool + 1] = entry end
	end
	for slot = 1, 19 do if st.worn[slot] then add(st.worn[slot]) end end
	for _, entry in ipairs(Suggest.Bags()) do add(entry) end
	for _, entry in ipairs(Suggest.Bank()) do add(entry) end

	local out, used = {}, {}
	for _, slot in ipairs({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 18 }) do
		local entry = bestFor(slot, pool, st, used)
		if entry then out[slot], used[entry] = entry, true end
	end
	local th, thValue = bestFor(16, pool, st, used, true)
	local mh, mhValue = bestFor(16, pool, st, used, false)
	if mh then used[mh] = true end
	local oh, ohValue = bestFor(17, pool, st, used)
	if th and thValue >= mhValue + ohValue then out[16] = th else out[16], out[17] = mh, oh end
	return out
end

function OffSpec.Baseline(key)
	local class, level = player()
	local spec = class and (ns.Weights[class] or NONE)[key]
	if not spec then return {}, "vs best you own" end

	local set = chosenSet(key, spec.label)
	if set then return setItems(set.id), "vs " .. set.name end

	local tmp = Score.Build({ class = class, level = level, spec = key, solo = ns.db and ns.db.prefs.solo, equipped = Score.Equipped() })
	return tmp and bestOwned(tmp) or {}, "vs best you own"
end

-- The rating key the items and their enchants give.
local function gearRating(equipped, key)
	local sum = 0
	for _, entry in pairs(equipped) do
		local enchant = ns.Enchant and ns.Enchants and ns.Enchants[ns.Enchant.Of(entry.link)] or NONE
		sum = sum + ((entry.stats or NONE)[key] or 0) + ((enchant.stats or NONE)[key] or 0)
	end
	return sum
end

-- ponytail: a worn set bonus and the current spec's hit talents stay in: the client does not split its rating.
local function totalsOn(equipped, spec, level)
	local _, totals = Score.Caps(spec, level)
	local worn = Score.Equipped()
	for key, live in pairs(totals) do totals[key] = math.max(0, live - gearRating(worn, key)) + gearRating(equipped, key) end
	return totals
end

local state, label, verdicts, count = nil, nil, {}, 0

local function reset() state, label, verdicts, count = nil, nil, {}, 0 end
-- The baseline reads the bags, the bank and the sets, so those reset the state too.
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "EG_SPEC_CHANGED", "PLAYER_LEVEL_UP", "COMBAT_RATING_UPDATE", "EG_PREFS_CHANGED", "EG_WEIGHTS_CHANGED", "SKILL_LINES_CHANGED", "EG_ITEMS_LOADED", "EG_BAGS_CHANGED", "EG_BANK_CHANGED", "EQUIPMENT_SETS_CHANGED" }) do ns.On(event, reset) end

function OffSpec.State()
	if state then return state, label end

	local key = OffSpec.Key()
	local class, level = player()
	if not (key and class) then return nil end

	local equipped, text = OffSpec.Baseline(key)
	state = Score.Build({ class = class, level = level, spec = key, solo = ns.db and ns.db.prefs.solo, equipped = equipped, totals = totalsOn(equipped, ns.Weights[class][key], level) })
	label = text
	return state, label
end

function OffSpec.ForLink(link)
	if type(link) ~= "string" or ns.Secret(link) then return nil end
	if verdicts[link] then return verdicts[link] end

	local st, text = OffSpec.State()
	if not st then return nil end
	local item, loaded = Score.FromLink(link)
	if not item then return nil end

	local v = Score.Judge(item, st)
	v.label, v.specLabel = text, st.spec.label
	if not loaded then return v end
	if count >= LINK_CAP then verdicts, count = {}, 0 end
	verdicts[link], count = v, count + 1
	return v
end
