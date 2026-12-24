-- Looting without hitches: bag events that change no carried gear rebuild nothing: lua tests/perf_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local items = {
	[1] = { slot = 5, cls = 4, sub = 2, rl = 10, stats = { agi = 5 }, src = { { t = "quest", id = 1, lvl = 10 } } },
	[2] = { slot = 5, cls = 4, sub = 2, rl = 15, stats = { agi = 10 }, src = { { t = "quest", id = 2, lvl = 15 } } },
	[3] = { slot = 5, cls = 4, sub = 2, rl = 18, stats = { agi = 15 }, src = { { t = "quest", id = 3, lvl = 18 } } },
	[4] = { slot = 7, cls = 4, sub = 2, rl = 24, stats = { agi = 30 }, src = { { t = "quest", id = 4, lvl = 24 } } },
}
-- Fake client items by link: id, equip location, required level, stats; junk has no equip location.
local LINKS = {
	["|Hitem:1|h"] = { 1, "INVTYPE_CHEST", 10, { ITEM_MOD_AGILITY_SHORT = 5 } },
	["|Hitem:2|h"] = { 2, "INVTYPE_CHEST", 15, { ITEM_MOD_AGILITY_SHORT = 10 } },
	["|Hitem:3|h"] = { 3, "INVTYPE_CHEST", 18, { ITEM_MOD_AGILITY_SHORT = 15 } },
	["|Hitem:4|h"] = { 4, "INVTYPE_LEGS", 24, { ITEM_MOD_AGILITY_SHORT = 30 } },
	["|Hitem:90|h"] = { 90, "", 0, {} },
	["|Hitem:91|h"] = { 91, "", 0, {} },
}
local ticks = {}
local W = dofile(here .. "/wow.lua")(here .. "/..", {
	items = items, class = "ROGUE", level = 20,
	item = {
		GetItemInfoInstant = function(link)
			local f = LINKS[link]
			return f[1], "Armor", "Leather", f[2], 0, f[2] == "" and 15 or 4, 2
		end,
		GetItemStats = function(link) return LINKS[link][4] end,
		GetItemInfo = function(link) local f = LINKS[link] return "name", link, 2, 20, f and f[3] end,
		RequestLoadItemDataByID = function() end,
	},
	timer = { After = function(_, fn) ticks[#ticks + 1] = fn end },
})
local ns = W.ns
local Score, Suggest = ns.Score, ns.Suggest
W.login()

local worn = { [5] = "|Hitem:1|h" }
function GetInventoryItemLink(_, slot) return worn[slot] end
local bag = { "|Hitem:2|h", "|Hitem:90|h", false, "|Hitem:3|h" }
C_Container = { GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end, GetContainerItemLink = function(_, i) return bag[i] or nil end }

local builds, bagsChanged, build = 0, 0, Score.Build
function Score.Build(...)
	builds = builds + 1
	return build(...)
end
ns.On("EG_BAGS_CHANGED", function() bagsChanged = bagsChanged + 1 end)

local function frame()
	local queued = ticks
	ticks = {}
	for _, fn in ipairs(queued) do fn() end
end

-- Settle: the first look records the bags.
W.fire("BAG_UPDATE_DELAYED")
frame()
local all, cur, bags = Suggest.All(), Score.Current(), Suggest.Bags()
local verdict = Score.ForLink("|Hitem:3|h")
assert(verdict and verdict.upgrade and verdict.best, "item 3 is the carried best")
builds, bagsChanged = 0, 0

-- 50 bag events: junk comes and goes, and gear moves between slots.
for n = 1, 50 do
	if n % 3 == 0 then bag[3] = bag[3] and false or "|Hitem:91|h"
	elseif n % 3 == 1 then bag[1], bag[4] = bag[4], bag[1]
	else bag[2] = bag[2] == "|Hitem:90|h" and false or "|Hitem:90|h" end
	W.fire("BAG_UPDATE_DELAYED")
	W.fire("BAG_UPDATE_DELAYED")
	assert(#ticks == 1, "one look per frame")
	frame()
	assert(Suggest.All() == all and Score.Current() == cur and Score.ForLink("|Hitem:3|h") == verdict and Suggest.Bags() == bags)
end
assert(builds == 0 and bagsChanged == 0, ("builds %d, EG_BAGS_CHANGED %d"):format(builds, bagsChanged))

-- New gear: one EG_BAGS_CHANGED, one rebuild across ten calls; the player's state is kept.
bag[#bag + 1] = "|Hitem:4|h"
W.fire("BAG_UPDATE_DELAYED")
frame()
assert(bagsChanged == 1)
local after = Suggest.All()
assert(after ~= all and Score.Current() == cur and Suggest.Bags() ~= bags and #Suggest.Bags() == 3)
local perRebuild = builds
for _ = 1, 10 do assert(Suggest.All() == after and Score.ForLink("|Hitem:3|h")) end
assert(builds == perRebuild, ("%d builds after the rebuild"):format(builds - perRebuild))
assert(Score.ForLink("|Hitem:3|h") ~= verdict, "the verdict reads the new bags")

-- Herald Tips on the full data: one look-ahead scan (16 run, one per frame) and one Until (up to 12 scans in one frame).
local full, zonesFull = {}, {}
assert(loadfile(here .. "/../Data/Items.lua"))("GearHerald", full)
assert(loadfile(here .. "/../Data/Zones.lua"))("GearHerald", zonesFull)
-- Until scores the item from its link: the chest answers as a chest of its own armor type.
local chestItem = {
	GetItemInfoInstant = function(link)
		local id = tonumber(link:match("item:(%d+)"))
		return id, "Armor", "", "INVTYPE_CHEST", 0, 4, full.Items[id].sub
	end,
	GetItemStats = function() return nil end, GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end,
}
local F = dofile(here .. "/wow.lua")(here .. "/..", { items = full.Items, zones = zonesFull.Zones, class = "PALADIN", level = 30, points = { 0, 0, 20 }, item = chestItem })
for _, file in ipairs({ "Track.lua", "Tips.lua" }) do assert(loadfile(here .. "/../" .. file))("GearHerald", F.ns) end
F.login()
local FS = F.ns.Suggest
FS.All()
local aheadCtx, t0, worst = FS.Context(35), os.clock(), 0
for slot = 1, 18 do
	local s0 = os.clock()
	FS.For(slot, aheadCtx)
	worst = math.max(worst, (os.clock() - s0) * 1000)
end
local scans = (os.clock() - t0) * 1000
local chest = FS.For(5, FS.Context(30))[1]
t0 = os.clock()
local lasts = F.ns.Tips.Until(chest, FS.Context(30))
local untilMs = (os.clock() - t0) * 1000
io.stdout:write(string.format("perf_spec: Herald Tips look-ahead: 16 scans %.0f ms (worst one %.0f ms), one Until %.0f ms\n", scans, worst, untilMs))
assert(lasts ~= false and worst < 100 and untilMs < 500, "a frame's job stays small")

io.stdout:write("perf_spec: all checks passed\n")
