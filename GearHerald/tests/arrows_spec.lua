-- Upgrade arrows and outdated slot marks (UI/Arrows.lua), the pure decisions: lua tests/arrows_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."

local W = dofile(here .. "/wow.lua")(here .. "/..", { class = "WARRIOR", level = 30 })
local ns = W.ns
W.login()
-- Frames the overlays create: any capitalised method is a no-op, plain fields are real; points and scripts are kept.
local made = {}
local function frame()
	local f
	f = setmetatable({ points = {}, scripts = {} }, { __index = function(_, k) if k:match("^%u") then return function() return f end end end })
	function f.SetPoint(_, ...) f.points[#f.points + 1] = { ... } end
	function f.SetAllPoints(_, to) f.all = to end
	function f.SetScript(_, name, fn) f.scripts[name] = fn end
	function f.SetSize(_, w, h) f.w, f.h = w, h end
	function f.CreateTexture() return frame() end
	made[#made + 1] = f
	return f
end
function CreateFrame() return frame() end
assert(loadfile(here .. "/../UI/Arrows.lua"))("GearHerald", ns)
local A = ns.Arrows

-- Upgrade: wearable now and an upgrade, or filling an empty slot with something.
assert(A.Upgrade({ canUse = true, upgrade = true, gain = 12 }))
assert(A.Upgrade({ canUse = true, upgrade = false, empty = true, gain = 1 }), "empty slot")
assert(not A.Upgrade({ canUse = true, upgrade = false, empty = true, gain = 0 }), "empty slot, nothing gained")
assert(not A.Upgrade({ canUse = true, upgrade = false, gain = 2 }), "below the threshold")
assert(not A.Upgrade({ canUse = false, reason = "level", fromLevel = 32, upgrade = true, gain = 40 }), "not wearable yet")
assert(not A.Upgrade({ canUse = true, reason = "slot" }), "not gear")
assert(not A.Upgrade(nil) and not A.Upgrade(false))

-- Behind: the worn item's required level against the player's level and the pref.
assert(A.Behind(18, 30, 8) == "12 lv")
assert(A.Behind(22, 30, 8) == "8 lv", "exactly the pref")
assert(A.Behind(23, 30, 8) == nil)
assert(A.Behind(nil, 30, 8) == nil, "unknown rl is never behind")

-- SlotMark: only the worn entry's rl matters (no arrow on Character slots). Stubs replace Top and FromLink.
local top, fromLink = {}, {}
local realTop, realFromLink = ns.Suggest.Top, ns.Score.FromLink
ns.Suggest.Top = function(slot) return top[slot] or {} end
ns.Score.FromLink = function(link) return fromLink[link] end

top[5] = { { itemID = 9, slot = 5, gain = 20 } }
fromLink["item:old"], fromLink["item:new"] = { rl = 12 }, { rl = 29 }
local m = A.SlotMark(5, "item:old", 30, 8)
assert(m.arrow == nil and m.text == "18 lv" and m.color == "RED_FONT_COLOR", "behind only, no arrow even with an upgrade")
assert(A.SlotMark(5, nil, 30, 8) == nil, "empty slot: no mark even with an upgrade")
assert(A.SlotMark(6, nil, 30, 8) == nil, "empty slot, no upgrade")
m = A.SlotMark(6, "item:old", 30, 8)
assert(m.arrow == nil and m.text == "18 lv", "behind only")
assert(A.SlotMark(6, "item:new", 30, 8) == nil, "current item, no upgrade")
assert(A.SlotMark(6, "item:unknown", 30, 8) == nil, "uncached worn item")
-- A known rl is remembered per link; an unknown one is asked again.
fromLink["item:old"] = nil
assert(A.SlotMark(6, "item:old", 30, 8).text == "18 lv", "rl cached per link")
fromLink["item:unknown"] = { rl = 10 }
assert(A.SlotMark(6, "item:unknown", 30, 8).text == "20 lv", "unknown rl not cached")
ns.Suggest.Top, ns.Score.FromLink = realTop, realFromLink

-- QuestPick: the single best upgrade; a level-gated one inside the look-ahead wins with its level.
local now = function(gain) return { canUse = true, upgrade = true, gain = gain } end
local later = function(gain, from) return { canUse = false, reason = "level", upgrade = true, fromLevel = from, gain = gain } end
local pick, soon = A.QuestPick({ now(5), now(14), now(9) }, 30, 0)
assert(pick == 2 and soon == nil, "best of three")
pick = A.QuestPick({ false, { canUse = true, upgrade = false, gain = 1 }, { canUse = true, reason = "slot" } }, 30, 0)
assert(pick == nil, "no upgrade among the choices")
pick, soon = A.QuestPick({ now(5), later(30, 33) }, 30, 0)
assert(pick == 2 and soon == 33, "look-ahead wins with its level (default window 10)")
pick, soon = A.QuestPick({ now(5), later(30, 41) }, 30, 0)
assert(pick == 1 and soon == nil, "past the 10-level window")
pick, soon = A.QuestPick({ now(5), later(30, 33) }, 30, 2)
assert(pick == 1 and soon == nil, "prefs.ahead 2 replaces the 10")
pick, soon = A.QuestPick({ later(30, 32), now(5) }, 30, 2)
assert(pick == 1 and soon == 32, "inside prefs.ahead")
pick, soon = A.QuestPick({ later(10, 32), now(10) }, 30, 0)
assert(pick == 2 and soon == nil, "a tie goes to the one wearable now")
pick = A.QuestPick({ { canUse = false, reason = "class", gain = 50, upgrade = true } }, 30, 0)
assert(pick == nil, "a class the player can't wear")

-- AHVerdict: element data is an index into the browse results.
local results = {
	{ itemKey = { itemID = 100, itemLevel = 20, itemSuffix = 0 } },
	{ itemKey = { itemID = 200, itemLevel = 20, itemSuffix = 14308 } },
	{ itemKey = { itemID = 300, itemLevel = 20 } },
}
local SUFFIX_LINK = "|Hitem:200::::::::30:::1:1:12741|h[Glimmering Flamberge of the Bear]|h"
local verdicts = { [100] = now(8), [300] = { canUse = true, upgrade = false, gain = 1 }, [SUFFIX_LINK] = now(9) }
local asked, keys = {}, {}
local function verdictFor(id)
	asked[#asked + 1] = id
	return verdicts[id]
end
local function linkFor(key)
	keys[#keys + 1] = key
	return key.itemSuffix == 14308 and SUFFIX_LINK or nil
end
assert(A.Upgrade(A.AHVerdict(1, results, verdictFor, linkFor)), "upgrade row")
assert(A.Upgrade(A.AHVerdict(2, results, verdictFor, linkFor)), "random suffix row, judged from its own link")
assert(keys[1] == results[2].itemKey and asked[2] == SUFFIX_LINK, "the suffix row asks with the row's link, not the base itemID")
local v = A.AHVerdict(3, results, verdictFor, linkFor)
assert(v and not A.Upgrade(v), "no suffix field, not an upgrade")
assert(A.AHVerdict(4, results, verdictFor, linkFor) == nil, "past the results")
assert(A.AHVerdict({ index = 1 }, results, verdictFor, linkFor) == nil, "table element data")
assert(A.AHVerdict(nil, results, verdictFor, linkFor) == nil)
assert(#asked == 3 and asked[1] == 100 and asked[3] == 300, "one verdict per row")
assert(#keys == 1, "base rows never ask for a link")
results[2].itemKey.itemSuffix = 14321
assert(A.AHVerdict(2, results, verdictFor, linkFor) == nil and #asked == 3, "a suffix row without a link: nothing, never the base item")
assert(A.AHVerdict(2, results, verdictFor) == nil, "no link reader")
results[2].itemKey.itemSuffix = 14308
verdicts[100] = nil
assert(A.AHVerdict(1, results, verdictFor, linkFor) == nil, "unknown or uncached item")
verdicts[100] = now(8)

-- Bank buttons: the Refresh hook goes on Camelot's mixin and marks character bank buttons only.
local hooks = {}
function hooksecurefunc(owner, method, fn) hooks[#hooks + 1] = { owner = owner, method = method, fn = fn } end
Enum = { BankType = { Character = 0, Account = 2 } }
CamelotBankPanelItemButtonMixin = { Refresh = function() end }
PaperDollItemSlotButton_Update = function() end
C_Container.GetContainerItemLink = function(tab, slot) return tab == 6 and slot == 1 and "|Hitem:5|h" or nil end
C_Item.GetItemInfo = function(link) return "Name", link end
ns.Score.ForLink = function() return { canUse = true, upgrade = true, gain = 12 } end
W.fire("PLAYER_LOGIN")
local bankHook
for _, h in ipairs(hooks) do if h.owner == CamelotBankPanelItemButtonMixin and h.method == "Refresh" then bankHook = h.fn end end
assert(bankHook, "Refresh of the Camelot bank button is hooked")
local function button(kind, tab, slot) return { GetBankType = function() return kind end, GetBankTabID = function() return tab end, GetContainerSlotID = function() return slot end } end
local mine = button(Enum.BankType.Character, 6, 1)
bankHook(mine)
local shown
for _, f in ipairs(made) do if f.group == "bank" then shown = f end end
assert(shown and shown.want == true and shown.button == mine, "an upgrade in the character bank gets an arrow")
local madeBefore = #made
bankHook(button(Enum.BankType.Account, 6, 1))
assert(shown.want == true, "another button's overlay is untouched")
bankHook(button(Enum.BankType.Character, 6, 2))
assert(#made == madeBefore, "an empty slot makes no overlay")
local again = button(Enum.BankType.Account, 15, 1)
bankHook(again)
assert(#made == madeBefore, "the warband bank is never marked")
-- A pooled button that comes back as empty hides what it carried.
C_Container.GetContainerItemLink = function() return nil end
bankHook(mine)
assert(shown.want == false, "an empty slot hides the arrow it carried")

-- Character slots: the "N lv" mark only with prefs.slotBehind on (nil reads as off).
local slotHook
for _, h in ipairs(hooks) do if h.owner == "PaperDollItemSlotButton_Update" then slotHook = h.method end end
local realLink, realFrom = GetInventoryItemLink, ns.Score.FromLink
GetInventoryItemLink = function() return "item:old" end
ns.Score.FromLink = function() return { rl = 12 } end
local slotButton = { GetID = function() return 5 end, GetFrameLevel = function() return 3 end }
local function slotOverlay()
	for _, f in ipairs(made) do if f.group == "character" and f.button == slotButton then return f end end
end
slotHook(slotButton)
assert(slotOverlay() == nil, "off by default: no mark")
ns.db.prefs.slotBehind = true
slotHook(slotButton)
assert(slotOverlay() and slotOverlay().want == true, "on: 18 lv behind gets its mark")
ns.db.prefs.slotBehind = false
slotHook(slotButton)
assert(slotOverlay().want == false, "off again: the mark hides")
ns.db.prefs.slotBehind = nil
GetInventoryItemLink, ns.Score.FromLink = realLink, realFrom

-- AHMark: the gain in small green numbers instead of an arrow; "New" for an empty slot; "+99%" at most.
-- ARIALN 10 (NumberFont_Shadow_Tiny) at about 4.6 px a digit, 4.8 for "+" and 7.2 for "%": "+100%" is about 26 px, over
-- the 22 px between the price cell and the icon; "+99%" is about 21.
local function arialn10(text)
	local w = 0
	for c in text:gmatch(".") do w = w + (c == "%" and 7.2 or c == "+" and 4.8 or c:match("%d") and 4.6 or 6.5) end
	return w
end
assert(arialn10("+100%") > 22 and arialn10("+99%") <= 22, "the ceiling is needed and fits")
ns.AHGainText = function(r) return r.empty and "New" or string.format("+%d%%", math.floor(r.gain + 0.5)) end
local mark = A.AHMark(now(12.4))
assert(mark.text == "+12%" and mark.color == "GREEN_FONT_COLOR" and mark.arrow == nil and mark.font == "NumberFont_Shadow_Tiny", "gain text, no arrow")
assert(A.AHMark(now(140)).text == "+99%" and A.AHMark(now(99.4)).text == "+99%", "ceiling")
assert(A.AHMark({ canUse = true, upgrade = false, empty = true, gain = 3 }).text == "New", "empty slot")
assert(A.AHMark({ canUse = true, upgrade = false, gain = 2 }) == nil and A.AHMark(nil) == nil, "no mark below the threshold")
assert(arialn10(A.AHMark(now(500)).text) <= 22, "the widest text fits")

-- AH browse poll: a suffix row is judged from Blizzard's sample link, and its gain sits left of the row's icon.
local judged = {}
ns.Score.ForLink = function(link)
	judged[#judged + 1] = link
	return link == SUFFIX_LINK and { canUse = true, upgrade = true, gain = 9 } or nil
end
C_AuctionHouse = {
	GetBrowseResults = function() return results end,
	GetItemKeySampleLink = function(key) return key.itemSuffix == 14308 and SUFFIX_LINK or nil end,
	GetItemKeyInfo = function() return {} end,
}
local function row(index, icon)
	return { cells = { {}, { Icon = icon } }, GetElementData = function() return index end, IsVisible = function() return true end, GetFrameLevel = function() return 3 end }
end
local icon = {}
local suffixRow, baseRow = row(2, icon), row(3, {})
local box = { GetView = function() return true end, ForEachFrame = function(_, fn) fn(suffixRow) fn(baseRow) end }
AuctionHouseFrame = { BrowseResultsFrame = { ItemList = { IsVisible = function() return true end, ScrollBox = box } } }
W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
made[1].scripts.OnUpdate(made[1], 1)
local ah
for _, f in ipairs(made) do if f.group == "ah" and f.button == suffixRow then ah = f end end
assert(judged[1] == SUFFIX_LINK, "the suffix row is scored from its sample link")
assert(ah and ah.want == true and ah.all == icon, "the suffix upgrade row gets an overlay on its icon")
local textAt = ah.points[#ah.points]
assert(textAt[1] == "RIGHT" and textAt[2] == ah and textAt[3] == "LEFT" and textAt[4] == -2 and textAt[5] == 0, "the AH gain's right edge sits 2 px left of the icon, centred")

-- Level follow: on the 0.1 s tick, not every frame, and not at all while no overlay is wanted.
local levelReads = 0
function suffixRow.GetFrameLevel()
	levelReads = levelReads + 1
	return 3
end
local onUpdate = made[1].scripts.OnUpdate
onUpdate(made[1], 0.01)
assert(levelReads == 0, "no follow between ticks")
onUpdate(made[1], 0.1)
assert(levelReads == 1, "the tick follows the wanted overlay")
ns.db.prefs.arrows = false
ns.Fire("EG_PREFS_CHANGED")
ns.db.prefs.arrows = nil
assert(ah.want == false)
AuctionHouseFrame = nil
onUpdate(made[1], 0.1)
assert(levelReads == 1, "nothing wanted: no follow")

-- Place: three corners (bottom right holds the stack count) and two sizes; anything else reads as bottom left, normal.
local function place(corner, size) return table.concat({ tostring((A.Place(corner, size))), select(2, A.Place(corner, size)) }, " ") end
assert(place("TOPLEFT", "normal") == "TOPLEFT 20 22" and place("TOPRIGHT", "small") == "TOPRIGHT 14 15" and place("BOTTOMLEFT", "small") == "BOTTOMLEFT 14 15")
assert(place("BOTTOMRIGHT", "huge") == "BOTTOMLEFT 20 22" and place(nil, nil) == "BOTTOMLEFT 20 22", "unknown values: the defaults")

-- A prefs change moves the overlays already made, wanted or not.
local function at(o) return o.arrow.points[#o.arrow.points][1] .. " " .. o.arrow.w .. "x" .. o.arrow.h end
assert(at(ah) == "BOTTOMLEFT 20x22", "the default corner: bottom left")
ns.db.prefs.arrowCorner, ns.db.prefs.arrowSize = "TOPRIGHT", "small"
ns.Fire("EG_PREFS_CHANGED")
assert(at(ah) == "TOPRIGHT 14x15", at(ah))
ns.db.prefs.arrowCorner, ns.db.prefs.arrowSize = "BOTTOMLEFT", "normal"
ns.Fire("EG_PREFS_CHANGED")

-- IsUpgrade: true or false once cached, nil while the item loads.
C_Item.GetItemInfo = function(link) if link ~= "item:loading" then return "Name", link end end
ns.Score.ForLink = function(link) return link == "item:up" and now(12) or { canUse = true, upgrade = false, gain = 1 } end
assert(A.IsUpgrade("item:up") == true and A.IsUpgrade("item:side") == false and A.IsUpgrade("item:loading") == nil)

-- Mark: another addon's button gets our overlay for an upgrade only, never while arrows are off; OnRefresh runs after a
-- refresh and when arrows turn off, and one failing listener does not stop the next.
local theirs = { GetFrameLevel = function() return 3 end }
A.Mark("bagnon", theirs, "item:up")
local mine
for _, f in ipairs(made) do if f.button == theirs then mine = f end end
assert(mine and mine.want == true and mine.group == "bagnon", "an upgrade on another addon's button")
A.Mark("bagnon", theirs, "item:side")
assert(mine.want == false, "not an upgrade: hidden")
local refreshed = 0
A.OnRefresh(function() error("boom") end)
A.OnRefresh(function() refreshed = refreshed + 1 end)
ns.db.prefs.arrows = false
A.Mark("bagnon", theirs, "item:up")
assert(mine.want == false, "arrows off: no mark")
ns.Fire("EG_PREFS_CHANGED")
assert(refreshed == 1, "arrows off: other addons redraw")
ns.db.prefs.arrows = nil
ns.Fire("EG_PREFS_CHANGED")
slotButton.IsVisible = function() return false end
onUpdate(made[1], 0.1)
assert(refreshed == 2, "the refresh after a change")

io.stdout:write("arrows_spec: all checks passed\n")
