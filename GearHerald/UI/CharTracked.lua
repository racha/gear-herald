-- Gear Herald tracked gear: the character page's Tracking tab. The list area holds one compact
-- row per item tracked for the spec the page shows (the spec chip; switching it switches the list) (UI/CharDetail.lua's Get Item adds them, Track.lua keeps them): icon, name, gain, and the
-- current step in short. The right pane (or, collapsed, the list area with Back) holds the selected item's Guide:
-- header with progress bar, numbered steps with who, where, levels and live quest objectives, Untrack and Show in Easy
-- Gear. When the store reports an item obtained ("Gear obtained") or one can be got in the zone you entered ("Tracked gear here", EG_TRACKED_HERE), a loot-toast-style frame says so.
-- Left click on it fires EG_SHOW_TRACKED(itemID) ("Tracked gear here") or EG_SHOW_SLOT(itemID, slot) ("Gear obtained"),
-- EG_TOGGLE_WINDOW for one without a slot; right click dismisses it; hover holds it. With the Character window closed
-- the left click also opens it: a secure button of ours over the toast clicks CharacterMicroButton (opening the window
-- from our code taints it, see docs/probe-results.md R2b). That button sits on UIParent at the toast's spot, never anchored to the toast, so the toast
-- stays unprotected; it hides for combat, when a click says "Press C" instead. Own frames only.
--   CharTracked.Rows(blocks)   pure: { { kind = "item", block } } in store order, or { { kind = "empty" } }.
--   CharTracked.Progress(block) -> done, total, current   steps done, steps, index of the current step (nil when all done).
--   CharTracked.Short(block)   pure: the row's second line, "Step 2 of 5 · Pick up The Corrupter from …", or "Done".
--   CharTracked.Side(block)    pure: the row's gain, "+24%", "New" or "Not an upgrade".
--   CharTracked.GainLine(block, worn)  pure: "+17% over Rough Bronze Shoulders · Shoulders" (worn = the worn item's name).
--   CharTracked.Guide(block)   pure: { done, total, current, rows = { { kind = "step"|"line"|"map", step, n?, line? } } };
--                              a finished step is its title alone, the others carry their lines and, with a place, a map row;
--                              current = the current step's row.
--   CharTracked.Count() -> n   items tracked for the current spec (0 without the store).
--   CharTracked.Build(host, actions)  the rows in host; actions = { open() (a row was clicked), show(slot, itemID),
--                              update() (the data changed: redraw the pane) }.
--   CharTracked.BuildGuide(panel, onBack) -> frame, CharTracked.Place(host, compact), CharTracked.ShowGuide()
--   CharTracked.Picked()       the selected tracked item's block (the first one until a row is clicked), nil when none.
--   CharTracked.Reset()        back to the first row; the page calls it when the view opens.
--   CharTracked.Select(itemID) -> picked   picks that item's row; false (the first row picked) when it is no longer tracked.
--   CharTracked.PadNodes()     the pad nodes (UI/Pad.lua) of the visible tracked rows and, while the Guide shows, its step
--                              rows, map buttons, Untrack and Show in Gear Herald; {} before Build. The Guide's Back is
--                              frame.back of BuildGuide's frame.
--   CharTracked.Opener(onClick)  our secure button that opens the Character window on click (hidden; nil without the micro button).
--   CharTracked.Toast(e)       queues a toast: e = { label, name, gainText, icon, event } (no item); a left click fires e.event.
local _, ns = ...
local CharTracked = {}
ns.CharTracked = CharTracked

local NONE = {}
local THROTTLE, HOLD = 0.2, 5
local ROW, EMPTY_H, MAP_H = 40, 80, 26
-- Guide text caps; a step title or line longer than this ends in "…".
local TITLE_LINES, TEXT_LINES = 4, 6
local CHECK = "ui-questtracker-tracker-check"
local EMPTY = "Nothing tracked yet. Pick an upgrade and press Get Item."
local COLOR = { grey = "GRAY_FONT_COLOR", red = "RED_FONT_COLOR", green = "GREEN_FONT_COLOR" }
local BAND = { Easy = "GREEN_FONT_COLOR", Moderate = "YELLOW_FONT_COLOR", Hard = "RED_FONT_COLOR" }

function CharTracked.Rows(blocks)
	if not blocks[1] then return { { kind = "empty" } } end

	local out = {}
	for i, b in ipairs(blocks) do out[i] = { kind = "item", block = b } end
	return out
end

function CharTracked.Progress(b)
	local steps, done, current = b.steps or NONE, 0, nil
	for i, s in ipairs(steps) do
		if s.state == "done" then done = done + 1 end
		if s.state == "current" and not current then current = i end
	end
	return done, #steps, current
end

function CharTracked.Short(b)
	local _, total, current = CharTracked.Progress(b)
	if total == 0 then return b.label or "" end
	if not current then return "Done" end

	return string.format("Step %d of %d · %s", current, total, b.steps[current].text)
end

-- Track.Blocks' gainText reads "<slot name> <gain>"; the gain is its last word.
function CharTracked.Side(b) return b.stale and "Not an upgrade" or (b.gainText or ""):match("(%S+)$") or "" end

function CharTracked.GainLine(b, worn)
	local gain, slot = CharTracked.Side(b), ns.CharPage.SlotName(b.slot)
	if b.stale or gain == "New" or not worn then return gain .. " · " .. slot end

	return gain .. " over " .. worn .. " · " .. slot
end

function CharTracked.Guide(b)
	local done, total, current = CharTracked.Progress(b)
	local rows, at = {}, nil
	for n, s in ipairs(b.steps or NONE) do
		rows[#rows + 1] = { kind = "step", step = s, n = n }
		if n == current then at = #rows end
		if s.state ~= "done" then
			for _, l in ipairs(s.lines or NONE) do rows[#rows + 1] = { kind = "line", step = s, line = l } end
			if s.target then rows[#rows + 1] = { kind = "map", step = s } end
		end
	end
	return { done = done, total = total, current = at, rows = rows }
end

function CharTracked.Count() return ns.Track and #ns.Track.Of() or 0 end

---------------------------------------------------------------------------------------------------------------------
-- Data: the store's blocks, cached until something changes, and the picked item.

local blocks, pick

local function load()
	blocks = ns.Track and ns.Track.Blocks() or {}
	local found
	for _, b in ipairs(blocks) do if b.id == pick then found = b end end
	if not found then pick = blocks[1] and blocks[1].id end
end

function CharTracked.Picked()
	if not blocks then load() end

	for _, b in ipairs(blocks) do if b.id == pick then return b end end
end

function CharTracked.Reset() blocks, pick = nil, nil end

local function guard(name, fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then ns.debug("tracked %s: %s", name, tostring(err)) end
	end
end

local function hideTip(owner) if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end end

local function itemTip(owner, id)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetHyperlink("item:" .. id)
	GameTooltip:Show()
end

local function colorOf(name) return _G[COLOR[name] or "HIGHLIGHT_FONT_COLOR"] end

-- Lines wrap; measured with the font they draw in, capped like the detail pane's text.
local function measured(fs, w, text, maxLines)
	fs:SetWidth(w)
	fs:SetText(text)
	local _, size = fs:GetFont()
	return math.min(fs:GetStringHeight(), maxLines * ((size or 10) + 2))
end

---------------------------------------------------------------------------------------------------------------------
-- List: one row per tracked item

local host, box, actions, pending

-- The upgrade rows' highlight (SkillsEntryMixin): 0.20 selected, 0.10 hovered.
local function paint(row)
	local e = row.data
	local on = e and e.kind == "item"
	row.highlight:SetAlpha((on and e.block.id == pick and 0.20) or (on and row:IsMouseOver() and 0.10) or 0)
end

local function addHighlight(row)
	row.highlight = CreateFrame("Frame", nil, row)
	row.highlight:SetAllPoints()
	row.highlight:SetAlpha(0)
	local left = row.highlight:CreateTexture(nil, "BACKGROUND")
	left:SetAtlas("charactercreate-customize-dropdown-linemouseover-side")
	left:SetWidth(6)
	left:SetPoint("TOPLEFT")
	left:SetPoint("BOTTOMLEFT")
	local right = row.highlight:CreateTexture(nil, "BACKGROUND")
	right:SetAtlas("charactercreate-customize-dropdown-linemouseover-side")
	right:SetTexCoord(1, 0, 0, 1)
	right:SetWidth(6)
	right:SetPoint("TOPRIGHT")
	right:SetPoint("BOTTOMRIGHT")
	local middle = row.highlight:CreateTexture(nil, "BACKGROUND")
	middle:SetAtlas("charactercreate-customize-dropdown-linemouseover-middle")
	middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
	middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
end

local function rowEnter(row)
	paint(row)
	local e = row.data
	if e and e.kind == "item" then itemTip(row, e.block.id) end
end

local function rowLeave(row)
	paint(row)
	hideTip(row)
end

local function pickRow(row)
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	pick = row.data.block.id
	box:ForEachFrame(paint)
	actions.open()
end

local function rowClick(row, mouse)
	local e = row.data
	if mouse ~= "LeftButton" or not (e and e.kind == "item") or not row:IsMouseOver() then return end
	if ns.ItemClick(e.block.id) then return end

	pickRow(row)
end

local function buildRow(row)
	row:EnableMouse(true)
	addHighlight(row)
	row:SetScript("OnEnter", guard("enter", rowEnter))
	row:SetScript("OnLeave", guard("leave", rowLeave))
	row:SetScript("OnMouseUp", guard("click", rowClick))
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(26, 26)
	row.icon:SetPoint("LEFT", 10, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.gain = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.gain:SetJustifyH("RIGHT")
	row.gain:SetPoint("TOPRIGHT", -10, -6)
	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 1)
	row.name:SetPoint("RIGHT", row.gain, "LEFT", -6, 0)
	row.step = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.step:SetJustifyH("LEFT")
	row.step:SetWordWrap(false)
	row.step:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 1)
	row.step:SetPoint("RIGHT", -10, 0)
	row.empty = row:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	row.empty:SetPoint("LEFT", 20, 0)
	row.empty:SetPoint("RIGHT", -20, 0)
	row.empty:SetText(EMPTY)
end

local function initRow(row, e)
	if not row.icon then buildRow(row) end
	row.data = e
	local item, b = e.kind == "item", e.block
	for _, part in ipairs({ row.icon, row.name, row.gain, row.step }) do part:SetShown(item) end
	row.empty:SetShown(not item)
	paint(row)
	if not item then return end

	row.icon:SetTexture(C_Item.GetItemIconByID(b.id))
	ns.CharPage.SetName(row.name, b.id, function() if row.data == e then initRow(row, e) end end)
	row.gain:SetText(CharTracked.Side(b))
	row.gain:SetTextColor((b.stale and GRAY_FONT_COLOR or GREEN_FONT_COLOR):GetRGB())
	row.step:SetText(CharTracked.Short(b))
end

local function fill()
	if not blocks then load() end

	box:SetDataProvider(CreateDataProvider(CharTracked.Rows(blocks)), ScrollBoxConstants.RetainScrollPosition)
end

function CharTracked.Select(id)
	blocks, pick = nil, id
	load()
	if box then box:ForEachFrame(paint) end
	return pick == id
end

function CharTracked.Build(frame, handlers)
	host, actions = frame, handlers
	box = ns.CharPage.ScrollList(host, function(_, e) return e.kind == "item" and ROW or EMPTY_H end, function(factory) factory("Frame", initRow) end)
	host:SetScript("OnShow", guard("show", fill))
end

---------------------------------------------------------------------------------------------------------------------
-- Guide: the picked item, in the detail pane's frame and fonts.

local guide, gBox, gBack, gIcon, gTitle, gGain, gKind, gBar, gList, gMeasureTitle, gMeasureLine, guideBack, gUntrack, gShow
local width, shownID = 195, nil

local function stepEnter(row)
	local s = row.data and row.data.step
	if not (s and s.quest) then return end

	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	pcall(GameTooltip.SetHyperlink, GameTooltip, string.format("quest:%d:%d", s.quest, ((ns.Quests or NONE)[s.quest] or NONE).lvl or -1))
	GameTooltip:Show()
end

local function mapClick(button)
	local t = button:GetParent().data.step.target
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	ns.CharPage.Waypoint(t.map, t.x, t.y, t.text)
end

local function mapEnter(button)
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	GameTooltip:SetText("Show on map")
	GameTooltip:AddLine(button:GetParent().data.step.target.text, 1, 1, 1, true)
	GameTooltip:Show()
end

-- One frame kind for every guide row; each init shows only its own parts.
local function buildGuideRow(row)
	row:EnableMouse(true)
	row:SetScript("OnEnter", guard("step", stepEnter))
	row:SetScript("OnLeave", hideTip)
	row.check = row:CreateTexture(nil, "ARTWORK")
	row.check:SetAtlas(CHECK)
	row.check:SetSize(14, 14)
	row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	row.title:SetJustifyH("LEFT")
	row.title:SetJustifyV("TOP")
	row.title:SetMaxLines(TITLE_LINES)
	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.text:SetJustifyH("LEFT")
	row.text:SetJustifyV("TOP")
	row.text:SetMaxLines(TEXT_LINES)
	row.text:SetPoint("TOPLEFT", 16, -1)
	row.map = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.map:SetSize(96, 20)
	row.map:SetPoint("LEFT", 14, 0)
	row.map:SetText("Show on map")
	row.map:SetScript("OnClick", guard("map", mapClick))
	row.map:SetScript("OnEnter", guard("map", mapEnter))
	row.map:SetScript("OnLeave", hideTip)
end

-- Text width and height are set, not taken from the row's anchors: the extent measures the same text at the same width,
-- so a wrapped step fills its row exactly. The scroll bar's 14 px stay reserved whether it shows or not.
local function textWidth()
	local w = gList:GetWidth()
	return (w > 100 and w or width) - 30
end

-- Title: gold while current, white ahead, grey with the tracker's check once done. Line: its own colour, ticked grey.
local function initGuideRow(row, e)
	if not row.title then buildGuideRow(row) end
	row.data = e
	local kind, s, l = e.kind, e.step, e.line
	local done = (kind == "step" and s.state == "done") or (kind == "line" and l.done)
	row.title:SetShown(kind == "step")
	row.text:SetShown(kind == "line")
	row.map:SetShown(kind == "map")
	row.check:SetShown(not not done)
	row.check:ClearAllPoints()
	row.check:SetPoint("TOPLEFT", kind == "step" and 0 or 1, kind == "step" and -5 or 0)
	if kind == "step" then
		row.title:SetPoint("TOPLEFT", done and 16 or 2, -6)
		row.title:SetFontObject(s.state == "current" and "GameFontNormal" or done and "GameFontDisable" or "GameFontHighlight")
		row.title:SetHeight(measured(row.title, textWidth(), e.n .. ". " .. s.title, TITLE_LINES))
	end
	if kind == "line" then
		row.text:SetHeight(measured(row.text, textWidth(), l.text, TEXT_LINES))
		row.text:SetTextColor((done and GRAY_FONT_COLOR or colorOf(l.color)):GetRGB())
	end
end

local function guideExtent(_, e)
	if e.kind == "map" then return MAP_H end
	if e.kind == "step" then return measured(gMeasureTitle, textWidth(), e.n .. ". " .. e.step.title, TITLE_LINES) + 8 end
	return measured(gMeasureLine, textWidth(), e.line.text, TEXT_LINES) + 3
end

local function untrackClick()
	local b = CharTracked.Picked()
	if not (b and ns.Track) then return end

	PlaySound(SOUNDKIT.IG_QUEST_LOG_ABANDON_QUEST)
	ns.Track.Remove(b.id, ns.Spec.Current())
	if gBack:IsShown() then guideBack() end
end

local function showClick()
	local b = CharTracked.Picked()
	if not b then return end

	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	actions.show(b.slot, b.id)
end

-- The tracker's progress bar (ObjectiveTrackerProgressBarTemplate) on our own StatusBar: skills bar border, blue fill.
local function buildBar(parent)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetHeight(15)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(0.26, 0.42, 1)
	local bg = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
	bg:SetAllPoints()
	bg:SetColorTexture(0.04, 0.07, 0.18)
	local border = "Interface\\PaperDollInfoFrame\\UI-Character-Skills-BarBorder"
	local left = bar:CreateTexture(nil, "ARTWORK")
	left:SetTexture(border)
	left:SetSize(9, 22)
	left:SetTexCoord(0.007843, 0.043137, 0.193548, 0.774193)
	left:SetPoint("LEFT", -3, 0)
	local right = bar:CreateTexture(nil, "ARTWORK")
	right:SetTexture(border)
	right:SetSize(9, 22)
	right:SetTexCoord(0.043137, 0.007843, 0.193548, 0.774193)
	right:SetPoint("RIGHT", 3, 0)
	local mid = bar:CreateTexture(nil, "ARTWORK")
	mid:SetTexture(border)
	mid:SetTexCoord(0.113726, 0.1490196, 0.193548, 0.774193)
	mid:SetPoint("TOPLEFT", left, "TOPRIGHT")
	mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
	bar.label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.label:SetPoint("CENTER", 0, -1)
	return bar
end

local function centered(font, maxLines)
	local fs = guide:CreateFontString(nil, "ARTWORK", font)
	fs:SetJustifyH("CENTER")
	fs:SetMaxLines(maxLines)
	return fs
end

function CharTracked.BuildGuide(panel, onBack)
	guideBack = onBack
	guide = CreateFrame("Frame", nil, panel)
	guide:EnableMouse(true)
	guide:Hide()
	gBack = CreateFrame("Button", nil, guide, "UIPanelButtonTemplate")
	gBack:SetSize(70, 22)
	gBack:SetPoint("TOPLEFT")
	gBack:SetText(BACK or "Back")
	gBack:SetScript("OnClick", function() onBack() end)
	guide.back = gBack

	gIcon = CreateFrame("Button", nil, guide)
	gIcon:SetSize(36, 36)
	local slotArt = gIcon:CreateTexture(nil, "BACKGROUND")
	slotArt:SetAtlas("UI-Character-Info-GearSlot", true)
	slotArt:SetPoint("CENTER")
	gIcon.texture = gIcon:CreateTexture(nil, "ARTWORK")
	gIcon.texture:SetAllPoints()
	gIcon.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	gIcon:SetScript("OnEnter", guard("icon", function(self)
		local b = CharTracked.Picked()
		if b then itemTip(self, b.id) end
	end))
	gIcon:SetScript("OnLeave", hideTip)
	gIcon:SetScript("OnClick", guard("icon", function()
		local b = CharTracked.Picked()
		if b then ns.ItemClick(b.id) end
	end))
	gTitle = centered("GameFontNormalMed3", 2)
	gTitle:SetPoint("TOP", gIcon, "BOTTOM", 0, -4)
	gGain = centered("GameFontHighlightSmall", 2)
	gGain:SetPoint("TOP", gTitle, "BOTTOM", 0, -3)
	gKind = centered("GameFontHighlightSmall", 1)
	gKind:SetPoint("TOP", gGain, "BOTTOM", 0, -3)
	gBar = buildBar(guide)
	gBar:SetPoint("TOP", gKind, "BOTTOM", 0, -8)
	local gDivider = guide:CreateTexture(nil, "ARTWORK")
	gDivider:SetAtlas("UI-Character-Info-ScrollLine", true)
	gDivider:SetPoint("TOP", gBar, "BOTTOM", 0, -8)

	gUntrack = CreateFrame("Button", nil, guide, "UIPanelButtonTemplate")
	gUntrack:SetSize(72, 22)
	gUntrack:SetPoint("BOTTOMLEFT")
	gUntrack:SetText("Untrack")
	gUntrack:SetScript("OnClick", guard("untrack", untrackClick))
	gShow = CreateFrame("Button", nil, guide, "UIPanelButtonTemplate")
	gShow:SetSize(118, 22)
	gShow:SetPoint("BOTTOMRIGHT")
	gShow:SetText("Show in Gear Herald")
	gShow:SetScript("OnClick", guard("show", showClick))

	gList = CreateFrame("Frame", nil, guide)
	gList:SetPoint("TOP", gDivider, "BOTTOM", 0, -2)
	gList:SetPoint("LEFT")
	gList:SetPoint("RIGHT")
	gList:SetPoint("BOTTOM", gUntrack, "TOP", 0, 6)
	gMeasureTitle = guide:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	gMeasureLine = guide:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	gMeasureTitle:SetMaxLines(TITLE_LINES)
	gMeasureLine:SetMaxLines(TEXT_LINES)
	for _, fs in ipairs({ gMeasureTitle, gMeasureLine }) do
		fs:SetPoint("TOPLEFT")
		fs:SetAlpha(0)
	end
	gBox = ns.CharPage.ScrollList(gList, guideExtent, function(factory) factory("Frame", initGuideRow) end)
	return guide
end

-- The detail pane's placement: side-pane insets and a 195 column, or the whole list area with Back and 300.
function CharTracked.Place(frame, compact)
	guide:ClearAllPoints()
	if compact then
		guide:SetAllPoints(frame)
	else
		guide:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -14)
		guide:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 14)
	end
	width = compact and 300 or 195
	gBack:SetShown(compact)
	gIcon:ClearAllPoints()
	gIcon:SetPoint("TOP", 0, compact and -4 or 0)
	for _, fs in ipairs({ gTitle, gGain, gKind }) do fs:SetWidth(width) end
	gBar:SetWidth(width - 24)
end

local function wornName(slot)
	local ok, link = pcall(GetInventoryItemLink, "player", slot)
	if not ok or ns.Secret(link) or not link then return nil end

	return link:match("%[(.-)%]")
end

local function kindText(b)
	local label = b.label or ""
	local effort = b.src and ns.Effort.Of(b.src, ns.Suggest.Context(), nil, ((ns.Items or NONE)[b.id] or NONE).il)
	if not effort then return label end

	local word = ns.Effort.Word(effort)
	return label .. " · " .. _G[BAND[word]]:WrapTextInColorCode(word)
end

-- Refills the Guide from the cached blocks; a newly picked item scrolls to its current step.
function CharTracked.ShowGuide()
	local b = CharTracked.Picked()
	if not b then return end

	gIcon.texture:SetTexture(C_Item.GetItemIconByID(b.id))
	ns.CharPage.SetName(gTitle, b.id, function() if guide:IsShown() and CharTracked.Picked() == b then CharTracked.ShowGuide() end end)
	local side = CharTracked.Side(b)
	gGain:SetText((b.stale and GRAY_FONT_COLOR or GREEN_FONT_COLOR):WrapTextInColorCode(side) .. CharTracked.GainLine(b, wornName(b.slot)):sub(#side + 1))
	gKind:SetText(kindText(b))
	local model = CharTracked.Guide(b)
	gBar:SetMinMaxValues(0, math.max(1, model.total))
	gBar:SetValue(model.done)
	gBar.label:SetText(string.format("%d / %d steps", model.done, model.total))
	gBox:SetDataProvider(CreateDataProvider(model.rows), ScrollBoxConstants.RetainScrollPosition)
	if shownID ~= b.id and model.current then gBox:ScrollToElementDataIndex(model.current, ScrollBoxConstants.AlignBegin) end
	shownID = b.id
end

function CharTracked.PadNodes()
	local out = {}
	if not box then return out end

	box:ForEachFrame(function(row, e)
		if e.kind == "item" then out[#out + 1] = { region = row, key = e.block.id, box = box, index = box:FindElementDataIndex(e), select = function() pickRow(row) end } end
	end)
	if not (guide and guide:IsShown()) then return out end

	gBox:ForEachFrame(function(row, e)
		local index = gBox:FindElementDataIndex(e)
		if e.kind == "step" then out[#out + 1] = { region = row, key = "step:" .. (e.n or index), box = gBox, index = index } end
		if e.kind == "map" then out[#out + 1] = { region = row.map, key = "map:" .. index, box = gBox, index = index } end
	end)
	out[#out + 1] = { region = gUntrack, key = "untrack" }
	out[#out + 1] = { region = gShow, key = "show" }
	return out
end

-- Throttled; a hidden view and Guide refresh on their next show.
local function schedule()
	blocks = nil
	local visible = (host and host:IsVisible()) or (guide and guide:IsVisible())
	if not visible or pending then return end

	pending = true
	C_Timer.After(THROTTLE, guard("refresh", function()
		pending = false
		if not ((host and host:IsVisible()) or (guide and guide:IsVisible())) then return end

		load()
		fill()
		actions.update()
	end))
end

local EVENTS = {
	"EG_TRACK_CHANGED", "EG_SPEC_CHANGED", "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "SKILL_LINES_CHANGED", "EG_AH_SCANNED",
	"PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED", "EG_PREFS_CHANGED", "PLAYER_MONEY", "CURRENCY_DISPLAY_UPDATE",
}
for _, event in ipairs(EVENTS) do ns.On(event, schedule) end
-- A failed load fires EG_ITEMS_LOADED too, and scoring asks for the item again: following it would go round without end. So
-- only one after an item that did land counts.
local landed = false
ns.On("ITEM_DATA_LOAD_RESULT", function(_, ok) if ok then landed = true end end)
ns.On("EG_ITEMS_LOADED", function()
	if not landed then return end

	landed = false
	schedule()
end)

---------------------------------------------------------------------------------------------------------------------
-- Gear obtained toast (also "Tracked gear here"): LootWonAlertFrameTemplate's layout (AlertFrameSystems.xml) on our own frame, one at a time.

local queue, toast, overlay, busy = {}, nil, nil, false

local function inCombat() return not not (InCombatLockdown and InCombatLockdown()) end

-- Our secure button that clicks CharacterMicroButton, then runs onClick (PostClick, so the window is up by then); with
-- the window already open a click would close it, so type1 is cleared and only onClick runs. Nil without the button.
local function opener(onClick)
	if not CharacterMicroButton then return end

	local b = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	-- SecureActionButton_OnClick acts on the down stroke when the ActionButtonUseKeyDown cvar is 1 (the user's client, in game
	-- 2026-11-25), on the up stroke when 0; so both are registered and onClick runs on the stroke the action used.
	b:RegisterForClicks("LeftButtonDown", "LeftButtonUp", "RightButtonUp")
	b:SetAttribute("clickbutton1", CharacterMicroButton)
	b:SetScript("PreClick", function(self)
		if not inCombat() then self:SetAttribute("type1", not (CharacterFrame and CharacterFrame:IsShown()) and "click" or nil) end
	end)
	b:SetScript("PostClick", function(self, button, down)
		if button == "LeftButton" and not ns.ActsOn(down) then return end

		onClick(self, button, down)
	end)
	b:Hide()
	return b
end
CharTracked.Opener = opener

-- AlertFrame's own spot (AlertFrames.xml BOTTOM 0, 128), for the toast and the button over it.
local function spot(frame)
	frame:SetSize(276, 96)
	frame:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 128)
end

local function cover(on) if overlay and not inCombat() then overlay:SetShown(on) end end

local function itemInfo(id)
	local ok, name, _, quality = pcall(C_Item.GetItemInfo, id)
	if ok and name and not ns.Secret(name) and not ns.Secret(quality) then return name, quality end
end

local showToast

-- AlertFrameTemplate: hover holds the toast, leaving fades it after 1 s, right click dismisses; left click opens the item.
local function toastEnter()
	toast.anim:Stop()
	toast.out:Stop()
	GameTooltip:SetOwner(toast, "ANCHOR_RIGHT")
	GameTooltip:SetText("Click to see it in Gear Herald")
	GameTooltip:Show()
end

local function toastLeave()
	hideTip(toast)
	toast.out:Play()
end

local function toastClick(_, mouse)
	local e = toast.entry
	toast.anim:Stop()
	toast.out:Stop()
	hideTip(toast)
	toast:Hide()
	if mouse ~= "LeftButton" then return end

	-- EG_SHOW_SLOT needs the slot; without one the page just opens, since the secure button may have opened the window.
	ns.Fire(e.event or (e.label and "EG_SHOW_TRACKED") or (e.slot and "EG_SHOW_SLOT") or "EG_TOGGLE_WINDOW", e.id, e.slot)
end

local function fadeOut(group, delay, order)
	local a = group:CreateAnimation("Alpha")
	a:SetFromAlpha(1)
	a:SetToAlpha(0)
	a:SetStartDelay(delay)
	a:SetDuration(1.5)
	a:SetOrder(order)
end

local function buildToast()
	toast = CreateFrame("Button", nil, UIParent)
	toast:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	toast:SetScript("OnEnter", guard("toast", toastEnter))
	toast:SetScript("OnLeave", guard("toast", toastLeave))
	toast:SetScript("OnClick", guard("toast", toastClick))
	toast:Hide()
	toast:SetFrameStrata("HIGH")
	-- ponytail: AlertFrame's spot, not its queue; a Blizzard toast shown at the same moment overlaps ours.
	spot(toast)
	local bg = toast:CreateTexture(nil, "BACKGROUND")
	bg:SetAtlas("LootToast-MoreAwesome", true)
	bg:SetPoint("CENTER")
	toast.icon = toast:CreateTexture(nil, "BORDER")
	toast.icon:SetSize(52, 52)
	toast.icon:SetPoint("TOPLEFT", 22, -23)
	toast.border = toast:CreateTexture(nil, "ARTWORK")
	toast.border:SetPoint("CENTER", toast.icon)
	toast.label = toast:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	toast.label:SetJustifyH("LEFT")
	toast.label:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 7, 5)
	toast.gain = toast:CreateFontString(nil, "ARTWORK", "GameFontGreen")
	toast.gain:SetJustifyH("RIGHT")
	toast.gain:SetPoint("TOPRIGHT", -20, -18)
	toast.name = toast:CreateFontString(nil, "ARTWORK", "GameFontNormalMed3")
	toast.name:SetSize(167, 33)
	toast.name:SetJustifyH("LEFT")
	toast.name:SetJustifyV("MIDDLE")
	toast.name:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 10, -19)

	-- The template's timing: 0.2 s in, held, then 1.5 s out.
	toast.anim = toast:CreateAnimationGroup()
	local fadeIn = toast.anim:CreateAnimation("Alpha")
	fadeIn:SetFromAlpha(0)
	fadeIn:SetToAlpha(1)
	fadeIn:SetDuration(0.2)
	fadeIn:SetOrder(1)
	fadeOut(toast.anim, HOLD, 2)
	toast.anim:SetScript("OnFinished", guard("toast", function() toast:Hide() end))
	toast.out = toast:CreateAnimationGroup()
	fadeOut(toast.out, 1, 1)
	toast.out:SetScript("OnFinished", guard("toast", function() toast:Hide() end))
	toast:SetScript("OnHide", guard("toast", function()
		busy = false
		cover(false)
		showToast()
	end))

	overlay = opener(guard("toast", toastClick))
	if not overlay then return end

	spot(overlay)
	overlay:SetFrameStrata("HIGH")
	overlay:SetFrameLevel(toast:GetFrameLevel() + 5)
	overlay:SetScript("OnEnter", guard("toast", toastEnter))
	overlay:SetScript("OnLeave", guard("toast", toastLeave))
end

-- Waits out combat (Track.lua holds its event then too) and the toast already showing; order is kept.
showToast = function()
	if busy or not queue[1] or inCombat() then return end
	if not toast then buildToast() end

	local e = table.remove(queue, 1)
	toast.entry = e
	local name, quality
	if e.id then name, quality = itemInfo(e.id) end
	local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	toast.name:SetText(e.name or name or RETRIEVING_ITEM_INFO)
	toast.name:SetTextColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
	toast.icon:SetTexture(e.icon or C_Item.GetItemIconByID(e.id))
	toast.border:SetAtlas((LOOT_BORDER_BY_QUALITY or NONE)[quality] or "loottoast-itemborder-white", true)
	-- "Tracked gear here" carries a long source line ("Quest: Earthen Echo") that ran over the label at the top right
	-- (in game 2026-11-25), so it goes under the name, left-aligned and truncated; the gain keeps the label's row.
	-- Under the name it sat on the frame's bottom border (in game, same day), so both lines share the dark name box:
	-- the name on one line at its top, the source on the second.
	toast.gain:ClearAllPoints()
	if e.label then
		toast.name:SetJustifyV("TOP")
		toast.name:SetMaxLines(1)
		toast.name:ClearAllPoints()
		toast.name:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 10, -22)
		toast.gain:SetPoint("TOPLEFT", toast.name, "TOPLEFT", 0, -17)
		toast.gain:SetWidth(167)
		toast.gain:SetJustifyH("LEFT")
		toast.gain:SetWordWrap(false)
	else
		toast.name:SetJustifyV("MIDDLE")
		toast.name:SetMaxLines(2)
		toast.name:ClearAllPoints()
		toast.name:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 10, -19)
		toast.gain:SetPoint("TOPRIGHT", -20, -18)
		toast.gain:SetWidth(0)
		toast.gain:SetJustifyH("RIGHT")
	end
	toast.gain:SetText(e.gainText or "")
	toast.label:SetText(e.label or "Gear obtained")
	busy = true
	PlaySound(e.label and (SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01 or SOUNDKIT.IG_QUEST_LIST_OPEN) or SOUNDKIT.UI_EPICLOOT_TOAST)
	toast:Show()
	cover(true)
	toast.anim:Play()
end

function CharTracked.Toast(e)
	queue[#queue + 1] = e
	showToast()
end

ns.On("EG_GEAR_OBTAINED", function(id, e)
	queue[#queue + 1] = e or { id = id }
	showToast()
end)
-- Track.lua holds this in combat; the source line rides where the gain goes, and a quest sound replaces the epic loot one.
ns.On("EG_TRACKED_HERE", function(id, _, _, text)
	queue[#queue + 1] = { id = id, label = "Tracked gear here", gainText = text }
	showToast()
end)
-- Fires before the lockdown: the last moment our secure button can hide. A toast still up after the fight gets it back.
ns.On("EG_COMBAT_START", function() cover(false) end)
ns.On("PLAYER_REGEN_ENABLED", function()
	if toast then cover(toast:IsShown()) end
	showToast()
end)
