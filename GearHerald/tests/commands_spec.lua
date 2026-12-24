-- Chat test commands (/gh spec, suggest, equipped, why) and db.lastTest: lua tests/commands_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local zones = { [1436] = { name = "Westfall", cont = 1415 }, [291] = { name = "Deadmines", cont = 1415, inst = true, ent = { 1436, 42, 71 } } }
local items = {
	[2] = { slot = 5, cls = 4, sub = 2, rl = 18, stats = { agi = 10 }, src = { { t = "quest", id = 1, zone = 1436, x = 50, y = 40, lvl = 18 } } },
	[3] = { slot = 5, cls = 4, sub = 2, rl = 19, stats = { agi = 12 }, src = { { t = "drop", id = 9, zone = 291, inst = true, boss = true } } },
}
local W = dofile(here .. "/wow.lua")(here .. "/..", { items = items, zones = zones, zone = 1436, class = "ROGUE", level = 20, points = { 0, 12, 0 } })

local function linkOf(id) return "|cff1eff00|Hitem:" .. id .. "::::|h[Item " .. id .. "]|h|r" end
local function idOf(x) return type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)")) end
local STATS = { { ITEM_MOD_AGILITY_SHORT = 5 }, { ITEM_MOD_AGILITY_SHORT = 10 }, { ITEM_MOD_AGILITY_SHORT = 12 } }
local cached, requested = { [1] = true, [2] = true }, {}
C_Item = {
	GetItemInfoInstant = function(x) return idOf(x), "Armor", "Leather", "INVTYPE_CHEST", 0, 4, 2 end,
	GetItemStats = function(x) return STATS[idOf(x)] end,
	GetItemInfo = function(x)
		local id = idOf(x)
		if cached[id] then return "Item " .. id, linkOf(id), 2, 20, (items[id] or { rl = 10 }).rl end
	end,
	RequestLoadItemDataByID = function(x) requested[#requested + 1] = x end,
}
function GetInventoryItemLink(_, slot) return slot == 5 and linkOf(1) or nil end
W.login()
local db = W.ns.db

local function has(text)
	for _, line in ipairs(W.lines) do if line:find(text, 1, true) then return true end end
	return false
end
local function saved(text)
	for _, line in ipairs(db.lastTest.lines) do if line:find(text, 1, true) then return true end end
	return false
end

-- /gh spec: auto from the middle third, ranks, override.
W.slash("spec")
assert(has("spec: combat (auto combat, override auto)") and has("0 / 12 / 0"))
assert(db.lastTest.cmd == "spec" and #db.lastTest.lines == 2)

-- /gh suggest chest: the cached item prints at once, the other after ITEM_DATA_LOAD_RESULT; both land in lastTest
-- with plain links.
W.slash("suggest chest")
assert(has("chest " .. linkOf(2) .. " +") and has("Easy (1) quest #1 Westfall 50.0, 40.0, req 18"))
assert(not has("[Item 3]") and requested[1] == 3 and has("1 item(s) loading"))
cached[3] = true
W.fire("ITEM_DATA_LOAD_RESULT", 3, true)
assert(has("chest " .. linkOf(3)) and has("dungeon #9 Deadmines (entrance Westfall 42.0, 71.0), req 19"))
assert(db.lastTest.cmd == "suggest chest" and saved("[Item 2] (item:2) +") and saved("[Item 3] (item:3) +"))
assert(not saved("|c"), "lastTest holds plain text")

-- Bad input: no run, lastTest kept.
W.slash("suggest elbow")
assert(has("unknown slot") and db.lastTest.cmd == "suggest chest")
W.slash("suggest all 70")
assert(has("level must be 1-60"))
W.slash("suggest all 22")
assert(db.lastTest.cmd == "suggest all 22" and saved("suggest: ROGUE level 22"))

-- /gh equipped: the worn chest and its value.
W.slash("equipped")
assert(db.lastTest.cmd == "equipped" and saved("chest [Item 1] (item:1) ") and saved("total "))

-- /gh why: a link with spaces in its name survives; breakdown, worn piece, verdict.
W.slash("why " .. linkOf(2):gsub("Item 2", "Item  Two"))
local agiW = W.ns.Score.WeightsFor("ROGUE", "combat", 20).agi
assert(saved("replaces: [Item 1]") and saved(("agi +5 × %g → %+.2f"):format(agiW, 5 * agiW)))
assert(saved("verdict: chest ") and saved("UPGRADE"))
W.slash("why nothing")
assert(has("usage: /gh why"))

-- /gh selftest: addon version, locale and the overlapping addons that are loaded ("none" without C_AddOns answers).
W.slash("selftest")
assert(has("selftest: Gear Herald n/a, locale n/a") and has("selftest: loaded none"))
local LOADED = { Baganator = true, TomTom = true }
C_AddOns = { GetAddOnMetadata = function(name, key) return name == "GearHerald" and key == "Version" and "1.0.1" or nil end, IsAddOnLoaded = function(name) return LOADED[name] == true, true end }
function GetLocale() return "deDE" end
W.slash("selftest")
assert(has("selftest: Gear Herald 1.0.1, locale deDE") and has("selftest: loaded Baganator, TomTom"))
C_AddOns, GetLocale = nil, nil

-- /gh tips opens the Tips view (EG_SHOW_TIPS); /gh tips reset forgets what this character was shown.
function InCombatLockdown() return false end
for _, file in ipairs({ "Track.lua", "Tips.lua" }) do assert(loadfile(here .. "/../" .. file))("GearHerald", W.ns) end
local showTips = 0
W.ns.On("EG_SHOW_TIPS", function() showTips = showTips + 1 end)
W.slash("tips")
assert(showTips == 1, "/gh tips")
W.ns.Char().tips.state["quest:1"], W.ns.Char().tips.level = "gone", 20
W.slash("tips reset")
assert(next(W.ns.Char().tips.state) == nil and W.ns.Char().tips.level == nil and showTips == 1 and has("tips reset"), "/gh tips reset")
W.slash("help")
assert(has("| tips [reset|onboard]"), "help lists it")

-- A damaged lastTest is dropped by the repair pass.
GearHeraldDB = { version = 2, lastTest = "junk" }
assert(W.ns.LoadDB().lastTest == nil)

io.stdout:write("commands_spec: all checks passed\n")
