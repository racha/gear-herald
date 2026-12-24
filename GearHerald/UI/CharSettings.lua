-- Gear Herald settings list: the character page's Settings tab, in the left pane's list area. Every change writes
-- ns.db.prefs (a char row ns.Char()) and fires EG_PREFS_CHANGED, so the page behind it refreshes at once. Own frames with
-- the dropdown and minimal checkbox art; no Blizzard Settings or Menu code.
--   CharSettings.ROWS        the rows in order: { kind = "section"|"stepper"|"check"|"cycle"|"profile"|"dropdown"|"edit"|"ignored"|"dismissed"|
--                            "buttons", label, key? (prefs key; with char = true an ns.Char() key), source? (prefs.src kind; a
--                            check row is on unless that source is Never), weights? (the "profile" row, Stat weights: the
--                            current spec's ns.StatWeights choice), options? (a list, or fn() -> list), text? (a profile or
--                            dropdown row's words for its values, a table or fn(v) -> string; others show as they are),
--                            min?, max?, step? (1), default?, value?(v) -> text, help? (text, or fn(data) -> text), tipsOn? (shown only
--                            while prefs.tips is not "off": the "When to tip" rows) }.
--                            The edit row ("Edit weights") opens the weights editor in the same list. A dropdown row is a
--                            profile row shown as a dropdown: a click (pad A) opens one shared popup of its options, the
--                            active one ticked; pad left/right step it like a profile row.
--   CharSettings.Build(host, actions)  fills host with the list; actions = { help(owner, label, text) }.
--   CharSettings.Rows(ignored, open, tipsOff?)  pure: ROWS (without the tipsOn rows when tipsOff), and under the "ignored"
--                            row while open one { kind = "restore", itemID } per hidden item (lowest id first) and a
--                            { kind = "restoreAll" } row.
--   CharSettings.EditorRows(class, specKey)  the weights editor: a section "Stat weights · <spec label>", the Stat weights
--                            row, one { kind = "weight", stat, specKey } per StatWeights.Keys stat (Default: the number,
--                            read-only; a custom profile: an edit box, 0..20, saved on Enter or focus loss), then
--                            { kind = "weightButtons" } (Default: Copy to new profile, Import; custom: New, Import, Export)
--                            and { kind = "editButtons" } (Delete for a custom profile, Back), or { kind = "confirmDelete" }.
--   CharSettings.Popup()     the Import/Export box (own frame on UIParent, DIALOG); nil before its first use.
--   CharSettings.Back() -> bool  closes the editor back to the settings list; false when it was not open (pad B).
--   CharSettings.PadStep(row, value, dir) -> value  pure: a stepper's value moved by dir (-1 | 1) times its step and clamped to min..max,
--                            a cycle's value moved by dir through its options (default the source prefs), wrapping.
--   CharSettings.PadNodes()  the pad nodes (UI/Pad.lua) of the visible rows; {} before Build.
local _, ns = ...
local CharSettings = {}
ns.CharSettings = CharSettings

local NONE = {}
local HEIGHT = {
	section = 28, stepper = 30, check = 30, cycle = 26, profile = 26, dropdown = 30, edit = 30, buttons = 34, editButtons = 34, ignored = 30, dismissed = 30, restore = 26, restoreAll = 30,
	weight = 26, weightButtons = 34, confirmDelete = 34,
}
local CYCLE = { "prefer", "normal", "avoid", "never" }
-- A profile row (Stat weights, arrow corner and size) and a dropdown row are a cycle over their own options.
local CYCLES = { cycle = true, profile = true, dropdown = true }
local CYCLE_TEXT = { prefer = "Prefer", normal = "Normal", avoid = "Avoid", never = "Never" }
local CYCLE_COLOR = { prefer = "GREEN_FONT_COLOR", normal = "HIGHLIGHT_FONT_COLOR", avoid = "ORANGE_FONT_COLOR", never = "RED_FONT_COLOR" }
local BAND = { Easy = "GREEN_FONT_COLOR", Moderate = "YELLOW_FONT_COLOR", Hard = "RED_FONT_COLOR" }
local SOURCE_LABEL = {
	quest = "Quest", vendor = "Vendor", ah = "Auction House", bank = "In your bank", world = "World drop", rare = "Rare drop", dungeon = "Dungeon", raid = "Raid",
	craft = "Crafted", rep = "Reputation vendor", pvp = "PvP vendor", unknown = "Unknown source",
}
local SOURCE_HELP = "Prefer: counts as easier. Normal: as rated. Avoid: counts as harder, listed last. Never: hidden."
local PROFILE_TEXT = { default = "Default" }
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

local WEIGHTS_ROW = {
	kind = "profile", label = "Stat weights", weights = true, options = function() return ns.StatWeights.Choices() end, text = PROFILE_TEXT,
	help = "Which stat values score your gear for this spec. Default follows your level; a profile of your own keeps its numbers at every level. Each spec remembers its choice.",
}

local function player()
	local _, class = UnitClass("player")
	return class, ns.Spec.Current()
end

local function specOptions()
	local class, current = player()
	local out = { "none" }
	for _, key in ipairs(ns.Spec.List(class)) do if key ~= current then out[#out + 1] = key end end
	return out
end

local function specText(v)
	local spec = (ns.Weights[player()] or NONE)[v]
	return v == "none" and "Off" or spec and spec.label or v
end

local function setOptions()
	local out = { "auto", "owned" }
	for _, set in ipairs(ns.OffSpec and ns.OffSpec.Sets() or NONE) do out[#out + 1] = set.id end
	return out
end

-- A set that is gone scores with the best you own, as OffSpec.Baseline does.
local function setText(v)
	if v == "auto" then return "Auto (set by name)" end
	for _, set in ipairs(ns.OffSpec and ns.OffSpec.Sets() or NONE) do if set.id == v then return set.name end end
	return "Best you own"
end

local ROWS = {
	{ kind = "section", label = "Herald Tips" },
	{
		kind = "dropdown", label = "Tips", key = "tips", default = "casual", options = { "off", "casual", "detailed" }, text = { off = "Off", casual = "Casual", detailed = "Detailed" },
		help = "Off: no tips, no alerts. Casual: a tip every few levels and when a new dungeon opens for you; only upgrades that are easy to get. Detailed: every level and every new zone, exact gains per slot with item links in chat. Never in combat, dungeons or battlegrounds.",
	},
	{ kind = "check", label = "Dungeon tips", key = "tipDungeon", default = true, tipsOn = true, help = "Tips when a dungeon opens for your level and has upgrades for you." },
	{ kind = "check", label = "Quest tips", key = "tipQuest", default = true, tipsOn = true, help = "Tips for easy quest rewards." },
	{ kind = "check", label = "Vendor and Auction House tips", key = "tipBuy", default = true, tipsOn = true, help = "Tips for upgrades you can buy." },
	{ kind = "check", label = "Bag and bank tips", key = "tipNow", default = true, tipsOn = true, help = "Tips for upgrades you already own." },
	{
		kind = "dismissed", label = "Dismissed tips", tipsOn = true,
		help = function()
			local names = ns.Tips and ns.Tips.Dismissed() or {}
			local shown = {}
			for _, name in ipairs(names) do if name ~= "" and #shown < 12 then shown[#shown + 1] = name end end
			local more = #names - #shown
			local list = #shown > 0 and "\n\n" .. table.concat(shown, "\n") .. (more > 0 and "\n+" .. more .. " more" or "") or ""
			return "Dungeons and tips you dismissed with an X in the Tips view. Clear brings them all back." .. list
		end,
	},
	{ kind = "section", label = "When to tip", tipsOn = true },
	{ kind = "check", label = "Level up", key = "tipOnLevel", default = true, tipsOn = true },
	{ kind = "check", label = "New zone", key = "tipOnZone", default = true, tipsOn = true, help = "Once per zone, only zones at your level. Zones above you wait until you are ready." },
	{ kind = "check", label = "After a few deaths", key = "tipOnDeath", default = true, tipsOn = true, help = "After 3 deaths in 30 minutes outdoors." },
	{ kind = "check", label = "Leaving a dungeon", key = "tipOnLeave", default = true, tipsOn = true },
	{ kind = "check", label = "Outgrown gear", key = "tipOutgrown", default = true, tipsOn = true, help = "When a slot falls 10 or more levels behind." },
	{ kind = "section", label = "General" },
	{ kind = "stepper", label = "Upgrades per slot", key = "perSlot", min = 1, max = 10, default = 3, help = "How many upgrades each slot lists." },
	{ kind = "stepper", label = "Show upgrades ahead", key = "ahead", min = 0, max = 5, default = 0, value = aheadText, help = "Also list upgrades you can wear up to this many levels above you." },
	{ kind = "stepper", label = "Max effort", key = "maxEffort", min = 1, max = 5, default = 5, value = effortText, help = "Hides anything harder to get than this." },
	{ kind = "stepper", label = "Slot is behind after", key = "behind", min = 3, max = 20, default = 8, value = function(v) return v .. " levels" end, help = "Marks a slot when its item is this many levels under you." },
	{
		kind = "stepper", label = "Good until: next upgrade", key = "tipReplace", min = 10, max = 50, step = 5, default = 15, value = function(v) return "+" .. v .. "%" end,
		help = "Tooltips and tips: \"Good until ~L34\" is the first level where a new item at least this much better can be got.",
	},
	{ kind = "check", label = "Alert when a tracked item is here", key = "alertZone", default = true, help = "Says so once when you enter a zone where a tracked item can be got." },
	{ kind = "check", label = "Extra survival (Stamina, armor)", key = "solo", help = "Values Stamina and armor more while levelling, for safer pulls." },
	WEIGHTS_ROW,
	{ kind = "edit", label = "Edit weights", help = "Shows what each stat is worth for your spec. Profiles of your own can be changed, imported and exported (Pawn scale strings)." },
	{ kind = "check", label = "Tooltip lines", key = "tooltip", default = true, help = "Adds the upgrade line to item tooltips." },
	{
		kind = "dropdown", label = "Off-spec on tooltips", char = true, key = "offspec", default = "none", options = specOptions, text = specText,
		help = "Adds a second line for this spec to item tooltips, compared with its gear set or the best you own. Off by default.",
	},
	{
		kind = "dropdown", label = "Compare off-spec with", char = true, key = "offspecSet", default = "auto", options = setOptions, text = setText,
		help = "Auto uses an Equipment Manager set whose name has the spec in it (e.g. Resto), else the best items you own.",
	},
	{ kind = "check", label = "Level marks on Character slots", key = "slotBehind", help = "Shows how many levels behind a worn item is, on the Character window slots." },
	{ kind = "check", label = "Upgrade arrows", key = "arrows", default = true, help = "Green arrows on upgrades in bags, bank, vendors, quest rewards and the loot window." },
	{
		kind = "profile", label = "Arrow corner", key = "arrowCorner", options = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT" }, text = { TOPLEFT = "Top left", TOPRIGHT = "Top right", BOTTOMLEFT = "Bottom left" },
		help = "Where the arrow sits on an item button. Move it if another addon's icon is there. Baganator places it itself (its Icons settings).",
	},
	{ kind = "profile", label = "Arrow size", key = "arrowSize", options = { "normal", "small" }, text = { normal = "Normal", small = "Small" }, help = "The upgrade arrow's size on item buttons." },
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

local box, actions, open, editing, confirming, popup

-- name, stats, level the editor shows for specKey: the player's choice for it (StatWeights.Shown).
local function shown(class, specKey)
	local level = UnitLevel("player")
	if ns.Secret(level) or ns.Secret(class) then return "default", NONE, nil end

	local name, stats = ns.StatWeights.Shown(class, specKey, level, ns.db.prefs.solo)
	return name, stats, level
end

local function weightHelp(data)
	local _, class = UnitClass("player")
	local name, stats, level = shown(class, data.specKey)
	if not level then return nil end

	local text = string.format("%s: %.2f per point", data.label, stats[data.stat] or 0)
	if name ~= "default" then return text .. ". Your profile scores with these numbers at every level. Type 0 to 20; Enter saves." end

	local lo, hi = ns.StatWeights.Bracket(class, data.specKey, level)
	local span = lo and string.format("levels %d-%d", lo, hi) or "level 60"
	local solo = ns.db.prefs.solo and ", with Extra survival's Stamina and armor" or ""
	return string.format("%s at level %d. Default weights change with your level: these are the ones for %s%s. Copy them to a new profile to change them.", text, level, span, solo)
end

function CharSettings.EditorRows(class, specKey)
	local spec = ns.Weights[class] and ns.Weights[class][specKey]
	local out = { { kind = "section", label = "Stat weights" .. (spec and " \194\183 " .. spec.label or "") }, WEIGHTS_ROW }
	local _, stats = shown(class, specKey)
	for _, stat in ipairs(spec and ns.StatWeights.Keys(class, specKey, stats) or NONE) do
		out[#out + 1] = { kind = "weight", label = STAT[stat] or stat, stat = stat, specKey = specKey, help = weightHelp }
	end
	out[#out + 1] = { kind = "weightButtons" }
	out[#out + 1] = { kind = confirming and "confirmDelete" or "editButtons" }
	return out
end

function CharSettings.Rows(ignored, showing, tipsOff)
	local ids, out = {}, {}
	for id in pairs(ignored) do ids[#ids + 1] = id end
	table.sort(ids)
	for _, data in ipairs(ROWS) do
		if not (tipsOff and data.tipsOn) then out[#out + 1] = data end
		if data.kind == "ignored" and showing and ids[1] then
			for _, id in ipairs(ids) do out[#out + 1] = { kind = "restore", itemID = id } end
			out[#out + 1] = { kind = "restoreAll" }
		end
	end
	return out
end

local function get(data)
	local prefs = ns.db.prefs
	if data.weights then return ns.StatWeights.Using(ns.Spec.Current()) end
	if data.char then return (ns.Char() or NONE)[data.key] or data.default end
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

local refill

-- The weights row writes through ns.StatWeights, which fires its own messages; the editor's rows follow the choice.
local function set(data, v)
	if data.weights then
		ns.StatWeights.Use(ns.Spec.Current(), v)
		confirming = false
		if editing then refill() end
		return
	end
	local prefs = ns.db.prefs
	if data.char then
		local char = ns.Char()
		if char then char[data.key] = v end
	elseif data.source then
		prefs.src[data.source] = data.kind == "check" and (v and "normal" or "never") or v
	else
		prefs[data.key] = v
	end
	ns.Fire("EG_PREFS_CHANGED")
end

local function rows()
	if not editing then return CharSettings.Rows(ns.Suggest.Ignored(), open, ns.db.prefs.tips == "off") end

	local _, class = UnitClass("player")
	return CharSettings.EditorRows(class, ns.Spec.Current())
end

-- top: a view switch (editor in or out) starts at the top and moves the pad focus onto the new rows.
refill = function(top)
	box:SetDataProvider(CreateDataProvider(rows()), top and ScrollBoxConstants.DiscardScrollPosition or ScrollBoxConstants.RetainScrollPosition)
	if ns.Pad then ns.Pad.Refresh() end
end

local function openEditor()
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	editing, confirming = true, false
	refill(true)
end

function CharSettings.Back()
	if not editing then return false end

	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	editing, confirming = false, false
	refill(true)
	return true
end

-- New (custom) or Copy to new profile (Default): the numbers shown now, as a new profile selected for this spec.
local function newProfile()
	local class, specKey = player()
	local name, stats = shown(class, specKey)
	if not (ns.Weights[class] and ns.Weights[class][specKey]) then return end

	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	ns.StatWeights.Create(name ~= "default" and name or ns.StatWeights.NewName(class, specKey), stats, specKey)
	refill()
end

local function askDelete(yes)
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	confirming = yes
	refill()
end

local function deleteProfile()
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	ns.StatWeights.Delete(ns.StatWeights.Using(ns.Spec.Current()))
	confirming = false
	refill()
end

ns.On("EG_SPEC_CHANGED", function()
	confirming = false
	if editing and box and box:IsVisible() then refill(true) end
end)

---------------------------------------------------------------------------------------------------------------------
-- Import/Export box: our own frame on UIParent (the confirm box look of UI/CharDetail.lua), never a StaticPopup.

local function button(parent, label, width, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	return b
end

local function doImport()
	local name, skipped = ns.StatWeights.Import(popup.scroll:GetInputText(), ns.Spec.Current())
	if not name then return popup.note:SetText(RED_FONT_COLOR:WrapTextInColorCode(skipped)) end

	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	local extra = skipped > 0 and string.format(" (%d stat%s Gear Herald does not use skipped)", skipped, skipped == 1 and "" or "s") or ""
	ns.log(string.format('imported the Pawn scale "%s"%s', name, extra))
	popup:Hide()
	if box then refill() end
end

local function buildPopup()
	popup = CreateFrame("Frame", nil, UIParent, "NineSlicePanelTemplate")
	popup:SetSize(380, 230)
	popup:SetPoint("CENTER", 0, 80)
	popup:SetFrameStrata("DIALOG")
	popup:SetToplevel(true)
	popup:SetClampedToScreen(true)
	popup:EnableMouse(true)
	popup:Hide()
	if NineSliceUtil then NineSliceUtil.ApplyLayoutByName(popup, "TooltipDefaultLayout") end
	local bg = popup:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetPoint("TOPLEFT", 3, -3)
	bg:SetPoint("BOTTOMRIGHT", -3, 3)
	bg:SetColorTexture(0, 0, 0, 0.9)

	popup.title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	popup.title:SetPoint("TOPLEFT", 12, -12)
	popup.note = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	popup.note:SetPoint("TOPLEFT", 12, -32)
	popup.note:SetPoint("TOPRIGHT", -12, -32)
	popup.note:SetJustifyH("LEFT")

	local well = popup:CreateTexture(nil, "BACKGROUND")
	well:SetPoint("TOPLEFT", 10, -50)
	well:SetPoint("BOTTOMRIGHT", -10, 40)
	well:SetColorTexture(1, 1, 1, 0.06)
	popup.scroll = CreateFrame("Frame", nil, popup, "ScrollingEditBoxTemplate")
	popup.scroll:SetPoint("TOPLEFT", well, "TOPLEFT", 4, -4)
	popup.scroll:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -18, 4)
	local bar = CreateFrame("EventFrame", nil, popup, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", popup.scroll, "TOPRIGHT", 4, 0)
	bar:SetPoint("BOTTOMLEFT", popup.scroll, "BOTTOMRIGHT", 4, 0)
	ScrollUtil.RegisterScrollBoxWithScrollBar(popup.scroll.ScrollBox, bar)
	popup.edit = popup.scroll:GetEditBox()
	popup.edit:SetFontObject("ChatFontNormal")
	popup.edit:HookScript("OnEscapePressed", function() popup:Hide() end)

	popup.close = button(popup, CLOSE or "Close", 90, function() popup:Hide() end)
	popup.close:SetPoint("BOTTOMRIGHT", -10, 10)
	popup.ok = button(popup, "Import", 90, doImport)
	popup.ok:SetPoint("RIGHT", popup.close, "LEFT", -6, 0)

	popup.layer = {
		owner = popup,
		modal = true,
		nodes = function()
			local out = { { region = popup.scroll, key = "text", select = function() popup.edit:SetFocus() end } }
			if popup.ok:IsShown() then out[#out + 1] = { region = popup.ok, key = "import" } end
			out[#out + 1] = { region = popup.close, key = "close" }
			return out
		end,
		keys = { PAD2 = function() popup:Hide() end },
	}
	popup:SetScript("OnShow", function(self) if ns.Pad then ns.Pad.Push(self.layer) end end)
end

function CharSettings.Popup() return popup end

-- mode "export" shows the shown profile as a Pawn scale string, selected so Ctrl+C copies it; "import" takes one.
local function openPopup(mode)
	if not popup then buildPopup() end

	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	local export = mode == "export"
	local class, specKey = player()
	local name, stats = shown(class, specKey)
	popup.title:SetText(export and "Export \194\183 " .. name or "Import a Pawn scale")
	popup.note:SetText(export and "Ctrl+C copies it. Pawn and Gear Herald can import it." or "Paste a Pawn scale string (Ctrl+V), then Import. It becomes a profile for this spec.")
	popup.ok:SetShown(not export)
	popup.scroll:SetText(export and ns.StatWeights.Export(name, stats) or "")
	popup:Show()
	popup.edit:SetFocus()
	if export then popup.edit:HighlightText() end
end

local drop

ns.On("EG_COMBAT_START", function()
	if popup then popup:Hide() end
	if drop then drop:Hide() end
end)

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

local function clearDismissed()
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	ns.Tips.Undismiss()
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

local function optionsOf(data) return type(data.options) == "function" and data.options() or data.options or CYCLE end

local function valueText(data, v)
	local text = data.text
	if type(text) == "function" then return text(v) end
	return text and text[v] or CYCLE_TEXT[v] or v
end

function CharSettings.PadStep(data, v, dir)
	if not CYCLES[data.kind] then return math.max(data.min, math.min(data.max, v + dir * (data.step or 1))) end

	local list = optionsOf(data)
	local at = data.options and 1 or 2
	for i, name in ipairs(list) do if name == v then at = i end end
	return list[(at - 1 + dir) % #list + 1]
end

local function step(arrow)
	local row = arrow.row
	local data = row.data
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	set(data, CharSettings.PadStep(data, get(data), arrow.dir))
	-- The "When to tip" rows come and go with this one.
	if data.key == "tips" then return refill() end
	if row.data == data then init(row, data) end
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

---------------------------------------------------------------------------------------------------------------------
-- Dropdown rows: the spec chip's look and popup (UI/CharPage.lua) on our own frames; Blizzard's Menu taints the gamepad
-- binding stack. One popup serves every dropdown row, refilled from the row's options on each open.

local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local function strataAbove(frame)
	local current = frame:GetFrameStrata()
	for i, name in ipairs(STRATA) do if name == current then return STRATA[math.min(i + 1, #STRATA)] end end
	return "HIGH"
end

local function arrowState(button)
	local atlas = (button:IsMouseOver() and "common-dropdown-a-button-hover") or (drop:IsShown() and drop.owner == button and "common-dropdown-a-button-open") or "common-dropdown-a-button"
	button.arrow:SetAtlas(atlas, true)
end

local function pick(self)
	local data = drop.data
	drop:Hide()
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	set(data, self.value)
	refill()
end

-- MenuVariants.CreateRadio: the empty radial on every row, the yellow tick over it on the active one.
local function dropRow(i)
	if drop.rows[i] then return drop.rows[i] end

	local row = CreateFrame("Button", nil, drop)
	row:SetHeight(20)
	row:SetPoint("TOPLEFT", 8, -8 - (i - 1) * 20)
	row:SetPoint("RIGHT", -8, 0)
	local wash = row:CreateTexture(nil, "HIGHLIGHT")
	wash:SetAllPoints()
	wash:SetColorTexture(1, 1, 1, 0.1)
	local radial = row:CreateTexture(nil, "ARTWORK")
	radial:SetAtlas("common-dropdown-tickradial", true)
	radial:SetPoint("LEFT", -3, 0)
	row.tick = row:CreateTexture(nil, "OVERLAY")
	row.tick:SetAtlas("common-dropdown-icon-radialtick-yellow", true)
	row.tick:SetPoint("TOPLEFT", radial)
	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetPoint("LEFT", radial, "RIGHT", 1, 0)
	row:SetScript("OnClick", pick)
	drop.rows[i] = row
	return row
end

local function buildDrop(host)
	drop = CreateFrame("Frame", nil, host)
	drop:Hide()
	drop:EnableMouse(true)
	-- MenuStyle1Mixin: common-dropdown-bg 10,3 outside the menu; the atlas carries its own slicing.
	local bg = drop:CreateTexture(nil, "BACKGROUND")
	bg:SetAtlas("common-dropdown-bg")
	bg:SetPoint("TOPLEFT", -10, 3)
	bg:SetPoint("BOTTOMRIGHT", 10, -3)
	bg:SetAlpha(0.925)
	drop.rows = {}
	drop.layer = {
		owner = drop,
		modal = true,
		nodes = function()
			local out = {}
			for _, row in ipairs(drop.rows) do if row:IsShown() then out[#out + 1] = { region = row, key = row.value } end end
			return out
		end,
		keys = { PAD2 = function() drop:Hide() end },
	}
	drop:SetScript("OnHide", function() if drop.owner then arrowState(drop.owner) end end)
end

-- A second click on the open row's button closes the popup; a click on another row's moves it there.
local function openDrop(button)
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	local was = drop:IsShown() and drop.owner
	drop:Hide()
	if was == button then return end

	local data = button.row.data
	local list, active = optionsOf(data), get(data)
	drop.owner, drop.data = button, data
	for i, value in ipairs(list) do
		local row = dropRow(i)
		row.value = value
		row.text:SetText(valueText(data, value))
		row.tick:SetShown(value == active)
		row:Show()
	end
	for i = #list + 1, #drop.rows do drop.rows[i]:Hide() end
	drop:ClearAllPoints()
	drop:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -4)
	drop:SetWidth(button:GetWidth())
	drop:SetHeight(#list * 20 + 23)
	drop:SetFrameStrata(strataAbove(drop:GetParent()))
	drop:Show()
	arrowState(button)
	if ns.Pad then ns.Pad.Push(drop.layer) end
end

ns.On("GLOBAL_MOUSE_DOWN", function()
	if not (drop and drop:IsShown()) or drop:IsMouseOver() or drop.owner:IsMouseOver() then return end

	drop:Hide()
end)

-- WowStyle1DropdownTemplate's look on a plain button: textholder 8,7 / 8,9 outside, arrow at the right.
local function makeDrop(row)
	local b = CreateFrame("Button", nil, row)
	b:SetSize(140, 25)
	b:SetPoint("RIGHT", -16, 0)
	b.row = row
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAtlas("common-dropdown-textholder")
	bg:SetPoint("TOPLEFT", -8, 7)
	bg:SetPoint("BOTTOMRIGHT", 8, -9)
	b.arrow = b:CreateTexture(nil, "OVERLAY")
	b.arrow:SetAtlas("common-dropdown-a-button", true)
	b.arrow:SetPoint("RIGHT", 1, -3)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.text:SetPoint("LEFT", 8, -1)
	b.text:SetPoint("RIGHT", b.arrow, "LEFT", 0, 2)
	b.text:SetJustifyH("LEFT")
	b.text:SetWordWrap(false)
	b:SetScript("OnEnter", function(self)
		arrowState(self)
		enter(self)
	end)
	b:SetScript("OnLeave", function(self)
		arrowState(self)
		leave(self)
	end)
	b:SetScript("OnClick", openDrop)
	return b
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

-- A custom weight's edit box: a number in 0..MAX is saved (rounded to hundredths), anything else reverts; Escape reverts.
local function commit(input)
	local row = input:GetParent()
	local data = row.data
	local x = tonumber(input:GetText())
	if not input.revert and data.kind == "weight" and x and x >= 0 and x <= ns.StatWeights.MAX then
		ns.StatWeights.SetStat(ns.StatWeights.Using(data.specKey), data.stat, x)
	end
	input.revert = nil
	init(row, data)
end

local function makeInput(row)
	local input = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
	input:SetSize(56, 20)
	input:SetPoint("RIGHT", -12, 0)
	input:SetAutoFocus(false)
	input:SetMaxLetters(6)
	input:SetJustifyH("RIGHT")
	input.row = row
	input:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	input:SetScript("OnEscapePressed", function(self)
		self.revert = true
		self:ClearFocus()
	end)
	input:SetScript("OnEditFocusLost", commit)
	input:SetScript("OnEnter", enter)
	input:SetScript("OnLeave", leave)
	return input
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
	row.value:SetWordWrap(false)
	row.value:SetJustifyH("CENTER")
	row.value:SetPoint("RIGHT", row.next, "LEFT", 0, 0)
	row.prev = makeArrow(row, -1)
	row.prev:SetPoint("RIGHT", row.value, "LEFT", 0, 0)
	row.drop = makeDrop(row)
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
	row.clear = makeButton(row, "Clear", "Brings every dismissed tip and dungeon back.", clearDismissed)
	row.clear:SetPoint("RIGHT", -8, 0)
	row.edit = makeButton(row, "Edit", "Change how much each stat counts for your spec.", openEditor)
	row.edit:SetPoint("RIGHT", -8, 0)
	row.back = makeButton(row, BACK or "Back", "Back to the settings.", CharSettings.Back)
	row.back:SetPoint("RIGHT", -8, 0)

	row.number = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.number:SetPoint("RIGHT", -16, 0)
	row.input = makeInput(row)
	row.new = makeButton(row, "New", nil, newProfile)
	row.new:SetPoint("LEFT", 10, 0)
	row.import = makeButton(row, "Import", "Paste a Pawn scale string to add it as a profile for this spec.", function() openPopup("import") end)
	row.import:SetWidth(80)
	row.import:SetPoint("LEFT", row.new, "RIGHT", 6, 0)
	row.export = makeButton(row, "Export", "Shows this profile as a Pawn scale string to copy and share.", function() openPopup("export") end)
	row.export:SetWidth(80)
	row.export:SetPoint("LEFT", row.import, "RIGHT", 6, 0)
	row.delete = makeButton(row, DELETE or "Delete", "Deletes this profile for all your characters. Specs that used it go back to Default.", function() askDelete(true) end)
	row.delete:SetPoint("LEFT", 10, 0)
	row.no = makeButton(row, CANCEL or "Cancel", nil, function() askDelete(false) end)
	row.no:SetWidth(80)
	row.no:SetPoint("RIGHT", -8, 0)
	row.yes = makeButton(row, DELETE or "Delete", nil, deleteProfile)
	row.yes:SetWidth(80)
	row.yes:SetPoint("RIGHT", row.no, "LEFT", -6, 0)
end

init = function(row, data)
	if not row.band then build(row) end
	-- A recycled row saves what was typed for its old stat first.
	if row.input:HasFocus() then row.input:ClearFocus() end
	row.data = data
	local kind = data.kind
	local stepped = kind == "stepper" or CYCLES[kind]
	local arrows = stepped and kind ~= "dropdown"
	local weight, custom = kind == "weight", ns.StatWeights.Using(ns.Spec.Current()) ~= "default"
	row.band:SetShown(kind == "section")
	row.heading:SetShown(kind == "section")
	row.heading:SetText(data.label or "")
	row.label:SetShown(stepped or kind == "check" or kind == "ignored" or kind == "dismissed" or kind == "edit" or weight or kind == "confirmDelete")
	row.label:SetText(kind == "confirmDelete" and "Delete this profile?" or data.label or "")
	row.show:SetShown(kind == "ignored")
	row.clear:SetShown(kind == "dismissed")
	row.restore:SetShown(kind == "restore")
	row.item:SetShown(kind == "restore")
	row.all:SetShown(kind == "restoreAll")
	row.edit:SetShown(kind == "edit")
	row.back:SetShown(kind == "editButtons")
	row.delete:SetShown(kind == "editButtons" and custom)
	row.yes:SetShown(kind == "confirmDelete")
	row.no:SetShown(kind == "confirmDelete")
	row.new:SetShown(kind == "weightButtons")
	row.new:SetText(custom and "New" or "Copy to new profile")
	row.new:SetWidth(custom and 80 or 140)
	row.new.help = custom and "A copy of this profile, for this spec." or "A profile of your own with these numbers, for this spec; you can then change each one."
	row.import:SetShown(kind == "weightButtons")
	row.export:SetShown(kind == "weightButtons" and custom)
	row.number:SetShown(weight and not custom)
	row.input:SetShown(weight and custom)
	if weight then
		local _, class = UnitClass("player")
		local _, stats = shown(class, data.specKey)
		local text = string.format("%.2f", stats[data.stat] or 0)
		row.number:SetText(text)
		row.input:SetText(text)
	end
	if kind == "ignored" then
		local n = 0
		for _ in pairs(ns.Suggest.Ignored()) do n = n + 1 end
		row.label:SetText(string.format("%s (%d)", data.label, n))
		row.show:SetText(open and n > 0 and (HIDE or "Hide") or (SHOW or "Show"))
		row.show:SetEnabled(n > 0)
	end
	if kind == "dismissed" then
		local n = ns.Tips and #ns.Tips.Dismissed() or 0
		row.label:SetText(string.format("%s (%d)", data.label, n))
		row.clear:SetEnabled(n > 0)
	end
	if kind == "restore" then ns.CharPage.SetName(row.item, data.itemID, function() if row.data == data then init(row, data) end end) end
	row.prev:SetShown(arrows)
	row.next:SetShown(arrows)
	row.value:SetShown(arrows)
	row.drop:SetShown(kind == "dropdown")
	row.check:SetShown(kind == "check")
	row.tour:SetShown(kind == "buttons")
	row.defaults:SetShown(kind == "buttons" and ns.DEFAULT_PREFS ~= nil)
	if kind == "check" then row.check:SetChecked(get(data) == true) end
	if not stepped then return end

	local v = get(data)
	if CYCLES[kind] then
		setArrow(row.prev, true)
		setArrow(row.next, true)
		local text = valueText(data, v)
		row.drop.text:SetText(text)
		return row.value:SetText(_G[not data.text and CYCLE_COLOR[v] or "HIGHLIGHT_FONT_COLOR"]:WrapTextInColorCode(text))
	end
	setArrow(row.prev, v > data.min)
	setArrow(row.next, v < data.max)
	row.value:SetText(data.value and data.value(v) or tostring(v))
end

function CharSettings.Build(host, handlers)
	actions = handlers
	box = ns.CharPage.ScrollList(host, function(_, data) return HEIGHT[data.kind] end, function(factory) factory("Frame", init) end)
	buildDrop(host)
	host:SetScript("OnShow", function() refill() end)
	host:SetScript("OnHide", function()
		editing, confirming = false, false
		if popup then popup:Hide() end
		drop:Hide()
	end)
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
		elseif kind == "dropdown" then
			add(row.drop, key, nil, function(dir) padStep(row, dir) end)
		elseif CYCLES[kind] then
			add(row, key, function() padStep(row, 1) end, function(dir) padStep(row, dir) end)
		elseif kind == "check" then
			add(row, key, function() row.check:Click() end)
		elseif kind == "ignored" then
			add(row, key, function() if row.show:IsEnabled() then toggleIgnored() end end)
		elseif kind == "dismissed" then
			add(row, key, function() if row.clear:IsEnabled() then clearDismissed() end end)
		elseif kind == "restore" then
			add(row, key, function() restore(row.restore) end)
		elseif kind == "restoreAll" then
			add(row, key, restoreAll)
		elseif kind == "edit" then
			add(row, key, openEditor)
		elseif kind == "weight" then
			add(row, key, function() if row.input:IsShown() then row.input:SetFocus() end end).noSide = true
		elseif kind == "weightButtons" or kind == "editButtons" or kind == "confirmDelete" then
			for _, name in ipairs({ "new", "import", "export", "delete", "back", "yes", "no" }) do
				if row[name]:IsShown() then add(row[name], "weights:" .. name) end
			end
		elseif kind == "buttons" then
			for _, name in ipairs({ "tour", "defaults" }) do add(row[name], name) end
		end
	end)
	return out
end
