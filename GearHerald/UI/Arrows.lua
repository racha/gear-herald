-- Gear Herald upgrade arrows and outdated marks on Blizzard's own item buttons: bags, the Character window's slots, quest
-- rewards (giver and log), the character bank, the merchant, the Auction House browse list and the loot window. One pooled frame of ours per
-- button, created as a child of that button (all points, a few levels up, no mouse), so it draws, hides and re-raises
-- with it. An overlay on UIParent drew under Forever's Character window art (levels in the hundreds) and lagged behind
-- quick open/close. Only our own child frame is added; no Blizzard frame property is changed and Blizzard's own
-- UpgradeIcon is never shown. Refreshed from hooksecurefunc hooks (each
-- body in pcall), our events, and a read-only poll of the AH and loot ScrollBoxes. Textures only, so combat is fine.
--   Arrows.Upgrade(v)                pure: a Score.ForLink verdict is worth an arrow (wearable now and an upgrade, or it
--                                    fills an empty slot, or its best random-suffix roll, verdict hi, is an upgrade).
--   Arrows.Counts(v)                 pure: an upgrade, wearable or not. A verdict turned down for its sources alone (reason
--                                    "source") counts too: the item is right here to take.
--   Arrows.Later(v, level, ahead)    pure: the level a level-gated upgrade can be worn at, when that is within ahead levels, or
--                                    10 when ahead is 0 (as the tooltip line); else nil. QuestPick and Rolls.Advice share it.
--   Arrows.Behind(rl, level, behind) pure: "12 lv" when the worn item's required level is behind+ levels under level.
--   Arrows.SlotMark(slot, link, level, behind)  the Character slot mark: { text, color } or nil, only when the worn item is behind;
--                                    text from the worn entry's rl. Shown only while prefs.slotBehind (nil = off).
--   Arrows.QuestPick(verdicts, level, ahead)  pure: the index of the single best upgrade among the reward choices
--                                    (verdicts[i] or false) and, when it can't be worn yet, the level it can (Later).
--   Arrows.AHVerdict(index, results, verdictFor, linkFor)  pure: the verdict for a browse row's element data (an index
--                                    into the browse results): verdictFor(itemID), or for a random-suffix row
--                                    verdictFor(linkFor(itemKey)) so the rolled stats count; nil for a bad index, a suffix
--                                    row without a link or an unknown item.
--   Arrows.AHMark(v)                 pure: an AH browse row's mark for its verdict, nil when not an upgrade: the gain
--                                    ("+12%", "New", at most "+99%"; "≤31%" for an unrolled random suffix's best roll) in
--                                    small green numbers left of the row icon.
--   Arrows.Place(corner, size)       pure: the arrow's point, width and height for prefs.arrowCorner ("TOPLEFT" |
--                                    "TOPRIGHT" | "BOTTOMLEFT", else bottom left) and prefs.arrowSize ("normal" 20×22 |
--                                    "small" 14×15, else normal). Every overlay moves at once on EG_PREFS_CHANGED.
--   Arrows.IsUpgrade(link)           true or false for an item link, nil while the item loads (EG_ITEMS_LOADED refreshes).
--                                    An item in Suggest.Ignored gets no mark on any surface.
--   Arrows.Mark(group, button, link, anchor?)  another bag addon's button (UI/BagAddons.lua): our arrow on it for an
--                                    upgrade, else hidden; nothing while prefs.arrows is off. hideGroup reaches it too.
--   Arrows.OnRefresh(fn)             fn() after every refresh and when prefs.arrows turns off, so other bag addons redraw.
--   prefs.arrows                     false hides every mark; nil reads as on.
local _, ns = ...
local Arrows = {}
ns.Arrows = Arrows

local NONE = {}
local SOON = 10
local SHIRT, TABARD, LAST_SLOT = 4, 19, 19
local ATLAS = "bags-greenarrow"
local TICK, POLL = 0.1, 0.2
local UP = { arrow = "up" }
-- Blizzard's browse row puts the name cell 24 px right of the price cell (price right padding 14 + name left padding
-- 10); the gain sits 2 px left of the 14 px row icon, so 22 px are clear. "+100%" in ARIALN 10 is about 26 px, so the
-- text stops at "+99%".
local AH_FONT, AH_MAX = "NumberFont_Shadow_Tiny", 99
-- Normal is the bags-greenarrow atlas size of Blizzard's own bag UpgradeIcon.
local CORNERS, SIZES = { TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true }, { normal = { 20, 22 }, small = { 14, 15 } }

