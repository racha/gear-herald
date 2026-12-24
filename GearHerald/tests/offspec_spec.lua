-- OffSpec.lua: the off-spec key, Equipment Manager sets, the set or best-owned baseline, the cached verdicts and their
-- resets, and a client without C_EquipmentSet: lua tests/offspec_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", { class = "SHAMAN", level = 30 })
local ns = W.ns
assert(loadfile(here .. "/../OffSpec.lua"))("GearHerald", ns)
W.login()
local OffSpec, Suggest = ns.OffSpec, ns.Suggest

-- Fake client items by link: item id, equip location, class/subclass, stats. Required level 20.
local LINKS = {
	["item:10"] = { 10, "INVTYPE_CHEST", 4, 2, 5 }, ["item:11"] = { 11, "INVTYPE_CHEST", 4, 2, 15 }, ["item:12"] = { 12, "INVTYPE_CHEST", 4, 2, 2 },
	["item:13"] = { 13, "INVTYPE_CHEST", 4, 2, 30 },
	["item:20"] = { 20, "INVTYPE_FINGER", 4, 0, 4 }, ["item:21:5"] = { 21, "INVTYPE_FINGER", 4, 0, 8 }, ["item:22"] = { 22, "INVTYPE_FINGER", 4, 0, 6 },
	["item:30:7"] = { 30, "INVTYPE_LEGS", 4, 2, 7 }, ["item:30"] = { 30, "INVTYPE_LEGS", 4, 2, 7 }, ["item:31"] = { 31, "INVTYPE_LEGS", 4, 2, 3 },
	["item:40"] = { 40, "INVTYPE_WEAPON", 2, 4, 3 }, ["item:41"] = { 41, "INVTYPE_SHIELD", 4, 6, 3 }, ["item:42"] = { 42, "INVTYPE_2HWEAPON", 2, 10, 10 },
	["item:43"] = { 43, "INVTYPE_2HWEAPON", 2, 10, 4 }, ["item:50"] = { 50, "INVTYPE_SHOULDER", 4, 2, 1 },
}
C_Item = {
	GetItemInfoInstant = function(link)
		local f = LINKS[link]
		return f[1], "Armor", "Leather", f[2], 0, f[3], f[4]
	end,
	GetItemStats = function(link) return { ITEM_MOD_INTELLECT_SHORT = LINKS[link][5] } end,
	GetItemInfo = function(link) return "name", link, 2, 25, 20 end,
}
local worn = { [5] = "item:10", [11] = "item:20", [16] = "item:40" }
local bag = { "item:11", "item:21:5", "item:22", "item:42", "item:41", "item:12" }
function GetInventoryItemLink(_, slot) return worn[slot] end
C_Container = { GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end, GetContainerItemLink = function(b, i) return b == 0 and bag[i] or nil end }
ns.Char().bank = { "item:30:7" }

-- The client's location packing (Constants.lua) and EquipmentManager_GetLocationData (Shared/EquipmentManager.lua) on
-- Lua 5.1 arithmetic: a bag location carries the player bit too.
ITEM_INVENTORY_LOCATION_PLAYER, ITEM_INVENTORY_LOCATION_BAGS, ITEM_INVENTORY_LOCATION_BANK = 0x00100000, 0x00200000, 0x00400000
ITEM_INVENTORY_BAG_BIT_OFFSET, ITEM_INVENTORY_BANK_BAG_OFFSET = 8, 5
bit = {
	band = function(a, b) return math.floor(a / b) % 2 == 1 and b or 0 end,
	rshift = function(a, n) return math.floor(a / 2 ^ n) end,
	lshift = function(a, n) return a * 2 ^ n end,
}
function EquipmentManager_GetLocationData(location)
	local data = {}
	if location < 0 then return data end
	data.isPlayer = bit.band(location, ITEM_INVENTORY_LOCATION_PLAYER) ~= 0
	data.isBank = bit.band(location, ITEM_INVENTORY_LOCATION_BANK) ~= 0
	data.isBags = bit.band(location, ITEM_INVENTORY_LOCATION_BAGS) ~= 0
	data.slot = location
	if data.isPlayer then data.slot = data.slot - ITEM_INVENTORY_LOCATION_PLAYER elseif data.isBank then data.slot = data.slot - ITEM_INVENTORY_LOCATION_BANK end
	if data.isBags then
		data.slot = data.slot - ITEM_INVENTORY_LOCATION_BAGS
		data.bag = bit.rshift(data.slot, ITEM_INVENTORY_BAG_BIT_OFFSET)
		data.slot = data.slot - bit.lshift(data.bag, ITEM_INVENTORY_BAG_BIT_OFFSET)
		if data.isBank then data.bag = data.bag + ITEM_INVENTORY_BANK_BAG_OFFSET end
	end
	return data
