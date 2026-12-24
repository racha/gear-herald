-- Tracked gear: list rows and their short step with progress, the empty state, gain texts, the Guide model built from
-- real CharDetail.Steps (quest chain, drop, vendor, craft), the Track button's count, a smoke run of every frame path,
-- and the Gear obtained toast queue (held in combat, one at a time, in order), its click and the secure button over it.
-- lua tests/tracked_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local item = {
	GetItemInfo = function(id) return "Item " .. id, "link", 3 end,
	GetItemIconByID = function() return 134400 end,
	RequestLoadItemDataByID = function() end,
}
-- Globals this spec stubs, put back at the end for the specs after it.
local SAVED = {
	"CreateFrame", "SOUNDKIT", "PlaySound", "InCombatLockdown", "HEADSLOT", "NECKSLOT", "GRAY_FONT_COLOR", "GREEN_FONT_COLOR",
	"HIGHLIGHT_FONT_COLOR", "RED_FONT_COLOR", "YELLOW_FONT_COLOR", "CreateDataProvider", "ScrollBoxConstants", "GameTooltip", "CharacterFrame",
	"GetInventoryItemLink", "CharacterMicroButton", "time",
}
local saved = {}
for _, name in ipairs(SAVED) do saved[name] = _G[name] end
-- No character window: an earlier spec's fake one would build the whole page at login.
CharacterFrame = nil