local function better(v)
	local gain = v.gain or 0
	return (v.empty == true and gain > 0) or math.max(v.reason == "source" and gain or 0, v.hi or 0) >= ns.Score.THRESHOLD
end

function Arrows.Counts(v) return v.upgrade == true or (v.reason == "source" and better(v)) end

function Arrows.Upgrade(v)
	if not v or not v.canUse then return false end

	return v.upgrade == true or better(v)
end

-- "source" replaces "level" as the reason, but keeps fromLevel.
function Arrows.Later(v, level, ahead)
	if not v or v.canUse or not (v.fromLevel and level and Arrows.Counts(v)) then return nil end

	local window = (ahead or 0) > 0 and ahead or SOON
	return v.fromLevel - level <= window and v.fromLevel or nil
end

function Arrows.Place(corner, size)
	local wh = SIZES[size] or SIZES.normal
	return CORNERS[corner] and corner or "BOTTOMLEFT", wh[1], wh[2]
end

function Arrows.Behind(rl, level, behind)
	local gap = rl and level - rl
	if gap and gap >= behind then return gap .. " lv" end
end

-- The worn entry's rl per link; only known levels are kept, so an uncached item is asked again next time.
local rlOf = {}
local function wornRl(link)
	if rlOf[link] then return rlOf[link] end

	local item = ns.Score.FromLink(link)
	if item and item.rl then rlOf[link] = item.rl end
	return item and item.rl
end