end
local function onPlayer(slot) return ITEM_INVENTORY_LOCATION_PLAYER + slot end
local function inBag(b, slot) return ITEM_INVENTORY_LOCATION_PLAYER + ITEM_INVENTORY_LOCATION_BAGS + b * 256 + slot end
local BANK = ITEM_INVENTORY_LOCATION_BANK + 40

-- Set 7 "Resto heals": chest worn, ring in bag 0 slot 2 (its bag link, not item:<id>), legs in the bank (saved), legs 31 in the bank (not saved);
-- head missing (-1), neck empty (0), shoulder ignored (1). Set 3 "Tank" holds nothing.
local sets = { { 3, "Tank" }, { 7, "Resto heals" } }
local locations = { [7] = { [5] = onPlayer(5), [11] = inBag(0, 2), [7] = BANK, [8] = BANK, [1] = -1, [2] = 0, [3] = 1 }, [3] = {} }
local itemIDs = { [7] = { [5] = 10, [11] = 21, [7] = 30, [8] = 31, [1] = 99 }, [3] = {} }
local canUse = true
local api = {
	CanUseEquipmentSets = function() return canUse end,
	GetEquipmentSetIDs = function()
		local out = {}
		for i, s in ipairs(sets) do out[i] = s[1] end
		return out
	end,
	GetEquipmentSetInfo = function(id) for _, s in ipairs(sets) do if s[1] == id then return s[2], 1, id, false, 0, 0, 0, 0, 0 end end end,
	GetItemLocations = function(id) return locations[id] end,
	GetItemIDs = function(id) return itemIDs[id] end,
}
C_EquipmentSet = api

