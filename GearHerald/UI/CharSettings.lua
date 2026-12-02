-- Gear Herald settings list: behind the character page's cog, in the left pane's list area. Every change writes
-- ns.db.prefs and fires EG_PREFS_CHANGED, so the page behind it refreshes at once. Own frames with the dropdown and
-- minimal checkbox art; no Blizzard Settings or Menu code.
--   CharSettings.ROWS        the rows in order: { kind = "section"|"stepper"|"check"|"cycle"|"profile"|"edit"|"ignored"|"buttons",
--                            label, key? (prefs key), source? (prefs.src kind; a check row is on unless that source is Never),
--                            weights? (the "profile" row, Stat weights: the ns.StatWeights profile), options?, text? (a profile
--                            row's values and their words), min?, max?, default?, value?(v) -> text, help? (text, or fn(data) -> text) }.
--                            The edit row ("Edit weights") opens the weights editor in the same list.
--   CharSettings.Build(host, actions)  fills host with the list; actions = { done(), help(owner, label, text) }.
--   CharSettings.Rows(ignored, open)  pure: ROWS, and under the "ignored" row while open one { kind = "restore", itemID }
--                            per hidden item (lowest id first) and a { kind = "restoreAll" } row.
--   CharSettings.EditorRows(class, specKey)  the weights editor: a section "Stat weights · <spec label>", one stepper per
--                            ns.StatWeights.Keys stat ({ stat, specKey }, value in tenths 0..30 shown "×1.0", help = the
--                            effective weight at the player's level), then { kind = "editButtons" } (Reset, Back).
--   CharSettings.Back() -> bool  closes the editor back to the settings list; false when it was not open (pad B).
--   CharSettings.PadStep(row, value, dir) -> value  pure: a stepper's value moved by dir (-1 | 1) and clamped to min..max,
--                            a cycle's value moved by dir through its options (default the source prefs), wrapping.
--   CharSettings.PadNodes()  the pad nodes (UI/Pad.lua) of the visible rows; {} before Build.
local _, ns = ...
local CharSettings = {}
ns.CharSettings = CharSettings

local NONE = {}
local HEIGHT = { section = 28, stepper = 30, check = 30, cycle = 26, profile = 26, edit = 30, buttons = 34, editButtons = 34, ignored = 30, restore = 26, restoreAll = 30 }
local CYCLE = { "prefer", "normal", "avoid", "never" }
-- A profile row (Stat weights) is a cycle over its own options.
local CYCLES = { cycle = true, profile = true }
local CYCLE_TEXT = { prefer = "Prefer", normal = "Normal", avoid = "Avoid", never = "Never" }
local CYCLE_COLOR = { prefer = "GREEN_FONT_COLOR", normal = "HIGHLIGHT_FONT_COLOR", avoid = "ORANGE_FONT_COLOR", never = "RED_FONT_COLOR" }
local BAND = { Easy = "GREEN_FONT_COLOR", Moderate = "YELLOW_FONT_COLOR", Hard = "RED_FONT_COLOR" }
local SOURCE_LABEL = {
	quest = "Quest", vendor = "Vendor", ah = "Auction House", bank = "In your bank", world = "World drop", rare = "Rare drop", dungeon = "Dungeon", raid = "Raid",
	craft = "Crafted", rep = "Reputation vendor", pvp = "PvP vendor", unknown = "Unknown source",
}
local SOURCE_HELP = "Prefer: counts as easier. Normal: as rated. Avoid: counts as harder, listed last. Never: hidden."
local PROFILE_TEXT = { leveling = "Default", custom = "Custom" }
local TIMES = "\195\151"
local STAT = {
	str = ITEM_MOD_STRENGTH_SHORT or "Strength", agi = ITEM_MOD_AGILITY_SHORT or "Agility", sta = ITEM_MOD_STAMINA_SHORT or "Stamina",
	int = ITEM_MOD_INTELLECT_SHORT or "Intellect", spi = ITEM_MOD_SPIRIT_SHORT or "Spirit", ap = ITEM_MOD_ATTACK_POWER_SHORT or "Attack Power",
	rap = ITEM_MOD_RANGED_ATTACK_POWER_SHORT or "Ranged Attack Power", sp = ITEM_MOD_SPELL_POWER_SHORT or "Spell Power",
	heal = ITEM_MOD_SPELL_HEALING_DONE_SHORT or "Healing", hit = ITEM_MOD_HIT_RATING_SHORT or "Hit Rating",
	crit = ITEM_MOD_CRIT_RATING_SHORT or "Critical Strike Rating", haste = ITEM_MOD_HASTE_RATING_SHORT or "Haste Rating",
	expertise = ITEM_MOD_EXPERTISE_RATING_SHORT or "Expertise Rating", def = ITEM_MOD_DEFENSE_SKILL_RATING_SHORT or "Defense Rating",
	dodge = ITEM_MOD_DODGE_RATING_SHORT or "Dodge Rating", parry = ITEM_MOD_PARRY_RATING_SHORT or "Parry Rating",
	block = ITEM_MOD_BLOCK_RATING_SHORT or "Block Rating", blockvalue = ITEM_MOD_BLOCK_VALUE_SHORT or "Block Value",
	mp5 = ITEM_MOD_MANA_REGENERATION_SHORT or "Mana per 5 sec.", hp5 = ITEM_MOD_HEALTH_REGENERATION_SHORT or "Health per 5 sec.",
	armor = ARMOR or "Armor", dps = "Weapon DPS", rdps = "Ranged DPS", wand = "Wand DPS",
}

local function effortText(v)
	local word = ns.Effort.Word(v)
	return _G[BAND[word]]:WrapTextInColorCode(v .. " · " .. word)
end

local function aheadText(v)
	if v == 0 then return "Off" end
	return "+" .. v .. (v == 1 and " level" or " levels")
end

local ROWS = {
	{ kind = "section", label = "General" },
	{ kind = "stepper", label = "Upgrades per slot", key = "perSlot", min = 1, max = 10, default = 3, help = "How many upgrades each slot lists." },
	{ kind = "stepper", label = "Show upgrades ahead", key = "ahead", min = 0, max = 5, default = 0, value = aheadText, help = "Also list upgrades you can wear up to this many levels above you." },
	{ kind = "stepper", label = "Max effort", key = "maxEffort", min = 1, max = 5, default = 5, value = effortText, help = "Hides anything harder to get than this." },
	{ kind = "stepper", label = "Slot is behind after", key = "behind", min = 3, max = 20, default = 8, value = function(v) return v .. " levels" end, help = "Marks a slot when its item is this many levels under you." },
	{ kind = "check", label = "Only this zone", key = "onlyZone", help = "Lists only upgrades you can get in the zone you are in." },
	{ kind = "check", label = "Alert when a tracked item is here", key = "alertZone", default = true, help = "Says so once when you enter a zone where a tracked item can be got." },
	{ kind = "check", label = "Solo play", key = "solo", default = true, help = "Counts stamina and armor a little more while levelling." },
	{ kind = "profile", label = "Stat weights", weights = true, options = { "leveling", "custom" }, text = PROFILE_TEXT, help = "Which stat values score your gear. Custom lets you change each stat for your spec." },
	{ kind = "edit", label = "Edit weights", help = "Change how much each stat counts for your spec." },
	{ kind = "check", label = "Tooltip lines", key = "tooltip", default = true, help = "Adds the upgrade line to item tooltips." },
	{ kind = "check", label = "Need/Greed advice on loot rolls", key = "rollAdvice", default = true, help = "Adds Need or Greed above the item name on loot roll windows. It never rolls for you." },
	{ kind = "check", label = "Scan when the Auction House opens", key = "ahAuto", help = "Runs the Upgrades scan each time you open the AH, at most every 15 minutes." },
	{ kind = "ignored", label = "Ignored items", help = "Items you hid with the eye icon in an upgrade's detail. Show lists them so you can restore them." },
	{ kind = "section", label = "Sources" },
}
for _, kind in ipairs(ns.SOURCES or NONE) do
	if kind ~= "event" then ROWS[#ROWS + 1] = { kind = "cycle", label = SOURCE_LABEL[kind] or kind, source = kind, help = SOURCE_HELP } end
end
ROWS[#ROWS + 1] = { kind = "check", label = "Show seasonal and event items", source = "event", help = "Lists items from seasonal events (Never keeps them hidden, the default)." }
ROWS[#ROWS + 1] = { kind = "buttons" }
CharSettings.ROWS = ROWS

local box, actions, open, editing

local function multText(v) return string.format("%s%.1f", TIMES, v / 10) end

local get

-- The effective weight: the profile's, after the level and solo modifiers, times the multiplier.
local function weightHelp(data)
	local level, _, class = UnitLevel("player"), UnitClass("player")
	if ns.Secret(level) or ns.Secret(class) then return nil end

	local w = ns.Score.WeightsFor(class, data.specKey, level, ns.db.prefs.solo) or NONE
	return string.format("%s: worth %.2f per point at level %d (%s)", data.label, w[data.stat] or 0, level, multText(get(data)))
end

function CharSettings.EditorRows(class, specKey)
	local spec = ns.Weights[class] and ns.Weights[class][specKey]
	local out = { { kind = "section", label = "Stat weights" .. (spec and " \194\183 " .. spec.label or "") } }
	for _, stat in ipairs(spec and ns.StatWeights.Keys(class, specKey) or NONE) do
		out[#out + 1] = { kind = "stepper", label = STAT[stat] or stat, stat = stat, specKey = specKey, min = 0, max = 30, value = multText, help = weightHelp }
	end
	out[#out + 1] = { kind = "editButtons" }
	return out
end

function CharSettings.Rows(ignored, showing)
	local ids, out = {}, {}
	for id in pairs(ignored) do ids[#ids + 1] = id end
	table.sort(ids)
	for _, data in ipairs(ROWS) do
		out[#out + 1] = data
		if data.kind == "ignored" and showing and ids[1] then
			for _, id in ipairs(ids) do out[#out + 1] = { kind = "restore", itemID = id } end
			out[#out + 1] = { kind = "restoreAll" }
		end
	end
	return out
end

get = function(data)
	local prefs = ns.db.prefs
	if data.weights then return (ns.StatWeights.Store() or NONE).profile or ns.DEFAULT_WEIGHTS end
	if data.stat then
		local w = ns.StatWeights.Store() or NONE
		return math.floor((((w.mult or NONE)[data.specKey] or NONE)[data.stat] or 1) * 10 + 0.5)
	end
	if data.source then
		local v = (prefs.src or NONE)[data.source] or ((ns.DEFAULT_PREFS or NONE).src or NONE)[data.source]
		if data.kind == "check" then return (v or "never") ~= "never" end
		return v or "normal"
	end

	local v = prefs[data.key]
	if v == nil then v = (ns.DEFAULT_PREFS or NONE)[data.key] end
	if v == nil then v = data.default end
	return v
end

-- The weights rows write through ns.StatWeights, which fires its own messages.
local function set(data, v)
	if data.weights then return ns.StatWeights.SetProfile(v) end
	if data.stat then return ns.StatWeights.SetMult(data.specKey, data.stat, v / 10) end
	local prefs = ns.db.prefs
	if data.source then
		prefs.src[data.source] = data.kind == "check" and (v and "normal" or "never") or v
	else
		prefs[data.key] = v
	end
	ns.Fire("EG_PREFS_CHANGED")
end

local function rows()
	if not editing then return CharSettings.Rows(ns.Suggest.Ignored(), open) end

	local _, class = UnitClass("player")
	return CharSettings.EditorRows(class, ns.Spec.Current())
end

-- top: a view switch (editor in or out) starts at the top and moves the pad focus onto the new rows.
local function refill(top)
	box:SetDataProvider(CreateDataProvider(rows()), top and ScrollBoxConstants.DiscardScrollPosition or ScrollBoxConstants.RetainScrollPosition)
	if top and ns.Pad then ns.Pad.Refresh() end
end

local function openEditor()
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	editing = true
	refill(true)
end

function CharSettings.Back()
	if not editing then return false end

	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	editing = false
	refill(true)
	return true
end

local function resetWeights()
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	ns.StatWeights.Reset()
	refill()
end

ns.On("EG_SPEC_CHANGED", function() if editing and box and box:IsVisible() then refill(true) end end)

local function toggleIgnored()
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	open = not open
	refill()
end

local function restore(button)
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	ns.Suggest.Ignore(button:GetParent().data.itemID, false)
	refill()
end

local function restoreAll()
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	local ids = {}
	for id in pairs(ns.Suggest.Ignored()) do ids[#ids + 1] = id end
	for _, id in ipairs(ids) do ns.Suggest.Ignore(id, false) end
	refill()
end

local function defaults()
	local D = ns.DEFAULT_PREFS
	if not D then return end

	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	local prefs = ns.db.prefs
	for key, v in pairs(D) do
		if type(v) == "table" then
			local copy = {}
			for k, x in pairs(v) do copy[k] = x end
			v = copy
		end
		prefs[key] = v
	end
	ns.Fire("EG_PREFS_CHANGED")
	refill()
end

local function enter(self)
	local row = self.row or self
	local data = row.data
	local text = data and data.help
	if type(text) == "function" then text = text(data) end
	if text then actions.help(self, data.label, text) end
	if self.help then actions.help(self, self:GetText(), self.help) end
end

local function leave(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end

local init

function CharSettings.PadStep(data, v, dir)
	if not CYCLES[data.kind] then return math.max(data.min, math.min(data.max, v + dir)) end

	local list = data.options or CYCLE
	local at = data.options and 1 or 2
	for i, name in ipairs(list) do if name == v then at = i end end
	return list[(at - 1 + dir) % #list + 1]
end

local function step(arrow)
	local row = arrow.row
	local data = row.data
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	set(data, CharSettings.PadStep(data, get(data), arrow.dir))
	if row.data ~= data then return end

	init(row, data)
	if data.stat then enter(arrow) end
end

-- Dropdown arrow button (MenuTemplates' common-dropdown-c-button art), its icon greyed at the range end.
local function makeArrow(row, dir)
	local b = CreateFrame("Button", nil, row)
	b:SetSize(22, 22)
	b.row, b.dir = row, dir
	b.atlas = dir < 0 and "common-dropdown-icon-back" or "common-dropdown-icon-next"
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAtlas("common-dropdown-c-button", true)
	b.bg:SetPoint("CENTER")
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("CENTER")
	b:SetScript("OnEnter", function(self)
		self.bg:SetAtlas("common-dropdown-c-button-hover-2", true)
		enter(self)
	end)
	b:SetScript("OnLeave", function(self)
		self.bg:SetAtlas("common-dropdown-c-button", true)
		leave(self)
	end)
	b:SetScript("OnClick", step)
	return b
end

local function setArrow(b, enabled)
	b:SetEnabled(enabled)
	b.icon:SetAtlas(b.atlas .. (enabled and "" or "-disabled"), true)
end

local function makeButton(row, label, help, onClick)
	local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	b:SetSize(96, 22)
	b:SetText(label)
	b.help = help
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", enter)
	b:SetScript("OnLeave", leave)
	return b
end

-- One frame kind for every row (the pool mixes them while scrolling); each init shows only its own parts.
local function build(row)
	row:EnableMouse(true)
	row:SetScript("OnEnter", enter)
	row:SetScript("OnLeave", leave)
	row.band = row:CreateTexture(nil, "BACKGROUND")
	row.band:SetAtlas("common-button-list-collapseExpand")
	row.band:SetAllPoints()
	row.heading = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	row.heading:SetPoint("LEFT", 10, 0)
	row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.label:SetPoint("LEFT", 10, 0)
	row.next = makeArrow(row, 1)
	row.next:SetPoint("RIGHT", -8, 0)
	row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.value:SetWidth(96)
	row.value:SetJustifyH("CENTER")
	row.value:SetPoint("RIGHT", row.next, "LEFT", 0, 0)
	row.prev = makeArrow(row, -1)
	row.prev:SetPoint("RIGHT", row.value, "LEFT", 0, 0)
	row.check = CreateFrame("CheckButton", nil, row, "MinimalCheckboxArtTemplate")
	row.check:SetSize(24, 24)
	row.check:SetPoint("RIGHT", -8, 0)
	row.check.row = row
	row.check:SetScript("OnEnter", enter)
	row.check:SetScript("OnLeave", leave)
	row.check:SetScript("OnClick", function(self)
		local on = self:GetChecked()
		PlaySound(on and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		set(row.data, not not on)
	end)
	row.tour = makeButton(row, "Tour", "Shows the Gear Herald tour again.", function() if ns.Guide then ns.Guide.Start() end end)
	row.tour:SetPoint("LEFT", 10, 0)
	row.defaults = makeButton(row, "Defaults", "Puts every setting back to its default.", defaults)
	row.defaults:SetPoint("LEFT", row.tour, "RIGHT", 6, 0)
	row.done = makeButton(row, DONE or "Done", "Back to the upgrade list.", function() actions.done() end)
	row.done:SetPoint("RIGHT", -8, 0)
	row.show = makeButton(row, "Show", nil, toggleIgnored)
	row.show:SetPoint("RIGHT", -8, 0)
	row.restore = makeButton(row, "Restore", nil, restore)
	row.restore:SetSize(70, 20)
	row.restore:SetPoint("RIGHT", -8, 0)
	row.item = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.item:SetJustifyH("LEFT")
	row.item:SetWordWrap(false)
	row.item:SetPoint("LEFT", 24, 0)
	row.item:SetPoint("RIGHT", row.restore, "LEFT", -6, 0)
	row.all = makeButton(row, "Restore all", "Shows every hidden item in the suggestions again.", restoreAll)
	row.all:SetPoint("RIGHT", -8, 0)
	row.edit = makeButton(row, "Edit", "Change how much each stat counts for your spec.", openEditor)
	row.edit:SetPoint("RIGHT", -8, 0)
	row.reset = makeButton(row, RESET or "Reset", "Puts every stat back to " .. multText(10) .. " and the profile you started from.", resetWeights)
	row.reset:SetPoint("LEFT", 10, 0)
	row.back = makeButton(row, BACK or "Back", "Back to the settings.", CharSettings.Back)
	row.back:SetPoint("RIGHT", -8, 0)
end

init = function(row, data)
	if not row.band then build(row) end
	row.data = data
	local kind = data.kind
	local stepped = kind == "stepper" or CYCLES[kind]
	row.band:SetShown(kind == "section")
	row.heading:SetShown(kind == "section")
	row.heading:SetText(data.label or "")
	row.label:SetShown(stepped or kind == "check" or kind == "ignored" or kind == "edit")
	row.label:SetText(data.label or "")
	row.show:SetShown(kind == "ignored")
	row.restore:SetShown(kind == "restore")
	row.item:SetShown(kind == "restore")
	row.all:SetShown(kind == "restoreAll")
	row.edit:SetShown(kind == "edit")
	row.reset:SetShown(kind == "editButtons")
	row.back:SetShown(kind == "editButtons")
	if kind == "ignored" then
		local n = 0
		for _ in pairs(ns.Suggest.Ignored()) do n = n + 1 end
		row.label:SetText(string.format("%s (%d)", data.label, n))
		row.show:SetText(open and n > 0 and (HIDE or "Hide") or (SHOW or "Show"))
		row.show:SetEnabled(n > 0)
	end
	if kind == "restore" then ns.CharPage.SetName(row.item, data.itemID, function() if row.data == data then init(row, data) end end) end
	row.prev:SetShown(stepped)
	row.next:SetShown(stepped)
	row.value:SetShown(stepped)
	row.check:SetShown(kind == "check")
	row.tour:SetShown(kind == "buttons")
	row.defaults:SetShown(kind == "buttons" and ns.DEFAULT_PREFS ~= nil)
	row.done:SetShown(kind == "buttons")
	if kind == "check" then row.check:SetChecked(get(data) == true) end
	if not stepped then return end

	local v = get(data)
	if CYCLES[kind] then
		setArrow(row.prev, true)
		setArrow(row.next, true)
		local text = data.text and data.text[v] or CYCLE_TEXT[v] or v
		return row.value:SetText(_G[not data.text and CYCLE_COLOR[v] or "HIGHLIGHT_FONT_COLOR"]:WrapTextInColorCode(text))
	end
	setArrow(row.prev, v > data.min)
	setArrow(row.next, v < data.max)
	row.value:SetText(data.value and data.value(v) or tostring(v))
end

function CharSettings.Build(host, handlers)
	actions = handlers
	box = ns.CharPage.ScrollList(host, function(_, data) return HEIGHT[data.kind] end, function(factory) factory("Frame", init) end)
	host:SetScript("OnShow", function() refill() end)
	host:SetScript("OnHide", function() editing = false end)
	refill()
end

-- A disabled arrow is the range end; the press is still ours, so focus does not slide off the stepper.
local function padStep(row, dir)
	local arrow = dir < 0 and row.prev or row.next
	if arrow:IsEnabled() then step(arrow) end
end

function CharSettings.PadNodes()
	local out = {}
	if not box then return out end

	box:ForEachFrame(function(row, data)
		local kind, index = data.kind, box:FindElementDataIndex(data)
		local function add(region, key, select, onDir)
			out[#out + 1] = { region = region, key = key, select = select, onDir = onDir, box = box, index = index }
			return out[#out]
		end
		local key = data.label or data.itemID or kind
		if kind == "stepper" then
			add(row, key, nil, function(dir) padStep(row, dir) end).noSide = true
		elseif CYCLES[kind] then
			add(row, key, function() padStep(row, 1) end, function(dir) padStep(row, dir) end)
		elseif kind == "check" then
			add(row, key, function() row.check:Click() end)
		elseif kind == "ignored" then
			add(row, key, function() if row.show:IsEnabled() then toggleIgnored() end end)
		elseif kind == "restore" then
			add(row, key, function() restore(row.restore) end)
		elseif kind == "restoreAll" then
			add(row, key, restoreAll)
		elseif kind == "edit" then
			add(row, key, openEditor)
		elseif kind == "editButtons" then
			add(row.reset, "weights:reset")
			add(row.back, "weights:back")
		elseif kind == "buttons" then
			for _, name in ipairs({ "tour", "defaults", "done" }) do add(row[name], name) end
		end
	end)
	return out
end
