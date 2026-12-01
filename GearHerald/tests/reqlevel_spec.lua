-- Score.ReqLevel: rl, else the lowest quest level, else il - 5; gates Suggest and FromLink: lua tests/reqlevel_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local zones = { [1451] = { name = "Silithus", cont = 1414 } }
local items = {
	[200] = { slot = 5, cls = 4, sub = 2, il = 30, rl = 25, stats = { agi = 5 }, src = { { t = "vendor", zone = 1451 } } },
	-- A Silithus quest reward: rl 0, the quest gates it at 55.
	[201] = { slot = 5, cls = 4, sub = 2, il = 60, rl = 0, stats = { agi = 40 }, src = { { t = "quest", id = 1, zone = 1451, lvl = 55 } } },
	[202] = { slot = 5, cls = 4, sub = 2, il = 40, rl = 0, stats = {}, src = { { t = "quest", lvl = 30 }, { t = "drop" }, { t = "quest", lvl = 24 } } },
	[203] = { slot = 5, cls = 4, sub = 2, il = 40, rl = 0, stats = {} },
}
local W = dofile(here .. "/wow.lua")(here .. "/..", { items = items, zones = zones, class = "ROGUE", level = 25 })
local Score, Suggest = W.ns.Score, W.ns.Suggest
W.login()

assert(Score.ReqLevel(items[200]) == 25)
assert(Score.ReqLevel(items[201]) == 55)
assert(Score.ReqLevel(items[202]) == 24, "lowest quest level wins")
assert(Score.ReqLevel(items[203]) == 35, "il - 5 without level data")
assert(Score.ReqLevel({ il = 3 }) == 0 and Score.ReqLevel({ rl = 70 }) == 60 and Score.ReqLevel({}) == 0)
-- E9: rl 1 is no level either; the quest gates it, else il - 5.
assert(Score.ReqLevel({ rl = 1, il = 20, src = { { t = "quest", lvl = 14 } } }) == 14 and Score.ReqLevel({ rl = 1, il = 20 }) == 15)
assert(Score.ReqLevel({ rl = 2, il = 20, src = { { t = "quest", lvl = 14 } } }) == 2)
assert(not Score.CanUse(items[201], "ROGUE", 25) and Score.CanUse(items[201], "ROGUE", 55))

local function ctx(level)
	return { class = "ROGUE", spec = "combat", level = level, playerLevel = level, faction = "Horde", zone = 1451, cont = 1414, money = 1e6, prefs = { src = {}, maxEffort = 5 }, equipped = {}, bags = {} }
end
local function has(rows, id)
	for _, r in ipairs(rows) do if r.itemID == id then return r end end
end
assert(not has(Suggest.For(5, ctx(25)), 201), "hidden at 25")
local row = assert(has(Suggest.For(5, ctx(55)), 201), "shown at 55")
assert(row.rl == 55, "the row shows the effective level")

-- FromLink: a known quest reward takes the effective level; an unknown item falls back to the client's level data.
C_Item = {
	GetItemInfoInstant = function(link) return tonumber(link:match("item:(%d+)")), "Armor", "Leather", "INVTYPE_CHEST", 0, 4, 2 end,
	GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 5 } end,
	GetItemInfo = function() return "name", "link", 2, 40, 0 end,
}
assert(Score.FromLink("|Hitem:201|h").rl == 55)
assert(Score.FromLink("|Hitem:999|h").rl == 35)

-- Real data: no rl-0 item of item level 50+ should be wearable much below level 30. 19979 is the fishing contest
-- trinket, whose quest really is open from level 1; items with their own rl > 0 are taken as the data says.
local EXPECTED_LOW = { [19979] = true }
local ns = {}
assert(loadfile(here .. "/../Data/Items.lua"))("GearHerald", ns)
local quest, fallback, low = 0, 0, {}
for id, it in pairs(ns.Items) do
	if (it.rl or 0) == 0 then
		local q
		for _, s in ipairs(it.src or {}) do if s.t == "quest" then q = true end end
		if q then quest = quest + 1 else fallback = fallback + 1 end
	end
	if (it.rl or 0) == 0 and (it.il or 0) >= 50 and Score.ReqLevel(it) < 30 and not EXPECTED_LOW[id] then low[#low + 1] = id end
end
if os.getenv("REQLEVEL_REPORT") then io.stderr:write(string.format("rl 0: %d quest level, %d il fallback; il 50+ below 30: %d", quest, fallback, #low) .. "\n") end
assert(#low == 0, "il 50+ items below level 30: " .. table.concat(low, ",", 1, math.min(#low, 10)))
