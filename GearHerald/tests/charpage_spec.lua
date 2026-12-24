-- Character page model and list: slot order, upgrades capped per slot, ring/trinket pairs, behind threshold, empty and
-- two-hand slots, counts, list elements with a collapsed slot; on fake frames the toast click events (EG_SHOW_TRACKED,
-- EG_SHOW_SLOT) with the window shown and closed, the tracked check on upgrade rows, the tabs and the Only this zone checkbox, Waypoint opening the map, and the pad strip (R1/L1, glyphs, legend and cursor fades).
-- lua tests/charpage_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", {})
assert(loadfile(here .. "/../UI/CharPage.lua"))("GearHerald", W.ns)
W.login()
local CharPage = W.ns.CharPage
local Model, Elements = CharPage.Model, CharPage.Elements
local ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }

-- A fake Suggest.Top: the rows given per slot; records which slots were asked and with which n.
local function topper(bySlot)
	local asked = {}
	return function(slot, n)
		asked[slot] = n
		return bySlot[slot] or {}
	end, asked
end

local function item(rl, invType, id) return { itemID = id or rl, link = "|cff[Item " .. rl .. "]|r", slot = invType or 1, rl = rl } end

-- Every slot worn at the player's level, a one-hander in the main hand: nothing behind.
local function current(level)
	local worn = {}
	for slot = 1, 19 do worn[slot] = item(level, slot == 16 and 13 or 1, 100 + slot) end
	return worn
end

local function at(m, slot)
	for _, d in ipairs(m.slots) do if d.slot == slot then return d end end
end

local ctx = { playerLevel = 30, level = 30, prefs = { perSlot = 3 } }

