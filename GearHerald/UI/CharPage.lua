-- Gear Herald character page: a 7th side tab and a page inside CharacterFrame. Left: a spec chip, then the List,
-- Tracking and Settings tabs over the list area, with an Only this zone checkbox on the List tab. List holds one group
-- per equipment slot (header + up to prefs.perSlot upgrade rows); right: the selected upgrade's detail
-- (UI/CharDetail.lua). With the frame collapsed, a row click swaps the list for that detail with Back. Settings swaps
-- the list for the settings list (UI/CharSettings.lua), Tracking for the tracked gear (UI/CharTracked.lua), whose
-- Guide then takes the right pane. Look of probe round 2c (docs/probe-results.md). Our own
-- frames are children of CharacterFrame, so they rise and sink with it like a native page; Blizzard frames are faded
-- with SetAlpha and watched with hooksecurefunc, nothing else. We never open CharacterFrame ourselves: ToggleCharacter
-- from addon code taints it (TextStatusBar.lua:110 secret compare), so /gh asks for C instead.
--   CharPage.Model(ctx, worn, behind, top)  pure: { upgrades, lagging, slots = { { slot, worn, behind, twoHand,
--                            pair?, upgrades = rows } } } in paperdoll order. top(slot, n) defaults to ns.Suggest.Top
--                            (else Suggest.For); rows are capped at prefs.perSlot and kept only when they land on slot.
--   CharPage.Elements(model, collapsed, tips?)  pure: the list's elements, { slot = entry } then { row, slot } per upgrade
--                            unless collapsed[slot]; first a { tips = tips } Herald Tips row when tips = { total, new }
--                            has a total above 0.
--   CharPage.PadBack(state) -> "popup"|"confirm"|"back"|"upgrades"|"pass"   pure: what B does on the page; state =
--                            { popup, confirm, compactDetail, tips, settings, tracked }, first set wins in that order (tips:
--                            "back", the Tips view closes to the list).
--   Gamepad (UI/Pad.lua): R1 on the last native tab opens the page; the page layer walks the
--                            header, the open view and the detail; B per PadBack ("upgrades" in the weights editor returns
--                            to settings), X Tracking, Y Settings, L1 back to the native tab; the chip popup is a modal
--                            layer. While the page shows, Blizzard's legend and SmartNavigation cursor are faded.
--   CharPage.Offer(row)      the row's cached AH source ({ t = "ah", cost, seen }) when any of its sources is one.
--   CharPage.Bind(itemID)    the item's bind type (2 = on equip) from the data, else the client; nil when unknown.
--   CharPage.AHStatus(model, last, now, bindOf) -> text, stale   the footer line under the list; last = AH.LastScan().
--   CharPage.Where(src), CharPage.Target(src) -> map, x, y   place text and waypoint target of a source.
--   CharPage.Waypoint(map, x, y, text)   sets and super-tracks a user waypoint and, out of combat, opens the world map there.
--   CharPage.SetName(fontString, itemID, refill)   item name in quality colour, RETRIEVING_ITEM_INFO until cached.
--   CharPage.ScrollList(host, extent, factory)   WowScrollBoxList + MinimalScrollBar filling host; returns the box.
--   CharPage.Anchors()       the page's frames for the tour (UI/Guide.lua): { tab, chip, tracking, zone, settings, list,
--                            detail, page } (tracking and settings the tabs, zone the checkbox); nil before PLAYER_LOGIN.
--   CharPage.ShowList()      selects the List tab while the page shows (the tour's zone step).
--   EG_TOGGLE_WINDOW         shows the page, or arms it for the next CharacterFrame show.
--   EG_WINDOW_SHOWN(page, on)  fired on show and hide.
--   EG_SHOW_ITEM(itemID, slot)  selects that upgrade (UI/Tracker.lua fires it): listed, or an upgrade past the per-slot cap; says so when
--                            it is no longer one. Arms the page for the next CharacterFrame show like EG_TOGGLE_WINDOW.
--   EG_SHOW_TRACKED(itemID)  the tracked view with that item's Guide (the toast click; UI/CharTracked.lua fires it); one no
--                            longer tracked opens the view as the Tracking tab does. Arms the page with "Press C to see <item>" when closed.
--   EG_SHOW_SLOT(itemID, slot)  the upgrade list with that slot's group open and scrolled to, the item selected while it is
--                            still listed (the Gear obtained toast click). Armed the same way.
--   EG_SHOW_TIPS             the Tips view (UI/Tips.lua) inside the List tab; armed with "Press C to see your tips" when closed.
--   EG_ARM_TIPS, EG_DISARM_TIPS  arm the next C for the Tips view silently (the tips callout), or drop that arm.
local _, ns = ...
local CharPage = {}
ns.CharPage = CharPage

local NONE = {}
local ICON = "Interface\\AddOns\\GearHerald\\Art\\portrait"
local THROTTLE, PER_SLOT, OFF_HAND, TWO_HAND, BIND_ON_EQUIP = 0.2, 3, 17, 17, 2
-- A scan older than this is worth repeating: prices move and items sell within a play session.
local STALE, FOOTER = 12 * 3600, 26
local COIN = "|A:coin-gold:12:12|a "
-- The Get Item button's "Tracking" check (UI/CharDetail.lua).
local CHECK = "ui-questtracker-tracker-check"
-- Paperdoll order; shirt (4) and tabard (19) never hold an upgrade.
local ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
local PAIR = { [11] = 12, [12] = 11, [13] = 14, [14] = 13 }
local TWO_HAND_TEXT = "Two-hand equipped"
local NO_UPGRADES = "No upgrades within your limits. Open Settings to raise Max effort or allow more sources."
local NO_UPGRADES_HERE = "No upgrades in this zone. Untick Only this zone to see the rest."
local TIPS_HELP = "Now and then Gear Herald points out gear you can go get: when you level up, when a new dungeon opens for your level, and when you enter a new zone.\n\nEach tip can be tracked like any upgrade. Dismiss one with its X, or a whole group (a dungeon for good) with the X on its header. Settings turns a whole kind off."


function CharPage.Model(ctx, worn, behind, top)
	top = top or ns.Suggest.Top or function(slot) return ns.Suggest.For(slot, ctx) end
	local prefs = ctx.prefs or (ns.db and ns.db.prefs) or NONE
	local perSlot, level = prefs.perSlot or PER_SLOT, ctx.playerLevel or ctx.level
	local twoHand = worn[16] ~= nil and worn[16].slot == TWO_HAND
	local slots, upgrades, lagging = {}, 0, 0
	for _, slot in ipairs(ORDER) do
		local w, blocked = worn[slot], slot == OFF_HAND and twoHand
		local lag = w and w.rl and level - w.rl
		local rows = {}
		-- A ring or trinket is judged against the weaker of the pair, so each slot keeps only the rows that land on it.
		for _, r in ipairs(blocked and NONE or top(slot, perSlot)) do
			if r.slot == slot and #rows < perSlot then rows[#rows + 1] = r end
		end
		local entry = { slot = slot, worn = w, behind = lag and lag >= behind and lag or nil, twoHand = blocked, pair = PAIR[slot], upgrades = rows }
		if rows[1] then upgrades = upgrades + 1 end
		if entry.behind or not (w or blocked) then lagging = lagging + 1 end
		slots[#slots + 1] = entry
	end
	return { upgrades = upgrades, lagging = lagging, slots = slots }
end

function CharPage.Offer(row)
	for _, src in ipairs(row.srcs or { row.src }) do if src.t == "ah" then return src end end
end

function CharPage.Bind(id)
	local bind = ((ns.Items or NONE)[id] or NONE).bind
	if bind then return bind end

	local ok, info = pcall(function() return select(14, C_Item.GetItemInfo(id)) end)
	if ok and not ns.Secret(info) then return info end
end

function CharPage.AHStatus(model, last, now, bindOf)
	local listed, buyable = 0, 0
	for _, d in ipairs(model.slots) do
		for _, r in ipairs(d.upgrades) do
			if CharPage.Offer(r) then listed = listed + 1 end
			if r.src.t ~= "bag" and bindOf(r.itemID) == BIND_ON_EQUIP then buyable = buyable + 1 end
		end
	end
	if not last and buyable == 0 then return "Auction House: not scanned yet. Visit an auctioneer and press Scan on the Upgrades tab.", false end
	if not last then return string.format("Auction House: not scanned yet. %d of your upgrades can be bought there: visit an auctioneer and press Scan on the Upgrades tab.", buyable), false end

	local text = string.format("Auction House: scanned %s · %d upgrade%s listed", ns.Ago(now - last), listed, listed == 1 and "" or "s")
	if now - last > STALE then return text .. " · scan again", true end
	return text, false
end

function CharPage.Elements(model, collapsed, tips)
	local out = {}
	if tips and (tips[1] or 0) > 0 then out[1] = { tips = tips } end
	for _, d in ipairs(model.slots) do
		out[#out + 1] = { slot = d }
		if not collapsed[d.slot] then
			for _, r in ipairs(d.upgrades) do out[#out + 1] = { row = r, slot = d.slot } end
		end
	end
	return out
end

function CharPage.PadBack(state)
	if state.popup then return "popup" end
	if state.confirm then return "confirm" end
	if state.compactDetail or state.tips then return "back" end
	if state.settings or state.tracked then return "upgrades" end
	return "pass"
end

---------------------------------------------------------------------------------------------------------------------
-- Text

local SLOTS = {
	"HeadSlot", "NeckSlot", "ShoulderSlot", "ShirtSlot", "ChestSlot", "WaistSlot", "LegsSlot", "FeetSlot", "WristSlot", "HandsSlot",
	"Finger0Slot", "Finger1Slot", "Trinket0Slot", "Trinket1Slot", "BackSlot", "MainHandSlot", "SecondaryHandSlot", "RangedSlot",
}
local KIND_WORD = {
	quest = "Quest", vendor = "Vendor", world = "Drop", rare = "Rare", dungeon = "Dungeon", raid = "Raid", craft = "Crafted",
	ah = "Auction", bag = "In bags", bank = "In bank", rep = "Reputation", pvp = "PvP", event = "Event", unknown = "Unknown",
}
local BAND = { Easy = "GREEN_FONT_COLOR", Moderate = "YELLOW_FONT_COLOR", Hard = "RED_FONT_COLOR" }

-- Blizzard's localized slot names (HEADSLOT, FINGER0SLOT_UNIQUE = "Finger 1", ...).
local function slotName(slot)
	local key = (SLOTS[slot] or ""):upper()
	return _G[key .. "_UNIQUE"] or _G[key] or tostring(slot)
end
CharPage.SlotName = slotName

local function zoneOf(src) return src.zone and ns.Zones and ns.Zones[src.zone] end

-- Coordinates when known, else an instance's entrance.
local function where(src)
	local zone = zoneOf(src)
	if not zone then return nil end
	if src.x then return string.format("%s %.1f, %.1f", zone.name, src.x, src.y or 0) end

	local ent = zone.ent
	if not ent then return zone.name end
	local outside = ns.Zones[ent[1]]
	return string.format("%s · entrance %s %.1f, %.1f", zone.name, outside and outside.name or tostring(ent[1]), ent[2], ent[3])
end
CharPage.Where = where

-- The waypoint for a source: an instance's entrance (ent = { mapID, x, y }), else the source's own coordinates.
local function target(src)
	local zone = zoneOf(src)
	if not zone then return nil end
	if zone.ent then return zone.ent[1], zone.ent[2], zone.ent[3] end
	if src.x and src.y then return src.zone, src.x, src.y end
end
CharPage.Target = target

-- OpenWorldMap is Blizzard's own entry (Blizzard_WorldMap.lua:1413; ContentTrackingManager.lua:146 calls it alike): ShowUIPanel is blocked in combat, so the map waits.
local function openMap(map) if not InCombatLockdown() and OpenWorldMap then pcall(OpenWorldMap, map) end end

function CharPage.Waypoint(map, x, y, text)
	if not C_Map.CanSetUserWaypointOnMap(map) then
		openMap(map)
		return ns.log("No waypoint can be set on that map.")
	end

	C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, x / 100, y / 100))
	C_SuperTrack.SetSuperTrackedUserWaypoint(true)
	openMap(map)
	ns.log("Waypoint set: " .. (text or "") .. (InCombatLockdown() and " (map opens out of combat)" or ""))
end

local function bandColor(effort) return _G[BAND[ns.Effort.Word(effort or 5)]] end

local function qualityColor(q)
	local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
	if c then return c.r, c.g, c.b end
	return 1, 1, 1
end

-- Item id -> { [fontString] = refill }: one load callback per item, and a refresh repeated while it loads only replaces
-- that font string's refill.
local loading = {}

-- Uncached items read RETRIEVING_ITEM_INFO until the client has them; refill decides whether the text still shows id.
local function setName(text, id, refill)
	local name, _, quality = C_Item.GetItemInfo(id)
	if name and not ns.Secret(name) then
		text:SetText(name)
		return text:SetTextColor(qualityColor(quality))
	end
	text:SetText(RETRIEVING_ITEM_INFO)
	text:SetTextColor(GRAY_FONT_COLOR:GetRGB())
	-- Through Suggest too: an item the client cannot load (removed on Forever) then drops out of the list.
	ns.Suggest.Load(id)
	if loading[id] then
		loading[id][text] = refill
		return
	end
	if not (Item and Item.CreateFromItemID) then return end

	loading[id] = { [text] = refill }
	Item:CreateFromItemID(id):ContinueOnItemLoad(function()
		local refills = loading[id]
		loading[id] = nil
		for _, fn in pairs(refills) do fn() end
	end)
end
CharPage.SetName = setName

local function setGrey(text, value)
	text:SetText(value)
	text:SetTextColor(GRAY_FONT_COLOR:GetRGB())
end

local function gainText(r)
	if r.empty then return "New" end
	return string.format("+%d%%", math.floor(r.gain + 0.5))
end
CharPage.GainText = gainText

---------------------------------------------------------------------------------------------------------------------
-- Page

local button, panel, list, upgradesView, settingsView, scrollBox, detail, leftBlock, rightBlock, chip, popup, footer
local model, ctx, worn, elements, sel, selRow, compact, settings, pendingOpen, pending, want, pendingWant, tipsView, tipsOpen, tipRow
local faded, ownCollapsed, legendHooked = {}, {}, {}
local tabLayer, pageLayer, padQueued, glyphFaded, navFaded

local function padOn() return ns.Pad ~= nil and ns.Pad.On() end

-- Next frame: the ScrollBox lays its frames out after SetDataProvider.
local function padRefresh()
	if padQueued or not (pageLayer and panel:IsShown() and padOn()) then return end

	padQueued = true
	C_Timer.After(0, function()
		padQueued = false
		pcall(ns.Pad.Refresh, pageLayer)
	end)
end

-- The chip's dropdown opens one strata above the page, over every window part it could cross.
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local function strataAbove(frame)
	local current = frame:GetFrameStrata()
	for i, name in ipairs(STRATA) do if name == current then return STRATA[math.min(i + 1, #STRATA)] end end
	return "HIGH"
end

local function paneOpen()
	local right = CharacterFrame.RightPaneHost
	return not CharacterFrame:IsRightPaneCollapsed() and right ~= nil and right:IsShown()
end

local function slotEntry(slot)
	for _, d in ipairs(model and model.slots or NONE) do if d.slot == slot then return d end end
end

-- Per character; a secret name (no store) keeps the state for the session only.
local function collapsedStore()
	local char = ns.Char()
	return char and char.collapsed or ownCollapsed
end

local function guard(name, fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then ns.debug("charpage %s: %s", name, tostring(err)) end
	end
end

-- SkillsEntryMixin:RefreshHighlightVisuals: white line highlight at 0.20 selected, 0.10 hover.
local function refreshHighlight(row)
	local key = row.key
	row.highlight:SetAlpha((key ~= nil and key == sel and 0.20) or (key ~= nil and row:IsMouseOver() and 0.10) or 0)
end

-- Pinned to the row's right edge, level with it (the user asked for the row, not the cursor). The Tooltip unit adds
-- its upgrade line through the item post-call.
local function itemTip(owner, link, id)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetHyperlink(link or "item:" .. id)
	if ns.Track.Has(id) then GameTooltip:AddLine("|A:" .. CHECK .. ":14:14|a Tracked", HIGHLIGHT_FONT_COLOR:GetRGB()) end
	GameTooltip:Show()
end

local function hideTip(owner) if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end end

local function onEnter(row)
	refreshHighlight(row)
	local r = row.data
	if r then itemTip(row, r.link, r.itemID) end
end

local function onLeave(row)
	refreshHighlight(row)
	hideTip(row)
end

local function markTracked(row) if row.tracked then row.tracked:SetShown(ns.Track.Has(row.data.itemID)) end end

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
	row:SetScript("OnEnter", onEnter)
	row:SetScript("OnLeave", onLeave)
end

local trackedView, guidePane, tracked, zoneCheck
-- name -> our tab Button.
local pageTabs = {}

-- What the list area and the right pane show: the upgrade list, the settings list, the tracked gear or (collapsed,
-- after a row or tracked item click) the detail or Guide with Back; the right pane shows the detail, the tracked
-- item's Guide, the settings help or the empty text.
local function showDetail()
	padRefresh()
	local open = paneOpen()
	local picked = tracked and guidePane ~= nil and ns.CharTracked.Picked() ~= nil
	local shownRow = tipsOpen and tipRow or (not tipsOpen and selRow or nil)
	local inList = not open and compact and not settings and (picked or (not tracked and shownRow ~= nil))
	local pane = open or inList
	upgradesView:SetShown(not settings and not tracked and not tipsOpen and not inList)
	tipsView:SetShown(tipsOpen and not inList)
	settingsView:SetShown(settings)
	trackedView:SetShown(tracked and not inList)
	if guidePane then guidePane:SetShown(pane and picked) end
	detail:SetShown(pane and not picked)
	if not pane then return end

	local host, level = inList and list or CharacterFrame.RightPaneHost, (inList and list or rightBlock):GetFrameLevel() + 2
	if picked then
		ns.CharTracked.Place(host, inList)
		guidePane:SetFrameLevel(level)
		return ns.CharTracked.ShowGuide()
	end
	ns.CharDetail.Place(host, inList)
	detail:SetFrameLevel(level)
	if open and settings then return ns.CharDetail.Help("Settings", "Changes apply right away.\n\nItem sources: QuestieDB by the Questie team (GPL-3).") end
	if tracked then return ns.CharDetail.Help("Tracked gear", "Pick an upgrade and press Get Item in its detail: the steps to get it show here.") end
	-- Not "tipRow and Show(tipRow) or Help(...)": Show returns nothing, so Help ran right after it and the card click
	-- seemed to do nothing.
	if tipsOpen and tipRow then return ns.CharDetail.Show(tipRow) end
	if tipsOpen then return ns.CharDetail.Help("Herald Tips", TIPS_HELP) end
	if selRow then return ns.CharDetail.Show(selRow) end
	ns.CharDetail.Clear(model and model.upgrades == 0 and (ns.db and ns.db.prefs.onlyZone and NO_UPGRADES_HERE or NO_UPGRADES) or nil)
end

local function tipsCount() return ns.Tips and { ns.Tips.Count() } or nil end

local function fill()
	elements = CharPage.Elements(model, collapsedStore(), tipsCount())
	scrollBox:SetDataProvider(CreateDataProvider(elements), ScrollBoxConstants.RetainScrollPosition)
	padRefresh()
end

-- Keeps the selected upgrade across refreshes (its row data replaced by the new one); a lost selection falls back to
-- the first upgrade in list order while the right pane is open, so the pane is never blank when an upgrade exists.
local function keepSelection()
	selRow = nil
	for _, d in ipairs(model.slots) do
		for _, r in ipairs(d.upgrades) do
			if d.slot .. ":" .. r.itemID == sel then selRow = r end
		end
	end

	-- Past the per-slot cap (or in another slot's list) but still an upgrade: the detail shows without a list row.
	local slot, id = (sel or ""):match("^(%d+):(%d+)$")
	slot, id = tonumber(slot), tonumber(id)
	for _, r in ipairs(not selRow and slot and ns.Suggest.All()[slot] or NONE) do
		if r.itemID == id and r.slot == slot then selRow, compact = r, not paneOpen() end
	end
	if not selRow and want then ns.log("That item is no longer an upgrade.") end
	if selRow or not paneOpen() then
		if not selRow then sel, compact = nil, false end
		return
	end

	for _, e in ipairs(elements) do
		if e.row and not selRow then sel, selRow = e.slot .. ":" .. e.row.itemID, e.row end
	end
	for _, d in ipairs(model.slots) do
		if d.upgrades[1] and not selRow then sel, selRow = d.slot .. ":" .. d.upgrades[1].itemID, d.upgrades[1] end
	end
end

local function clickRow(row)
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	sel, selRow, compact = row.key, row.data, not paneOpen()
	scrollBox:ForEachFrame(function(f) if f.highlight then refreshHighlight(f) end end)
	showDetail()
end

local function toggleGroup(header)
	local d = header.data
	if not d.upgrades[1] then return end

	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	local store = collapsedStore()
	store[d.slot] = not store[d.slot] or nil
	fill()
end

local function badge(d)
	if d.twoHand then return "" end
	if not d.worn then return RED_FONT_COLOR:WrapTextInColorCode("Empty") end
	if d.behind then return RED_FONT_COLOR:WrapTextInColorCode(d.behind .. " lv behind") end
	if d.upgrades[1] then return "" end

	local partner = d.pair and slotEntry(d.pair)
	if partner and partner.upgrades[1] then return GRAY_FONT_COLOR:WrapTextInColorCode("see " .. slotName(d.pair)) end
	return GRAY_FONT_COLOR:WrapTextInColorCode("no upgrades")
end

local function headerEnter(header)
	local d = header.data
	-- The worn item as the character slot shows it: an inventory tooltip draws no "Equipped" comparison of itself.
	if d.worn then
		GameTooltip:SetOwner(header, "ANCHOR_RIGHT")
		GameTooltip:SetInventoryItem("player", d.slot)
		return GameTooltip:Show()
	end

	GameTooltip:SetOwner(header, "ANCHOR_RIGHT")
	GameTooltip:SetText(slotName(d.slot))
	GameTooltip:AddLine(d.twoHand and TWO_HAND_TEXT or "Empty", GRAY_FONT_COLOR:GetRGB())
	GameTooltip:Show()
end

-- Group header, SkillsFrame's category button art: slot name, worn item, badge, open/collapsed icon.
local function initHeader(row, e)
	local d = e.slot
	if not row.band then
		row.band = row:CreateTexture(nil, "BACKGROUND")
		row.band:SetAtlas("common-button-list-collapseExpand")
		row.band:SetAllPoints()
		local glow = row:CreateTexture(nil, "HIGHLIGHT")
		glow:SetAtlas("common-button-list-collapseExpand")
		glow:SetAllPoints()
		glow:SetBlendMode("ADD")
		glow:SetAlpha(0.3)
		row.state = row:CreateTexture(nil, "BORDER")
		row.state:SetPoint("RIGHT", -8, -1)
		row.slotText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		row.slotText:SetPoint("LEFT", 10, 0)
		row.badge = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.badge:SetJustifyH("RIGHT")
		row.badge:SetPoint("RIGHT", -28, 0)
		row.worn = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.worn:SetJustifyH("LEFT")
		row.worn:SetWordWrap(false)
		row.worn:SetPoint("LEFT", 96, 0)
		row.worn:SetPoint("RIGHT", row.badge, "LEFT", -6, 0)
		row:SetScript("OnClick", toggleGroup)
		row:SetScript("OnEnter", headerEnter)
		row:SetScript("OnLeave", hideTip)
	end
	row.data = d
	row.slotText:SetText(slotName(d.slot))
	row.badge:SetText(badge(d))
	local w = d.worn
	if w then
		setName(row.worn, w.itemID, function() if row.data == d then initHeader(row, e) end end)
	else
		setGrey(row.worn, d.twoHand and TWO_HAND_TEXT or "Empty")
	end
	row.state:SetShown(d.upgrades[1] ~= nil)
	row.state:SetAtlas(collapsedStore()[d.slot] and "common-button-list-plus" or "common-button-list-minus", true)
end

-- Upgrade row: icon (with a check while the item is tracked), name, "Lv N" in orange on a look-ahead row, source word in its effort colour, gain. Hover = item tooltip, click = select.
local function initRow(row, e)
	local r = e.row
	if not row.icon then
		row:EnableMouse(true)
		addHighlight(row)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(20, 20)
		row.icon:SetPoint("LEFT", 14, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		row.tracked = row:CreateTexture(nil, "OVERLAY")
		row.tracked:SetAtlas(CHECK)
		row.tracked:SetSize(14, 14)
		row.tracked:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 4, -3)
		row.gain = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.gain:SetJustifyH("RIGHT")
		row.gain:SetWidth(44)
		row.gain:SetPoint("RIGHT", -8, 0)
		row.gain:SetTextColor(GREEN_FONT_COLOR:GetRGB())
		row.kind = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.kind:SetJustifyH("RIGHT")
		row.kind:SetWidth(66)
		row.kind:SetPoint("RIGHT", -56, 0)
		row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(false)
		row.name:SetPoint("LEFT", 40, 0)
		row.future = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.future:SetJustifyH("RIGHT")
		row.future:SetPoint("RIGHT", row.kind, "LEFT", 0, 0)
		row.future:SetTextColor(ORANGE_FONT_COLOR:GetRGB())
		row.name:SetPoint("RIGHT", row.future, "LEFT", -6, 0)
		row:SetScript("OnMouseUp", function(self, mouse)
			if mouse ~= "LeftButton" or not self:IsMouseOver() or ns.ItemClick(self.data.itemID, self.data.link) then return end
			clickRow(self)
		end)
	end
	row.key, row.data = e.slot .. ":" .. r.itemID, r
	refreshHighlight(row)
	row.icon:SetTexture(C_Item.GetItemIconByID(r.itemID))
	markTracked(row)
	setName(row.name, r.itemID, function() if row.data == r then initRow(row, e) end end)
	local kind = ns.Effort.Kind(r.src, ctx)
	local word = KIND_WORD[kind] or kind
	row.kind:SetText(CharPage.Offer(r) and COIN .. word or word)
	row.kind:SetTextColor(bandColor(r.effort):GetRGB())
	row.gain:SetText(gainText(r))
	row.future:SetText(r.future and "Lv " .. r.future or "")
end

local function updateChip()
	local _, class = UnitClass("player")
	local spec = ns.Weights[class] and ns.Weights[class][ns.Spec.Current()]
	local char = ns.Char()
	chip.text:SetText(spec and spec.label or "")
	chip.auto:SetShown(not char or char.spec == "auto")
end

-- The open tip's row out of the new list, nil when it left; the old one while the list is being built.
local function freshTip()
	if not (tipRow and ns.Tips) then return tipRow end

	local tips, ready = ns.Tips.List()
	if not ready then return tipRow end
	for _, tip in ipairs(tips) do
		for _, r in ipairs(tip.rows) do if r.itemID == tipRow.itemID and r.slot == tipRow.slot then return r end end
	end
end

local schedule, combatDirty

local function refresh()
	local lv = UnitLevel("player")
	if ns.Secret(lv) or type(lv) ~= "number" then return ns.debug("charpage: level unreadable, refresh skipped") end

	ctx, worn = ns.Suggest.Context(), ns.Score.Equipped()
	model = CharPage.Model(ctx, worn, ns.db.prefs.behind)
	updateChip()
	local text, stale = CharPage.AHStatus(model, ns.AH and ns.AH.LastScan(), time(), CharPage.Bind)
	footer:SetText(text)
	footer:SetTextColor((stale and ORANGE_FONT_COLOR or GRAY_FONT_COLOR):GetRGB())
	elements = CharPage.Elements(model, collapsedStore(), tipsCount())
	-- keepSelection sets compact for the upgrade list's own selection; with the Tips view open it is the tip's.
	local tipCompact = compact
	keepSelection()
	if tipsOpen then
		tipRow = freshTip()
		compact = tipRow ~= nil and tipCompact
	end
	fill()
	showDetail()
end

-- Throttled; a hidden page is not refreshed, it refreshes on its next show. In combat the page keeps what it shows and
-- refreshes once when the fight ends (PLAYER_REGEN_ENABLED below).
schedule = function()
	if not (panel and panel:IsShown()) or pending then return end

	pending = true
	C_Timer.After(THROTTLE, guard("refresh", function()
		pending = false
		if not panel:IsShown() then return end
		if InCombatLockdown() then combatDirty = true else refresh() end
	end))
end

-- After an ignore: the row under it in the list (else the one above) takes the selection.
local function selectAfterIgnore()
	local keys, at = {}, nil
	for _, e in ipairs(elements or NONE) do
		if e.row then
			keys[#keys + 1] = e.slot .. ":" .. e.row.itemID
			if keys[#keys] == sel then at = #keys end
		end
	end
	sel = at and (keys[at + 1] or keys[at - 1]) or nil
	refresh()
end

local function backToList()
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	if tipsOpen then
		tipRow, compact = nil, false
		return showDetail()
	end
	sel, selRow, compact = nil, nil, false
	fill()
	showDetail()
end

local function currentTab() return settings and "settings" or tracked and "tracking" or "list" end

-- MinimalTabMixin's look (Blizzard_SharedXML/Shared/Tabs/MinimalTab.lua); its hover atlases are the up ones.
local function tabLook(tab)
	local on = tab.selected
	for _, part in ipairs({ "Left", "Middle", "Right" }) do tab[part]:SetAtlas((on and "Options_Tab_Active_" or "Options_Tab_") .. part, true) end
	tab.text:SetPoint("BOTTOM", 0, on and 6 or 4)
	tab.text:SetFontObject((on or tab.over) and "GameFontHighlightSmall" or "GameFontNormalSmall")
end

local function setTabText(tab, text)
	tab.text:SetText(text)
	tab:SetWidth(tab.text:GetStringWidth() + 40)
end

-- The selected look, the Tracking count and the checkbox (List only, following prefs.onlyZone).
local function updateTabs()
	local tracking, current = pageTabs.tracking, currentTab()
	local n = tracking:IsShown() and ns.CharTracked.Count() or 0
	setTabText(tracking, n > 0 and "Tracking (" .. n .. ")" or "Tracking")
	for name, tab in pairs(pageTabs) do
		tab.selected = name == current
		tabLook(tab)
	end
	zoneCheck:SetShown(current == "list" and not tipsOpen)
	zoneCheck:SetChecked(ns.db and ns.db.prefs.onlyZone)
end

-- Every way out of the Herald Tips view that opens something else. compact goes only when it was the tip's; what opens next
-- sets its own.
local function leaveTips()
	if tipsOpen then compact = false end
	tipsOpen, tipRow = false, nil
end

-- Called from EG_SHOW_ITEM once the page is up; want is read by keepSelection during this refresh only.
local function selectItem(key)
	settings = false
	leaveTips()
	updateTabs()
	want, sel = key, key
	refresh()
	want = nil
end

-- compact off: in the collapsed frame a tab leaves an open detail for the view it switches to.
local function selectTab(name)
	if name == currentTab() and not tipsOpen then return end

	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	settings, tracked, compact, tipsOpen, tipRow = name == "settings", name == "tracking", false, false, nil
	if tracked then ns.CharTracked.Reset() end
	updateTabs()
	showDetail()
end

-- Settings row hover: help in the right pane when it is open, else a tooltip on the row.
local function settingsHelp(owner, label, text)
	if paneOpen() then return ns.CharDetail.Help("Settings", text) end

	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(label)
	GameTooltip:AddLine(text, 1, 1, 1, true)
	GameTooltip:Show()
end

-- A tracked row was clicked: its Guide in the right pane, or (collapsed) over the list with Back.
local function openTracked()
	compact = not paneOpen()
	showDetail()
end

-- The toast click: the tracked view on that item, its Guide in the pane (or, collapsed, over the list); not tracked any
-- more, the rows alone.
local function showTracked(id)
	tracked, settings = true, false
	leaveTips()
	compact = ns.CharTracked.Select(id) and not paneOpen()
	updateTabs()
	showDetail()
end

-- The Gear obtained toast click: sel without want, so an item that left the list falls back quietly.
local function showSlot(id, slot)
	tracked, settings = false, false
	leaveTips()
	updateTabs()
	collapsedStore()[slot] = nil
	sel = slot .. ":" .. id
	refresh()
	scrollBox:ScrollToElementDataByPredicate(function(e) return not e.row and e.slot ~= nil and e.slot.slot == slot end, ScrollBoxConstants.AlignBegin)
end

-- The Herald Tips view in the list area; what it lists counts as seen.
local function showTips()
	settings, tracked, tipsOpen, compact, tipRow = false, false, true, false, nil
	updateTabs()
	showDetail()
	if ns.Tips then ns.Tips.Seen() end
end

local function closeTips()
	leaveTips()
	updateTabs()
	fill()
	showDetail()
end

-- A card was clicked: its detail in the right pane, or (collapsed) over the list with Back to the Tips view.
local function openTip(row)
	tipRow, compact = row, not paneOpen()
	showDetail()
end

-- The Herald Tips row atop the List: the slot header's art with a gold edge, the count of tips not seen yet.
local function initTipsRow(row, e)
	if not row.band then
		row.band = row:CreateTexture(nil, "BACKGROUND")
		row.band:SetAtlas("common-button-list-collapseExpand")
		row.band:SetAllPoints()
		row.band:SetVertexColor(1, 0.82, 0)
		local glow = row:CreateTexture(nil, "HIGHLIGHT")
		glow:SetAtlas("common-button-list-collapseExpand")
		glow:SetAllPoints()
		glow:SetBlendMode("ADD")
		glow:SetAlpha(0.3)
		local icon = row:CreateTexture(nil, "ARTWORK")
		icon:SetTexture(ICON)
		icon:SetSize(20, 20)
		icon:SetPoint("LEFT", 8, 0)
		local title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
		title:SetText("Herald Tips")
		row.new = row:CreateFontString(nil, "OVERLAY", "GameFontGreenSmall")
		row.new:SetPoint("LEFT", title, "RIGHT", 6, 0)
		local hint = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		hint:SetPoint("RIGHT", -10, 0)
		hint:SetText("Upgrades you can go get")
		row:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
			showTips()
		end)
	end
	local new = e.tips[2] or 0
	row.new:SetText(new .. " new")
	row.new:SetShown(new > 0)
end

-- Show in Gear Herald: the upgrade list with that item selected, its group opened and scrolled to.
local function showInList(slot, id)
	tracked = false
	collapsedStore()[slot] = nil
	selectItem(slot .. ":" .. id)
	scrollBox:ScrollToElementDataByPredicate(function(e) return e.row ~= nil and e.row == selRow end, ScrollBoxConstants.AlignCenter)
end

---------------------------------------------------------------------------------------------------------------------
-- Spec chip and its popup: our own frames with the dropdown art; Blizzard's Menu taints the gamepad binding stack.

local function arrowState()
	local atlas = (chip:IsMouseOver() and "common-dropdown-a-button-hover") or (popup:IsShown() and "common-dropdown-a-button-open") or "common-dropdown-a-button"
	chip.arrow:SetAtlas(atlas, true)
end

local function fillPopup()
	local _, class = UnitClass("player")
	local labels, char = ns.Weights[class] or NONE, ns.Char()
	local active = char and char.spec or "auto"
	for _, row in ipairs(popup.rows) do
		local spec = labels[row.key == "auto" and ns.Spec.Auto(class) or row.key]
		local label = spec and spec.label or row.key
		row.text:SetText(row.key == "auto" and "Auto (" .. label .. ")" or label)
		row.tick:SetShown(row.key == active)
	end
end

local function buildPopup()
	local _, class = UnitClass("player")
	popup = CreateFrame("Frame", nil, panel)
	popup:Hide()
	popup:EnableMouse(true)
	popup:SetPoint("TOPLEFT", chip, "BOTTOMLEFT", 0, -4)
	popup:SetWidth(chip:GetWidth())
	-- MenuStyle1Mixin: common-dropdown-bg 10,3 outside the menu, 8/8/8/15 inset; the atlas carries its own slicing.
	local bg = popup:CreateTexture(nil, "BACKGROUND")
	bg:SetAtlas("common-dropdown-bg")
	bg:SetPoint("TOPLEFT", -10, 3)
	bg:SetPoint("BOTTOMRIGHT", 10, -3)
	bg:SetAlpha(0.925)

	popup.rows = {}
	local keys, y = { "auto" }, -8
	for _, key in ipairs(ns.Spec.List(class)) do keys[#keys + 1] = key end
	for i, key in ipairs(keys) do
		local row = CreateFrame("Button", nil, popup)
		row:SetHeight(20)
		row:SetPoint("TOPLEFT", 8, y)
		row:SetPoint("RIGHT", -8, 0)
		row.key = key
		local wash = row:CreateTexture(nil, "HIGHLIGHT")
		wash:SetAllPoints()
		wash:SetColorTexture(1, 1, 1, 0.1)
		-- MenuVariants.CreateRadio: the empty radial on every row, the yellow tick over it on the active one.
		local radial = row:CreateTexture(nil, "ARTWORK")
		radial:SetAtlas("common-dropdown-tickradial", true)
		radial:SetPoint("LEFT", -3, 0)
		row.tick = row:CreateTexture(nil, "OVERLAY")
		row.tick:SetAtlas("common-dropdown-icon-radialtick-yellow", true)
		row.tick:SetPoint("TOPLEFT", radial)
		row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		row.text:SetPoint("LEFT", radial, "RIGHT", 1, 0)
		row:SetScript("OnClick", function(self)
			popup:Hide()
			PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
			ns.Spec.Set(self.key)
			sel, selRow, compact = nil, nil, false
			refresh()
		end)
		popup.rows[i] = row
		y = y - 20
		if i == 1 then
			local divider = popup:CreateTexture(nil, "ARTWORK")
			divider:SetAtlas("UI-Character-Info-ScrollLine", true)
			divider:SetPoint("TOP", popup, "TOP", 0, y - 4)
			y = y - 9
		end
	end
	popup:SetHeight(-y + 15)
	popup.layer = {
		owner = popup,
		modal = true,
		nodes = function()
			local out = {}
			for i, row in ipairs(popup.rows) do out[i] = { region = row, key = row.key } end
			return out
		end,
		keys = { PAD2 = function() popup:Hide() end },
	}
	popup:SetScript("OnShow", arrowState)
	popup:SetScript("OnHide", arrowState)
end

local function buildChip()
	-- WowStyle1DropdownTemplate's look on a plain button: textholder 8,7 / 8,9 outside, arrow at the right.
	chip = CreateFrame("Button", nil, panel)
	chip:SetSize(150, 25)
	local bg = chip:CreateTexture(nil, "BACKGROUND")
	bg:SetAtlas("common-dropdown-textholder")
	bg:SetPoint("TOPLEFT", -8, 7)
	bg:SetPoint("BOTTOMRIGHT", 8, -9)
	chip.arrow = chip:CreateTexture(nil, "OVERLAY")
	chip.arrow:SetAtlas("common-dropdown-a-button", true)
	chip.arrow:SetPoint("RIGHT", 1, -3)
	chip.text = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	chip.text:SetPoint("LEFT", 8, -1)
	chip.auto = chip:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	chip.auto:SetPoint("LEFT", chip.text, "RIGHT", 0, 0)
	chip.auto:SetText(" · Auto")
	buildPopup()
	chip:SetScript("OnEnter", function(self)
		arrowState()
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Scoring spec")
		GameTooltip:AddLine("Gear Herald picks upgrades for this spec. Auto follows your talents.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	chip:SetScript("OnLeave", function(self)
		arrowState()
		hideTip(self)
	end)
	chip:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
		if popup:IsShown() then return popup:Hide() end

		fillPopup()
		popup:SetFrameStrata(strataAbove(panel))
		popup:Show()
		if ns.Pad then ns.Pad.Push(popup.layer) end
	end)
end

---------------------------------------------------------------------------------------------------------------------
-- Tabs and the Only this zone checkbox. The tabs are own Buttons with MinimalTabTemplate's art, no Blizzard template
-- or mixin.

local TABS = { { "list", "List" }, { "tracking", "Tracking" }, { "settings", "Settings" } }
-- MinimalTabTemplate's height; the native Settings panel's gap between tabs.
local TAB_H, TAB_GAP = 37, 5

local function zoneTip(self)
	local on = ns.db.prefs.onlyZone
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText("Only this zone: " .. (on and "on" or "off"))
	GameTooltip:AddLine(GetRealZoneText() or "", HIGHLIGHT_FONT_COLOR:GetRGB())
	GameTooltip:AddLine("Lists only gear you can get here: drops, quests and vendors in this zone, and in a dungeon what drops inside. Your bags always count.", 1, 1, 1, true)
	GameTooltip:Show()
end

local function buildTabs()
	local prev
	for _, def in ipairs(TABS) do
		local name, label = def[1], def[2]
		local tab = CreateFrame("Button", nil, panel)
		tab:SetHeight(TAB_H)
		tab.Left = tab:CreateTexture(nil, "ARTWORK")
		tab.Left:SetPoint("BOTTOMLEFT")
		tab.Right = tab:CreateTexture(nil, "ARTWORK")
		tab.Right:SetPoint("BOTTOMRIGHT")
		tab.Middle = tab:CreateTexture(nil, "ARTWORK")
		tab.Middle:SetPoint("TOPLEFT", tab.Left, "TOPRIGHT")
		tab.Middle:SetPoint("TOPRIGHT", tab.Right, "TOPLEFT")
		tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		setTabText(tab, label)
		-- Tracking needs the store and the view (each loads from the toc); without it Settings follows List.
		tab:SetShown(name ~= "tracking" or (ns.Track ~= nil and ns.CharTracked ~= nil))
		if prev then tab:SetPoint("LEFT", prev, "RIGHT", TAB_GAP, 0) else tab:SetPoint("BOTTOMLEFT", list, "TOPLEFT") end
		if tab:IsShown() then prev = tab end
		tab:SetScript("OnMouseDown", function(self, mouse) if mouse == "LeftButton" then self.text:SetPoint("BOTTOM", 1, self.selected and 5 or 3) end end)
		tab:SetScript("OnMouseUp", tabLook)
		tab:SetScript("OnClick", function() selectTab(name) end)
		tab:SetScript("OnEnter", function(self)
			self.over = true
			tabLook(self)
			if name ~= "tracking" then return end

			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText("The items you track with Get Item, and the steps to get them.", 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		tab:SetScript("OnLeave", function(self)
			self.over = nil
			tabLook(self)
			hideTip(self)
		end)
		pageTabs[name] = tab
	end

	zoneCheck = CreateFrame("CheckButton", nil, panel, "MinimalCheckboxArtTemplate")
	zoneCheck:SetSize(24, 24)
	zoneCheck:SetPoint("BOTTOMRIGHT", list, "TOPRIGHT", 0, 2)
	local label = zoneCheck:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	label:SetText("Only this zone")
	label:SetPoint("RIGHT", zoneCheck, "LEFT", -2, 0)
	-- The label takes the click too, like the native option checkboxes.
	zoneCheck:SetHitRectInsets(-label:GetStringWidth() - 2, 0, 0, 0)
	zoneCheck:SetScript("OnClick", function(self)
		local on = not not self:GetChecked()
		ns.db.prefs.onlyZone = on
		PlaySound(on and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		ns.Fire("EG_PREFS_CHANGED")
		zoneTip(self)
	end)
	zoneCheck:SetScript("OnEnter", zoneTip)
	zoneCheck:SetScript("OnLeave", hideTip)
	updateTabs()
end

---------------------------------------------------------------------------------------------------------------------
-- Gamepad: the page layer (UI/Pad.lua). The right-pane toggle is Blizzard's RightPaneToggleButton, whose OnClick runs
-- panel-manager code that taints from addon code, so it is never a node and stays mouse/native only.

local HEADER_KEYS = { chip = true, ["tab:list"] = true, ["tab:tracking"] = true, ["tab:settings"] = true, zone = true }

local function backButton()
	for _, b in ipairs({ detail.back, guidePane and guidePane.back }) do if b:IsVisible() then return b end end
end

local function padState()
	local box = ns.CharDetail.Confirm()
	return { popup = popup:IsShown(), confirm = box and box:IsShown(), compactDetail = backButton() ~= nil, tips = tipsOpen, settings = settings, tracked = tracked }
end

local BACK = {
	popup = function() popup:Hide() end,
	confirm = function() ns.CharDetail.Confirm():Hide() end,
	back = function()
		local b = backButton()
		if b then return b:Click() end
		closeTips()
	end,
	-- In the weights editor B goes back to the settings list first.
	upgrades = function()
		if settings and ns.CharSettings.Back() then return end
		selectTab("list")
	end,
}

-- Collapsed frame: the detail replaces the list, so focus goes on to its Get Item once the pane is laid out.
local function padPick(row)
	clickRow(row)
	if not compact then return end

	C_Timer.After(0, function()
		ns.Pad.Refresh(pageLayer)
		for _, node in ipairs(pageLayer.list or NONE) do
			if node.key == "detail:get" then return ns.Pad.Focus(pageLayer, node) end
		end
	end)
end

local function upgradeNodes()
	local out = {}
	scrollBox:ForEachFrame(function(f, e)
		local index = scrollBox:FindElementDataIndex(e)
		if e.row then out[#out + 1] = { region = f, key = f.key, box = scrollBox, index = index, row = true, select = function() padPick(f) end } end
		if e.tips then out[#out + 1] = { region = f, key = "tips", box = scrollBox, index = index, select = showTips } end
		if e.slot and not e.row then out[#out + 1] = { region = f, key = "slot:" .. e.slot.slot, box = scrollBox, index = index } end
	end)
	return out
end

local function pageNodes()
	-- Pad.lua drops the hidden ones (Tracking without its modules, the checkbox off the List tab).
	local out = { { region = chip, key = "chip" } }
	for _, def in ipairs(TABS) do out[#out + 1] = { region = pageTabs[def[1]], key = "tab:" .. def[1] } end
	out[#out + 1] = { region = zoneCheck, key = "zone" }
	local view = settings and ns.CharSettings.PadNodes() or tracked and ns.CharTracked.PadNodes() or tipsOpen and ns.CharTips and ns.CharTips.PadNodes() or upgradeNodes()
	for _, node in ipairs(view) do out[#out + 1] = node end
	for _, node in ipairs(ns.CharDetail.PadNodes()) do out[#out + 1] = node end
	local back = backButton()
	if back then out[#out + 1] = { region = back, key = "back" } end
	return out
end

-- The first upgrade row, else the first node of the list area, else the chip.
local function firstNode(nodes)
	local row, other
	for _, node in ipairs(nodes) do
		if node.row and not (row and row.index < node.index) then row = node end
		if not (other or HEADER_KEYS[node.key]) then other = node end
	end
	return row or other or nodes[1]
end

local function pagePrompts(_, node)
	local L, box = ns.Pad.L, node and node.box
	local out = {}
	if node and (node.select or node.region.Click) then out[#out + 1] = { "PAD1", L.SELECT } end
	out[#out + 1] = { "PAD2", CharPage.PadBack(padState()) == "pass" and L.CLOSE or L.BACK }
	if pageTabs.tracking:IsShown() then out[#out + 1] = { "PAD3", "Tracking" } end
	out[#out + 1] = { "PAD4", "Settings" }
	if box and box:HasScrollableExtent() then out[#out + 1] = { "GAMEPAD_STICK_RIGHT_VERTICAL", L.SCROLL } end
	return out
end

pageLayer = {
	native = CharacterFrame,
	scroll = true,
	nodes = pageNodes,
	first = firstNode,
	prompts = pagePrompts,
	keys = {
		PAD2 = function()
			local fn = BACK[CharPage.PadBack(padState())]
			if not fn then return false end
			fn()
		end,
		PAD3 = function()
			if not pageTabs.tracking:IsShown() then return false end
			selectTab("tracking")
		end,
		PAD4 = function() selectTab("settings") end,
		-- Back off the end of the strip: hiding reveals the selected native tab, and panel OnHide pushes the tab layer.
		PADLSHOULDER = function() panel:Hide() end,
		-- Ours is the end of the strip; taken, so the native cycle does not switch tabs under the page.
		PADRSHOULDER = function() end,
	},
}

---------------------------------------------------------------------------------------------------------------------
-- Frames and Blizzard hooks

-- Sets alpha 0 every call: the pad fades below repeat after Blizzard raised the alpha again.
local function fade(region)
	if region and pcall(region.SetAlpha, region, 0) then faded[region] = true end
end

-- The cursor comes back only while it still serves the open window and Blizzard did not hide it after us (HideCursor
-- hook below); otherwise its next ShowCursor sets its own alpha.
local function restore()
	for region in pairs(faded) do pcall(region.SetAlpha, region, 1) end
	faded = {}
	if navFaded and CharacterFrame:IsShown() then pcall(SmartNavigation.SetAlpha, SmartNavigation, 1) end
	navFaded = false
end

-- The gamepad legends are frames InputPromptLegends.CreateInputLegend makes on first refresh with parentKey debugName ..
-- "inputLegend" (PromptedBindingFooter.lua:278-282, InputLegendPromptGroup.lua:47-50); leftFooter/rightFooter themselves
-- are plain tables (CharacterFrame.lua:625-636). SwapToLeft/RightSide show them again, hence the OnShow hook.
local LEGENDS = { "CharacterLeftFooterinputLegend", "CharacterRightFooterinputLegend" }

local padFade
padFade = guard("padFade", function()
	if not (panel:IsShown() and padOn()) then return end

	for _, key in ipairs(LEGENDS) do
		local legend = CharacterFrame[key]
		if legend then fade(legend) end
		if legend and not legendHooked[legend] then
			legendHooked[legend] = true
			legend:HookScript("OnShow", padFade)
		end
	end
	-- SmartNavigation is not protected and its cursor is only ever its alpha (ShowCursor 1, ShowCursorAsActive 1/0.35,
	-- HideCursor 0: SmartNavigation.lua:374-424), so SetAlpha is safe in combat. A cursor already at 0 is Blizzard's
	-- hidden one and is not ours to restore; another panel's cursor (GetActiveFrame, as PaperDollFrame.lua:3634) is left.
	local nav = SmartNavigation
	if not nav then return end

	local ok, active = pcall(nav.GetActiveFrame, nav)
	if (not ok or not active or active == CharacterFrame) and nav:GetAlpha() > 0 and pcall(nav.SetAlpha, nav, 0) then navFaded = true end
end)

-- The native R1 glyph sits TOP to the last native tab's BOTTOM (TabIndicators.lua:80), where our tab is; ours replaces
-- it. Nothing in Blizzard sets its alpha (InputIconTexture.lua:719 swaps textures only), so it stays faded while the
-- Gamepad UI is on, and comes back only if we faded it.
local function fadeTabGlyph()
	local indicators = CharacterFrame.TabIndicators
	local glyph, on = indicators and indicators.RightTabButton, padOn()
	if not (glyph and (on or glyphFaded)) then return end

	glyphFaded = pcall(glyph.SetAlpha, glyph, on and 0 or 1) and on
end

-- The native strip (TabIndicators.lua:26-82) stops at its last enabled tab, so R1 there steps on to ours. Its L1/R1
-- bindings are live only while TabIndicators shows (left side focused, CharacterFrame.lua:450-470) and unlocked.
local function onLastTab()
	local indicators = CharacterFrame.TabIndicators
	if indicators and (indicators.isLocked or not indicators:IsShown()) then return false end

	local last
	for _, tab in ipairs(CharacterFrame.ModeTabs and CharacterFrame.ModeTabs.Tabs or NONE) do
		if tab:IsVisible() and not tab.isDisabled then last = tab end
	end
	-- PanelTemplates_GetSelectedTab(CharacterFrame) is this field (SharedUIPanelTemplates.lua:446).
	return last ~= nil and last:GetID() == CharacterFrame.selectedTab
end

-- Insets: list 8,-72 / -8,15 in LeftPaneHost (wider than SkillsFrame's 10 / -25, bar inside), raised by FOOTER for the
-- AH status line under it; side pane 16,-14 / -12,14 in RightPaneHost like SkillsFrame (CharDetail.Place). The header
-- row (chip) sits in the top 36 px, left of the native collapse button; the tab row under it sits on the list.
-- The pane hosts' art children carry absolute levels (divider 505, CharacterFrame.xml), so the page goes above the highest
-- one. That lands level with the collapse button (510), whose rect none of our mouse frames covers.
local function artTop(left, right)
	local top = 0
	for _, host in ipairs({ left, right }) do
		top = math.max(top, host:GetFrameLevel())
		for _, child in ipairs({ host:GetChildren() }) do top = math.max(top, child:GetFrameLevel()) end
	end
	return top
end

-- HIGH like the native pages, so the faded HIGH lists and side panes under us (Skills, Reputation, Currency, Statistics)
-- take no mouse. Dropping to MEDIUM while the world map showed left the shown page undrawn in game (1.0.1 test), so the
-- strata never changes while the page shows.
-- ponytail: a window dragged over the Character window (map, spellbook) draws under our page; same as before 1.0.0.
local function layer(left, right)
	panel:SetFrameStrata(strataAbove(CharacterFrame))
	panel:SetFrameLevel(artTop(left, right) + 5)
	list:SetFrameLevel(leftBlock:GetFrameLevel() + 2)
	local top = list:GetFrameLevel() + 4
	chip:SetFrameLevel(top)
	zoneCheck:SetFrameLevel(top)
	for _, tab in pairs(pageTabs) do tab:SetFrameLevel(top) end
end

local function anchor()
	local left, right = CharacterFrame.LeftPaneHost, CharacterFrame.RightPaneHost
	if not (left and right) then return ns.debug("charpage: CharacterFrame pane hosts missing") end

	panel:ClearAllPoints()
	panel:SetAllPoints(CharacterFrame)
	panel.title:ClearAllPoints()
	panel.title:SetPoint("TOP", CharacterFrame.TitleContainer or CharacterFrame, "TOP", 0, -5)
	chip:ClearAllPoints()
	-- Starts right of the portrait ring (it reaches about 54 px into the left pane), like the native pages' headers.
	chip:SetPoint("TOPLEFT", left, "TOPLEFT", 58, -10)
	leftBlock:ClearAllPoints()
	leftBlock:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -36)
	leftBlock:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT")
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -72)
	list:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 15 + FOOTER)
	footer:ClearAllPoints()
	footer:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 6, -5)
	footer:SetPoint("TOPRIGHT", list, "BOTTOMRIGHT", -6, -5)
	layer(left, right)
	rightBlock:SetAllPoints(right)
	rightBlock:SetShown(paneOpen())
end

local function fadeBlizzardPage()
	local active = CharacterFrame.activeSubframe
	fade(type(active) == "string" and _G[active] or nil)
	-- These are children of CharacterFrame, not of PaperDollFrame, so the page fade alone does not hide them.
	if active == "PaperDollFrame" then
		fade(PaperDollSidebarTabs)
		fade(PaperDollFrame.currentSideBar or CharacterStatsPaneScrollBox)
		fade(CharacterFrame.RightPaneHost.StoneBg)
	end
	fade(CharacterFrame.TitleContainer)
	for _, tab in ipairs(CharacterFrame.ModeTabs and CharacterFrame.ModeTabs.Tabs or NONE) do
		if tab.SelectedTexture and tab.SelectedTexture:IsShown() then fade(tab.SelectedTexture) end
	end
end

-- Our frames are not protected, so the page opens and stays open in combat like the native pages.
local function showPage()
	if not CharacterFrame:IsShown() or panel:IsShown() then return end

	sel, selRow, compact, settings, tracked, tipsOpen, tipRow = nil, nil, false, false, false, false, nil
	updateTabs()
	anchor()
	fadeBlizzardPage()
	panel:Show()
	-- Blizzard's legend and cursor would sit next to ours.
	padFade()
	button:SetChecked(true)
	if ns.Suggest.Warm then ns.Suggest.Warm() end
	refresh()
	if not ns.Pad then return end

	ns.Pad.Pop(tabLayer)
	ns.Pad.Push(pageLayer)
end

-- SidePanelTabButtonMixin:OnMouseDown/OnMouseUp: the icon nudges +1,-1 while pressed.
local function placeTabIcon(dx, dy)
	button.icon:ClearAllPoints()
	for _, p in ipairs(button.iconPoints) do button.icon:SetPoint(p[1], button, p[2], p[3] + dx, p[4] + dy) end
end

local function buildTab()
	-- Same art as LargeSideTabButtonTemplate (SharedUIPanelTemplates.xml), our own frame, no Blizzard mixin.
	button = CreateFrame("Button", nil, CharacterFrame)
	button:Hide()
	button.bg = button:CreateTexture(nil, "BACKGROUND")
	button.bg:SetAtlas("common-sidetab", true)
	button.bg:SetPoint("CENTER")
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetTexture(ICON)
	button.mask = button:CreateMaskTexture(nil, "ARTWORK")
	button.mask:SetAtlas("common-sidetab-mask", true)
	button.mask:SetPoint("CENTER")
	button.icon:AddMaskTexture(button.mask)
	button.selected = button:CreateTexture(nil, "OVERLAY")
	button.selected:SetAtlas("common-sidetab-selected", true)
	button.selected:SetPoint("CENTER")
	button.selected:Hide()
	button:SetHighlightAtlas("common-sidetab-hover")
	button.iconPoints = {}
	button.SetChecked = function(self, on) self.selected:SetShown(on) end
	button:SetScript("OnMouseDown", function(_, mouse) if mouse == "LeftButton" then placeTabIcon(1, -1) end end)
	button:SetScript("OnMouseUp", function(_, mouse)
		if mouse ~= "LeftButton" then return end

		placeTabIcon(0, 0)
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
	end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Gear Herald")
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- Native side tabs ignore clicks on the selected tab; the page only closes when another tab is picked.
	button:SetScript("OnClick", showPage)
	-- Hidden with the window, the frame stays IsShown; clear it so padTab does not push the tab layer for a closed window.
	button:SetScript("OnHide", function(self) self:Hide() end)
	-- The native R1 glyph's template, size and place under the last tab (TabIndicators.xml, TabIndicators.lua:80), on our frame.
	button.r1 = CreateFrame("Frame", nil, button, "InputIconTextureFrameTemplate")
	button.r1:SetSize(26, 26)
	button.r1:SetPoint("TOP", button, "BOTTOM")
	button.r1:Hide()
	tabLayer = {
		owner = button,
		native = CharacterFrame,
		keys = {
			PADRSHOULDER = function()
				if not onLastTab() then return false end
				showPage()
			end,
		},
	}
end

-- R1 under our tab in place of the native glyph while the Character window shows and our page does not.
local function padTab()
	local on = padOn()
	if on then button.r1:SetInputKey("PADRSHOULDER") end
	button.r1:SetShown(on)
	fadeTabGlyph()
	if ns.Pad and button:IsShown() and not panel:IsShown() then ns.Pad.Push(tabLayer) end
end

-- SkillsFrame's list (WowScrollBoxList + MinimalScrollBar, generic SharedXML) with our own row frames; the bar sits
-- inside the host's right edge and hides when everything fits.
function CharPage.ScrollList(host, extent, factory)
	local box = CreateFrame("Frame", nil, host, "WowScrollBoxList")
	local bar = CreateFrame("EventFrame", nil, host, "MinimalScrollBar")
	bar:SetPoint("TOPRIGHT", host, "TOPRIGHT", 0, -2)
	bar:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 4)
	local view = CreateScrollBoxListLinearView(6, 6, 0, 0, 2)
	view:SetElementExtentCalculator(extent)
	view:SetElementFactory(factory)
	ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
	local withBar = { CreateAnchor("TOPLEFT", host, "TOPLEFT"), CreateAnchor("BOTTOMRIGHT", host, "BOTTOMRIGHT", -14, 0) }
	local withoutBar = { CreateAnchor("TOPLEFT", host, "TOPLEFT"), CreateAnchor("BOTTOMRIGHT", host, "BOTTOMRIGHT") }
	ScrollUtil.AddManagedScrollBarVisibilityBehavior(box, bar, withBar, withoutBar)
	return box
end

local function build()
	buildTab()

	-- The faded Blizzard page under ours is alpha 0, so mouse blockers keep its rows from catching clicks.
	panel = CreateFrame("Frame", nil, CharacterFrame)
	panel:Hide()
	pageLayer.owner = panel
	-- PortraitFrame TitleContainer.TitleText: GameFontNormal, TOP -5. Gold title like the Reputation/Currency pages.
	panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	panel.title:SetText("Gear Herald")

	-- The left blocker starts 36 px down so the native collapse button (TOPRIGHT -6,-6, 28 px) stays clickable.
	leftBlock = CreateFrame("Frame", nil, panel)
	leftBlock:EnableMouse(true)
	footer = leftBlock:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	footer:SetJustifyH("LEFT")
	footer:SetJustifyV("TOP")
	footer:SetMaxLines(2)
	rightBlock = CreateFrame("Frame", nil, panel)
	rightBlock:EnableMouse(true)

	list = CreateFrame("Frame", nil, panel)
	list:EnableMouse(true)
	for _, edge in ipairs({ "TOP", "BOTTOM" }) do
		local line = list:CreateTexture(nil, "OVERLAY")
		line:SetAtlas("UI-Character-Info-ScrollLine-Long", true)
		line:SetPoint("CENTER", list, edge, 0, 0)
	end

	-- Headers are Buttons and upgrade rows Frames, so the two kinds pool apart.
	upgradesView = CreateFrame("Frame", nil, list)
	upgradesView:SetAllPoints()
	-- The Herald Tips row is a CheckButton so it pools apart from both.
	scrollBox = CharPage.ScrollList(upgradesView, function(_, e) return e.tips and 30 or e.row and 26 or 28 end, function(factory, e)
		if e.tips then return factory("CheckButton", initTipsRow) end
		if e.row then return factory("Frame", initRow) end
		factory("Button", initHeader)
	end)
	settingsView = CreateFrame("Frame", nil, list)
	settingsView:SetAllPoints()
	settingsView:Hide()
	ns.CharSettings.Build(settingsView, { help = settingsHelp })
	trackedView = CreateFrame("Frame", nil, list)
	trackedView:SetAllPoints()
	trackedView:Hide()
	if ns.CharTracked then
		ns.CharTracked.Build(trackedView, { open = openTracked, show = showInList, update = function() if panel:IsShown() then showDetail() end end })
		guidePane = ns.CharTracked.BuildGuide(panel, backToList)
	end
	tipsView = CreateFrame("Frame", nil, list)
	tipsView:SetAllPoints()
	tipsView:Hide()
	if ns.CharTips then ns.CharTips.Build(tipsView, { open = openTip, back = closeTips, settings = function() selectTab("settings") end }) end

	buildChip()
	buildTabs()
	detail = ns.CharDetail.Build(panel, backToList, selectAfterIgnore)

	panel:SetScript("OnShow", function(self) ns.Fire("EG_WINDOW_SHOWN", self, true) end)
	panel:SetScript("OnHide", function(self)
		-- Hidden with the window, the page would stay IsShown and come back with the next C, unfaded.
		self:Hide()
		popup:Hide()
		ns.CharDetail.Confirm():Hide()
		button:SetChecked(false)
		restore()
		padTab()
		ns.Fire("EG_WINDOW_SHOWN", self, false)
	end)
end

local function num(frame, method)
	local v = frame[method](frame)
	if not ns.Secret(v) and type(v) == "number" then return v end
end

-- The last shown native tab, then any shown frame chained under it in the same column (Talents Forever puts its tab
-- there too), so ours goes under the lowest instead of on top of it. Returns the tab and whether another addon made it.
-- ponytail: geometry sees tabs parented to CharacterFrame or its ModeTabs only; one parented to UIParent would need a UIParent child scan.
local function lastSideTab()
	local start
	for _, tab in ipairs(CharacterFrame.ModeTabs and CharacterFrame.ModeTabs.Tabs or {}) do if tab:IsShown() then start = tab end end
	if not start then
		for i = 1, 6 do
			local tab = _G["CharacterFrameModeTab" .. i]
			if tab and tab:IsShown() then start = tab end
		end
	end
	if not start then return end

	local left, width, cur = num(start, "GetLeft"), num(start, "GetWidth"), start
	if not (left and width) then return start, false end

	for _ = 1, 10 do
		local bottom, below = num(cur, "GetBottom")
		if not bottom then break end

		for _, parent in ipairs({ CharacterFrame, CharacterFrame.ModeTabs }) do
			for _, f in ipairs(parent.GetChildren and { parent:GetChildren() } or {}) do
				local l, t, w = num(f, "GetLeft"), num(f, "GetTop"), num(f, "GetWidth")
				local fits = l and t and w and math.abs(l - left) <= 6 and t <= bottom + 1 and t >= bottom - 12 and math.abs(w - width) <= 10
				if fits and f ~= button and f ~= cur and f:IsShown() then below = f end
			end
		end
		if not below then break end

		cur = below
	end
	return cur, cur ~= start
end

-- CharacterFrameModeTabs (Camelot/CharacterFrame.xml) stacks Tab1..Tab6 down the right edge; ours goes under the last
-- shown one, with its size, 2 px gap (CharacterFrameMixin:UpdateTabLayout) and icon points copied at show time.
local function place()
	local last = lastSideTab()
	if not last then return ns.debug("charpage: no CharacterFrame mode tab shown") end

	-- Sized the way the native tabs size themselves (SidePanelTabButtonMixin: the tab art's size, height minus its 5 px
	-- of padding; CharacterFrameModeSideTabTemplate fills a 50 px interior with trimmed texcoords, centred -3, 0), not
	-- copied from the last tab, whose size or icon could still be mid-layout and gave ours a different aspect.
	local calc = SidePanelTabButtonMixin and SidePanelTabButtonMixin.CalculateTabSizeBasedOnTabArt
	if calc then button:SetSize(calc()) else button:SetSize(last:GetSize()) end
	button:ClearAllPoints()
	button:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -2)
	button:SetFrameLevel(last:GetFrameLevel())
	button.iconPoints = { { "CENTER", "CENTER", -3, 0 } }
	placeTabIcon(0, 0)
	button.icon:SetSize(50, 50)
	button.icon:SetTexCoord(0.03125, 0.96875, 0.03125, 0.96875)
	button:Show()
	padTab()
	local icon = last.Icon
	ns.debug("charpage: tab %dx%d under %s, last %dx%d, last icon %dx%d", button:GetWidth(), button:GetHeight(), last:GetName() or "other addon tab", last:GetWidth(), last:GetHeight(), icon and icon:GetWidth() or 0, icon and icon:GetHeight() or 0)
	return true
end

local function onCharacterShow()
	if not place() then return end

	-- Other addons may chain their tab in their own OnShow, after ours; place again once they have.
	C_Timer.After(0, guard("place", function() if CharacterFrame:IsShown() then place() end end))
	if not pendingOpen then return end

	pendingOpen = false
	-- Next frame, so the window has finished picking its subframe before we fade it.
	C_Timer.After(0, guard("open", function()
		showPage()
		local fn = pendingWant
		pendingWant = nil
		if fn and panel:IsShown() then fn() end
	end))
end

local function hook(owner, name, fn)
	if type(owner[name]) ~= "function" then return ns.debug("charpage: %s missing, not hooked", name) end
	if owner == _G then return hooksecurefunc(name, guard(name, fn)) end
	hooksecurefunc(owner, name, guard(name, fn))
end

ns.On("PLAYER_LOGIN", function()
	if not CharacterFrame then return ns.debug("charpage: CharacterFrame missing at login") end

	build()
	hook(CharacterFrame, "Show", onCharacterShow)
	hook(CharacterFrame, "OnModeTabClicked", function() panel:Hide() end)
	-- A keybind (ToggleCharacter: Reputation, Skills, ...) switches the native page without OnModeTabClicked. Our own
	-- open path never calls ShowSubFrame; opening the window does, before Show, while the page is still hidden.
	hook(CharacterFrame, "ShowSubFrame", function() panel:Hide() end)
	-- SetRightPaneCollapsed -> RefreshRightPane shows/hides RightPaneHost; the detail moves between the right pane and
	-- the list area, and expanding returns to the list with the detail on the right.
	hook(CharacterFrame, "RefreshRightPane", function()
		if not (panel:IsShown() and model) then return end

		compact = false
		anchor()
		keepSelection()
		fill()
		showDetail()
	end)
	-- Sidebar tab OnClick calls the global PaperDollFrame_SetSidebar(self, index); hooking the global writes nothing on the tabs.
	hook(_G, "PaperDollFrame_SetSidebar", function() panel:Hide() end)
	-- Post-hooks only; padFade and fadeTabGlyph act only with the Gamepad UI on (and padFade only while the page shows).
	if SmartNavigation then
		hook(SmartNavigation, "ShowCursor", padFade)
		hook(SmartNavigation, "ShowCursorAsActive", padFade)
		hook(SmartNavigation, "HideCursor", function() navFaded = false end)
	end
	if CharacterFrame.TabIndicators then hook(CharacterFrame.TabIndicators, "UpdateTabVisibility", fadeTabGlyph) end
end)

function CharPage.Anchors()
	if not panel then return end

	local tabs = pageTabs
	return { tab = button, chip = chip, tracking = tabs.tracking, zone = zoneCheck, settings = tabs.settings, list = list, detail = detail, page = panel }
end

function CharPage.ShowList() if panel and panel:IsShown() then selectTab("list") end end

ns.On("GLOBAL_MOUSE_DOWN", function()
	if not (popup and popup:IsShown()) or popup:IsMouseOver() or chip:IsMouseOver() then return end

	popup:Hide()
end)

-- The page now, or with the window closed armed for the next C with fn run once it is up (see the header: never opened here).
local function whenShown(fn, msg)
	if not CharacterFrame:IsShown() then
		pendingOpen, pendingWant = true, fn
		return ns.log(msg or (padOn() and "Open the Character window to see Gear Herald." or "Press C to open Gear Herald."))
	end

	showPage()
	if fn then fn() end
end

local function seeText(id)
	local ok, _, link = pcall(C_Item.GetItemInfo, id)
	if not (ok and link) or ns.Secret(link) then return end

	return (padOn() and "Open the Character window to see " or "Press C to see ") .. link .. " in Gear Herald."
end

ns.On("EG_TOGGLE_WINDOW", function() if panel then whenShown() end end)

ns.On("EG_SHOW_ITEM", function(itemID, slot)
	if not panel then return end

	local key = slot .. ":" .. itemID
	whenShown(function() selectItem(key) end)
end)

ns.On("EG_SHOW_TRACKED", function(itemID)
	if not (panel and ns.CharTracked) then return end

	whenShown(function() showTracked(itemID) end, seeText(itemID))
end)

ns.On("EG_SHOW_SLOT", function(itemID, slot)
	if not (panel and slot) then return end

	whenShown(function() showSlot(itemID, slot) end, seeText(itemID))
end)

ns.On("EG_SHOW_TIPS", function()
	if not panel then return end

	whenShown(showTips, padOn() and "Open the Character window to see your tips in Gear Herald." or "Press C to see your tips in Gear Herald.")
end)

-- The tips callout: the next C opens on the Tips view, without a chat line (the callout says Press C).
ns.On("EG_ARM_TIPS", function() if panel and not CharacterFrame:IsShown() then pendingOpen, pendingWant = true, showTips end end)
ns.On("EG_DISARM_TIPS", function() if pendingWant == showTips then pendingOpen, pendingWant = false, nil end end)

local EVENTS = {
	"PLAYER_EQUIPMENT_CHANGED", "EG_BAGS_CHANGED", "PLAYER_LEVEL_UP", "TRAIT_CONFIG_UPDATED", "EG_AH_SCANNED", "EG_SPEC_CHANGED",
	"EG_PREFS_CHANGED", "EG_ITEMS_LOADED", "QUEST_TURNED_IN", "ZONE_CHANGED_NEW_AREA", "EG_TIPS_CHANGED",
}
for _, event in ipairs(EVENTS) do ns.On(event, schedule) end
ns.On("PLAYER_REGEN_ENABLED", function()
	if not combatDirty then return end

	combatDirty = false
	schedule()
end)
-- Pad.Push is a no-op with the Gamepad UI off, so what was open before it was turned on has no layer yet.
ns.On("EG_PAD_CHANGED", function()
	if not (panel and ns.Pad) then return end

	local layer = panel:IsShown() and pageLayer or tabLayer
	ns.Pad.Pop(layer)
	if layer == tabLayer then return padTab() end

	ns.Pad.Push(pageLayer)
	padFade()
end)
-- A spec switch shows that spec's tracked list, so its count and checks.
for _, event in ipairs({ "EG_TRACK_CHANGED", "EG_SPEC_CHANGED" }) do
	ns.On(event, function()
		if not panel then return end

		updateTabs()
		-- Only the visible rows' checks change; a hidden page re-fills on its next show.
		if panel:IsShown() then scrollBox:ForEachFrame(markTracked) end
	end)
end
-- /gh and Defaults change prefs.onlyZone too.
ns.On("EG_PREFS_CHANGED", function() if panel then updateTabs() end end)