local char = ns.Char()
local function ids(equipped)
	local out = {}
	for slot = 1, 19 do if equipped[slot] then out[#out + 1] = slot .. "=" .. equipped[slot].itemID end end
	return table.concat(out, " ")
end
local function choose(offspec, set)
	char.offspec, char.offspecSet = offspec, set
	ns.Fire("EG_PREFS_CHANGED")
end

-- 1: Key is nil for "none", the current spec (Enhancement, the class default) and a key the class lacks.
assert(ns.Spec.Current() == "enh")
for _, key in ipairs({ "none", "enh", "arms" }) do
	choose(key, "auto")
	assert(OffSpec.Key() == nil and OffSpec.ForLink("item:11") == nil, key)
end
choose("resto", "auto")
assert(OffSpec.Key() == "resto")

-- Sets: id and name per set; none when the client can't use them, a call fails or a name is secret.
local s = OffSpec.Sets()
assert(#s == 2 and s[1].id == 3 and s[1].name == "Tank" and s[2].id == 7 and s[2].name == "Resto heals")
canUse = false
assert(#OffSpec.Sets() == 0, "CanUseEquipmentSets false")
canUse = true
api.GetEquipmentSetIDs = function() error("boom") end
assert(#OffSpec.Sets() == 0, "a failing call")
api.GetEquipmentSetIDs = function() return { 3, 7 } end
issecretvalue = function(v) return v == "Tank" end
assert(#OffSpec.Sets() == 1 and OffSpec.Sets()[1].id == 7, "a secret name is skipped")
issecretvalue = nil

-- 2: a chosen set: worn, bag and bank locations resolve to their links (the bank by the saved snapshot, else item:<id>);
-- missing, empty and ignored slots stay empty.
choose("resto", 7)
local equipped, label = OffSpec.Baseline("resto")
assert(ids(equipped) == "5=10 7=30 8=31 11=21" and label == "vs Resto heals", ids(equipped) .. " / " .. label)
assert(equipped[5].link == "item:10" and equipped[11].link == "item:21:5" and equipped[7].link == "item:30:7" and equipped[8].link == "item:31")
-- An ignored slot keeps the worn item: shoulder 50 worn makes it the baseline there.
worn[3] = "item:50"
assert(ids(OffSpec.Baseline("resto")) == "3=50 5=10 7=30 8=31 11=21", "ignored slot keeps the worn item")
worn[3] = nil
choose("resto", 3)
equipped, label = OffSpec.Baseline("resto")
assert(next(equipped) == nil and label == "vs Tank", "an empty set")

-- 3: Auto takes the first set whose name holds the spec key or label, any case; with none, the best you own.
choose("resto", "auto")
assert(select(2, OffSpec.Baseline("resto")) == "vs Resto heals")
sets[2][2] = "My RESTORATION gear"
assert(select(2, OffSpec.Baseline("resto")) == "vs My RESTORATION gear", "the label matches too")
sets[2][2] = "Healing"
assert(select(2, OffSpec.Baseline("resto")) == "vs best you own", "no name matches")
choose("resto", 99)
assert(select(2, OffSpec.Baseline("resto")) == "vs best you own", "a deleted set")
sets[2][2] = "Resto heals"

-- 4: best owned: worn, carried and banked items; the best chest from the bags, two different rings (the best two), the
-- bank legs, a two-hander over a weaker main hand + shield pair; an ignored item is skipped; a weaker two-hander loses.
choose("resto", "owned")
equipped, label = OffSpec.Baseline("resto")
assert(ids(equipped) == "5=11 7=30 11=21 12=22 16=42" and label == "vs best you own", ids(equipped))
Suggest.Ignore(22, true)
assert(ids(OffSpec.Baseline("resto")) == "5=11 7=30 11=21 12=20 16=42", "ignored ring skipped: " .. ids(OffSpec.Baseline("resto")))
Suggest.Ignore(22, false)
bag[4] = "item:43"
W.fire("BAG_UPDATE_DELAYED")
assert(ids(OffSpec.Baseline("resto")) == "5=11 7=30 11=21 12=22 16=40 17=41", "MH + shield beat a weaker 2H: " .. ids(OffSpec.Baseline("resto")))
bag[4] = "item:42"
W.fire("BAG_UPDATE_DELAYED")

-- 5: ForLink against the set: a better chest is an upgrade, a worse one is not; the label and the spec label come along.
choose("resto", 7)
local v = OffSpec.ForLink("item:11")
assert(v.canUse and v.upgrade and v.slot == 5 and v.gain > 0 and v.label == "vs Resto heals" and v.specLabel == "Restoration")
v = OffSpec.ForLink("item:12")
assert(v.canUse and not v.upgrade and v.gain < 0)
assert(OffSpec.ForLink("item:10").gain == 0, "the set's own item: no gain")

-- 6: cached per link until the sets change; the state goes with bag changes too.
v = OffSpec.ForLink("item:11")
assert(OffSpec.ForLink("item:11") == v, "cached")
locations[7][5], itemIDs[7][5] = inBag(0, 1), 11
assert(OffSpec.ForLink("item:11") == v, "still cached until the event")
W.fire("EQUIPMENT_SETS_CHANGED")
v = OffSpec.ForLink("item:11")
assert(v.gain == 0 and not v.upgrade, "EQUIPMENT_SETS_CHANGED: judged against the new set item")
choose("resto", "owned")
local st = OffSpec.State()
assert(OffSpec.State() == st and st.worn[5].itemID == 11)
bag[#bag + 1] = "item:13"
W.fire("BAG_UPDATE_DELAYED")
assert(OffSpec.State() ~= st and OffSpec.State().worn[5].itemID == 13, "EG_BAGS_CHANGED: a new baseline")
table.remove(bag)
W.fire("BAG_UPDATE_DELAYED")

-- Best owned skips what the character's professions do not allow (item 13 needs Engineering 185).
ns.Items[13] = { skill = { 202, 185 } }
bag[#bag + 1] = "item:13"
W.fire("BAG_UPDATE_DELAYED")
assert(OffSpec.State().worn[5].itemID == 11, "no Engineering: not the baseline")
C_SkillInfo = { GetSkillLineInfoByID = function(id) return id == 202 and { rank = 185 } or nil end }
W.fire("SKILL_LINES_CHANGED")
assert(OffSpec.State().worn[5].itemID == 13, "Engineering 185")
ns.Items[13] = nil
table.remove(bag)
W.fire("BAG_UPDATE_DELAYED")

-- The hit total is the baseline's: 60 live = 40 on the worn chest (10) + 20 from elsewhere; the off-spec's chest (11) has 5.
local statsOf, HIT = C_Item.GetItemStats, { ["item:10"] = 40, ["item:11"] = 5 }
C_Item.GetItemStats = function(link)
	local stats = statsOf(link)
	stats.ITEM_MOD_HIT_RATING_SHORT = HIT[link]
	return stats
end
GetCombatRating = function(index) return (index == 6 or index == 8) and 60 or 0 end
choose("resto", "owned")
assert(OffSpec.State().worn[5].itemID == 11 and OffSpec.State().totals.hit == 25, OffSpec.State().totals.hit)
GetCombatRating, C_Item.GetItemStats = nil, statsOf

-- 7: no C_EquipmentSet (nor the location helper): no sets, the best you own, no error even with a set id chosen.
C_EquipmentSet, EquipmentManager_GetLocationData = nil, nil
choose("resto", 7)
assert(#OffSpec.Sets() == 0)
equipped, label = OffSpec.Baseline("resto")
assert(ids(equipped) == "5=11 7=30 11=21 12=22 16=42" and label == "vs best you own", ids(equipped))
v = OffSpec.ForLink("item:13")
assert(v.upgrade and v.label == "vs best you own")
assert(not W.said("an error in"), "no listener error")

io.stdout:write("offspec_spec: all checks passed\n")