-- Character slots show only the "N lv" behind mark: an upgrade nearly always exists, so an arrow on every slot says
-- nothing (the user's call); the slot tooltip already says "Upgrades available".
function Arrows.SlotMark(slot, link, level, behind)
	local text = link and Arrows.Behind(wornRl(link), level, behind)
	if not text then return nil end

	return { text = text, color = "RED_FONT_COLOR", at = "BOTTOM", x = 0, y = 2 }
end

function Arrows.AHMark(v)
	if not Arrows.Upgrade(v) then return nil end

	return { text = ns.AHGainText({ gain = math.min(v.gain or 0, AH_MAX), empty = v.empty, lo = v.lo, hi = v.hi and math.min(v.hi, AH_MAX) }), color = "GREEN_FONT_COLOR", font = AH_FONT, at = "RIGHT", rel = "LEFT", x = -2 }
end

function Arrows.QuestPick(verdicts, level, ahead)
	local pick, best, soon
	for i, v in ipairs(verdicts) do
		local now, later = Arrows.Upgrade(v), Arrows.Later(v, level, ahead)
		local gain = (now or later) and v.gain
		-- A tie goes to the choice you can wear today.
		if gain and (not pick or gain > best or (gain == best and now and soon)) then pick, best, soon = i, gain, later end
	end
	return pick, soon
end

function Arrows.AHVerdict(index, results, verdictFor, linkFor)
	local result = type(index) == "number" and results[index]
	local key = result and result.itemKey
	if not key or ns.Secret(key) or ns.Secret(key.itemID) or ns.Secret(key.itemSuffix) then return nil end
	if (key.itemSuffix or 0) == 0 then return verdictFor(key.itemID) end

	-- A rolled random suffix is a different item than its base: judged from its own link, never the base item's.
	local link = linkFor and linkFor(key)
	return link and verdictFor(link) or nil
end

---------------------------------------------------------------------------------------------------------------------
-- Live verdicts

local pending = false
-- [itemID] = true once its load was asked for, by the event-drawn places and by the AH and loot polls; a failed load stays,
-- so the refresh it fires (or the next poll) can't ask again in a loop.
local asked, askedPoll = {}, {}

-- The polls look again by themselves. Suggest.Load's EG_ITEMS_LOADED would drop every cache each time the AH scrolls.
local function request(id, polled)
	local list = polled and askedPoll or asked
	if list[id] then return end

	list[id] = true
	if not polled then return ns.Suggest.Load(id) end
	if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
end

-- Not cached yet = nothing: an uncached item has no required level and would read as wearable at any level.
local function verdict(link, polled)
	if type(link) ~= "string" or ns.Secret(link) then return nil end

	local id = tonumber(link:match("item:(%d+)"))
	if id and ns.Suggest.Ignored()[id] then return nil end

	local name, full = C_Item.GetItemInfo(link)
	if ns.Secret(name) or ns.Secret(full) then return nil end
	if not name then
		pending = true
		if id then request(id, polled) end
		return nil, true
	end

	if id then asked[id], askedPoll[id] = nil, nil end
	return ns.Score.ForLink(type(full) == "string" and full or link)
end

-- An AH row's itemID, or a suffix row's link.
local function itemVerdict(item)
	-- Parenthesised: the verdict alone, without its waiting flag.
	return (verdict(type(item) == "number" and "item:" .. item or item, true))
end

local function upgradeMark(link, polled) return Arrows.Upgrade(verdict(link, polled)) and UP or nil end

function Arrows.IsUpgrade(link)
	local v, waiting = verdict(link)
	if waiting then return nil end

	return Arrows.Upgrade(v)
end

local function on() return ns.db ~= nil and ns.db.prefs.arrows ~= false end

---------------------------------------------------------------------------------------------------------------------
-- Overlays

local root = CreateFrame("Frame", nil, UIParent)
-- wanted counts the overlays with want set, so the level follow skips the walk while nothing is marked.
local overlays, wanted = {}, 0

local function place(o)
	local prefs = ns.db and ns.db.prefs or NONE
	local point, w, h = Arrows.Place(prefs.arrowCorner, prefs.arrowSize)
	o.arrow:ClearAllPoints()
	o.arrow:SetPoint(point)
	o.arrow:SetSize(w, h)
end

local function overlay(button)
	local o = overlays[button]
	if o then return o end

	o = CreateFrame("Frame", nil, button)
	o:EnableMouse(false)
	o.arrow = o:CreateTexture(nil, "OVERLAY")
	o.arrow:SetAtlas(ATLAS)
	place(o)
	o.text = o:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	o:Hide()
	overlays[button] = o
	return o
end

local function hide(o)
	if o.want then wanted = wanted - 1 end
	o.want = false
	o:Hide()
end

local function syncLevel(o, button)
	local level = button:GetFrameLevel() + 5
	if o:GetFrameLevel() ~= level then o:SetFrameLevel(level) end
end

-- mark = { arrow = "up" | "soon" | nil, text?, color? (a global colour name), font?, at?, rel? (the overlay's point), x?, y? } or nil to hide.
local function show(group, button, anchor, mark)
	local o = overlays[button]
	if not mark then return o and hide(o) end

	o = o or overlay(button)
	if not o.want then wanted = wanted + 1 end
	o.group, o.button, o.want = group, button, true
	o:ClearAllPoints()
	o:SetAllPoints(anchor or button)
	syncLevel(o, button)

	o.arrow:SetShown(mark.arrow ~= nil)
	o.arrow:SetDesaturated(mark.arrow == "soon")

	o.text:SetFontObject(mark.font or "NumberFontNormalSmall")
	o.text:SetText(mark.text or "")
	o.text:ClearAllPoints()
	o.text:SetPoint(mark.at or "BOTTOM", o, mark.rel or mark.at or "BOTTOM", mark.x or 0, mark.y or 0)
	local color = mark.color and _G[mark.color]
	if color then o.text:SetTextColor(color:GetRGB()) end

	-- A child hides and shows with its button by itself.
	o:Show()
end

local function hideGroup(group)
	for _, o in pairs(overlays) do
		if not group or o.group == group then hide(o) end
	end
end

function Arrows.Mark(group, button, link, anchor) show(group, button, anchor, on() and upgradeMark(link) or nil) end

---------------------------------------------------------------------------------------------------------------------
-- Places

local slotButtons, bagFrames = {}, {}

local function markSlot(button, slot)
	local link = GetInventoryItemLink("player", slot)
	local level = UnitLevel("player")
	if not ns.db.prefs.slotBehind or ns.Secret(link) or ns.Secret(level) then return show("character", button) end

	show("character", button, nil, Arrows.SlotMark(slot, link, level, ns.db.prefs.behind or 8))
end

local function slotUpdate(button)
	local slot = button:GetID()
	-- Also fires for the bag bar's slot buttons (ids past 19).
	if button.isBag or type(slot) ~= "number" or slot < 1 or slot > LAST_SLOT or slot == SHIRT or slot == TABARD then return end

	slotButtons[slot] = button
	markSlot(button, slot)
end

local function bagUpdate(frame)
	for _, button in frame:EnumerateValidItems() do
		show("bags", button, nil, upgradeMark(C_Container.GetContainerItemLink(button:GetBagID(), button:GetID())))
	end
end

-- The character bank's buttons (the warband tabs hold no gear of ours to suggest).
local function bankButton(button)
	-- A pooled button can come back for the other bank: show(nil) hides what it carried.
	local mine = button.GetBankType and button:GetBankType() == Enum.BankType.Character
	show("bank", button, nil, mine and upgradeMark(C_Container.GetContainerItemLink(button:GetBankTabID(), button:GetContainerSlotID())) or nil)
end

local function bankUpdate()
	local panel = BankFrame and BankFrame.BankPanel
	if not (panel and panel.EnumerateValidItems) then return end

	for button in panel:EnumerateValidItems() do bankButton(button) end
end

local function merchantUpdate()
	local per, page = MERCHANT_ITEMS_PER_PAGE or 10, MerchantFrame.page or 1
	for i = 1, math.max(per, BUYBACK_ITEMS_PER_PAGE or 12) do
		local button = _G["MerchantItem" .. i .. "ItemButton"]
		if button then show("merchant", button, nil, i <= per and button:IsShown() and upgradeMark(GetMerchantItemLink((page - 1) * per + i)) or nil) end
	end
end

local function buybackUpdate()
	for i = 1, BUYBACK_ITEMS_PER_PAGE or 12 do
		local button = _G["MerchantItem" .. i .. "ItemButton"]
		if button then show("merchant", button, nil, button:IsShown() and upgradeMark(GetBuybackItemLink(i)) or nil) end
	end
end

-- QuestInfo_ShowRewards is stored by reference in Blizzard's template tables, so only QuestInfo_Display can be hooked;
-- it runs for the giver (detail, reward) and the quest log (map details, map rewards).
local function questUpdate()
	hideGroup("quest")
	local rewards = QuestInfoFrame and QuestInfoFrame.rewardsFrame
	local level = UnitLevel("player")
	if not rewards or ns.Secret(level) then return end

	local getLink = QuestInfoFrame.questLog and GetQuestLogItemLink or GetQuestItemLink
	local buttons, verdicts = {}, {}
	for _, button in ipairs(rewards.RewardButtons or NONE) do
		if button:IsShown() and button.objectType == "item" and button.type == "choice" then
			buttons[#buttons + 1] = button
			verdicts[#verdicts + 1] = verdict(getLink("choice", button:GetID())) or false
		end
	end

	local pick, soon = Arrows.QuestPick(verdicts, level, ns.db.prefs.ahead)
	if not pick then return end

	local button = buttons[pick]
	show("quest", button, button.Icon, { arrow = soon and "soon" or "up", text = soon and tostring(soon), color = "ORANGE_FONT_COLOR", at = "BOTTOMRIGHT", x = -1, y = 2 })
end

-- Blizzard's browse list indexes its own copy of the results: UPDATED replaces it, ADDED appends. Ours follows the same.
local results, resultsVersion, ahSig = {}, 0, nil

local function browseUpdated()
	local ok, list = pcall(C_AuctionHouse.GetBrowseResults)
	results = (ok and type(list) == "table" and not ns.Secret(list)) and list or {}
	resultsVersion = resultsVersion + 1
end

local function browseAdded(added)
	if type(added) ~= "table" or ns.Secret(added) then return browseUpdated() end

	for _, r in ipairs(added) do results[#results + 1] = r end
	resultsVersion = resultsVersion + 1
end

-- Blizzard's own tooltip reads a suffix row through this sample link. Forever links carry the roll as bonus ids
-- (docs/probe-results.md), so an "item:id:0:0:0:0:0:suffix" link built by hand would miss it.
local function sampleLink(key)
	local ok, link = pcall(C_AuctionHouse.GetItemKeySampleLink, key)
	if ok and type(link) == "string" and not ns.Secret(link) then return link end

	-- No key info yet: GetItemKeyInfo asks the server for it, and pending keeps the poll asking.
	local okInfo, info = pcall(C_AuctionHouse.GetItemKeyInfo, key)
	if okInfo and info == nil then pending = true end
end

-- The browse list's name cell holds the 14 px icon.
local function rowIcon(row)
	for _, cell in ipairs(row.cells or NONE) do
		if cell.Icon then return cell.Icon end
	end
end

local function visibleFrames(box)
	local frames = {}
	box:ForEachFrame(function(frame) if frame:IsVisible() then frames[#frames + 1] = frame end end)
	return frames
end

-- A hook on ItemList.ScrollBox:Update broke Blizzard (probe round 1), so this only reads the visible rows.
local function ahPoll()
	local browse = AuctionHouseFrame and AuctionHouseFrame.BrowseResultsFrame
	local list = browse and browse.ItemList
	local box = list and list:IsVisible() and list.ScrollBox
	if not (box and box:GetView()) then
		ahSig = nil
		return
	end

	local rows, sig = visibleFrames(box), { resultsVersion }
	for _, row in ipairs(rows) do sig[#sig + 1] = tostring(row:GetElementData()) end
	sig = table.concat(sig, " ")
	if sig == ahSig then return end

	pending = false
	for _, row in ipairs(rows) do
		local icon = rowIcon(row)
		local v = icon and Arrows.AHVerdict(row:GetElementData(), results, itemVerdict, sampleLink)
		show("ah", row, icon, Arrows.AHMark(v))
	end
	-- An item still loading keeps the poll asking until it is cached.
	ahSig = not pending and sig or nil
end

local lootVersion, lootSig = 0, nil

local function lootPoll()
	local box = LootFrame and LootFrame:IsVisible() and LootFrame.ScrollBox
	if not (box and box:GetView()) then
		lootSig = nil
		return
	end

	local frames, sig = visibleFrames(box), { lootVersion }
	for _, frame in ipairs(frames) do
		local data = frame:GetElementData()
		sig[#sig + 1] = tostring(type(data) == "table" and data.slotIndex)
	end
	sig = table.concat(sig, " ")
	if sig == lootSig then return end

	pending = false
	for _, frame in ipairs(frames) do
		local data = frame:GetElementData()
		local slot, button = type(data) == "table" and data.slotIndex, frame.Item
		if button and type(slot) == "number" then show("loot", button, nil, upgradeMark(GetLootSlotLink(slot), true)) end
	end
	lootSig = not pending and sig or nil
end

---------------------------------------------------------------------------------------------------------------------
-- Refresh

local function guarded(label, fn)
	return function(...)
		if not on() then return end

		local ok, err = pcall(fn, ...)
		if not ok then ns.debug("arrows %s: %s", label, tostring(err)) end
	end
end

local refreshers = {}

function Arrows.OnRefresh(fn) refreshers[#refreshers + 1] = fn end

local function refreshOthers()
	for _, fn in ipairs(refreshers) do
		local ok, err = pcall(fn)
		if not ok then ns.debug("arrows refresh: %s", tostring(err)) end
	end
end

local function refreshAll()
	if not on() then return hideGroup() end

	for slot, button in pairs(slotButtons) do
		if button:IsVisible() then markSlot(button, slot) end
	end
	for _, frame in ipairs(bagFrames) do
		if frame:IsVisible() then bagUpdate(frame) end
	end
	if BankFrame and BankFrame:IsVisible() then bankUpdate() end
	if MerchantFrame and MerchantFrame:IsVisible() then
		if MerchantFrame.selectedTab == 2 then buybackUpdate() else merchantUpdate() end
	end
	local rewards = QuestInfoFrame and QuestInfoFrame.rewardsFrame
	if rewards and rewards:IsVisible() then questUpdate() end
	ahSig, lootSig = nil, nil
	refreshOthers()
end

local dirty, characterOpen, tickAt, pollAt = false, false, 0, 0

-- A button whose own children sit at its level would cover ours after a re-raise; keep ours a few levels above.
local function follow()
	for button, o in pairs(overlays) do
		if o.want and button:IsVisible() then syncLevel(o, button) end
	end
end

local function tick()
	local open = CharacterFrame ~= nil and CharacterFrame:IsVisible()
	if open and not characterOpen then dirty = true end
	characterOpen = open

	if dirty then
		dirty = false
		refreshAll()
	end
end

local function poll()
	if not on() then return end

	ahPoll()
	lootPoll()
end

local runFollow, runTick, runPoll = guarded("follow", follow), guarded("tick", tick), guarded("poll", poll)
root:SetScript("OnUpdate", function(_, elapsed)
	tickAt, pollAt = tickAt + elapsed, pollAt + elapsed
	if tickAt >= TICK then
		tickAt = 0
		-- ponytail: a re-raise shows over our mark for up to one tick (0.1 s); per frame again if that is ever seen.
		if wanted > 0 then runFollow() end
		runTick()
	end
	if pollAt >= POLL then
		pollAt = 0
		runPoll()
	end
end)

local function markDirty() dirty = true end
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "EG_SPEC_CHANGED", "BAG_UPDATE_DELAYED", "EG_ITEMS_LOADED", "BANKFRAME_OPENED", "EG_BANK_CHANGED" }) do ns.On(event, markDirty) end
-- Prefs off has to hide what is up now, which the guarded tick would skip.
ns.On("EG_PREFS_CHANGED", function()
	markDirty()
	for _, o in pairs(overlays) do place(o) end
	if on() then return end

	hideGroup()
	refreshOthers()
end)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() browseUpdated() end)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", browseAdded)
for _, event in ipairs({ "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_SLOT_CHANGED" }) do ns.On(event, function() lootVersion = lootVersion + 1 end) end

---------------------------------------------------------------------------------------------------------------------
-- Hooks: installed at login, when every non-LoD Blizzard UI file has loaded.

local hooked = {}

local function hook(label, target, method, fn)
	local owner = target or _G
	if type(owner[method]) ~= "function" then return ns.debug("arrows: no %s", label) end
	hooked[#hooked + 1] = label

	if target then hooksecurefunc(target, method, guarded(label, fn)) else hooksecurefunc(method, guarded(label, fn)) end
end

ns.On("PLAYER_LOGIN", function()
	bagFrames[1] = ContainerFrameCombinedBags
	for i = 1, NUM_CONTAINER_FRAMES or 0 do bagFrames[#bagFrames + 1] = _G["ContainerFrame" .. i] end
	for _, frame in ipairs(bagFrames) do hook("bags", frame, "UpdateItems", bagUpdate) end

	-- Camelot's bank button overrides Refresh and calls the Mainline one; either way the mixin is copied onto each button as it is made.
	local mixin = CamelotBankPanelItemButtonMixin or BankPanelItemButtonMixin
	hook("BankItemButton_Refresh", mixin, "Refresh", bankButton)
	hook("PaperDollItemSlotButton_Update", nil, "PaperDollItemSlotButton_Update", slotUpdate)
	hook("MerchantFrame_UpdateMerchantInfo", nil, "MerchantFrame_UpdateMerchantInfo", merchantUpdate)
	hook("MerchantFrame_UpdateBuybackInfo", nil, "MerchantFrame_UpdateBuybackInfo", buybackUpdate)
	hook("QuestInfo_Display", nil, "QuestInfo_Display", questUpdate)
end)

-- /gh arrows: what the arrows see right now, for in-game checks.
function ns.commands.arrows()
	local total, want, shown, fails = 0, 0, 0, {}
	for _, o in pairs(overlays) do
		total = total + 1
		if o.want then want = want + 1 end
		if o:IsShown() then shown = shown + 1 end
	end
	local slots = 0
	for _ in pairs(slotButtons) do slots = slots + 1 end
	ns.log(string.format("arrows: on %s, hooks %d (%s), slot buttons %d, overlays %d, wanted %d, shown %d", tostring(on()), #hooked, table.concat(hooked, ", "), slots, total, want, shown))
	local level = UnitLevel("player")
	for slot = 1, LAST_SLOT do
		if slot ~= SHIRT and slot ~= TABARD then
			local ok, mark = pcall(Arrows.SlotMark, slot, GetInventoryItemLink("player", slot), level, ns.db.prefs.behind or 8)
			if not ok then fails[#fails + 1] = slot .. ": " .. tostring(mark) elseif mark then fails[#fails + 1] = slot .. ": " .. (mark.arrow or "-") .. " " .. (mark.text or "") end
		end
	end
	ns.log("arrows: slot marks " .. (#fails > 0 and table.concat(fails, "; ") or "none"))
	if ns.BagAddons then ns.log("arrows: bag addons " .. ns.BagAddons.Report()) end
	local n = 0
	for button, o in pairs(overlays) do
		if n < 3 and o.want then
			n = n + 1
			local w, h = o:GetSize()
			ns.log(string.format("arrows: %s btnVisible %s btnStrata %s/%d | ov shown %s visible %s alpha %.2f size %dx%d strata %s/%d scale %.2f arrowShown %s | root visible %s",
				tostring(button:GetName()), tostring(button:IsVisible()), button:GetFrameStrata(), button:GetFrameLevel(), tostring(o:IsShown()), tostring(o:IsVisible()),
				o:GetAlpha(), w or 0, h or 0, o:GetFrameStrata(), o:GetFrameLevel(), o:GetScale(), tostring(o.arrow:IsShown()), tostring(root:IsVisible())))
		end
	end
end
