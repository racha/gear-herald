-- Gear Herald tips on screen: the Tips view inside the character page's List tab, and the alert when Tips.lua announces
-- (EG_TIPS_ALERT): a callout over the Character micro button with a pulse on it, else a loot-style toast; with the Gamepad UI on, neither (the chat line alone). Own frames
-- only; the Blizzard button is read and anchored to, never written. A click on the callout opens the window through our
-- secure button (CharTracked.Opener) over it; our code never opens CharacterFrame.
--   CharTips.Rows({ tips, mode, ready, collapsed })  pure: { kind = "group", id (a dungeon's tip key, else the kind), collapsed?,
--                            tipKind, title, sub, keys (a dungeon's own key, else its cards') } then, unless collapsed[id],
--                            { kind = "card", tip, row, key } per row (key: the dismiss key, dungeon:<zone>:<itemID> for a
--                            dungeon row), or one { kind = "empty", off?, loading? }. sub and keys count hidden cards too.
--   CharTips.Sticky(heads, scroll) -> element?, push  pure: the group whose header is pinned at the list's top and how many
--                            px the next header pushes it up; heads = { { e, top } } in list order, scroll the list offset.
--   CharTips.Build(host, actions)  the view in host; actions = { open(row) (a card was clicked), back(), settings() }.
--   CharTips.PadNodes()      the pad nodes (UI/Pad.lua) of Back, the group headers with their X and the cards with Track and X;
--                            none for a row the pinned header covers.
--   EG_ARM_TIPS / EG_DISARM_TIPS  fired for the page: the next C opens the Tips view / no longer. Every alert's arm ends: with
--                            its callout, or after the callout's time (LIFE + FADE) when none was shown.
local _, ns = ...
local CharTips = {}
ns.CharTips = CharTips

local NONE = {}
local ICON = "Interface\\AddOns\\GearHerald\\Art\\portrait"
local CHECK = "ui-questtracker-tracker-check"
local PULSE = "UI-HUD-MicroMenu-Highlightalert"
local THROTTLE, LIFE, FADE = 0.2, 10, 1.5
local HEIGHT = { group = 26, card = 40, empty = 220 }
-- The pinned header and the list's row spacing: a focused card stays this far under the list's top.
local COVER = HEIGHT.group + 2
local BAR_TOP, BAR_H, WIDTH, TEXT_WIDTH, PAD, STRIP = 8, 22, 240, 204, 15, 24
local TITLE = { now = "Now", quest = "Quest chain", buy = "Vendor & Auction House" }
local MODE_WORD = { off = "Off", casual = "Casual", detailed = "Detailed" }
local EMPTY_TEXT = "Gear Herald will tell you when an upgrade worth going for comes up: a dungeon you can now enter, an easy quest reward, or something to buy."
local OFF_TEXT = "Turn Herald Tips on and Gear Herald tells you when an upgrade worth going for comes up: a dungeon you can now enter, an easy quest reward, or something to buy."

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

function CharTips.Rows(state)
	local tips, mode, ready, collapsed = state.tips, state.mode, state.ready, state.collapsed or NONE
	if mode == "off" then return { { kind = "empty", off = true } } end
	if not tips[1] then return { { kind = "empty", loading = ready == false } } end

	local out, group, tipOf = {}, nil, {}
	for _, tip in ipairs(tips) do
		local id = tip.kind == "dungeon" and tip.key or tip.kind
		if not group or tipOf[group].id ~= id then
			group = { kind = "group", id = id, collapsed = collapsed[id], tipKind = tip.kind, title = tip.kind == "dungeon" and tip.name or TITLE[tip.kind], keys = tip.kind == "dungeon" and { tip.key } or {} }
			tipOf[group] = { id = id, tip = tip, n = 0 }
			out[#out + 1] = group
		end
		for _, row in ipairs(tip.rows) do
			tipOf[group].n = tipOf[group].n + 1
			local key = tip.kind == "dungeon" and tip.key .. ":" .. row.itemID or tip.key
			if not group.collapsed then out[#out + 1] = { kind = "card", tip = tip, row = row, key = key } end
			if tip.kind ~= "dungeon" then table.insert(group.keys, key) end
		end
	end
	for g, info in pairs(tipOf) do
		local t, n = info.tip, info.n
		g.sub = g.tipKind == "dungeon" and string.format("Dungeon \194\183 Lv %d\226\128\147%d \194\183 %s", t.min, t.max, plural(n, "upgrade")) or plural(n, "tip")
	end
	return out
end

-- Half a pixel of slack: the box keeps its offset as a percentage, so a header scrolled to the top is off by a rounding error.
function CharTips.Sticky(heads, scroll)
	local at
	for i, head in ipairs(heads) do if head.top < scroll - 0.5 then at = i end end
	if not at then return nil, 0 end

	local after = heads[at + 1]
	local push = after and math.max(0, scroll + HEIGHT.group - after.top) or 0
	if push > HEIGHT.group - 0.5 then return nil, 0 end
	return heads[at].e, push
end

---------------------------------------------------------------------------------------------------------------------
-- View

local host, box, bar, actions, pending, confirm, selected, sticky
-- heads: CharTips.Sticky's, rebuilt with the data; covered: the list offset down to which the pinned header hides rows.
local ownCollapsed, heads, covered = {}, NONE, 0
local pin

local function guard(name, fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then ns.debug("tips view %s: %s", name, tostring(err)) end
	end
end

local function hideTip(owner) if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end end

-- Per character, gone with /gh tips reset; a secret name (no store) keeps the state for the session only.
local function collapsedStore()
	local char = ns.Char()
	local tips = char and char.tips
	if not tips then return ownCollapsed end

	tips.collapsed = tips.collapsed or {}
	return tips.collapsed
end

local function fill()
	if not (box and host:IsVisible()) then return end

	local tips, ready = ns.Tips.List()
	local mode = ns.db.prefs.tips
	bar.mode:SetText(MODE_WORD[mode] or mode)
	local rows = CharTips.Rows({ tips = tips, mode = mode, ready = ready, collapsed = collapsedStore() })
	box:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
	heads = {}
	for i, e in ipairs(rows) do if e.kind == "group" then heads[#heads + 1] = { e = e, top = box:GetExtentUntil(i) } end end
	pin()
	if ns.Pad then pcall(ns.Pad.Refresh) end
end

local function schedule()
	if not (host and host:IsVisible()) or pending then return end

	pending = true
	C_Timer.After(THROTTLE, guard("refresh", function()
		pending = false
		fill()
	end))
end

for _, event in ipairs({ "EG_TIPS_CHANGED", "EG_TRACK_CHANGED", "EG_PREFS_CHANGED" }) do ns.On(event, schedule) end

-- Where in short, the proper noun bright: "In your bags", "Overlord Ramtusk", "Quest: Earthen Echo", "Auction House 1g".
local function whereShort(row)
	local src = row.src or NONE
	local function bright(text) return HIGHLIGHT_FONT_COLOR:WrapTextInColorCode(text) end
	local function name(map) return ((ns[map] or NONE)[src.id] or NONE).n end
	local coins = src.cost and GetMoneyString and " " .. GetMoneyString(src.cost) or ""
	if src.t == "bag" then return "In your bags" end
	if src.t == "bank" then return "In your bank" end
	if src.t == "ah" then return "Auction House" .. coins end
	if src.t == "quest" then return "Quest: " .. bright(name("Quests") or "a quest") end
	if src.t == "vendor" then return bright(name("Npcs") or "A vendor") .. coins end
	return bright(name("Npcs") or "A boss")
end

local function gainText(row)
	if row.empty then return "New" end
	local ok, v = pcall(ns.Score.ForLink, row.link or ("item:" .. row.itemID))
	if ok and v and v.lo and v.hi and math.floor(v.lo + 0.5) ~= math.floor(v.hi + 0.5) then return "\226\137\164" .. math.floor(v.hi + 0.5) .. "%" end
	return string.format("+%d%%", math.floor((row.gain or 0) + 0.5))
end

local function button(parent, label, w, h, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, h)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	return b
end

local function onTrack(button)
	local row = button:GetParent().data.row
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	if ns.Track.Has(row.itemID) then return ns.Track.Remove(row.itemID, ns.Spec.Current()) end

	local ok, why = ns.Track.Add(row)
	if not ok and why == "owned" then ns.log("You already have that item.") end
end

local function onDismiss(button)
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	ns.Tips.Dismiss(button:GetParent().data.key)
end

-- The header X dismisses its group's cards, as each card's X does, after a confirm; Settings mutes a whole kind. Our own
-- box as CharDetail's hide confirm (StaticPopup taints); DIALOG strata so the page's layer() never buries it.
local function onMute(button)
	local e = button:GetParent().data
	hideTip(button)
	confirm.keys = e.keys
	local text = e.tipKind == "dungeon" and "Stop suggesting %s in tips?" or "Dismiss the %s tips?"
	confirm.text:SetText(string.format(text, e.title or "this group"))
	confirm:ClearAllPoints()
	-- On the host, not the button: the header's frame is recycled by a scroll or a refresh while the box is open.
	confirm:SetPoint("TOPRIGHT", host, "TOPLEFT", button:GetRight() - host:GetLeft(), button:GetBottom() - host:GetTop() - 4)
	confirm:SetFrameStrata("DIALOG")
	confirm:Show()
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	if ns.Pad then ns.Pad.Push(confirm.layer) end
end

local function buildConfirm(parent)
	local f = CreateFrame("Frame", nil, parent, "NineSlicePanelTemplate")
	f:SetSize(200, 78)
	f:EnableMouse(true)
	f:Hide()
	if NineSliceUtil then NineSliceUtil.ApplyLayoutByName(f, "TooltipDefaultLayout") end
	local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetPoint("TOPLEFT", 3, -3)
	bg:SetPoint("BOTTOMRIGHT", -3, 3)
	bg:SetColorTexture(0, 0, 0, 0.9)
	f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.text:SetPoint("TOPLEFT", 10, -10)
	f.text:SetPoint("TOPRIGHT", -10, -10)
	f.text:SetJustifyH("LEFT")
	local yes = button(f, "Dismiss", 80, 20, function()
		f:Hide()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		ns.Tips.Dismiss(unpack(f.keys or {}))
	end)
	yes:SetPoint("BOTTOMLEFT", 10, 8)
	local no = button(f, CANCEL or "Cancel", 80, 20, function() f:Hide() end)
	no:SetPoint("BOTTOMRIGHT", -10, 8)
	f.layer = {
		owner = f,
		modal = true,
		nodes = function() return { { region = yes, key = "dismiss" }, { region = no, key = "cancel" } } end,
		first = function(nodes) return nodes[2] end,
		keys = { PAD2 = function() f:Hide() end },
	}
	parent:HookScript("OnHide", function() f:Hide() end)
	return f
end

local function muteEnter(button)
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	local e = button:GetParent().data
	local text = e.tipKind == "dungeon" and "Stop suggesting %s in tips." or "Dismiss the %s tips."
	GameTooltip:SetText(string.format(text, e.title or "group's") .. " Settings > Herald Tips turns a whole kind off.", 1, 1, 1, 1, true)
	GameTooltip:Show()
end

-- A row reaches under the pinned header, where the mouse is the header's.
local function isOver(row) return row:IsMouseOver() and not (sticky:IsShown() and sticky:IsMouseOver()) end

-- The open card stays lit as the List's selected row: 0.20 selected, 0.10 under the mouse.
local function shade(row)
	local e = row.data
	local card = e and e.kind == "card"
	row.highlight:SetAlpha(card and e.key == selected and 0.20 or card and isOver(row) and 0.10 or 0)
end

local function openCard(e)
	selected = e.key
	if box then box:ForEachFrame(shade) end
	actions.open(e.row)
end

-- The offset is kept, so a clicked header stays in place; from the pinned one the real header goes to the list's top.
local function toggle(e, pinned)
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	local store, id = collapsedStore(), e.id
	store[id] = not store[id] or nil
	fill()
	if not pinned then return end

	for _, head in ipairs(heads) do if head.e.id == id then return box:ScrollToOffset(head.top, ScrollBoxConstants.NoScrollInterpolation) end end
end

local function rowEnter(row)
	local e = row.data
	if not (e and e.kind == "card") then return end
	shade(row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetHyperlink(e.row.link or "item:" .. e.row.itemID)
	GameTooltip:Show()
end

local function rowLeave(row)
	shade(row)
	hideTip(row)
end

-- SkillsEntryMixin's line highlight, as the upgrade rows (UI/CharPage.lua addHighlight).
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

-- A group header's parts, for the list's rows and the pinned header. The plus/minus sits left, away from the X.
local function buildHead(row)
	row.band = row:CreateTexture(nil, "BACKGROUND")
	row.band:SetAtlas("common-button-list-collapseExpand")
	row.band:SetAllPoints()
	row.glow = row:CreateTexture(nil, "HIGHLIGHT")
	row.glow:SetAtlas("common-button-list-collapseExpand")
	row.glow:SetAllPoints()
	row.glow:SetBlendMode("ADD")
	row.glow:SetAlpha(0.3)
	row.state = row:CreateTexture(nil, "BORDER")
	row.state:SetPoint("LEFT", 8, -1)
	row.mute = CreateFrame("Button", nil, row)
	row.mute:SetSize(16, 16)
	row.mute:SetPoint("RIGHT", -8, 0)
	-- The details sit right, before the X, as the List's slot headers; a long dungeon name gives way, never them.
	row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.sub:SetPoint("RIGHT", row.mute, "LEFT", -8, 0)
	row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	row.title:SetJustifyH("LEFT")
	row.title:SetWordWrap(false)
	row.title:SetPoint("LEFT", 28, 0)
	row.title:SetPoint("RIGHT", row.sub, "LEFT", -6, 0)
	row.mute:SetNormalAtlas("common-icon-yellowx")
	row.mute:SetScript("OnClick", onMute)
	row.mute:SetScript("OnEnter", muteEnter)
	row.mute:SetScript("OnLeave", hideTip)
end

local function initHead(row, e)
	row.state:SetAtlas(e.collapsed and "common-button-list-plus" or "common-button-list-minus", true)
	row.title:SetText(e.title or "")
	row.sub:SetText(e.sub or "")
end

-- Inside the box, which clips it and carries its right edge along with the scroll bar.
local function buildSticky()
	local f = CreateFrame("Frame", nil, box)
	f:Hide()
	f:SetFrameLevel(box:GetFrameLevel() + 10)
	f:SetHeight(HEIGHT.group)
	f:EnableMouse(true)
	f:SetScript("OnMouseUp", function(self, mouse) if mouse == "LeftButton" and self:IsMouseOver() then toggle(self.data, true) end end)
	buildHead(f)
	-- The band is translucent: the page's own dark brown under it hides the cards.
	local back = f:CreateTexture(nil, "BACKGROUND", nil, -8)
	back:SetAllPoints()
	back:SetColorTexture(0.06, 0.04, 0.02)
	return f
end

-- On every scroll and data change (the box's OnScroll, fill).
pin = function()
	local scroll = box:GetDerivedScrollOffset()
	local e, push = CharTips.Sticky(heads, scroll)
	covered = e and scroll + HEIGHT.group - push or 0
	sticky:SetShown(e ~= nil)
	if not e then return hideTip(sticky.mute) end

	sticky:SetPoint("TOPLEFT", 0, push)
	sticky:SetPoint("TOPRIGHT", 0, push)
	if sticky.data == e then return end

	sticky.data = e
	initHead(sticky, e)
	if GameTooltip:IsOwned(sticky.mute) then muteEnter(sticky.mute) end
end

-- UI/Pad.lua's scroll to a focused row: a card also clears the pinned header.
local function padScroll(self, index, ...)
	self:ScrollToElementDataIndex(index, ...)
	if self:FindElementData(index).kind ~= "card" or self:GetExtentUntil(index) - self:GetDerivedScrollOffset() > COVER - 0.5 then return end

	self:ScrollToElementDataIndex(index, ScrollBoxConstants.AlignBegin, COVER, ScrollBoxConstants.NoScrollInterpolation)
end

-- One frame kind for every row (the pool mixes them while scrolling); each init shows only its own parts.
local function build(row)
	row:EnableMouse(true)
	addHighlight(row)
	row:SetScript("OnEnter", rowEnter)
	row:SetScript("OnLeave", rowLeave)
	row:SetScript("OnMouseUp", function(self, mouse)
		local e = self.data
		if mouse ~= "LeftButton" or not e or not isOver(self) then return end
		if e.kind == "group" then return toggle(e) end
		if e.kind ~= "card" or ns.ItemClick(e.row.itemID, e.row.link) then return end
		PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
		openCard(e)
	end)

	buildHead(row)

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(30, 30)
	row.icon:SetPoint("LEFT", 6, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.dismiss = CreateFrame("Button", nil, row)
	row.dismiss:SetSize(14, 14)
	row.dismiss:SetPoint("RIGHT", -6, 0)
	row.dismiss:SetAlpha(0.6)
	row.dismiss:SetNormalAtlas("common-icon-yellowx")
	row.dismiss:SetScript("OnClick", onDismiss)
	row.track = button(row, "Track", 50, 20, onTrack)
	row.track:SetPoint("RIGHT", row.dismiss, "LEFT", -6, 0)
	row.equip = row:CreateFontString(nil, "OVERLAY", "GameFontGreenSmall")
	row.equip:SetPoint("CENTER", row.track)
	row.equip:SetText("Equip it")
	row.gain = row:CreateFontString(nil, "OVERLAY", "GameFontGreen")
	row.gain:SetJustifyH("RIGHT")
	row.gain:SetPoint("TOPRIGHT", row.track, "TOPLEFT", -6, 2)
	row.slot = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.slot:SetJustifyH("RIGHT")
	row.slot:SetPoint("RIGHT", row.gain, "LEFT", -6, 0)
	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
	row.name:SetPoint("RIGHT", row.slot, "LEFT", -6, 0)
	row.line = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.line:SetJustifyH("LEFT")
	row.line:SetWordWrap(false)
	row.line:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 1)
	row.line:SetPoint("RIGHT", row.track, "LEFT", -6, 0)

	row.logo = row:CreateTexture(nil, "ARTWORK")
	row.logo:SetSize(40, 40)
	row.logo:SetTexture(ICON)
	row.logo:SetPoint("TOP", 0, -24)
	row.head = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	row.head:SetPoint("TOP", row.logo, "BOTTOM", 0, -10)
	row.body = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.body:SetWidth(260)
	row.body:SetPoint("TOP", row.head, "BOTTOM", 0, -8)
	row.modeLine = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.modeLine:SetPoint("TOP", row.body, "BOTTOM", 0, -10)
	row.settings = button(row, "Settings", 140, 22, function()
		PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
		actions.settings()
	end)
	row.settings:SetPoint("TOP", row.modeLine, "BOTTOM", 0, -10)
end

local function init(row, e)
	if not row.band then build(row) end
	row.data = e
	local kind = e.kind
	local group, card, empty = kind == "group", kind == "card", kind == "empty"
	shade(row)
	for _, part in ipairs({ "band", "glow", "state", "title", "sub", "mute" }) do row[part]:SetShown(group) end
	for _, part in ipairs({ "icon", "dismiss", "gain", "slot", "name", "line" }) do row[part]:SetShown(card) end
	for _, part in ipairs({ "logo", "head", "body", "modeLine", "settings" }) do row[part]:SetShown(empty) end
	row.track:Hide()
	row.equip:Hide()

	if group then return initHead(row, e) end
	if empty then
		local mode = ns.db.prefs.tips
		row.head:SetText(e.off and "Tips are off" or e.loading and "Looking for tips\226\128\166" or "No tips right now")
		row.body:SetText(e.off and OFF_TEXT or EMPTY_TEXT)
		row.modeLine:SetText("Tips mode: " .. HIGHLIGHT_FONT_COLOR:WrapTextInColorCode(MODE_WORD[mode] or mode))
		return row.settings:SetText(e.off and "Turn on in Settings" or "Settings")
	end

	local r = e.row
	row.icon:SetTexture(C_Item.GetItemIconByID(r.itemID))
	ns.CharPage.SetName(row.name, r.itemID, function() if row.data == e then init(row, e) end end)
	row.slot:SetText(ns.CharPage.SlotName(r.slot))
	row.gain:SetText(gainText(r))
	local lasting = ns.Tips.LastingOf(r, "detailed")
	row.line:SetText(whereShort(r) .. (lasting and " \194\183 " .. lasting or ""))
	if e.tip.kind == "now" then return row.equip:Show() end

	row.track:Show()
	row.track:SetText(ns.Track.Has(r.itemID) and "|A:" .. CHECK .. ":14:14|a" or "Track")
end

function CharTips.Build(frame, handlers)
	host, actions = frame, handlers
	-- Back where the detail's Back sits over the list (CharDetail.Place): 70 x 22, top left, 8 px under the tabs.
	bar = CreateFrame("Frame", nil, host)
	bar:SetPoint("TOPLEFT", 0, -BAR_TOP)
	bar:SetPoint("TOPRIGHT", 0, -BAR_TOP)
	bar:SetHeight(BAR_H)
	bar.back = button(bar, BACK or "Back", 70, 22, function()
		PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
		actions.back()
	end)
	bar.back:SetPoint("TOPLEFT")
	local title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("LEFT", bar.back, "RIGHT", 8, 0)
	title:SetText("Herald Tips")
	bar.mode = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.mode:SetPoint("RIGHT", -8, 0)
	local label = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	label:SetPoint("RIGHT", bar.mode, "LEFT", 0, 0)
	label:SetText("Mode: ")

	local area = CreateFrame("Frame", nil, host)
	area:SetPoint("TOPLEFT", 0, -(BAR_TOP + BAR_H + 4))
	area:SetPoint("BOTTOMRIGHT")
	box = ns.CharPage.ScrollList(area, function(_, e) return HEIGHT[e.kind] end, function(factory) factory("Frame", init) end)
	box.padScroll = padScroll
	sticky = buildSticky()
	box:RegisterCallback(BaseScrollBoxEvents.OnScroll, guard("pin", pin), sticky)
	host:SetScript("OnShow", guard("show", fill))
	host:HookScript("OnHide", function() selected = nil end)
	confirm = buildConfirm(host)
end

function CharTips.PadNodes()
	local out = {}
	if not box then return out end

	out[1] = { region = bar.back, key = "tips:back" }
	box:ForEachFrame(function(row, e)
		local index = box:FindElementDataIndex(e)
		if box:GetExtentUntil(index) < covered - 0.5 then return end

		local function add(region, key, select) out[#out + 1] = { region = region, key = key, select = select, box = box, index = index } end
		if e.kind == "group" then
			add(row, "tips:group:" .. e.id, function() toggle(e) end)
			add(row.mute, "tips:mute:" .. e.id)
		end
		if e.kind == "empty" then add(row.settings, "tips:settings") end
		if e.kind ~= "card" then return end

		add(row, "tips:card:" .. e.key, function() openCard(e) end)
		if row.track:IsShown() then add(row.track, "tips:track:" .. e.key) end
		add(row.dismiss, "tips:x:" .. e.key)
	end)
	return out
end

---------------------------------------------------------------------------------------------------------------------
-- Alert: callout over the Character micro button, pulse on it, else the toast

local callout, overlay, pulse, remaining

local function padOn() return ns.Pad ~= nil and ns.Pad.On() end

local function hideCallout(disarm)
	local was = callout ~= nil and callout:IsShown()
	if overlay and not InCombatLockdown() then overlay:Hide() end
	if pulse then pulse:Hide() end
	if was then
		callout.fade:Stop()
		callout:Hide()
	end
	if disarm and was then ns.Fire("EG_DISARM_TIPS") end
end

local function onUpdate(self, elapsed)
	if self.fade:IsPlaying() or self:IsMouseOver() or (overlay and overlay:IsMouseOver()) then return end
	remaining = remaining - elapsed
	if remaining <= 0 then self.fade:Play() end
end

local function buildPulse()
	local button = CharacterMicroButton
	if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(PULSE)) then return end

	pulse = CreateFrame("Frame", nil, UIParent)
	pulse:Hide()
	pulse:SetAllPoints(button)
	pulse:SetFrameStrata(button:GetFrameStrata())
	pulse:SetFrameLevel(button:GetFrameLevel() + 1)
	pulse:EnableMouse(false)
	local glow = pulse:CreateTexture(nil, "OVERLAY")
	glow:SetAtlas(PULSE)
	glow:SetAllPoints()
	glow:SetBlendMode("ADD")
	local anim = pulse:CreateAnimationGroup()
	anim:SetLooping("BOUNCE")
	local alpha = anim:CreateAnimation("Alpha")
	alpha:SetFromAlpha(0.2)
	alpha:SetToAlpha(1)
	alpha:SetDuration(1)
	pulse:SetScript("OnShow", function() anim:Play() end)
	pulse:SetScript("OnHide", function() anim:Stop() end)
end

-- The art lines of UI/Guide.lua's buildBox, copied: Guide owns the tour's box and state, this one is the tips'.
local function buildCallout()
	local ok, frame = pcall(CreateFrame, "Frame", nil, UIParent, "GlowBoxTemplate")
	if not ok then
		frame = CreateFrame("Frame", nil, UIParent)
		pcall(function() NineSliceUtil.ApplyLayoutByName(frame, "TooltipDefaultLayout") end)
	end
	callout = frame
	callout:Hide()
	callout:SetWidth(WIDTH)
	callout:SetFrameStrata("DIALOG")
	callout:SetClampedToScreen(true)
	callout:EnableMouse(true)
	callout.text = callout:CreateFontString(nil, "OVERLAY", "GameFontHighlightLeft")
	callout.text:SetWidth(TEXT_WIDTH)
	callout.text:SetJustifyH("LEFT")
	callout.text:SetPoint("TOPLEFT", PAD, -PAD)
	callout.hint = callout:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	callout.hint:SetPoint("TOPLEFT", callout.text, "BOTTOMLEFT", 0, -6)
	callout.hint:SetText("Press C to see them.")

	local close = CreateFrame("Button", nil, callout)
	close:SetSize(18, 18)
	close:SetPoint("TOPRIGHT", -2, -2)
	close:SetFrameLevel(callout:GetFrameLevel() + 10)
	close.texture = close:CreateTexture(nil, "ARTWORK")
	close.texture:SetPoint("TOPLEFT")
	close.texture:SetAtlas("common-icon-yellowx", true)
	close:SetScript("OnMouseDown", function(self) self.texture:SetAtlas("common-icon-yellowx-down", true) end)
	close:SetScript("OnMouseUp", function(self) self.texture:SetAtlas("common-icon-yellowx", true) end)
	close:SetScript("OnClick", function() hideCallout(true) end)

	-- CharTracked's toast fade: 1.5 s alpha out.
	callout.fade = callout:CreateAnimationGroup()
	local out = callout.fade:CreateAnimation("Alpha")
	out:SetFromAlpha(1)
	out:SetToAlpha(0)
	out:SetDuration(FADE)
	callout.fade:SetScript("OnFinished", guard("fade", function() hideCallout(true) end))
	callout:SetScript("OnUpdate", guard("timer", onUpdate))

	overlay = ns.CharTracked and ns.CharTracked.Opener(guard("click", function()
		hideCallout(false)
		ns.Fire("EG_SHOW_TIPS")
	end))
	if overlay then overlay:SetFrameStrata("DIALOG") end
	buildPulse()

	-- The native help box's "above" point (UI/Guide.lua POINTS.above): the arrow under the box, pointing down, unturned.
	if not ok then return end
	local made, a = pcall(CreateFrame, "Frame", nil, callout, "GlowBoxArrowTemplate")
	if not (made and a.Arrow and a.Glow) then return end
	a:SetSize(53, 21)
	a.Arrow:ClearAllPoints()
	a.Arrow:SetPoint("CENTER")
	a.Glow:ClearAllPoints()
	a.Glow:SetPoint("CENTER", a.Arrow, "CENTER", 0, -4)
	a:SetPoint("CENTER", callout, "BOTTOM", 0, -5)
end

-- The secure button sits on the micro button with the box's offsets, never on the box (a protected frame anchored to it
-- would lock the box in combat); the box's close strip on the right stays ours.
local function showCallout(count)
	if not callout then buildCallout() end

	local button = CharacterMicroButton
	callout.text:SetText(string.format("Hey! Gear Herald has %s for you.", count == 1 and "a new upgrade" or count .. " new upgrades"))
	callout:SetHeight(callout.text:GetStringHeight() + 6 + callout.hint:GetStringHeight() + 2 * PAD)
	callout:ClearAllPoints()
	callout:SetPoint("BOTTOM", button, "TOP", 0, 20)
	callout:SetAlpha(1)
	remaining = LIFE
	callout:Show()
	if overlay then
		overlay:ClearAllPoints()
		overlay:SetPoint("BOTTOMLEFT", button, "TOP", -WIDTH / 2, 20)
		overlay:SetSize(WIDTH - STRIP, callout:GetHeight())
		overlay:SetFrameLevel(callout:GetFrameLevel() + 5)
		overlay:Show()
	end
	if pulse then pulse:Show() end
	PlaySound(SOUNDKIT.IG_QUEST_LIST_OPEN)
end

-- Counts the arms: only the newest one's timer may disarm.
local armed = 0
local function expire()
	local mine = armed
	C_Timer.After(LIFE + FADE, function() if mine == armed then ns.Fire("EG_DISARM_TIPS") end end)
end
-- A click or a chat link arms the page for as long as it takes, so a running timer must not end it.
ns.On("EG_SHOW_TIPS", function() armed = armed + 1 end)

ns.On("EG_TIPS_ALERT", function(count)
	if not count or count < 1 then return end
	local anchors = ns.CharPage and ns.CharPage.Anchors()
	if anchors and anchors.page:IsShown() then return end

	armed = armed + 1
	ns.Fire("EG_ARM_TIPS")
	if CharacterFrame and CharacterFrame:IsShown() then return expire() end

	-- The Gamepad UI gets the chat line alone (the user's call): no callout, no toast.
	if padOn() then return expire() end
	local button = CharacterMicroButton
	if button and button:IsVisible() then return showCallout(count) end
	expire()
	if not ns.CharTracked then return end
	ns.CharTracked.Toast({
		label = "Herald Tips", name = count == 1 and "A new upgrade for you" or count .. " new upgrades for you", icon = ICON, event = "EG_SHOW_TIPS",
		gainText = "Press C to see them",
	})
end)

-- Fires before the lockdown: the last moment the secure button can hide.
ns.On("EG_COMBAT_START", function() hideCallout(true) end)
ns.On("PLAYER_ENTERING_WORLD", function()
	local ok, inside = pcall(IsInInstance)
	if not ok or ns.Secret(inside) or inside then hideCallout(true) end
end)
ns.On("EG_WINDOW_SHOWN", function(_, on) if on then hideCallout(false) end end)
