-- Gear Herald Auction House "Upgrades" tab: a bottom tab after Blizzard's and a page with the AH and bag upgrades from
-- AH.Rows. Own frames on UIParent only: Blizzard's AH frames are faded with SetAlpha and watched with one hooksecurefunc
-- on SetDisplayMode. Our frames mirror the Blizzard frames' rects and inherit generic SharedXML templates plus
-- AuctionHouseFrameTabTemplate (its mixin only resizes on show). Search hands the item to Blizzard's Buy list; the
-- player buys there, nothing here buys. With the Gamepad UI on, R3 on a native AH page opens ours and the D-pad walks
-- it (ns.Pad); B passes, so Blizzard closes the AH.
--
--   AHTab.PadSort(sort, column) -> sort   pure: the sort state after a click on column's header. A new column sorts
--                                         ascending, except "gain", which starts with the biggest gain; the same flips.
local _, ns = ...
local AH, Pad = ns.AH, ns.Pad

local AHTab = {}
ns.AHTab = AHTab

local ALL, NONE = "All slots", {}
-- sort = the active column header ({} = AH.Rows' order: per slot, cheapest first); kept for the session only.
local view = { rows = {}, category = ALL, sort = {} }
local page, tab, ghost, ghostHit, hooked, opener, padLayer
local COLUMNS = { "price", "name", "level", "gain" }
local faded = {}

-- Copying a Blizzard frame's strata and level still drew ours underneath (toplevel windows re-raise their levels), so
-- we sit one strata above the frame we decorate.
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local function strataAbove(frame)
	local current = frame:GetFrameStrata()
	for i, name in ipairs(STRATA) do if name == current then return STRATA[math.min(i + 1, #STRATA)] end end
	return "HIGH"
end

local function fade(region)
	if not region or faded[region] then return end
	region:SetAlpha(0)
	faded[region] = true
end

local function restore()
	for region in pairs(faded) do region:SetAlpha(1) end
	faded = {}
end

local function qualityColor(q)
	local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
	if c then return c.r, c.g, c.b end
	return 1, 1, 1
end

local function itemInfo(id)
	local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(id)
	if not name then C_Item.RequestLoadItemDataByID(id) end
	return name, quality or ((ns.Items or NONE)[id] or NONE).q, icon or C_Item.GetItemIconByID(id)
end

local function itemName(id) return (C_Item.GetItemInfo(id)) end

-- An empty slot has nothing to measure a percentage against; an unrolled random suffix shows its best roll ("≤31%"). The
-- sort still uses row.gain.
function ns.AHGainText(row)
	local lo, hi = row.lo, row.hi
	if row.empty then return "New" end
	if hi and math.floor(lo + 0.5) ~= math.floor(hi + 0.5) then return "≤" .. math.floor(hi + 0.5) .. "%" end
	return string.format("+%d%%", math.floor(row.gain + 0.5))
end

local function keyOf(row) return row.itemID .. ":" .. row.slot end

local function selectedRow()
	for _, row in ipairs(view.rows) do if keyOf(row) == view.selected then return row end end
end

function AHTab.PadSort(sort, column)
	if sort.column == column then return { column = column, desc = not sort.desc } end
	return { column = column, desc = column == "gain" }
end

-- AuctionHouseTableBuilder.GetBrowseListLayout: price 146 (168 with copper values), name fills, level 55, then our
-- "vs equipped" in place of Quantity (83).
local layers, placeTab, lastBlizzardTab

local function priceWidth() return (C_AuctionHouse.SupportsCopperValues and C_AuctionHouse.SupportsCopperValues()) and 168 or 146 end

---------------------------------------------------------------------------------------------------------------------
-- Status and list

local function status()
	if AH.Scanning() then return page.status:SetText(view.progress or "Scanning...") end

	local at = AH.LastScan()
	if not at then return page.status:SetText("Not scanned yet") end

	local m, n = math.floor((time() - at) / 60), #view.rows
	local ago = (m < 1 and "just now") or (m < 60 and m .. " min ago") or math.floor(m / 60) .. " h ago"
	page.status:SetText(string.format("%d upgrade%s · scanned %s", n, n == 1 and "" or "s", ago))
end

local function emptyText()
	if AH.Scanning() then return "Scanning..." end
	if not AH.LastScan() then return "Press Scan to search the Auction House for upgrades." end
	return view.category == ALL and "No upgrades on the Auction House right now." or "No upgrades for this slot."
end

local function refreshList()
	if not (page and page:IsShown()) then return end

	local shown, has = {}, {}
	for _, row in ipairs(view.rows) do
		has[row.group] = true
		if view.category == ALL or row.group == view.category then shown[#shown + 1] = row end
	end
	local sort = view.sort
	page.box:SetDataProvider(CreateDataProvider(AH.Sort(shown, sort.column, sort.desc, itemName)), ScrollBoxConstants.RetainScrollPosition)
	for key, h in pairs(page.headers) do
		h.arrow:SetShown(sort.column == key)
		-- AuctionHouseTableHeaderStringMixin:SetArrowState draws ascending with the atlas flipped.
		if sort.desc then h.arrow:SetTexCoord(0, 1, 0, 1) else h.arrow:SetTexCoord(0, 1, 1, 0) end
	end
	for _, b in ipairs(page.cats.buttons) do b:SetNormalFontObject((b.cat == ALL or has[b.cat]) and GameFontNormalSmall or GameFontDisableSmall) end
	page.empty:SetShown(#shown == 0)
	page.empty:SetText(emptyText())
	local row = selectedRow()
	page.search:SetEnabled(row ~= nil and row.price ~= nil)
	page.scan:SetText(AH.Scanning() and CANCEL or "Scan")
	status()
	if Pad.Top() == padLayer then Pad.Refresh(padLayer) end
end

local function rebuild()
	view.rows = AH.Rows(ns.Suggest.Context())
	refreshList()
end

local function buildRow(row)
	local w = priceWidth()
	row.selected = row:CreateTexture(nil, "OVERLAY")
	row.selected:SetAtlas("auctionhouse-ui-row-select")
	row.selected:SetBlendMode("ADD")
	row.selected:SetAllPoints()
	row:SetHighlightAtlas("auctionhouse-ui-row-highlight", "ADD")
	row.price = row:CreateFontString(nil, "BACKGROUND", "Number14FontWhite")
	row.price:SetJustifyH("RIGHT")
	row.price:SetPoint("LEFT")
	row.price:SetWidth(w - 14)
	-- Blizzard's own price cell (AuctionHouseTableMoneyDisplayTemplate): gold, silver and copper each in a fixed column, so the
	-- coins line up row to row like the Buy list.
	row.money = CreateFrame("Frame", nil, row, "AuctionHouseTableMoneyDisplayTemplate")
	row.money:SetPoint("LEFT")
	row.money:SetSize(w - 14, 16)
	row.money.MoneyDisplay:ClearAllPoints()
	row.money.MoneyDisplay:SetPoint("RIGHT")
	row.gain = row:CreateFontString(nil, "BACKGROUND", "Number14FontWhite")
	row.gain:SetJustifyH("LEFT")
	row.gain:SetPoint("RIGHT")
	row.gain:SetWidth(73)
	row.gain:SetTextColor(GREEN_FONT_COLOR:GetRGB())
	row.level = row:CreateFontString(nil, "BACKGROUND", "Number14FontWhite")
	row.level:SetJustifyH("LEFT")
	row.level:SetPoint("RIGHT", row.gain, "LEFT", -10, 0)
	row.level:SetWidth(45)
	-- AuctionHouseTableCellItemDisplayTemplate: 14 px icon, 16 px small border, name 4 px right.
	row.icon = row:CreateTexture(nil, "BACKGROUND", nil, 1)
	row.icon:SetSize(14, 14)
	row.icon:SetPoint("LEFT", w + 10, 0)
	row.border = row:CreateTexture(nil, "BACKGROUND", nil, 2)
	row.border:SetAtlas("auctionhouse-itemicon-small-border")
	row.border:SetSize(16, 16)
	row.border:SetPoint("CENTER", row.icon)
	row.name = row:CreateFontString(nil, "BACKGROUND", "Number14FontWhite")
	row.name:SetJustifyH("LEFT")
	row.name:SetMaxLines(1)
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, -1)
	row.name:SetPoint("RIGHT", row.level, "LEFT", -10, 0)
	-- Our tooltip line shows on these rows too (missed in game 2026-11-25), so the verdict reads the same everywhere.
	row:SetScript("OnEnter", function(self)
		local ok, err = pcall(function()
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink(self.data.link or "item:" .. self.data.itemID)
			GameTooltip:Show()
		end)
		if not ok then ns.debug("ah: tooltip failed: %s", tostring(err)) end
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row:SetScript("OnClick", function(self)
		if ns.ItemClick(self.data.itemID, self.data.link) then return end
		view.selected = keyOf(self.data)
		refreshList()
	end)
end

local function initRow(row, data)
	if not row.price then buildRow(row) end

	row.data = data
	local name, quality, icon = itemInfo(data.itemID)
	row.money:SetShown(data.price ~= nil)
	if data.price then row.money.MoneyDisplay:SetAmount(data.price) end
	row.price:SetText(not data.price and GRAY_FONT_COLOR:WrapTextInColorCode("In bags") or "")
	row.icon:SetTexture(icon)
	row.name:SetText(name or RETRIEVING_ITEM_INFO or "")
	row.name:SetTextColor(qualityColor(quality))
	row.level:SetText(data.rl > 0 and tostring(data.rl) or "")
	row.gain:SetText(ns.AHGainText(data))
	row.selected:SetShown(keyOf(data) == view.selected)
end

---------------------------------------------------------------------------------------------------------------------
-- Page

-- AuctionCategoryButtonTemplate + AuctionHouseFilterButton_SetUp ("category" type), on our own buttons.
local function makeCategory(parent, text)
	local b = CreateFrame("Button", nil, parent)
	b.cat = text
	b:SetSize(132, 21)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAtlas("auctionhouse-nav-button")
	b.bg:SetSize(136, 32)
	b.bg:SetPoint("TOPLEFT", -2, 0)
	b.hover = b:CreateTexture(nil, "BORDER")
	b.hover:SetAtlas("auctionhouse-nav-button-highlight")
	b.hover:SetSize(132, 21)
	b.hover:SetPoint("LEFT")
	b.hover:Hide()
	b.sel = b:CreateTexture(nil, "ARTWORK")
	b.sel:SetAtlas("auctionhouse-nav-button-select")
	b.sel:SetBlendMode("ADD")
	b.sel:SetSize(132, 21)
	b.sel:SetPoint("LEFT")
	b.sel:Hide()
	b:SetNormalFontObject(GameFontNormalSmall)
	b:SetHighlightFontObject(GameFontHighlightSmall)
	b:SetText(text)
	local label = b:GetFontString()
	label:ClearAllPoints()
	label:SetPoint("LEFT", 8, 0)
	label:SetShadowOffset(1, -1)
	b:SetPushedTextOffset(0, 0)
	b:SetScript("OnEnter", function(self) self.hover:Show() end)
	b:SetScript("OnLeave", function(self) self.hover:Hide() end)
	b:SetScript("OnMouseDown", function() label:AdjustPointsOffset(1, -1) end)
	b:SetScript("OnMouseUp", function() label:AdjustPointsOffset(-1, 1) end)
	b:SetScript("OnClick", function(self)
		view.category = text
		for _, other in ipairs(parent.buttons) do other.sel:SetShown(other == self) end
		PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
		refreshList()
	end)
	return b
end

local function inset(frame, atlas, yOffset)
	frame.border = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
	frame.border:SetPoint("TOPLEFT", 0, yOffset)
	frame.border:SetPoint("BOTTOMRIGHT")
	NineSliceUtil.ApplyLayoutByName(frame.border, "InsetFrameTemplate")
	frame.bg = frame:CreateTexture(nil, "BACKGROUND")
	frame.bg:SetAtlas(atlas, true)
	frame.bg:SetPoint("TOPLEFT", 3, yOffset - 3)
end

local function closePage()
	if page and page:IsShown() then page:Hide() end
end

-- Option (b) of the probe: our browse query by name fills Blizzard's own browse list through its own event handler,
-- then our page closes so the player clicks Blizzard's row and buys there.
local function search()
	local row = selectedRow()
	if not (row and row.price) then return end

	local name = C_Item.GetItemInfo(row.itemID)
	if not name then return page.status:SetText("Item info is loading, click Search again") end
	if not C_AuctionHouse.IsThrottledMessageSystemReady() then return page.status:SetText("The Auction House is busy, click Search again") end

	AH.Cancel()
	local ok, err = pcall(C_AuctionHouse.SendBrowseQuery, { searchString = name, minLevel = 0, maxLevel = 0, filters = {}, itemClassFilters = {}, sorts = AH.PriceSort() })
	if not ok then return ns.debug("ah: search failed: %s", tostring(err)) end

	closePage()
	if AuctionHouseFrame:GetDisplayMode() ~= AuctionHouseFrameDisplayMode.Buy then ns.log("click Buy to see " .. name) end
end

local function buildPage()
	local p = CreateFrame("Frame", nil, UIParent)
	page = p
	p:Hide()
	p:EnableMouse(true)

	p.bar = CreateFrame("Frame", nil, p)
	p.scan = CreateFrame("Button", nil, p.bar, "UIPanelButtonTemplate")
	p.scan:SetSize(132, 22)
	p.scan:SetPoint("RIGHT")
	p.scan:SetText("Scan")
	p.scan:SetScript("OnClick", function()
		if AH.Scanning() then return AH.Cancel() end
		AH.Scan()
		refreshList()
	end)
	p.search = CreateFrame("Button", nil, p.bar, "UIPanelButtonTemplate")
	p.search:SetSize(132, 22)
	p.search:SetPoint("RIGHT", p.scan, "LEFT", -10, 0)
	p.search:SetText(SEARCH or "Search")
	p.search:Disable()
	p.search:SetScript("OnClick", search)
	p.status = p.bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	p.status:SetPoint("LEFT", 10, 0)
	p.status:SetPoint("RIGHT", p.search, "LEFT", -10, 0)
	p.status:SetJustifyH("LEFT")
	p.status:SetMaxLines(1)

	p.cats = CreateFrame("Frame", nil, p)
	inset(p.cats, "auctionhouse-background-categories", 0)
	p.cats.buttons = {}
	local names = { ALL }
	for _, entry in ipairs(AH.SLOTS) do names[#names + 1] = entry.name end
	for i, text in ipairs(names) do
		local b = makeCategory(p.cats, text)
		-- CategoriesList ScrollBox TOPLEFT 3,-6, view left padding 3, no spacing.
		b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 21)
		p.cats.buttons[i] = b
	end
	p.cats.buttons[1].sel:Show()

	-- AuctionHouseItemListTemplate with the browse list keys: background-index atlas, 19 px header, no stripes.
	p.list = CreateFrame("Frame", nil, p)
	inset(p.list, "auctionhouse-background-index", -19)
	p.header = CreateFrame("Frame", nil, p.list)
	p.header:SetHeight(19)
	p.header:SetPoint("TOPLEFT", 4, -1)
	p.header:SetPoint("TOPRIGHT", -26, -1)
	p.headers = {}
	-- AuctionHouseTableHeaderStringTemplate's look on the generic template: sort arrow 3 px right of the text.
	local function column(text, key)
		local h = CreateFrame("Button", nil, p.header, "ColumnDisplayButtonShortTemplate")
		h:SetHeight(19)
		h:SetText(text)
		h.arrow = h:CreateTexture(nil, "OVERLAY")
		h.arrow:SetAtlas("auctionhouse-ui-sortarrow", true)
		h.arrow:SetPoint("LEFT", h:GetFontString(), "RIGHT", 3, 0)
		h.arrow:Hide()
		h:SetScript("OnClick", function()
			view.sort = AHTab.PadSort(view.sort, key)
			PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
			refreshList()
		end)
		p.headers[key] = h
		return h
	end
	local price, name, level, gain = column(AUCTION_HOUSE_BROWSE_HEADER_PRICE or "Price", "price"), column(NAME or "Name", "name"), column("Lvl", "level"), column("vs equipped", "gain")
	price:SetPoint("TOPLEFT")
	price:SetWidth(priceWidth())
	gain:SetPoint("TOPRIGHT")
	gain:SetWidth(83)
	level:SetPoint("TOPRIGHT", gain, "TOPLEFT", 2, 0)
	level:SetWidth(55)
	name:SetPoint("TOPLEFT", price, "TOPRIGHT", -2, 0)
	name:SetPoint("TOPRIGHT", level, "TOPLEFT", 2, 0)

	p.box = CreateFrame("Frame", nil, p.list, "WowScrollBoxList")
	p.box:SetPoint("TOPLEFT", p.header, "BOTTOMLEFT", 0, -6)
	p.box:SetPoint("RIGHT", p.header, "RIGHT")
	p.box:SetPoint("BOTTOM", 0, 3)
	p.scrollBar = CreateFrame("EventFrame", nil, p.list, "MinimalScrollBar")
	p.scrollBar:SetPoint("TOPLEFT", p.box, "TOPRIGHT", 9, 0)
	p.scrollBar:SetPoint("BOTTOMLEFT", p.box, "BOTTOMRIGHT", 9, 4)
	local lines = CreateScrollBoxListLinearView()
	lines:SetElementExtent(20)
	lines:SetElementInitializer("Button", initRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(p.box, p.scrollBar, lines)

	p.empty = p.list:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	p.empty:SetPoint("TOP", p.box, "TOP", 0, -45)
	p.empty:SetPoint("LEFT", 45, 0)
	p.empty:SetPoint("RIGHT", -67, 0)
	p.empty:SetShadowOffset(1, -1)

	p:SetScript("OnShow", function()
		rebuild()
		Pad.Pop(opener)
		Pad.Push(padLayer)
	end)
	-- The engine's OnHide hook runs after this script and pops the page layer, so the opener ends on top.
	p:SetScript("OnHide", function()
		if AuctionHouseFrame:IsShown() then Pad.Push(opener) end
		ghost:Hide()
		ghost:UnlockHighlight()
		ghostHit:Hide()
		PanelTemplates_DeselectTab(tab)
		placeTab()
		restore()
	end)
	p:SetScript("OnUpdate", function(self, elapsed)
		if not AuctionHouseFrame:IsShown() then return self:Hide() end

		self.tick = (self.tick or 0) + elapsed
		if self.tick < 15 then return end
		self.tick = 0
		status()
	end)
end

local function layoutPage()
	local AHF = AuctionHouseFrame
	page:SetFrameStrata(strataAbove(AHF))
	-- Same rect as AuctionHouseFrame.DialogOverlay: everything under the title bar, so the close button stays live.
	page:ClearAllPoints()
	page:SetPoint("TOPLEFT", AHF, "TOPLEFT", 0, -22)
	page:SetPoint("BOTTOMRIGHT", AHF, "BOTTOMRIGHT")
	page.bar:SetAllPoints(AHF.SearchBar)
	page.cats:SetAllPoints(AHF.CategoriesList)
	page.list:SetAllPoints(AHF.BrowseResultsFrame.ItemList)
end

-- The gap Blizzard's own tabs have. On Forever they sit 3 px apart (Buy 56-126, Sell 129-199, Auctions 202-292, measured
-- in game 2026-11-25), not at the XML's -15 that put ours 15 px into Auctions; so ours copies the live gap of the first two.
local TAB_GAP = 3
placeTab = function()
	local last, tabs = lastBlizzardTab(), AuctionHouseFrame.Tabs or NONE
	if not last then return end

	local a, b = tabs[1], tabs[2]
	local gap = a and b and a:GetRight() and b:GetLeft() and math.floor(b:GetLeft() - a:GetRight() + 0.5) or TAB_GAP
	tab:ClearAllPoints()
	tab:SetPoint("LEFT", last, "RIGHT", gap, 0)
end

local function showPage()
	local AHF = AuctionHouseFrame
	if not (AHF and AHF:IsShown()) or page:IsShown() then return end

	layoutPage()
	local mode = AHF:GetDisplayMode()
	for _, key in ipairs(type(mode) == "table" and mode or NONE) do fade(AHF[key]) end
	-- Blizzard's selected tab is faded whole and replaced by our deselected copy, which acts as "back to that tab".
	local selected = AHF.Tabs and AHF.Tabs[AHF.selectedTab or 0]
	if selected then
		fade(selected)
		ghost:ClearAllPoints()
		ghost:SetAllPoints(selected)
		ghost:SetText(selected:GetText())
		ghost:Show()
		PanelTemplates_DeselectTab(ghost)
		ghostHit:SetFrameStrata(strataAbove(AHF))
		ghostHit:ClearAllPoints()
		ghostHit:SetAllPoints(selected)
		ghostHit:Show()
	end
	placeTab()
	page:Show()
	PanelTemplates_SelectTab(tab)
	ns.debug("ah: selected, layers %s", layers())
end

---------------------------------------------------------------------------------------------------------------------
-- Pad: categories, headers, visible rows, then the bar's buttons. Every node is a Button, so A clicks it.

local function padNodes()
	local list = {}
	for _, b in ipairs(page.cats.buttons) do list[#list + 1] = { region = b, key = "cat:" .. b.cat } end
	for _, column in ipairs(COLUMNS) do list[#list + 1] = { region = page.headers[column], key = "header:" .. column } end
	page.box:ForEachFrame(function(row)
		local data = row.data
		if data then list[#list + 1] = { region = row, key = keyOf(data), box = page.box, index = row:GetElementDataIndex() } end
	end)
	list[#list + 1] = { region = page.search, key = "search" }
	list[#list + 1] = { region = page.scan, key = "scan" }
	return list
end

local function padFirst(nodes)
	local firstRow, firstCat
	for _, node in ipairs(nodes) do
		local region = node.region
		if region.cat == view.category then return node end
		firstRow = firstRow or node.box and node
		firstCat = firstCat or region.cat and node
	end
	return firstRow or firstCat
end

local function padPrompts(_, node)
	local L, list = Pad.L, {}
	if node and node.region:IsEnabled() then list[1] = { "PAD1", L.SELECT } end
	list[#list + 1] = { "PAD2", L.CLOSE }
	if page.box:HasScrollableExtent() then list[#list + 1] = { "GAMEPAD_STICK_RIGHT_VERTICAL", L.SCROLL } end
	return list
end

local function makePadLayers()
	padLayer = { owner = page, native = AuctionHouseFrame, scroll = true, nodes = padNodes, first = padFirst, prompts = padPrompts }
	opener = { owner = tab, native = AuctionHouseFrame, keys = { PADRSTICK = function() showPage() return true end } }
	tab.padGlyph = tab:CreateTexture(nil, "OVERLAY")
	tab.padGlyph:SetSize(14, 14)
	tab.padGlyph:SetPoint("RIGHT", tab:GetFontString(), "LEFT", -2, 0)
end

---------------------------------------------------------------------------------------------------------------------
-- Tab

-- Our own holder, so the tab template's parentArray "Tabs" lands on our frame, never on the AH.
local tabHolder = CreateFrame("Frame", nil, UIParent)
tabHolder:Hide()

local function rect(f)
	local l, t = f:GetLeft(), f:GetTop()
	if not (l and t) then return "unplaced" end
	local r = function(v) return math.floor(v + 0.5) end
	return string.format("left %d top %d %dx%d", r(l), r(t), r(f:GetWidth()), r(f:GetHeight()))
end

-- Debug only: strata and level of every tab and the frame border, to see what draws over what.
layers = function()
	local AHF, out = AuctionHouseFrame, {}
	local function add(name, f) if f then out[#out + 1] = string.format("%s %s/%d%s", name, f:GetFrameStrata(), f:GetFrameLevel(), f:IsShown() and "" or " hidden") end end
	for i, t in ipairs(AHF.Tabs or NONE) do add("tab" .. i, t) end
	add("ours", tab)
	add("ghost", ghost)
	add("holder", tabHolder)
	add("border", AHF.NineSlice)
	return table.concat(out, ", ")
end

lastBlizzardTab = function()
	local last
	for _, t in ipairs(AuctionHouseFrame.Tabs or NONE) do if t:IsShown() then last = t end end
	return last
end

-- Blizzard's tabs are AuctionHouseFrameDisplayModeTabTemplate, which inherits AuctionHouseFrameTabTemplate (on Forever's
-- Mainline family that is PanelTabButtonTemplate plus a resize on show). Ours takes the same template, Blizzard's XML
-- anchor and the template's own height. The probe's tab drew a strata above the AH, so its top strip showed over the
-- frame border that hides Blizzard's; tabHolder's level fixes that.
-- Our tabs sit in the strata of Blizzard's last tab, under the frame border like Blizzard's (a strata above drew the top
-- strip over the border). AuctionHouseFrame is toplevel and re-raises on click, so this follows its tabs every frame.
-- Like Blizzard's selected tab, the open one draws over its neighbour: ours above the ghost while the page shows, else under
-- Blizzard's last tab, so a selected Auctions keeps its right edge.
local function syncLevels()
	local last = lastBlizzardTab()
	if not last then return end
	local level = last:GetFrameLevel() + 1
	local mine = page and page:IsShown() and level + 1 or level - 2
	if ghost:GetFrameLevel() == level and tab:GetFrameLevel() == mine then return end

	tabHolder:SetFrameStrata(last:GetFrameStrata())
	tabHolder:SetFrameLevel(math.min(level - 1, mine))
	ghost:SetFrameLevel(level)
	tab:SetFrameLevel(mine)
end

tabHolder:SetScript("OnUpdate", function(self)
	if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then return self:Hide() end
	syncLevels()
end)

local function makeTab(text)
	local t = CreateFrame("Button", nil, tabHolder, "AuctionHouseFrameTabTemplate")
	t:SetText(text)
	return t
end

local function tabGlyph() if Pad.On() then Pad.Glyph(tab.padGlyph, "PADRSTICK") else tab.padGlyph:Hide() end end

local function setup()
	local AHF = AuctionHouseFrame
	if not (AHF and AHF:IsShown()) then return end

	if not page then
		buildPage()
		tab = makeTab("Upgrades")
		ghost = makeTab("")
		ghost:Hide()
		ghost:EnableMouse(false)
		-- Blizzard's faded (and disabled) selected tab may share or beat the ghost's level and swallow its clicks, so an empty
		-- button one strata above the AH takes them and lights the ghost's hover highlight.
		ghostHit = CreateFrame("Button", nil, UIParent)
		ghostHit:Hide()
		ghostHit:SetScript("OnEnter", function() ghost:LockHighlight() end)
		ghostHit:SetScript("OnLeave", function() ghost:UnlockHighlight() end)
		-- Same sound as AuctionHouseFrameDisplayModeTabMixin:OnClick. A selected tab is disabled, so ours ignores self-clicks.
		tab:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
			showPage()
		end)
		ghostHit:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
			closePage()
		end)
		makePadLayers()
	end

	local last = lastBlizzardTab()
	if not last then return ns.debug("ah: no Blizzard tab shown") end

	tabHolder:SetAllPoints(AHF)
	tabHolder:Show()
	syncLevels()
	placeTab()
	PanelTemplates_DeselectTab(tab)
	tabGlyph()
	if not page:IsShown() then Pad.Push(opener) end
	ns.debug("ah: tab %s level %d, last Blizzard tab %s level %d, AH level %d", rect(tab), tab:GetFrameLevel(), rect(last), last:GetFrameLevel(), AHF:GetFrameLevel())
	ns.debug("ah: layers %s", layers())

	if hooked then return end
	hooked = true
	-- Every Blizzard tab click and view switch goes through SetDisplayMode.
	hooksecurefunc(AHF, "SetDisplayMode", function() pcall(closePage) end)
end

---------------------------------------------------------------------------------------------------------------------
-- Events

ns.On("AUCTION_HOUSE_SHOW", function()
	-- Next frame: Blizzard_AuctionHouseUI loads on demand from this same event.
	C_Timer.After(0, function()
		local ok, err = pcall(setup)
		if not ok then ns.debug("ah: tab setup failed: %s", tostring(err)) end
	end)
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
	closePage()
	tabHolder:Hide()
end)

-- Pad.Push is a no-op with the Gamepad UI off, so a page or tab shown before it was turned on has no layer yet.
ns.On("EG_PAD_CHANGED", function()
	if not padLayer then return end

	Pad.Pop(padLayer)
	Pad.Pop(opener)
	tabGlyph()
	if page:IsShown() then return Pad.Push(padLayer) end
	if tabHolder:IsShown() then Pad.Push(opener) end
end)

ns.On("EG_AH_PROGRESS", function(n, total, name)
	view.progress = string.format("Scanning %s (%d/%d)", name, n, total)
	refreshList()
end)

ns.On("EG_AH_SCANNED", function()
	view.progress = nil
	if page and page:IsShown() then rebuild() end
end)

-- One rebuild a frame, however many of these arrive together (an equip fires gear and bags).
local rebuildPending
local function rebuildSoon()
	if rebuildPending or not (page and page:IsShown()) then return end

	rebuildPending = true
	C_Timer.After(0, function()
		rebuildPending = false
		if page:IsShown() then rebuild() end
	end)
end
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "EG_BAGS_CHANGED", "EG_SPEC_CHANGED", "EG_PREFS_CHANGED", "PLAYER_LEVEL_UP", "EG_BANK_CHANGED", "SKILL_LINES_CHANGED" }) do ns.On(event, rebuildSoon) end
-- A failed load fires EG_ITEMS_LOADED too, and scoring asks for the item again: following it would go round without end. So
-- only one after an item that did land counts.
local landed = false
ns.On("ITEM_DATA_LOAD_RESULT", function(_, ok) if ok then landed = true end end)
ns.On("EG_ITEMS_LOADED", function()
	if not landed then return end

	landed = false
	rebuildSoon()
end)

local infoPending
ns.On("GET_ITEM_INFO_RECEIVED", function()
	if infoPending or not (page and page:IsShown()) then return end
	infoPending = true
	C_Timer.After(0.2, function()
		infoPending = false
		refreshList()
	end)
end)
