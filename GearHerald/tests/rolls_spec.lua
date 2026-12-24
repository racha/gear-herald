-- Need/Greed advice on loot rolls (UI/Rolls.lua): lua tests/rolls_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."

local W = dofile(here .. "/wow.lua")(here .. "/..", { class = "WARRIOR", level = 30 })
local ns = W.ns
W.login()

-- Frames with just what Rolls.lua calls.
local function region()
	local r = { shown = true }
	function r:SetText(t) self.text = t end
	function r:SetTextColor(...) self.color = { ... } end
	function r:SetPoint() end
	function r:SetJustifyH() end
	return r
end
local made = {}
function CreateFrame()
	local f = { shown = true, level = 0 }
	function f:EnableMouse() end
	function f:SetAllPoints() end
	function f:SetScript() end
	function f:SetFrameLevel(n) self.level = n end
	function f:GetFrameLevel() return self.level end
	function f:Show() self.shown = true end
	function f:Hide() self.shown = false end
	function f:IsShown() return self.shown end
	function f:CreateFontString() self.fs = region() return self.fs end
	made[#made + 1] = f
	return f
end
local function color(name) return { GetRGB = function() return name end } end
GREEN_FONT_COLOR, GRAY_FONT_COLOR = color("green"), color("gray")

local hooks = {}
function hooksecurefunc(name, fn) hooks[name] = fn end
GroupLootFrame_OnShow, GroupLootFrame_SetupItemDisplay, GroupLootFrame_OnHide = function() end, function() end, function() end

local function rollFrame()
	local f = CreateFrame()
	f.shown, f.level, f.Name = false, 10, region()
	f.IsShown = function(self) return self.shown end
	return f
end
GroupLootFrame1 = rollFrame()

-- Roll data per rollID: link and canNeed.
local rolls = { [7] = { link = "|cff0070dd|Hitem:111:0|h[Blade]|h|r", canNeed = true } }
function GetLootRollItemLink(id) return rolls[id] and rolls[id].link end
function GetLootRollItemInfo(id)
	local r = rolls[id]
	if r then return 1, "Blade", 1, 3, false, r.canNeed, true end
end

-- Arrows.lua makes one frame at load; the label checks below count from after it.
assert(loadfile(here .. "/../UI/Arrows.lua"))("GearHerald", ns)
assert(loadfile(here .. "/../UI/Rolls.lua"))("GearHerald", ns)
local R = ns.Rolls
local function advice(v, canNeed, ignored, ahead) return R.Advice(v, { canNeed = canNeed, ignored = ignored, level = 20, ahead = ahead }) end

-- Advice: every case.
local upgrade = { canUse = true, upgrade = true, gain = 14.4 }
local a = advice(upgrade, true, false)
assert(a.text == "Need · +14%" and a.color == "GREEN_FONT_COLOR", "upgrade")
a = advice({ canUse = true, upgrade = true, empty = true, gain = 1 }, true, false)
assert(a.text == "Need · New" and a.color == "GREEN_FONT_COLOR", "empty slot")
a = advice({ canUse = true, upgrade = false, gain = 1 }, true, false)
assert(a.text == "Greed" and a.color == "GRAY_FONT_COLOR", "usable, not an upgrade")
a = advice(upgrade, false, false)
assert(a.text == "Greed", "an upgrade the player can't need")
a = advice({ canUse = false, reason = "class", upgrade = true, gain = 40 }, true, false)
assert(a.text == "Greed · not for you" and a.color == "GRAY_FONT_COLOR", "not wearable")
a = advice(upgrade, true, true)
assert(a.text == "Greed", "ignored item")
assert(advice(nil, true, false) == nil, "no verdict")
assert(advice({ canUse = true, reason = "slot" }, true, false) == nil, "not gear")

-- Every source set to Never: the item drops right here, so it reads as any other upgrade.
a = advice({ canUse = true, upgrade = false, reason = "source", gain = 74 }, true, false)
assert(a.text == "Need · +74%" and a.color == "GREEN_FONT_COLOR", a.text)
assert(advice({ canUse = true, upgrade = false, reason = "source", gain = 1, empty = true }, true, false).text == "Need · New")
assert(advice({ canUse = true, upgrade = false, reason = "source", gain = 2 }, true, false).text == "Greed")
-- Wearable soon (level 20): the level it can be worn at, within 10 levels or the look-ahead.
local function soon(from, o)
	local v = { canUse = false, reason = "level", upgrade = true, gain = 31, fromLevel = from }
	for k, x in pairs(o or {}) do v[k] = x end
	return v
end
a = advice(soon(27), true, false)
assert(a.text == "Need · +31% at 27" and a.color == "GREEN_FONT_COLOR", a.text)
assert(advice(soon(27, { empty = true }), true, false).text == "Need · New at 27")
assert(advice(soon(27, { upgrade = false, reason = "source" }), true, false).text == "Need · +31% at 27", "source Never, level-gated")
assert(advice(soon(31), true, false).text == "Greed · not for you" and advice(soon(31), true, false, 12).text == "Need · +31% at 31", "the window")
assert(advice(soon(24), true, false, 3).text == "Greed · not for you", "a look-ahead of 3")
assert(advice(soon(27), false, false).text == "Greed · not for you", "can't need")
assert(advice(soon(27), true, true).text == "Greed", "ignored")
assert(advice(soon(27, { upgrade = false }), true, false).text == "Greed · not for you", "no upgrade")

-- Install hooks all three Blizzard functions.
R.Install()
assert(hooks.GroupLootFrame_OnShow and hooks.GroupLootFrame_SetupItemDisplay and hooks.GroupLootFrame_OnHide, "hooks")

-- A stub roll frame shows and hides the label.
local verdicts = { [rolls[7].link] = upgrade }
ns.Score.ForLink = function(link) return verdicts[link] end
local frame = GroupLootFrame1
frame.rollID, frame.shown = 7, true
hooks.GroupLootFrame_OnShow(frame)
local lbl = made[#made]
assert(lbl.shown and lbl.level == 15, "label frame up, five levels above the roll frame")
assert(lbl.fs.text == "Need · +14%" and lbl.fs.color[1] == "green", "upgrade label")

-- A new roll in the same frame re-reads; a gone link hides.
rolls[8] = { link = "|Hitem:222:0|h[Ring]|h", canNeed = true }
verdicts[rolls[8].link] = { canUse = false, reason = "class" }
frame.rollID = 8
hooks.GroupLootFrame_SetupItemDisplay(frame)
assert(lbl.shown and lbl.fs.text == "Greed · not for you" and lbl.fs.color[1] == "gray", "second roll")
frame.rollID = 9
hooks.GroupLootFrame_SetupItemDisplay(frame)
assert(not lbl.shown, "no link, no label")

-- The live label hands over the player's level and the look-ahead.
verdicts[rolls[8].link] = { canUse = false, reason = "level", upgrade = true, gain = 31, fromLevel = 37 }
frame.rollID = 8
hooks.GroupLootFrame_SetupItemDisplay(frame)
assert(lbl.fs.text == "Need · +31% at 37", lbl.fs.text)

-- An ignored item reads Greed.
frame.rollID = 7
ns.Suggest.Ignore(111, true)
hooks.GroupLootFrame_SetupItemDisplay(frame)
assert(lbl.shown and lbl.fs.text == "Greed", "ignored")
ns.Suggest.Ignore(111, false)

-- The pref off hides the label and keeps it hidden; a roll frame that hides takes it away.
hooks.GroupLootFrame_SetupItemDisplay(frame)
assert(lbl.shown and lbl.fs.text == "Need · +14%")
ns.db.prefs.rollAdvice = false
ns.Fire("EG_PREFS_CHANGED")
assert(not lbl.shown, "pref off")
hooks.GroupLootFrame_OnShow(frame)
assert(not lbl.shown, "pref off stays off")
ns.db.prefs.rollAdvice = true
ns.Fire("EG_PREFS_CHANGED")
assert(lbl.shown, "pref back on")
frame.shown = false
hooks.GroupLootFrame_OnHide(frame)
assert(not lbl.shown, "roll frame hidden")

-- A hook on a frame that isn't one of GroupLootFrame1..4 (the gamepad cards) does nothing.
local before = #made
hooks.GroupLootFrame_OnShow(rollFrame())
assert(#made == before + 1, "only the stray frame itself was made")

-- The pref is a real default and survives the repair pass.
assert(ns.DEFAULT_PREFS.rollAdvice == true)