local W = dofile(here .. "/wow.lua")(here .. "/..", { item = item })
for _, file in ipairs({ "UI/CharPage.lua", "UI/CharDetail.lua", "UI/CharTracked.lua" }) do assert(loadfile(here .. "/../" .. file))("GearHerald", W.ns) end
local frames = #W.frames
W.login()
local ns = W.ns
local CharTracked = ns.CharTracked
assert(#W.frames == frames, "loading and login create no frame")
HEADSLOT, NECKSLOT = "Head", "Neck"

local function kinds(rows)
	local out = {}
	for i, r in ipairs(rows) do out[i] = r.kind end
	return table.concat(out, " ")
end

-- List rows: one per block in store order, or the empty state.
assert(kinds(CharTracked.Rows({})) == "empty")
local a = { id = 11, slot = 1, gainText = "Head +24%", label = "Quest", steps = { { text = "one", state = "done" }, { text = "Kill Flayed Demons in Desolace", state = "current" }, { text = "three", state = "pending" } } }
local b = { id = 12, slot = 2, gainText = "Neck New", label = "Vendor", steps = {} }
local rows = CharTracked.Rows({ a, b })
assert(kinds(rows) == "item item" and rows[1].block == a and rows[2].block == b, "rows in store order")

-- The row's second line: the current step in short with its place in the list; all done; no steps.
local done, total, current = CharTracked.Progress(a)
assert(done == 1 and total == 3 and current == 2, "progress")
assert(CharTracked.Short(a) == "Step 2 of 3 · Kill Flayed Demons in Desolace", CharTracked.Short(a))
assert(CharTracked.Short({ steps = { { text = "x", state = "done" } } }) == "Done", "all done")
assert(CharTracked.Short(b) == "Vendor", "no steps: the source label")

-- Gain texts: the row's own, and the Guide header's with the worn item and the slot.
assert(CharTracked.Side(a) == "+24%" and CharTracked.Side(b) == "New")
assert(CharTracked.Side({ slot = 1, gainText = "Head +5%", stale = true }) == "Not an upgrade")
assert(CharTracked.GainLine(a, "Rough Bronze Helm") == "+24% over Rough Bronze Helm · Head", CharTracked.GainLine(a, "Rough Bronze Helm"))
assert(CharTracked.GainLine(a, nil) == "+24% · Head", "nothing worn")
assert(CharTracked.GainLine(b, "Old Chain") == "New · Neck", "empty slot")
assert(CharTracked.GainLine({ slot = 1, gainText = "Head +5%", stale = true }, "Helm") == "Not an upgrade · Head", "stale")

-- The Guide model from real Steps: a finished step is its title alone; the others carry their lines and a map row.
ns.Zones = { [1436] = { name = "Westfall", cont = 1415 }, [1519] = { name = "Stormwind City", cont = 1415 }, [1437] = { name = "Wetlands", cont = 1415 } }
local giver = { t = "npc", id = 234, zone = 1436, x = 56.3, y = 47.5 }
local NAMES = {
	quests = {
		[65] = { n = "The Defias Brotherhood", lvl = 14, by = giver, to = giver, obj = "Kill 5 Defias Rogues." },
		[66] = { n = "The Defias Brotherhood II", lvl = 16, pre = { 65 }, by = giver, to = giver },
	},
	npcs = { [234] = { n = "Gryan Stoutmantle" }, [167] = { n = "Smith Argus", sub = "Weapon Merchant" }, [600] = { n = "Dragonmaw Centurion", lo = 28 }, [1000] = { n = "Wenna Silkbeard" } },
	recipes = { [2312] = { item = 4293, n = "Pattern: Fine Leather Gloves", src = { { t = "vendor", id = 1000, zone = 1437, x = 25.7, y = 25.8, cost = 500 } } } },
}
local function env(o)
	o = o or {}
	return {
		level = 20, money = 10000, now = 100000, where = ns.CharPage.Where, target = ns.CharPage.Target, zones = ns.Zones,
		quests = NAMES.quests, npcs = NAMES.npcs, objects = {}, recipes = NAMES.recipes, coins = function(c) return c .. "c" end,
		done = function(id) return (o.done or {})[id] == true end, onQuest = function() return false end, title = function() end,
		skill = function() return o.skill end, standing = function() end, count = function() return 0 end, equipped = function() return false end,
		objectives = function() return {} end, ready = function() return false end, knows = function() return false end, atAH = false,
	}
end
local function guideOf(src, row, e) return CharTracked.Guide({ steps = ns.CharDetail.Steps(src, row, e).steps }) end

local g = guideOf({ t = "quest", id = 66 }, { itemID = 1, slot = 1 }, env())
assert(kinds(g.rows) == "step line line line line line line map step line line line line line line map step", kinds(g.rows))
assert(g.done == 0 and g.total == 3 and g.current == 1, "quest chain: nothing done, the first quest current")
assert(g.rows[1].step.title == "The Defias Brotherhood" and g.rows[9].step.title == "The Defias Brotherhood II" and g.rows[9].n == 2, "each quest by its own name")
g = guideOf({ t = "quest", id = 66 }, { itemID = 1, slot = 1 }, env({ done = { [65] = true } }))
assert(kinds(g.rows) == "step step line line line line line line map step" and g.current == 2 and g.done == 1, "finished quest folds: " .. kinds(g.rows))
g = guideOf({ t = "drop", id = 600, zone = 1437, x = 60, y = 40, chance = 5 }, { itemID = 1, slot = 1 }, env())
assert(kinds(g.rows) == "step line line line map step" and g.rows[1].step.title == "Kill Dragonmaw Centurion" and g.rows[2].line.text == "Level 28", kinds(g.rows))
g = guideOf({ t = "vendor", id = 167, zone = 1519, x = 56, y = 17, cost = 2877 }, { itemID = 1, slot = 1 }, env())
assert(kinds(g.rows) == "step line line line map step" and g.rows[2].line.text == "<Weapon Merchant>" and g.rows[4].line.text == "Costs 2877c", kinds(g.rows))
g = guideOf({ t = "craft", prof = 165, skill = 95 }, { itemID = 2312, slot = 10 }, env({ skill = 60 }))
assert(kinds(g.rows) == "step line map step line step step" and g.current == 1, kinds(g.rows))
assert(g.rows[1].step.title == "Learn Pattern: Fine Leather Gloves" and g.rows[4].step.title == "Reach Leatherworking 95" and g.rows[5].line.text == "Your skill: 60", "craft titles and lines")

-- Count for the Track button: 0 without the store, else the current spec's list length; no cap.
local n, cap = CharTracked.Count()
assert(n == 0 and cap == nil, "no store")
ns.Track = { List = function() return { {}, {}, {}, {}, {}, {}, {} } end, Of = function() return { {}, {}, {}, {}, {}, {} } end }
n, cap = CharTracked.Count()
assert(n == 6 and cap == nil, "six tracked for this spec, no cap")
ns.Track = nil

-- Frames that take any call, recording texts; Hide fires OnHide like a shown frame does.
local texts, sounds, combat, made = {}, 0, false, {}
local MOCK = {}
local function mock()
	local m = { scripts = {}, shown = true }
	function m:SetText(v)
		texts[#texts + 1] = v
		self.text = v
	end
	function m:SetWidth(w) self.width = w end
	function m:SetHeight(h) self.height = h end
	-- 6 px a character, 12 px a line at the width last set.
	function m:GetStringHeight() return 12 * math.max(1, math.ceil(#(self.text or "") * 6 / (self.width or 200))) end
	function m:SetScript(name, fn) self.scripts[name] = fn end
	function m:Show() self.shown = true end
	function m:IsShown() return self.shown end
	function m:SetShown(v) if v then self:Show() else self:Hide() end end
	function m:SetAttribute(k, v)
		self.attrs = rawget(self, "attrs") or {}
		self.attrs[k] = v
	end
	function m:Hide()
		local was = self.shown
		self.shown = false
		if was and self.scripts.OnHide then self.scripts.OnHide(self) end
	end
	made[#made + 1] = m
	return setmetatable(m, MOCK)
end
-- Methods only (capitalised); a field reads nil, as on a real frame.
MOCK.__index = function(_, k)
	if not k:find("^%u") then return nil end
	if k:find("^Create") then return function() return mock() end end
	if k:find("^Get") then return function() return 0 end end
	if k:find("^Is") then return function() return false end end
	return function() end
end
CreateFrame = function() return mock() end
SOUNDKIT = { UI_EPICLOOT_TOAST = 31578, UI_QUEST_ROLLING_FORWARD_01 = 7 }
local played
function PlaySound(id) sounds, played = sounds + 1, id end
function InCombatLockdown() return combat end
function GetInventoryItemLink() return "|cff1eff00|Hitem:2|h[Rough Bronze Helm]|h|r" end

local function said(text)
	for _, t in ipairs(texts) do if t == text then return true end end
	return false
end

-- Every frame path: the list (rows, empty), the Guide (header, every row kind, its heights), the first row picked.
local color = { GetRGB = function() return 0.5, 0.5, 0.5 end, WrapTextInColorCode = function(_, t) return t end }
GRAY_FONT_COLOR, GREEN_FONT_COLOR, HIGHLIGHT_FONT_COLOR, RED_FONT_COLOR, YELLOW_FONT_COLOR, ScrollBoxConstants = color, color, color, color, color, {}
GameTooltip = mock()
function CreateDataProvider(list) return list end
local boxes = {}
ns.CharPage.ScrollList = function(_, extent, factory)
	local box = mock()
	factory(function(_, fn) box.init = fn end, {})
	box.extent = extent
	function box:SetDataProvider(list) self.list = list end
	boxes[#boxes + 1] = box
	return box
end
local block = { id = 11, slot = 1, gainText = "Head +24%", label = "Quest", src = { t = "quest", id = 66 }, steps = ns.CharDetail.Steps({ t = "quest", id = 66 }, { itemID = 1, slot = 1 }, env()).steps }
ns.Track = { List = function() return { block, b } end, Of = function() return { block, b } end, Blocks = function() return { block, b } end }
assert(next(CharTracked.PadNodes()) == nil, "not built: no pad nodes")
local host = mock()
CharTracked.Build(host, { open = function() end, show = function() end, update = function() end })
assert(CharTracked.BuildGuide(mock(), function() end), "guide frame")
CharTracked.Reset()
host.scripts.OnShow(host)
local list, gBox = boxes[1], boxes[2]
assert(kinds(list.list) == "item item" and CharTracked.Picked() == block, "first row picked")
for _, e in ipairs(list.list) do
	local row = mock()
	list.init(row, e)
	assert(row.data == e and type(list.extent(nil, e)) == "number")
end
assert(said("Item 11") and said("+24%") and said("Step 1 of 3 · Pick up The Defias Brotherhood from Gryan Stoutmantle in Westfall"), "row texts")
CharTracked.Place(mock(), false)
CharTracked.ShowGuide()
assert(said("+24% over Rough Bronze Helm · Head") and said("0 / 3 steps"), "guide header")
for _, e in ipairs(gBox.list) do
	local row = mock()
	gBox.init(row, e)
	assert(row.data == e and type(gBox.extent(nil, e)) == "number", "guide row " .. e.kind)
end
assert(said("1. The Defias Brotherhood") and said("Pick up from Gryan Stoutmantle") and said("Show on map"), "guide rows")

-- Guide text wraps: the row's extent is the text's wrapped height at the width it draws at, which the row's text gets too,
-- so a long step leaves no gap and is not cut; past the cap (6 lines, 4 for a title) it ends in "…".
local function line(text) return { kind = "line", step = {}, line = { text = text } } end
local short, long = line("Turn in to Bashana"), line("Take the Titan Relic to the Elder Crone in the Thousand Needles, then come back to Bashana Runetotem")
assert(gBox.extent(nil, long) > gBox.extent(nil, short) and gBox.extent(nil, short) == 15, "a long line is taller")
local row = mock()
gBox.init(row, long)
assert(row.text.height == gBox.extent(nil, long) - 3 and row.text.width == 165, "the line draws at its measured size")
assert(gBox.extent(nil, line(string.rep("x", 1000))) == 6 * 12 + 3, "capped at six lines")
local step = { kind = "step", n = 2, step = { title = "Take the Titan Relic to the Elder Crone in the Thousand Needles", state = "current" } }
row = mock()
gBox.init(row, step)
assert(row.title.height == gBox.extent(nil, step) - 8 and row.title.height == 36, "a step title wraps to three lines")
-- Live refresh: level, gear, settings, money, currency and loaded items reload the blocks of a visible view, keep both scroll
-- positions and leave the Guide on its item; a load that only failed reloads nothing (its ask would go round without end).
local reloads, kept, jumps, stubTrack = 0, 0, 0, ns.Track
ns.Track = { List = stubTrack.List, Of = stubTrack.Of, Blocks = function()
	reloads = reloads + 1
	return { { id = 11, slot = 1, gainText = "Head +" .. reloads .. "%", label = "Quest", src = block.src, steps = block.steps }, b }
end }
ScrollBoxConstants = { RetainScrollPosition = "retain" }
for _, x in ipairs({ list, gBox }) do
	function x:SetDataProvider(rows, keep)
		self.list = rows
		if keep == "retain" then kept = kept + 1 end
	end
	function x:ScrollToElementDataIndex() jumps = jumps + 1 end
end
CharTracked.Build(host, { open = function() end, show = function() end, update = CharTracked.ShowGuide })
list = boxes[3]
function list:SetDataProvider(rows, keep)
	self.list = rows
	if keep == "retain" then kept = kept + 1 end
end
function host:IsVisible() return true end
for _, event in ipairs({ "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED", "EG_PREFS_CHANGED", "PLAYER_MONEY", "CURRENCY_DISPLAY_UPDATE", "EG_ITEMS_LOADED" }) do
	reloads, kept, jumps = 0, 0, 0
	if event == "EG_ITEMS_LOADED" then W.fire("ITEM_DATA_LOAD_RESULT", 11, true) end
	ns.Fire(event)
	assert(reloads == 1, event .. ": reloaded once, got " .. reloads)
	assert(CharTracked.Picked().gainText == "Head +1%" and kept == 2 and jumps == 0, event .. ": new gain, scroll kept")
end
W.fire("ITEM_DATA_LOAD_RESULT", 11, false)
ns.Fire("EG_ITEMS_LOADED")
assert(reloads == 1, "a failed load: nothing")
host.IsVisible, ns.Track, ScrollBoxConstants = nil, stubTrack, {}

-- Per spec, on the real store: each spec shows its own list; switching the spec chip (EG_SPEC_CHANGED) refills it.
assert(loadfile(here .. "/../Track.lua"))("GearHerald", ns)
C_Item.GetItemCount, C_Item.IsEquippedItem, time = function() return 0 end, function() return false end, function() return 1 end
ns.CharPage.SlotName = function(slot) return "Slot " .. slot end
local function shownIDs()
	local out = {}
	for i, e in ipairs(list.list) do out[i] = e.kind == "item" and e.block.id or e.kind end
	return table.concat(out, ",")
end
assert(ns.Spec.Current() == "arms")
ns.Track.Add({ itemID = 61, slot = 1, gain = 10 })
assert(ns.Spec.Set("fury"))
ns.Track.Add({ itemID = 62, slot = 2, gain = 12 })
ns.Track.Add({ itemID = 63, slot = 3, gain = 14 })
CharTracked.Reset()
host.scripts.OnShow(host)
assert(shownIDs() == "62,63" and CharTracked.Count() == 2, "fury: " .. shownIDs())
ns.Spec.Set("arms")
host.scripts.OnShow(host)
assert(shownIDs() == "61" and CharTracked.Count() == 1 and CharTracked.Picked().id == 61, "the chip switched to arms: " .. shownIDs())
ns.Spec.Set("fury")
host.scripts.OnShow(host)
assert(shownIDs() == "62,63" and CharTracked.Picked().id == 62, "and back")
-- Untrack in the Guide takes only the shown spec's entry.
ns.Spec.Set("arms")
ns.Track.Add({ itemID = 62, slot = 2, gain = 12 })
host.scripts.OnShow(host)
CharTracked.Select(62)
for _, m in ipairs(made) do if m.text == "Untrack" and m.scripts.OnClick then m.scripts.OnClick(m) end end
assert(not ns.Track.Has(62) and ns.Track.Has(62, "fury"), "untrack: arms only")
sounds = 0
for _, id in ipairs({ 61, 62, 63 }) do ns.Track.Remove(id) end
ns.Spec.Set("auto")
ns.Track = nil
CharTracked.Reset()
host.scripts.OnShow(host)
assert(kinds(list.list) == "empty" and CharTracked.Picked() == nil and said("Nothing tracked yet. Pick an upgrade and press Get Item."), "empty state")
-- Before the first toast: its secure button is built with it.
CharacterMicroButton, CharacterFrame = mock(), mock()
texts, made = {}, {}

local function finish()
	for _, m in ipairs(made) do
		local done = m.scripts.OnFinished
		if done then return done(m) end
	end
	error("no toast animation")
end

-- In combat nothing shows; out of it the first one does, the rest wait their turn.
combat = true
ns.Fire("EG_GEAR_OBTAINED", 21, { id = 21, slot = 1, gainText = "Head +24%" })
ns.Fire("EG_GEAR_OBTAINED", 22, { id = 22, slot = 2, gainText = "Neck New" })
assert(sounds == 0 and #made == 0, "held in combat")
combat = false
W.fire("PLAYER_REGEN_ENABLED")
assert(sounds == 1 and said("Item 21") and said("Head +24%") and said("Gear obtained") and not said("Item 22"), "first after combat")
ns.Fire("EG_GEAR_OBTAINED", 23, { id = 23, slot = 3, gainText = "Shoulder +3%" })
assert(sounds == 1 and not said("Item 23"), "waits while one shows")
finish()
assert(sounds == 2 and said("Item 22") and said("Neck New") and not said("Item 23"), "second after the first fades")
finish()
assert(sounds == 3 and said("Item 23"), "third in order")
finish()
assert(sounds == 3 and played == 31578, "queue empty; gear obtained keeps the epic loot sound")

-- Tracked gear here: the same toast with its own label, the source line where the gain goes, a quest sound.
ns.Fire("EG_TRACKED_HERE", 24, { id = 24 }, { t = "drop" }, "drops from Edwin VanCleef")
assert(sounds == 4 and played == 7 and said("Item 24") and said("Tracked gear here") and said("drops from Edwin VanCleef"), "tracked gear here")
finish()
ns.Fire("EG_GEAR_OBTAINED", 25, { id = 25, slot = 1, gainText = "Head +1%" })
assert(sounds == 5 and played == 31578 and said("Gear obtained"), "the default label returns")
finish()

-- A click opens the item in Gear Herald and dismisses the toast (the next one shows): a here toast fires EG_SHOW_TRACKED,
-- an obtained one EG_SHOW_SLOT with its slot; hover says so; a right click only dismisses.
local opened = {}
ns.On("EG_SHOW_TRACKED", function(id) opened[#opened + 1] = "tracked " .. id end)
ns.On("EG_SHOW_SLOT", function(id, slot) opened[#opened + 1] = "slot " .. id .. " " .. slot end)
local toast
for _, m in ipairs(made) do if m.scripts.OnClick then toast = m end end
ns.Fire("EG_TRACKED_HERE", 26, { id = 26 }, { t = "drop" }, "drops from Edwin VanCleef")
ns.Fire("EG_GEAR_OBTAINED", 27, { id = 27, slot = 3, gainText = "Shoulder +2%" })
toast.scripts.OnEnter(toast)
assert(said("Click to see it in Gear Herald"), "hover tooltip")
toast.scripts.OnClick(toast, "LeftButton")
assert(opened[1] == "tracked 26" and said("Item 27"), "here toast click: EG_SHOW_TRACKED, the next toast shows")
toast.scripts.OnClick(toast, "LeftButton")
assert(opened[2] == "slot 27 3" and not toast.shown, "obtained toast click: EG_SHOW_SLOT, dismissed")
ns.Fire("EG_TRACKED_HERE", 28, { id = 28 }, { t = "drop" }, "drops from Edwin VanCleef")
toast.scripts.OnClick(toast, "RightButton")
assert(#opened == 2 and not toast.shown, "right click only dismisses")
-- CharTracked.Toast: an entry with its own name, icon and event (the Herald Tips toast); its click fires that event.
local tipsOpened = 0
ns.On("EG_SHOW_TIPS", function() tipsOpened = tipsOpened + 1 end)
CharTracked.Toast({ label = "Herald Tips", name = "3 upgrades", icon = 1, event = "EG_SHOW_TIPS", gainText = "Press C" })
assert(said("Herald Tips") and said("3 upgrades"), "the tips toast")
toast.scripts.OnClick(toast, "LeftButton")
assert(tipsOpened == 1 and #opened == 2 and not toast.shown, "its click: EG_SHOW_TIPS")

-- The secure button over the toast: clicks CharacterMicroButton while the window is closed, no secure action while it is
-- open (a click would close it); its PostClick is the toast click; it hides on PLAYER_REGEN_DISABLED (the toast stays,
-- its own click says Press C) and comes back after the fight while the toast is still up.
local overlay
for _, m in ipairs(made) do if m.scripts.PostClick then overlay = m end end
assert(overlay and overlay.attrs.clickbutton1 == CharacterMicroButton and not overlay.shown, "secure button, hidden with no toast")
ns.Fire("EG_TRACKED_HERE", 29, { id = 29 }, { t = "drop" }, "drops from Edwin VanCleef")
assert(overlay.shown and toast.shown, "shown with the toast")
CharacterFrame:Hide()
overlay.scripts.PreClick(overlay, "LeftButton")
assert(overlay.attrs.type1 == "click", "window closed: clicks the micro button")
CharacterFrame:Show()
overlay.scripts.PreClick(overlay, "LeftButton")
assert(overlay.attrs.type1 == nil, "window open: no secure action")
overlay.scripts.PostClick(overlay, "LeftButton")
assert(opened[3] == "tracked 29" and not toast.shown and not overlay.shown, "PostClick arms the view and dismisses")
ns.Fire("EG_TRACKED_HERE", 30, { id = 30 }, { t = "drop" }, "drops from Edwin VanCleef")
texts = {}
overlay.scripts.OnEnter(overlay)
assert(said("Click to see it in Gear Herald"), "hover through the secure button")
W.fire("PLAYER_REGEN_DISABLED")
assert(not overlay.shown and toast.shown, "combat: the secure button hides, the toast stays")
W.fire("PLAYER_REGEN_ENABLED")
assert(overlay.shown, "back after the fight")
overlay.scripts.PostClick(overlay, "RightButton")
assert(#opened == 3 and not toast.shown and not overlay.shown, "right click only dismisses")
-- An obtained toast without a slot opens the page itself: EG_SHOW_SLOT would drop it after the window opened.
ns.On("EG_TOGGLE_WINDOW", function() opened[#opened + 1] = "window" end)
ns.Fire("EG_GEAR_OBTAINED", 31)
toast.scripts.OnClick(toast, "LeftButton")
assert(opened[4] == "window" and #opened == 4, "no slot: EG_TOGGLE_WINDOW")

-- The secure buttons act on the stroke the ActionButtonUseKeyDown cvar picks; ours follow it (in game: cvar 1, down).
local savedCVar = GetCVarBool
GetCVarBool = function() return true end
assert(ns.ActsOn(true) and not ns.ActsOn(false), "key down: act on the down stroke")
local downs = #opened
overlay:Show()
overlay.scripts.PostClick(overlay, "LeftButton", false)
assert(#opened == downs, "the up stroke does nothing when the cvar says down")
GetCVarBool = function() return false end
assert(ns.ActsOn(false) and not ns.ActsOn(true), "key up: act on the up stroke")
GetCVarBool = savedCVar

for _, name in ipairs(SAVED) do _G[name] = saved[name] end