-- Paperdoll order without shirt and tabard; each slot keeps its own rows in order, capped at perSlot; rows landing on
-- the other ring are dropped; pairs point at each other.
local worn = current(30)
local chest = {}
for i = 1, 8 do chest[i] = { itemID = i, slot = 5, gain = 20 - i } end
local ring = { { itemID = 50, slot = 12, gain = 9 }, { itemID = 51, slot = 11, gain = 4 } }
local top, asked = topper({ [5] = chest, [11] = ring, [12] = ring })
local m = Model(ctx, worn, 8, top)
assert(#m.slots == #ORDER, "17 slots")
for i, slot in ipairs(ORDER) do assert(m.slots[i].slot == slot and asked[slot] == 3, "order and n " .. slot) end
assert(asked[4] == nil and asked[19] == nil, "shirt and tabard never asked")
local c = at(m, 5)
assert(#c.upgrades == 3 and c.upgrades[1].itemID == 1 and c.upgrades[3].itemID == 3, "top perSlot in order")
assert(c.worn == worn[5] and c.behind == nil and c.twoHand == false and c.pair == nil)
assert(at(m, 11).upgrades[1].itemID == 51 and #at(m, 11).upgrades == 1 and at(m, 12).upgrades[1].itemID == 50 and #at(m, 12).upgrades == 1, "rings split")
assert(at(m, 11).pair == 12 and at(m, 12).pair == 11 and at(m, 13).pair == 14 and at(m, 14).pair == 13, "pairs")
assert(#at(m, 1).upgrades == 0)
assert(m.upgrades == 3 and m.lagging == 0)

-- perSlot from the prefs: 1 keeps one row; the db prefs are read when ctx has none.
m = Model({ playerLevel = 30, prefs = { perSlot = 1 } }, worn, 8, top)
assert(#at(m, 5).upgrades == 1 and asked[5] == 1, "perSlot 1")
W.ns.db.prefs.perSlot = 5
m = Model({ playerLevel = 30 }, worn, 8, top)
assert(#at(m, 5).upgrades == 5, "db perSlot 5")
W.ns.db.prefs.perSlot = nil
m = Model({ playerLevel = 30 }, worn, 8, top)
assert(#at(m, 5).upgrades == 3, "default 3")

-- Behind: 7 levels is not, 8 is; an empty slot counts as behind but has no level count.
worn = current(30)
worn[1] = item(23, 1)
worn[3] = item(22, 3)
worn[9] = item(10, 9)
worn[6] = nil
m = Model(ctx, worn, 8, (topper({})))
assert(at(m, 1).behind == nil, "7 behind: no")
assert(at(m, 3).behind == 8 and at(m, 9).behind == 20, "8 and 20 behind")
assert(at(m, 6).worn == nil and at(m, 6).behind == nil)
assert(m.upgrades == 0 and m.lagging == 3)

-- Off hand with a two-hander: flagged, never asked, not counted even when empty; with a one-hander it is a normal slot.
worn = current(30)
worn[16], worn[17] = item(30, 17), nil
top, asked = topper({ [17] = { { itemID = 9, slot = 17, gain = 5 } } })
m = Model(ctx, worn, 8, top)
assert(at(m, 17).twoHand == true and #at(m, 17).upgrades == 0 and asked[17] == nil, "2H: off hand skipped")
assert(m.upgrades == 0 and m.lagging == 0)
worn[16] = item(30, 13)
m = Model(ctx, worn, 8, top)
assert(at(m, 17).twoHand == false and at(m, 17).upgrades[1].itemID == 9 and m.upgrades == 1 and m.lagging == 1)

-- Without Suggest.Top the model falls back to Suggest.For(slot, ctx).
local savedTop, savedFor = W.ns.Suggest.Top, W.ns.Suggest.For
W.ns.Suggest.Top = nil
W.ns.Suggest.For = function(slot, given) return slot == 7 and given == ctx and { { itemID = 70, slot = 7, gain = 6 } } or {} end
m = Model(ctx, current(30), 8)
assert(at(m, 7).upgrades[1].itemID == 70, "Suggest.For fallback")
W.ns.Suggest.Top, W.ns.Suggest.For = savedTop, savedFor

-- List elements: a header per slot, then its rows unless the slot is collapsed.
top = topper({ [5] = chest, [1] = { { itemID = 60, slot = 1, gain = 4 } } })
m = Model(ctx, current(30), 8, top)
local e = Elements(m, {})
assert(#e == 17 + 3 + 1, "17 headers + 4 rows")
assert(e[1].slot == at(m, 1) and e[2].row.itemID == 60 and e[2].slot == 1 and e[3].slot == at(m, 2), "head then its row")
e = Elements(m, { [5] = true })
assert(#e == 17 + 1, "chest rows hidden")
for _, el in ipairs(e) do assert(not (el.row and el.slot == 5), "no chest row") end
local chestAt
for i, el in ipairs(e) do if el.slot == at(m, 5) then chestAt = i end end
assert(e[chestAt + 1].slot == at(m, 9), "header after chest is wrist")
-- The Herald Tips row: first while there are tips, gone at none.
e = Elements(m, {}, { 3, 1 })
assert(#e == 21 + 1 and e[1].tips[1] == 3 and e[1].tips[2] == 1 and e[2].slot == at(m, 1), "Herald Tips row first")
assert(#Elements(m, {}, { 0, 0 }) == 21 and not Elements(m, {}, { 0, 0 })[1].tips, "no tips: no row")

-- Settings list: "Show upgrades ahead" right after "Upgrades per slot"; Off, +1 level, +N levels.
assert(loadfile(here .. "/../UI/CharSettings.lua"))("GearHerald", W.ns)
local rows = W.ns.CharSettings.ROWS
local per
for i, r in ipairs(rows) do if r.key == "perSlot" then per = i end end
local ahead = rows[per + 1]
assert(ahead.key == "ahead" and ahead.label == "Show upgrades ahead" and ahead.min == 0 and ahead.max == 5 and ahead.default == 0)
assert(ahead.value(0) == "Off" and ahead.value(1) == "+1 level" and ahead.value(3) == "+3 levels" and ahead.value(5) == "+5 levels")
assert(ahead.help == "Also list upgrades you can wear up to this many levels above you.")
local auto
for _, r in ipairs(rows) do if r.key == "ahAuto" then auto = r end end
assert(auto.kind == "check" and auto.label == "Scan when the Auction House opens" and auto.help == "Runs the Upgrades scan each time you open the AH, at most every 15 minutes.")
-- Ignored items: one row after it; opened, one Restore row per hidden item (lowest id first) and Restore all; closed or
-- with nothing hidden, only the row itself.
local function shape(list)
	local out = {}
	for i, r in ipairs(list) do out[i] = r.kind .. (r.itemID and ":" .. r.itemID or "") end
	return table.concat(out, " ")
end
local ignoredAt
for i, r in ipairs(rows) do if r.kind == "ignored" then ignoredAt = i end end
assert(rows[ignoredAt - 1] == auto and rows[ignoredAt].label == "Ignored items", "ignored row after the AH scan check")
local Rows = W.ns.CharSettings.Rows
assert(#Rows({ [7] = true }, false) == #rows and #Rows({}, true) == #rows, "closed or empty: the rows alone")
local opened = Rows({ [30] = true, [7] = true }, true)
assert(#opened == #rows + 3, "two restore rows and Restore all")
assert(shape({ opened[ignoredAt + 1], opened[ignoredAt + 2], opened[ignoredAt + 3] }) == "restore:7 restore:30 restoreAll", shape(opened))
assert(opened[ignoredAt + 4] == rows[ignoredAt + 1], "the rest follows unchanged")
-- Herald Tips first; its "When to tip" rows hidden while the mode is Off; no Auction House trigger.
assert(rows[1].label == "Herald Tips" and rows[2].key == "tips" and rows[2].default == "casual", "Herald Tips section on top")
local whenRows, off = 0, Rows({}, false, true)
for _, r in ipairs(rows) do
	if r.tipsOn then whenRows = whenRows + 1 end
	assert(r.key ~= "tipOnAH", "no AH trigger row")
end
assert(whenRows == 11 and #off == #rows - 11, "the four kinds, Dismissed tips, When to tip (a section and five triggers): hidden while Off")
for _, r in ipairs(off) do assert(not r.tipsOn, "no trigger row while Off") end

-- AH badge: a row whose best or any other source is a cached AH offer.
local offer = { t = "ah", cost = 5, seen = 1 }
assert(CharPage.Offer({ src = offer, srcs = { offer } }) == offer, "best source")
assert(CharPage.Offer({ src = { t = "quest" }, srcs = { { t = "quest" }, offer } }) == offer, "a later source")
assert(CharPage.Offer({ src = offer }) == offer, "no srcs list")
assert(CharPage.Offer({ src = { t = "drop" }, srcs = { { t = "drop" } } }) == nil)

-- AH footer: never scanned (with and without bind-on-equip upgrades), scanned, older than 12 h.
local function up(id, t, more, slot) return { itemID = id, slot = slot or 5, gain = 10, src = { t = t }, srcs = { { t = t }, more } } end
top = topper({ [5] = { up(1, "ah"), up(2, "drop", offer), up(3, "bag") }, [1] = { up(4, "drop", nil, 1) } })
m = Model(ctx, current(30), 8, top)
local function bindOf(id) return (id == 4 or id == 3) and 2 or 1 end
local now = 100000
local text, stale = CharPage.AHStatus(m, nil, now, function() return 1 end)
assert(text == "Auction House: not scanned yet. Visit an auctioneer and press Scan on the Upgrades tab." and stale == false, text)
text = CharPage.AHStatus(m, nil, now, bindOf)
assert(text == "Auction House: not scanned yet. 1 of your upgrades can be bought there: visit an auctioneer and press Scan on the Upgrades tab.", text)
text, stale = CharPage.AHStatus(m, now - 3 * 3600, now, bindOf)
assert(text == "Auction House: scanned 3 h ago · 2 upgrades listed" and stale == false, text)
text, stale = CharPage.AHStatus(m, now - 13 * 3600, now, bindOf)
assert(text == "Auction House: scanned 13 h ago · 2 upgrades listed · scan again" and stale == true, text)
m = Model(ctx, current(30), 8, topper({ [1] = { up(4, "ah", nil, 1) } }))
assert(CharPage.AHStatus(m, now - 60, now, bindOf) == "Auction House: scanned 1 min ago · 1 upgrade listed")

-- Waypoint place text: coordinates, else the instance entrance.
W.ns.Zones = { [1436] = { name = "Westfall" }, [36] = { name = "The Deadmines", inst = true, min = 18, max = 23, ent = { 1436, 42.5, 71.7 } } }
assert(CharPage.Where({ zone = 1436, x = 56.3, y = 47.5 }) == "Westfall 56.3, 47.5")
assert(CharPage.Where({ zone = 36 }) == "The Deadmines · entrance Westfall 42.5, 71.7")
local map, x, y = CharPage.Target({ zone = 36 })
assert(map == 1436 and x == 42.5 and y == 71.7)

-- Pad B on the page: popup over confirm over the compact Back over leaving settings/tracked, else the press passes.
local PadBack = CharPage.PadBack
assert(PadBack({ popup = true, confirm = true, compactDetail = true, settings = true }) == "popup")
assert(PadBack({ confirm = true, compactDetail = true, tracked = true }) == "confirm")
assert(PadBack({ compactDetail = true, settings = true }) == "back")
assert(PadBack({ settings = true }) == "upgrades" and PadBack({ tracked = true }) == "upgrades")
assert(PadBack({}) == "pass")
assert(PadBack({ tips = true, settings = true }) == "back" and PadBack({ confirm = true, tips = true }) == "confirm", "Tips view: back to the list")

-- Pad steps in settings: a stepper clamps at both ends, a cycle wraps both ways; no frames yet, no nodes.
local PadStep, stepper, cycle = W.ns.CharSettings.PadStep, { kind = "stepper", min = 1, max = 10 }, { kind = "cycle" }
assert(PadStep(stepper, 5, 1) == 6 and PadStep(stepper, 10, 1) == 10 and PadStep(stepper, 1, -1) == 1)
assert(PadStep(cycle, "normal", 1) == "avoid" and PadStep(cycle, "never", 1) == "prefer" and PadStep(cycle, "prefer", -1) == "never")
assert(next(W.ns.CharSettings.PadNodes()) == nil, "settings not built: no pad nodes")

-- Extra survival: a check row on prefs.solo, off by default. Stat weights: a profile row after it, then the Edit weights row;
-- it cycles Default and every saved profile, wrapping.
local soloAt
for i, r in ipairs(rows) do if r.key == "solo" then soloAt = i end end
local survival = rows[soloAt]
assert(survival.kind == "check" and survival.label == "Extra survival (Stamina, armor)" and survival.default == nil and W.ns.DEFAULT_PREFS.solo == false)
assert(survival.help == "Values Stamina and armor more while levelling, for safer pulls.")
local weightsRow, editRow = rows[soloAt + 1], rows[soloAt + 2]
local SW = W.ns.StatWeights
assert(weightsRow.kind == "profile" and weightsRow.label == "Stat weights" and weightsRow.weights and weightsRow.help:find("^Which stat values score your gear for this spec%."))
assert(editRow.kind == "edit" and editRow.label == "Edit weights")
assert(table.concat(weightsRow.options(), ",") == "default" and weightsRow.text.default == "Default")
SW.Create("Mine", { str = 1 })
SW.Create("Alt", { str = 2 })
assert(table.concat(weightsRow.options(), ",") == "default,Alt,Mine", table.concat(weightsRow.options(), ","))
assert(PadStep(weightsRow, "default", 1) == "Alt" and PadStep(weightsRow, "Mine", 1) == "default" and PadStep(weightsRow, "default", -1) == "Mine")
-- Off-spec: two dropdown rows on ns.Char() right after Tooltip lines. The spec list is Off plus the class's specs but the
-- current one (arms); the set list Auto, Best you own and each OffSpec.Sets() id; the text functions name each value.
local tipAt
for i, r in ipairs(rows) do if r.key == "tooltip" then tipAt = i end end
local offRow, setRow = rows[tipAt + 1], rows[tipAt + 2]
assert(offRow.kind == "dropdown" and offRow.char and offRow.key == "offspec" and offRow.default == "none" and offRow.label == "Off-spec on tooltips")
assert(offRow.help == "Adds a second line for this spec to item tooltips, compared with its gear set or the best you own. Off by default.")
assert(setRow.kind == "dropdown" and setRow.char and setRow.key == "offspecSet" and setRow.default == "auto" and setRow.label == "Compare off-spec with")
assert(setRow.help == "Auto uses an Equipment Manager set whose name has the spec in it (e.g. Resto), else the best items you own.")
assert(table.concat(offRow.options(), ",") == "none,fury,prot", table.concat(offRow.options(), ","))
assert(offRow.text("none") == "Off" and offRow.text("prot") == "Protection" and offRow.text("fury") == "Fury")
assert(table.concat(setRow.options(), ",") == "auto,owned", "no OffSpec: no sets")
W.ns.OffSpec = { Sets = function() return { { id = 4, name = "Tank" }, { id = 0, name = "Arms" } } end }
assert(table.concat(setRow.options(), ",") == "auto,owned,4,0", table.concat(setRow.options(), ","))
assert(setRow.text("auto") == "Auto (set by name)" and setRow.text("owned") == "Best you own" and setRow.text(4) == "Tank" and setRow.text(0) == "Arms")
assert(setRow.text(9) == "Best you own", "a deleted set scores with the best you own")
assert(PadStep(offRow, "none", 1) == "fury" and PadStep(offRow, "none", -1) == "prot" and PadStep(setRow, 0, 1) == "auto" and PadStep(setRow, "auto", -1) == 0)
W.ns.OffSpec = nil
-- Level marks on Character slots: a check row after the off-spec rows, off by default.
local marks
for i, r in ipairs(rows) do if r.key == "slotBehind" then marks = i end end
assert(rows[marks - 1] == setRow and rows[marks].kind == "check" and rows[marks].label == "Level marks on Character slots" and W.ns.DEFAULT_PREFS.slotBehind == false)
assert(rows[marks].help == "Shows how many levels behind a worn item is, on the Character window slots.")
-- The editor: title with the spec, the profile row, one weight row per stat, then the profile buttons and Delete/Back.
W.class = "PALADIN"
local ed = W.ns.CharSettings.EditorRows("PALADIN", "ret")
assert(ed[1].kind == "section" and ed[1].label == "Stat weights \194\183 Retribution", ed[1].label)
assert(ed[2] == weightsRow and ed[#ed - 1].kind == "weightButtons" and ed[#ed].kind == "editButtons")
local strRow = ed[3]
assert(strRow.kind == "weight" and strRow.stat == "str" and strRow.specKey == "ret" and strRow.label == "Strength")
assert(type(strRow.help) == "function" and W.ns.CharSettings.Back() == false, "editor closed: B is not ours")
-- Default rows list every stat Default scores with (level floors too) and hover with the real number and the bracket.
local default = W.ns.Score.WeightsFor("PALADIN", "ret", 20, W.ns.db.prefs.solo, {})
local listed = {}
for _, r in ipairs(ed) do if r.stat then listed[r.stat] = true end end
for stat, x in pairs(default) do assert(x == 0 or listed[stat], stat) end
local lo, hi = SW.Bracket("PALADIN", "ret", 20)
assert(strRow.help(strRow):find(string.format("^Strength: %.2f per point at level 20%%. Default weights change with your level: these are the ones for levels %d%%-%d", default.str, lo, hi)), strRow.help(strRow))
-- A custom profile: its numbers as written.
SW.Use("ret", "Alt")
assert(strRow.help(strRow) == "Strength: 2.00 per point. Your profile scores with these numbers at every level. Type 0 to 20; Enter saves.", strRow.help(strRow))
SW.Delete("Alt")
SW.Delete("Mine")
W.class = "WARRIOR"

-- The page on fake frames: EG_SHOW_TRACKED with the window shown opens the tracked view on that item's Guide; with it
-- closed the item waits for the next C (CharacterFrame:Show), and nothing opens the window from code.
local SAVED = {
	"CreateFrame", "UIParent", "CharacterFrame", "CharacterFrameModeTab1", "hooksecurefunc", "CreateScrollBoxListLinearView", "ScrollUtil",
	"CreateAnchor", "CreateDataProvider", "ScrollBoxConstants", "SOUNDKIT", "PlaySound", "GameTooltip", "ToggleCharacter", "ShowUIPanel",
	"NORMAL_FONT_COLOR", "HIGHLIGHT_FONT_COLOR", "GRAY_FONT_COLOR", "ORANGE_FONT_COLOR", "GREEN_FONT_COLOR", "time", "SmartNavigation",
	"YELLOW_FONT_COLOR", "RED_FONT_COLOR", "InCombatLockdown", "OpenWorldMap", "UiMapPoint", "C_SuperTrack", "WorldMapFrame", "BaseScrollBoxEvents",
}
local saved = {}
for _, name in ipairs(SAVED) do saved[name] = _G[name] end
local item = { GetItemInfo = function(id) return "Item " .. id, "[Item " .. id .. "]", 3 end, GetItemIconByID = function() return 1 end, RequestLoadItemDataByID = function() end }
local P = dofile(here .. "/wow.lua")(here .. "/..", { item = item })
for _, file in ipairs({ "UI/CharTracked.lua", "UI/Tips.lua", "UI/CharPage.lua", "UI/CharSettings.lua", "UI/CharDetail.lua" }) do assert(loadfile(here .. "/../" .. file))("GearHerald", P.ns) end

-- Frames that take any call; Show/Hide/IsShown keep a flag, strata and level are recorded.
local MOCK = {}
local function mock()
	local m = { scripts = {}, shown = true }
	function m:SetScript(name, fn) self.scripts[name] = fn end
	function m:SetFrameStrata(strata) self.strata = strata end
	function m:SetFrameLevel(level) self.level = level end
	function m:GetFrameLevel() return self.level or 10 end
	function m:IsShown() return self.shown end
	function m:Show() self.shown = true end
	function m:Hide() self.shown = false end
	function m:SetShown(v) self.shown = not not v end
	return setmetatable(m, MOCK)
end
MOCK.__index = function(_, k)
	if not k:find("^%u") then return nil end
	if k:find("^Create") then return function() return mock() end end
	if k:find("^Get%a*Texture$") then return function() return mock() end end
	if k:find("^Get") then return function() return 10 end end
	if k:find("^Is") then return function() return false end end
	return function() end
end
local opened, made = 0, {}
CreateFrame, UIParent, GameTooltip = function(_, _, parent)
	local f = mock()
	f.parent = parent
	made[#made + 1] = f
	return f
end, mock(), mock()
function ToggleCharacter() opened = opened + 1 end
function ShowUIPanel() opened = opened + 1 end
CharacterFrame = mock()
CharacterFrame.LeftPaneHost, CharacterFrame.RightPaneHost, CharacterFrame.TitleContainer, CharacterFrame.ModeTabs = mock(), mock(), mock(), { Tabs = {} }
CharacterFrame:Hide()
function CharacterFrame:GetFrameStrata() return "MEDIUM" end
-- The world map: hidden, HookScript recorded as the script.
WorldMapFrame = mock()
WorldMapFrame:Hide()
function WorldMapFrame:HookScript(name, fn) self.scripts[name] = fn end
-- RightPaneHost's divider art sits at an absolute 505 (CharacterFrame.xml).
local divider = mock()
divider:SetFrameLevel(505)
function CharacterFrame:GetChildren() end
function CharacterFrame.LeftPaneHost:GetChildren() end
function CharacterFrame.RightPaneHost:GetChildren() return divider end
-- Blizzard frames the pad fades: alpha kept, HookScript recorded as the script.
local function alphaMock()
	local m = mock()
	m.alpha = 1
	function m:SetAlpha(a) self.alpha = a end
	function m:GetAlpha() return self.alpha end
	function m:HookScript(name, fn) self.scripts[name] = fn end
	return m
end
-- SmartNavigation.lua:374-424: the cursor is only its alpha.
SmartNavigation = alphaMock()
SmartNavigation.active = CharacterFrame
function SmartNavigation:ShowCursor() self:SetAlpha(1) end
function SmartNavigation:ShowCursorAsActive(on) self:SetAlpha(on and 1 or 0.35) end
function SmartNavigation:HideCursor() self:SetAlpha(0) end
function SmartNavigation:GetActiveFrame() return self.active end
CharacterFrame.TabIndicators = mock()
CharacterFrame.TabIndicators.RightTabButton = alphaMock()
function CharacterFrame.TabIndicators:UpdateTabVisibility() end
CharacterFrameModeTab1 = mock()
CharacterFrameModeTab1.Icon = mock()
CharacterFrameModeTab1:SetFrameLevel(7)
function hooksecurefunc(owner, name, fn)
	if type(owner) ~= "table" then return end
	local orig = owner[name]
	owner[name] = function(...)
		orig(...)
		fn(...)
	end
end
CreateScrollBoxListLinearView, ScrollUtil, CreateAnchor = mock, mock(), function() return {} end
-- Each list's box keeps its view, the view its element factory, so a spec can init a row the way the box would.
local boxes = {}
function CreateScrollBoxListLinearView()
	local view = mock()
	function view:SetElementFactory(fn) self.factory = fn end
	return view
end
function ScrollUtil.InitScrollBoxListWithScrollBar(box, _, view)
	box.view = view
	boxes[#boxes + 1] = box
end
function CreateDataProvider(list) return list end
local color = { GetRGB = function() return 1, 1, 1 end, WrapTextInColorCode = function(_, t) return t end }
NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR, GRAY_FONT_COLOR, ORANGE_FONT_COLOR, GREEN_FONT_COLOR, ScrollBoxConstants = color, color, color, color, color, {}
YELLOW_FONT_COLOR, RED_FONT_COLOR = color, color
SOUNDKIT, PlaySound, time, BaseScrollBoxEvents = {}, function() end, os.time, {}
P.login()
local ns = P.ns
assert(ns.CharPage.Anchors(), "page built")
local blocks = { { id = 11, slot = 1 }, { id = 12, slot = 3 } }
local trackedIDs = { [11] = true, [12] = true }
ns.Track = { List = function() return blocks end, Of = function() return blocks end, Blocks = function() return blocks end, Has = function(id) return trackedIDs[id] == true end }
local guides = {}
ns.CharTracked.ShowGuide = function() guides[#guides + 1] = ns.CharTracked.Picked().id end

CharacterFrame:Show()
ns.Fire("EG_SHOW_TRACKED", 12)
assert(ns.CharPage.Anchors().page:IsShown() and guides[#guides] == 12, "window shown: the Guide of that item")

-- Layering: page and tab are children of CharacterFrame, so they rise and sink with it; no strata of their own.
local layer = ns.CharPage.Anchors()
assert(layer.page.parent == CharacterFrame and layer.tab.parent == CharacterFrame, "page and tab parented to CharacterFrame")
assert(layer.tab.strata == nil, "tab keeps the window's strata")
assert(layer.page.strata == "HIGH" and layer.page.level == 510, "HIGH above the pane-host art")
WorldMapFrame:Show()
assert(WorldMapFrame.scripts.OnShow == nil, "the map is not hooked: the page never changes strata while shown")
assert(layer.tab.level == 7, "tab at the native tabs' level")

ns.CharPage.Anchors().page:Hide()
CharacterFrame:Hide()
guides = {}
ns.Fire("EG_SHOW_TRACKED", 11)
assert(not guides[1] and P.said("Press C to see %[Item 11%] in Gear Herald%."), "window closed: armed, the chat line names the item")
CharacterFrame:Show()
assert(guides[#guides] == 11, "the next C opens on that item's Guide")

-- No longer tracked: the view opens on its first row, quietly.
ns.Fire("EG_SHOW_TRACKED", 99)
assert(ns.CharTracked.Picked().id == 11 and not P.said("no longer"), "untracked item: the view, no complaint")

-- Herald Tips: shown, the Tips view at once; closed, armed with the chat line; the callout arms silently and disarms.
local tipsSeen = 0
ns.Tips = { Count = function() return 2, 1 end, Seen = function() tipsSeen = tipsSeen + 1 end }
CharacterFrame:Show()
ns.Fire("EG_SHOW_TIPS")
assert(tipsSeen == 1 and ns.CharPage.Anchors().page:IsShown(), "window shown: the Tips view, seen")
ns.CharPage.Anchors().page:Hide()
CharacterFrame:Hide()
ns.Fire("EG_SHOW_TIPS")
assert(tipsSeen == 1 and P.said("Press C to see your tips in Gear Herald%."), "closed: armed with the chat line")
CharacterFrame:Show()
assert(tipsSeen == 2, "the next C opens the Tips view")
ns.CharPage.Anchors().page:Hide()
CharacterFrame:Hide()
P.lines = {}
ns.Fire("EG_ARM_TIPS")
assert(#P.lines == 0, "armed silently")
ns.Fire("EG_DISARM_TIPS")
CharacterFrame:Show()
assert(tipsSeen == 2, "disarmed: the next C opens the page as usual")
-- The Tips view's rows build on these frames: a header, a card (tracked and not), the empty and Off states.
ns.Tips.LastingOf = function() return "good until ~L31" end
local tipRows, tipsBox = { { kind = "group", tipKind = "quest", title = "Quest chain", sub = "1 tip" } }, nil
for _, r in ipairs({ { itemID = 12, slot = 3, gain = 5, src = { t = "quest", id = 1 } }, { itemID = 40, slot = 3, gain = 4, src = { t = "bag" } } }) do
	tipRows[#tipRows + 1] = { kind = "card", tip = { kind = r.src.t == "bag" and "now" or "quest", key = "k" }, row = r, key = "k" }
end
tipRows[#tipRows + 1] = { kind = "empty" }
tipRows[#tipRows + 1] = { kind = "empty", off = true }
for _, box in ipairs(boxes) do
	local frame = mock()
	if pcall(box.view.factory, function(_, init) init(frame, tipRows[1]) end, tipRows[1]) and frame.mute then tipsBox = box end
end
assert(tipsBox, "the Tips view's list")
for _, e in ipairs(tipRows) do
	local ok, err = pcall(tipsBox.view.factory, function(_, init) init(mock(), e) end, e)
	assert(ok, e.kind .. ": " .. tostring(err))
end
-- A refresh with a tip open shows its new row; the old one while the list is being built; gone: back to the Tips view.
local card = mock()
tipsBox.view.factory(function(_, init) init(card, tipRows[2]) end, tipRows[2])
function card:IsMouseOver() return true end
local shownRows, tipList, tipReady, realShow = {}, {}, true, ns.CharDetail.Show
ns.CharDetail.Show = function(r) shownRows[#shownRows + 1] = r end
ns.Tips.List = function() return tipList, tipReady end
ns.CharPage.Anchors().page:Hide()
CharacterFrame:Hide()
function CharacterFrame:IsRightPaneCollapsed() return true end
function InCombatLockdown() return false end
ns.Fire("EG_SHOW_TIPS")
CharacterFrame:Show()
tipsSeen = 2
local detailFrame = ns.CharPage.Anchors().detail
card.scripts.OnMouseUp(card, "LeftButton")
assert(shownRows[#shownRows] == tipRows[2].row and detailFrame:IsShown(), "card: its detail over the list")
local newRow = { itemID = 12, slot = 3, gain = 8, src = { t = "quest", id = 1 } }
tipList = { { rows = { { itemID = 12, slot = 5, gain = 1 }, { itemID = 40, slot = 3, gain = 4 } } }, { rows = { newRow } } }
ns.Fire("EG_TIPS_CHANGED")
assert(shownRows[#shownRows] == newRow and detailFrame:IsShown(), "refresh: the new row, still open")
tipList, tipReady = {}, false
ns.Fire("EG_TIPS_CHANGED")
assert(shownRows[#shownRows] == newRow and detailFrame:IsShown(), "list not ready: the old row stays")
tipReady = true
ns.Fire("EG_TIPS_CHANGED")
assert(not detailFrame:IsShown(), "gone: the Tips view again")

-- With Herald Tips up, each way to another view leaves it: the Gear obtained toast, a tracked item, Show in Gear Herald. A
-- tip open in the collapsed window does not leave its detail over the list; a tracked item's Guide still opens over it.
local views = {}
for _, f in ipairs(made) do if f.parent == ns.CharPage.Anchors().list then views[#views + 1] = f end end
local listView, trackedList, tipsList = views[1], views[3], views[4]
local function onTips()
	tipList = { { rows = { newRow } } }
	ns.Fire("EG_SHOW_TIPS")
	assert(tipsList:IsShown() and not listView:IsShown(), "the Tips view")
	card.scripts.OnMouseUp(card, "LeftButton")
	assert(detailFrame:IsShown(), "a tip open")
end
-- The item is a listed upgrade, so keepSelection leaves compact as it finds it.
local Top = ns.Suggest.Top
ns.Suggest.Top = function(slot) return slot == 3 and { newRow } or {} end
onTips()
ns.Fire("EG_SHOW_SLOT", 12, 3)
assert(listView:IsShown() and not tipsList:IsShown() and not detailFrame:IsShown(), "gear obtained: the list")
onTips()
ns.Fire("EG_SHOW_ITEM", 12, 3)
assert(listView:IsShown() and not tipsList:IsShown() and not detailFrame:IsShown(), "show item: the list")
onTips()
local guidesBefore = #guides
ns.Fire("EG_SHOW_TRACKED", 12)
assert(not tipsList:IsShown() and not listView:IsShown() and not trackedList:IsShown() and #guides == guidesBefore + 1 and guides[#guides] == 12, "collapsed: the Guide over the list")
CharacterFrame.IsRightPaneCollapsed = nil
onTips()
ns.Fire("EG_SHOW_TRACKED", 12)
assert(trackedList:IsShown() and not tipsList:IsShown(), "wide: the tracked rows")
InCombatLockdown, ns.CharDetail.Show, ns.Tips.List, ns.Suggest.Top, tipsSeen = nil, realShow, nil, Top, 2

-- The alert with the window closed and no micro button: the toast, and the next C opens the Tips view.
local After, late = C_Timer.After, {}
C_Timer.After = function(delay, fn) if delay == 11.5 then late[#late + 1] = fn else After(delay, fn) end end
local function closed()
	ns.CharPage.Anchors().page:Hide()
	CharacterFrame:Hide()
end
closed()
ns.Fire("EG_TIPS_ALERT", 2, "level")
CharacterFrame:Show()
assert(tipsSeen == 3 and not P.said("an error in"), "toast: armed")
-- The arm ends with the toast's time; an older timer never ends a newer alert's arm, or one a click or link made.
closed()
ns.Fire("EG_TIPS_ALERT", 2, "level")
assert(#late == 2, "each alert has its timer")
late[1]()
CharacterFrame:Show()
assert(tipsSeen == 4, "the older timer: still armed")
closed()
ns.Fire("EG_TIPS_ALERT", 2, "level")
late[3]()
CharacterFrame:Show()
assert(tipsSeen == 4, "11.5 s later: the next C opens the page as usual")
closed()
ns.Fire("EG_TIPS_ALERT", 2, "level")
ns.Fire("EG_SHOW_TIPS")
late[4]()
CharacterFrame:Show()
assert(tipsSeen == 5, "a chat link's arm stays")
-- The Gamepad UI (chat line alone) and the window already open: a timer too.
ns.Pad = { On = function() return true end, Pop = function() end, Push = function() end, Refresh = function() end, Glyph = function() end, L = {} }
closed()
ns.Fire("EG_TIPS_ALERT", 2, "level")
ns.Pad = nil
assert(#late == 5, "gamepad: a timer")
late[5]()
CharacterFrame:Show()
assert(tipsSeen == 5, "gamepad: disarmed")
ns.CharPage.Anchors().page:Hide()
ns.Fire("EG_TIPS_ALERT", 2, "level")
assert(#late == 6, "window open: a timer")
C_Timer.After, tipsSeen = After, 3
-- With the micro button shown: the callout; combat hides it and drops the arm.
ns.CharPage.Anchors().page:Hide()
CharacterFrame:Hide()
CharacterMicroButton = mock()
function CharacterMicroButton:IsVisible() return true end
-- The arrow template's Arrow and Glow are textures, not the mock's methods.
local plainFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
	local f = plainFrame(kind, name, parent, template)
	if template == "GlowBoxArrowTemplate" then f.Arrow, f.Glow = mock(), mock() end
	return f
end
function InCombatLockdown() return false end
ns.Fire("EG_TIPS_ALERT", 2, "level")
ns.Fire("EG_COMBAT_START")
CharacterFrame:Show()
CreateFrame, InCombatLockdown = plainFrame, nil
assert(tipsSeen == 3 and not P.said("an error in"), "callout: combat hides it and disarms")
CharacterMicroButton = nil
ns.Tips = nil

-- Gear obtained: the upgrade list with that slot's group opened.
ns.Char().collapsed[3] = true
ns.Fire("EG_SHOW_SLOT", 12, 3)
assert(ns.Char().collapsed[3] == nil and not P.said("no longer"), "slot group opened")
assert(opened == 0 and not P.said("an error in"), "never opens the Character window, no error")

-- Tracked check: an upgrade row of a tracked item shows it (and its tooltip says so), an untracked one does not;
-- EG_TRACK_CHANGED re-marks the visible rows.
local function initUpgrade(r)
	local e = { row = r, slot = r.slot }
	for _, box in ipairs(boxes) do
		local frame = mock()
		if pcall(box.view.factory, function(_, init) init(frame, e) end, e) and frame.tracked then return frame, box end
	end
end
local trackedRow, listBox = initUpgrade({ itemID = 12, slot = 3, gain = 5, effort = 1, src = { t = "quest" } })
local plainRow = initUpgrade({ itemID = 40, slot = 3, gain = 4, effort = 1, src = { t = "quest" } })
assert(trackedRow and trackedRow.tracked:IsShown() and not plainRow.tracked:IsShown(), "tracked row checked, untracked not")
local tipLines = {}
function GameTooltip:AddLine(text) tipLines[#tipLines + 1] = text end
trackedRow.scripts.OnEnter(trackedRow)
plainRow.scripts.OnEnter(plainRow)
assert(#tipLines == 1 and tipLines[1]:find("Tracked$"), "tooltip: Tracked on the tracked row only")
function listBox:ForEachFrame(fn) for _, f in ipairs({ trackedRow, plainRow }) do fn(f) end end
assert(ns.CharPage.Anchors().page:IsShown())
trackedIDs[12], trackedIDs[40] = nil, true
ns.Fire("EG_TRACK_CHANGED")
assert(not trackedRow.tracked:IsShown() and plainRow.tracked:IsShown(), "EG_TRACK_CHANGED updates the checks")
-- A spec switch re-marks them too: the checks follow the shown spec's list.
trackedIDs[12] = true
ns.Fire("EG_SPEC_CHANGED", "fury")
assert(trackedRow.tracked:IsShown(), "EG_SPEC_CHANGED updates the checks")

-- The Tracking tab counts the current spec's items, with no cap.
local T = ns.CharPage.Anchors()
local trackingText = T.tracking.text
function trackingText:SetText(text) self.value = text end
function trackingText:GetText() return self.value end
-- Hidden at build: this spec sets ns.Track after login, where the toc loads Track.lua before the page.
assert(not T.tracking:IsShown(), "no store at build: no Tracking tab")
T.tracking:Show()
ns.Fire("EG_TRACK_CHANGED")
assert(trackingText:GetText() == "Tracking (2)", trackingText:GetText())

-- Tabs: Settings shows the settings list and a second click keeps it; List returns to the upgrades; Tracking shows the
-- tracked view. The Only this zone checkbox shows on List only.
local views, listTab = {}, nil
for _, f in ipairs(made) do
	if f.parent == T.list then views[#views + 1] = f end
	if rawget(f, "Left") and f ~= T.tracking and f ~= T.settings then listTab = f end
end
local upgradesView, settingsView, trackedView, tipsView = views[1], views[2], views[3], views[4]
local function click(f) f.scripts.OnClick(f) end
assert(#views == 4 and listTab and upgradesView:IsShown() and T.zone:IsShown(), "List: the upgrades and the checkbox")
click(T.settings)
assert(settingsView:IsShown() and not upgradesView:IsShown() and not T.zone:IsShown(), "Settings tab: the settings list, no checkbox")
click(T.settings)
assert(settingsView:IsShown() and not upgradesView:IsShown(), "Settings again: stays on settings")
click(listTab)
assert(upgradesView:IsShown() and not settingsView:IsShown() and T.zone:IsShown(), "List tab: back to the upgrades")
click(T.tracking)
assert(trackedView:IsShown() and not upgradesView:IsShown() and not T.zone:IsShown(), "Tracking tab: the tracked view, no checkbox")
click(listTab)

-- The checkbox writes prefs.onlyZone and fires EG_PREFS_CHANGED; a change from /gh or Defaults re-syncs it.
local zone, prefsFired = T.zone, 0
function zone:SetChecked(v) self.checked = not not v end
function zone:GetChecked() return self.checked end
function GetRealZoneText() return "Westfall" end
ns.On("EG_PREFS_CHANGED", function() prefsFired = prefsFired + 1 end)
ns.db.prefs.onlyZone = false
ns.Fire("EG_PREFS_CHANGED")
assert(zone.checked == false, "synced off")
prefsFired = 0
-- A CheckButton toggles itself before OnClick.
zone:SetChecked(true)
click(zone)
assert(ns.db.prefs.onlyZone == true and prefsFired == 1 and zone.checked == true, "click: pref on, prefs fired")
ns.db.prefs.onlyZone = false
ns.Fire("EG_PREFS_CHANGED")
assert(zone.checked == false and not P.said("an error in"), "pref changed elsewhere: re-synced")
GetRealZoneText = nil

-- The Extra survival row: unchecked on a fresh install; a click writes prefs.solo and fires EG_PREFS_CHANGED, both ways.
local survivalData, survivalRow, survivalInit
for _, r in ipairs(ns.CharSettings.ROWS) do if r.key == "solo" then survivalData = r end end
for _, box in ipairs(boxes) do
	local frame = mock()
	local function initSurvival() box.view.factory(function(_, init) init(frame, survivalData) end, survivalData) end
	if pcall(initSurvival) and frame.tour then survivalRow, survivalInit = frame, initSurvival end
end
local survivalCheck = survivalRow.check
function survivalCheck:SetChecked(v) self.checked = not not v end
function survivalCheck:GetChecked() return self.checked end
survivalInit()
assert(ns.db.prefs.solo == false and survivalCheck.checked == false and survivalCheck:IsShown(), "off by default")
prefsFired = 0
survivalCheck:SetChecked(true)
click(survivalCheck)
assert(ns.db.prefs.solo == true and prefsFired == 1, "click: Extra survival on, prefs fired")
survivalCheck:SetChecked(false)
click(survivalCheck)
assert(ns.db.prefs.solo == false and prefsFired == 2, "click again: off")

-- The off-spec dropdown: the char row reads and writes ns.Char(); the button shows the text function's words. A click
-- opens the one popup with every option and the active one ticked; picking writes ns.Char(), fires EG_PREFS_CHANGED and
-- closes it. A second click on the button, or a click elsewhere, closes it. Its pad node is the button; left/right step it.
local offData, offRowFrame, offInit, settingsBox
for _, r in ipairs(ns.CharSettings.ROWS) do if r.key == "offspec" then offData = r end end
for _, box in ipairs(boxes) do
	local frame = mock()
	local function initOff() box.view.factory(function(_, init) init(frame, offData) end, offData) end
	if pcall(initOff) and frame.drop then offRowFrame, offInit, settingsBox = frame, initOff, box end
end
local dropButton = offRowFrame.drop
function dropButton.text:SetText(text) self.value = text end
local dropPopup
for _, f in ipairs(made) do if f.parent == settingsView and rawget(f, "rows") then dropPopup = f end end
function dropPopup:GetParent() return settingsView end
assert(ns.Char().offspec == "none", "off by default")
offInit()
assert(dropButton:IsShown() and not offRowFrame.prev:IsShown() and not offRowFrame.value:IsShown() and dropButton.text.value == "Off", "a dropdown, not arrows")
local function values()
	local out = {}
	for _, r in ipairs(dropPopup.rows) do if r:IsShown() then out[#out + 1] = r.value .. (r.tick:IsShown() and "*" or "") end end
	return table.concat(out, ",")
end
click(dropButton)
assert(dropPopup:IsShown() and values() == "none*,fury,prot", values())
prefsFired = 0
click(dropPopup.rows[3])
assert(ns.Char().offspec == "prot" and prefsFired == 1 and not dropPopup:IsShown(), "picked: written per character, prefs fired, closed")
assert(ns.db.prefs.offspec == nil, "never a prefs key")
offInit()
assert(dropButton.text.value == "Protection")
click(dropButton)
assert(values() == "none,fury,prot*", values())
click(dropButton)
assert(not dropPopup:IsShown(), "second click closes")
click(dropButton)
ns.Fire("GLOBAL_MOUSE_DOWN")
assert(not dropPopup:IsShown(), "a click elsewhere closes")
local nodes
function settingsBox:ForEachFrame(fn) fn(offRowFrame, offData) end
nodes = ns.CharSettings.PadNodes()
assert(#nodes == 1 and nodes[1].region == dropButton and nodes[1].select == nil and nodes[1].onDir, "pad: the button, A clicks it")
function offRowFrame.next:IsEnabled() return true end
nodes[1].onDir(1)
assert(ns.Char().offspec == "none" and prefsFired == 2, "pad right wraps to Off")
-- The Tips mode stepped with the pad: the rows under "When to tip" go with Off and come back.
local tipsData, tipsRow, given = nil, mock(), nil
for _, r in ipairs(ns.CharSettings.ROWS) do if r.key == "tips" then tipsData = r end end
settingsBox.view.factory(function(_, init) init(tipsRow, tipsData) end, tipsData)
function settingsBox:ForEachFrame(fn) fn(tipsRow, tipsData) end
function settingsBox:SetDataProvider(list) given = list end
function tipsRow.next:IsEnabled() return true end
function tipsRow.prev:IsEnabled() return true end
local function whenRows()
	local n = 0
	for _, r in ipairs(given or {}) do if r.tipsOn then n = n + 1 end end
	return given and n
end
ns.db.prefs.tips = "casual"
local tipsNode = ns.CharSettings.PadNodes()[1]
tipsNode.onDir(-1)
assert(ns.db.prefs.tips == "off" and whenRows() == 0, "Off: the dependent rows go")
tipsNode.onDir(1)
assert(ns.db.prefs.tips == "casual" and whenRows() == 11, "on again: they come back")
assert(ns.CharSettings.PadNodes()[1].key == tipsNode.key, "the same key, so the focus stays on the row")
settingsBox.SetDataProvider = nil
function settingsBox:ForEachFrame() end
offRowFrame.next.IsEnabled = nil

-- The ignore confirm box closes with the page, so it never comes back with the next C.
local confirmBox = ns.CharDetail.Confirm()
confirmBox:Show()
local shownPage = ns.CharPage.Anchors().page
shownPage.scripts.OnHide(shownPage)
assert(not confirmBox:IsShown(), "page hidden: the confirm box too")
shownPage:Show()

-- Show on map: the waypoint, then the world map at that map out of combat; in combat only the waypoint; a map without
-- waypoints still opens out of combat; a failing OpenWorldMap is swallowed.
local maps, points, combat = {}, {}, false
function InCombatLockdown() return combat end
function OpenWorldMap(id) maps[#maps + 1] = id end
UiMapPoint = { CreateFromCoordinates = function(id, px, py) return { id, px, py } end }
C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
function C_Map.CanSetUserWaypointOnMap(id) return id ~= 36 end
function C_Map.SetUserWaypoint(point) points[#points + 1] = point end
ns.CharPage.Waypoint(1436, 42.5, 71.7, "Deadmines entrance")
assert(#points == 1 and points[1][1] == 1436 and maps[1] == 1436 and P.said("Waypoint set: Deadmines entrance$"), "out of combat: waypoint and map")
combat = true
ns.CharPage.Waypoint(1436, 50, 50, "Moonbrook")
assert(#points == 2 and #maps == 1 and P.said("Waypoint set: Moonbrook %(map opens out of combat%)$"), "in combat: waypoint only")
combat = false
ns.CharPage.Waypoint(36, 50, 50, "inside")
assert(#points == 2 and maps[2] == 36 and P.said("No waypoint can be set on that map%."), "no waypoint: the map still opens")
function OpenWorldMap() error("blocked") end
ns.CharPage.Waypoint(1436, 50, 50, "again")
assert(#points == 3, "OpenWorldMap error swallowed")

-- Combat: events do not refresh the open page; the end of the fight refreshes it once.
local equippedReads, equipped = 0, ns.Score.Equipped
function ns.Score.Equipped(...)
	equippedReads = equippedReads + 1
	return equipped(...)
end
assert(ns.CharPage.Anchors().page:IsShown())
P.fire("PLAYER_EQUIPMENT_CHANGED")
local perRefresh = equippedReads
assert(perRefresh > 0, "out of combat: refreshed")
equippedReads = 0
combat = true
P.fire("PLAYER_EQUIPMENT_CHANGED")
P.fire("BAG_UPDATE_DELAYED")
assert(equippedReads == 0, "no refresh in combat")
combat = false
P.fire("PLAYER_REGEN_ENABLED")
assert(equippedReads == perRefresh, "one refresh after the fight")
P.fire("PLAYER_REGEN_ENABLED")
assert(equippedReads == perRefresh, "nothing pending: no refresh")
ns.Score.Equipped = equipped

-- A keybind switching the native page (ToggleCharacter -> ShowSubFrame, no OnModeTabClicked) closes ours.
CharacterFrame:ShowSubFrame("ReputationFrame")
assert(not ns.CharPage.Anchors().page:IsShown(), "ShowSubFrame hides the page")

-- A last native tab without an Icon still gets our tab (the debug line no longer stops it).
local ourTab = ns.CharPage.Anchors().tab
CharacterFrame:Hide()
ourTab:Hide()
CharacterFrameModeTab1.Icon = nil
CharacterFrame:Show()
assert(ourTab:IsShown(), "tab shown without the last tab's Icon")
CharacterFrameModeTab1.Icon = mock()

-- An uncached name: one load callback per item however often the rows refresh; each font string gets its latest refill.
local loads, refilled = {}, {}
Item = { CreateFromItemID = function() return { ContinueOnItemLoad = function(_, fn) loads[#loads + 1] = fn end } end }
local cachedInfo = item.GetItemInfo
item.GetItemInfo = function() return nil end
local nameA, nameB = mock(), mock()
for i = 1, 3 do ns.CharPage.SetName(nameA, 77, function() refilled[#refilled + 1] = "A" .. i end) end
ns.CharPage.SetName(nameB, 77, function() refilled[#refilled + 1] = "B" end)
assert(#loads == 1, "one ContinueOnItemLoad per item")
loads[1]()
table.sort(refilled)
assert(#refilled == 2 and refilled[1] == "A3" and refilled[2] == "B", "each font string refilled once, with its latest refill")
ns.CharPage.SetName(nameA, 77, function() end)
assert(#loads == 2, "loaded and asked again: a new callback")
item.GetItemInfo, Item = cachedInfo, nil

-- Pad on fake frames: a stand-in engine that keeps the stack and pops a layer when its owner hides (Pad.Push's hook).
local stack = {}
local function drop(fn) for i = #stack, 1, -1 do if fn(stack[i]) then table.remove(stack, i) end end end
ns.Pad = { L = { SELECT = "Select", BACK = "Back", CLOSE = "Close", SCROLL = "Scroll" }, on = false }
function ns.Pad.On() return ns.Pad.on end
function ns.Pad.Glyph(texture, key)
	texture.key = key
	texture:Show()
end
function ns.Pad.Push(layer)
	if not ns.Pad.on then return end

	drop(function(l) return l == layer end)
	stack[#stack + 1] = layer
end
function ns.Pad.Pop(layer) drop(function(l) return l == layer end) end
function ns.Pad.Refresh() end

local A = ns.CharPage.Anchors()
local page, tab, nav = A.page, A.tab, SmartNavigation
local glyph = CharacterFrame.TabIndicators.RightTabButton
function page:Hide()
	if not self.shown then return end

	self.shown = false
	self.scripts.OnHide(self)
	drop(function(l) return l.owner == self end)
end
local left, right = alphaMock(), alphaMock()
CharacterFrame.CharacterLeftFooterinputLegend, CharacterFrame.CharacterRightFooterinputLegend = left, right
local tabs = {}
for i = 1, 6 do
	tabs[i] = mock()
	tabs[i].SelectedTexture = mock()
	tabs[i].IsVisible = function() return true end
	tabs[i].GetID = function() return i end
end
CharacterFrame.ModeTabs.Tabs = tabs

-- Another addon's side tab (Talents Forever) chained 2 px under Tab6, a child of CharacterFrame: ours goes under it, on
-- the show and on the next-frame pass alike; without it, under Tab6; a shown frame 100 px to the left is not in the column.
local function geo(f, left, y)
	f.GetLeft, f.GetTop, f.GetBottom, f.GetWidth = function() return left end, function() return y end, function() return y - 40 end, function() return 40 end
	f.Icon = mock()
	return f
end
for i, t in ipairs(tabs) do geo(t, 100, 500 - (i - 1) * 42) end
local foreign, far, anchors = geo(mock(), 100, tabs[6]:GetBottom() - 2), geo(mock(), 0, tabs[6]:GetBottom() - 2), {}
function tab:SetPoint(point, rel) if point == "TOPLEFT" then anchors[#anchors + 1] = rel end end
local function anchoredWith(a, b)
	function CharacterFrame:GetChildren() return a, b end
	anchors = {}
	CharacterFrame:Hide()
	CharacterFrame:Show()
	return #anchors == 2 and anchors[1] == anchors[2] and anchors[1]
end
assert(anchoredWith(tab, foreign) == foreign, "under the other addon's tab, on both passes")
assert(anchoredWith(tab) == tabs[6], "no other tab: under Tab6")
assert(anchoredWith(tab, far) == tabs[6], "a frame far to the left is not in the column")
function CharacterFrame:GetChildren() end

local function top() return stack[#stack] end

-- Gamepad UI off: no glyph, no layer, nothing faded.
page:Hide()
CharacterFrame:Show()
tab.scripts.OnClick()
assert(page:IsShown() and not tab.r1:IsShown() and not top(), "off: no R1 glyph, no layer")
assert(left.alpha == 1 and right.alpha == 1 and nav.alpha == 1 and glyph.alpha == 1, "off: nothing faded")

-- The Gamepad UI turned on with the page open: its layer is pushed then (EG_PAD_CHANGED), and dropped when turned off.
ns.Pad.on = true
ns.Fire("EG_PAD_CHANGED")
assert(top() and top().owner == page and #stack == 1 and left.alpha == 0, "turned on: the page layer, legends faded")
ns.Pad.on = false
ns.Fire("EG_PAD_CHANGED")
assert(not top() and page:IsShown(), "turned off: no layer, the page stays")

-- On: our R1 glyph, the native one faded, the tab layer up.
page:Hide()
ns.Pad.on = true
function tab.r1:SetInputKey(key) self.key = key end
CharacterFrame:Show()
local tabLayer = top()
assert(tabLayer.keys.PADRSTICK == nil, "R3 no longer opens the page: R1 does")
assert(tabLayer and tabLayer.owner == tab and tab.r1.key == "PADRSHOULDER" and tab.r1:IsShown() and glyph.alpha == 0, "on: R1 glyph swapped")
glyph.alpha = 1
CharacterFrame.TabIndicators:UpdateTabVisibility()
assert(glyph.alpha == 0, "UpdateTabVisibility fades it again")

-- R1 passes off the last tab, with the strip hidden or locked, and opens the page on the last enabled tab.
CharacterFrame.selectedTab = 3
assert(tabLayer.keys.PADRSHOULDER() == false and not page:IsShown(), "R1 on tab 3 passes")
CharacterFrame.selectedTab = 6
tabs[6].isDisabled = true
assert(tabLayer.keys.PADRSHOULDER() == false, "a disabled last tab is not the end")
CharacterFrame.selectedTab = 5
CharacterFrame.TabIndicators:Hide()
assert(tabLayer.keys.PADRSHOULDER() == false, "strip hidden (right side focused): passes")
CharacterFrame.TabIndicators:Show()
CharacterFrame.TabIndicators.isLocked = true
assert(tabLayer.keys.PADRSHOULDER() == false, "repair lock: passes")
CharacterFrame.TabIndicators.isLocked = nil
assert(tabLayer.keys.PADRSHOULDER() ~= false and page:IsShown(), "R1 on the last tab opens the page")
local pageLayer = top()
assert(pageLayer.owner == page and #stack == 1, "page layer replaces the tab layer")

-- Y Settings, X Tracking, B back to the List tab; the header nodes are the chip, the tabs and the checkbox.
pageLayer.keys.PAD4()
assert(settingsView:IsShown() and not upgradesView:IsShown(), "Y: Settings")
local keys = {}
for _, node in ipairs(pageLayer.nodes()) do keys[#keys + 1] = node.key end
assert(table.concat(keys, " ", 1, 5) == "chip tab:list tab:tracking tab:settings zone", table.concat(keys, " "))
pageLayer.keys.PAD3()
assert(trackedView:IsShown() and not settingsView:IsShown(), "X: Tracking")
pageLayer.keys.PAD2()
assert(upgradesView:IsShown() and not trackedView:IsShown() and T.zone:IsShown(), "B: the List tab")

-- Shown: both legends and the cursor faded, again after Blizzard shows them; another panel's cursor is left.
assert(left.alpha == 0 and right.alpha == 0 and nav.alpha == 0, "legends and cursor faded")
left.alpha = 1
left.scripts.OnShow(left)
nav:ShowCursor()
assert(left.alpha == 0 and nav.alpha == 0, "re-shown: faded again")
nav:ShowCursorAsActive(false)
assert(nav.alpha == 0, "ShowCursorAsActive: faded again")
nav.active = mock()
nav:ShowCursor()
assert(nav.alpha == 1, "another panel's cursor stays")
nav.active = CharacterFrame
nav:ShowCursor()

-- R1 on the page is taken; L1 closes it, everything comes back, the tab layer is up again.
assert(pageLayer.keys.PADRSHOULDER() ~= false and page:IsShown(), "R1 on the page: end of the strip")
assert(pageLayer.keys.PADLSHOULDER() ~= false and not page:IsShown(), "L1 closes the page")
assert(top() == tabLayer and #stack == 1, "tab layer pushed again")
assert(left.alpha == 1 and right.alpha == 1 and nav.alpha == 1 and glyph.alpha == 0, "legends and cursor back, R1 glyph still ours")

-- Blizzard hid the cursor after us, or the window closed: not brought back.
tabLayer.keys.PADRSHOULDER()
nav:HideCursor()
page:Hide()
assert(nav.alpha == 0, "hidden by Blizzard: stays hidden")
nav:ShowCursor()
tabLayer.keys.PADRSHOULDER()
CharacterFrame:Hide()
page:Hide()
assert(nav.alpha == 0 and left.alpha == 1, "window closed: cursor left to Blizzard, legend back")

-- With the Gamepad UI on, the armed page's chat line names the controller route, not C.
ns.Fire("EG_SHOW_TRACKED", 11)
assert(P.said("Open the Character window to see %[Item 11%] in Gear Herald%."), "controller hint")

-- Gamepad UI turned off: the native R1 glyph comes back, ours hides.
ns.Pad.on = false
CharacterFrame:Show()
assert(glyph.alpha == 1 and not tab.r1:IsShown(), "off again: native glyph back")
assert(not P.said("an error in"), "no error")

for _, name in ipairs(SAVED) do _G[name] = saved[name] end

io.stdout:write("charpage_spec: all checks passed\n")
