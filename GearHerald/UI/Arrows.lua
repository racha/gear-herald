-- Gear Herald upgrade arrows and outdated marks on Blizzard's own item buttons: bags, the Character window's slots, quest
-- rewards (giver and log), the character bank, the merchant, the Auction House browse list and the loot window. One pooled frame of ours per
-- button, created as a child of that button (all points, a few levels up, no mouse), so it draws, hides and re-raises
-- with it. An overlay on UIParent drew under Forever's Character window art (levels in the hundreds) and lagged behind
-- quick open/close. Only our own child frame is added; no Blizzard frame property is changed and Blizzard's own
-- UpgradeIcon is never shown. Refreshed from hooksecurefunc hooks (each
-- body in pcall), our events, and a read-only poll of the AH and loot ScrollBoxes. Textures only, so combat is fine.
--   Arrows.Upgrade(v)                pure: a Score.ForLink verdict is worth an arrow (wearable now and an upgrade, or it
--                                    fills an empty slot).
--   Arrows.Behind(rl, level, behind) pure: "12 lv" when the worn item's required level is behind+ levels under level.
--   Arrows.SlotMark(slot, link, level, behind)  the Character slot mark: { text, color } or nil, only when the worn item is behind;
--                                    text from the worn entry's rl.
--   Arrows.QuestPick(verdicts, level, ahead)  pure: the index of the single best upgrade among the reward choices
--                                    (verdicts[i] or false) and, when it can't be worn yet, the level it can. Level-gated
--                                    choices count within ahead levels, or 10 when ahead is 0 (as the tooltip line).
--   Arrows.AHVerdict(index, results, verdictFor, linkFor)  pure: the verdict for a browse row's element data (an index
--                                    into the browse results): verdictFor(itemID), or for a random-suffix row
--                                    verdictFor(linkFor(itemKey)) so the rolled stats count; nil for a bad index, a suffix
--                                    row without a link or an unknown item.
--   Arrows.PLACE[group]              the arrow's { width, height, point, relativePoint, x, y } on its overlay; the AH one
--                                    sits left of the row icon.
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
-- Arrow size and place per group: 20×22 is the bags-greenarrow atlas size of Blizzard's own bag UpgradeIcon. The AH row
-- icon is 14 px, so its arrow is 0.6 of that, left of the icon (on the corner it was missed). Blizzard's browse row puts
-- the name cell 24 px right of the price cell (price right padding 14 + name left padding 10), so 2 + 12 px stays clear.
local PLACE = { default = { 20, 22, "TOPLEFT", "TOPLEFT", 0, 0 }, ah = { 12, 13, "RIGHT", "LEFT", -2, 0 } }
Arrows.PLACE = PLACE

function Arrows.Upgrade(v)
	if not v or not v.canUse then return false end

	return v.upgrade == true or (v.empty == true and (v.gain or 0) > 0)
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

function Arrows.QuestPick(verdicts, level, ahead)
	local window = (ahead or 0) > 0 and ahead or SOON
	local pick, best, soon
	for i, v in ipairs(verdicts) do
		local now = Arrows.Upgrade(v)
		local later = v and not v.canUse and v.reason == "level" and v.upgrade and v.fromLevel and v.fromLevel - level <= window
		local gain = (now or later) and v.gain
		-- A tie goes to the choice you can wear today.
		if gain and (not pick or gain > best or (gain == best and now and soon)) then pick, best, soon = i, gain, not now and v.fromLevel or nil end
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

-- Not cached yet = nothing: an uncached item has no required level and would read as wearable at any level.
local function verdict(link)
	if type(link) ~= "string" or ns.Secret(link) then return nil end

	local name, full = C_Item.GetItemInfo(link)
	if ns.Secret(name) or ns.Secret(full) then return nil end
	if not name then
		pending = true
		return nil, true
	end

	return ns.Score.ForLink(type(full) == "string" and full or link)
end

-- An itemID, or a suffix row's link.
local function itemVerdict(item)
	if type(item) == "string" then return verdict(item) end
	if type(item) ~= "number" then return nil end

	local v, waiting = verdict("item:" .. item)
	if waiting and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(item) end
	return v
end

local function upgradeMark(link) return Arrows.Upgrade(verdict(link)) and UP or nil end

local function on() return ns.db ~= nil and ns.db.prefs.arrows ~= false end

---------------------------------------------------------------------------------------------------------------------
-- Overlays

local root = CreateFrame("Frame", nil, UIParent)
-- wanted counts the overlays with want set, so the level follow skips the walk while nothing is marked.
local overlays, wanted = {}, 0

local function overlay(button)
	local o = overlays[button]
	if o then return o end

	o = CreateFrame("Frame", nil, button)
	o:EnableMouse(false)
	o.arrow = o:CreateTexture(nil, "OVERLAY")
	o.arrow:SetAtlas(ATLAS)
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

-- mark = { arrow = "up" | "soon" | nil, text?, color? (a global colour name), at?, x?, y? } or nil to hide.
local function show(group, button, anchor, mark)
	local o = overlays[button]
	if not mark then return o and hide(o) end

	o = o or overlay(button)
	if not o.want then wanted = wanted + 1 end
	o.group, o.button, o.want = group, button, true
	o:ClearAllPoints()
	o:SetAllPoints(anchor or button)
	syncLevel(o, button)

	local place = PLACE[group] or PLACE.default
	o.arrow:SetShown(mark.arrow ~= nil)
	o.arrow:SetDesaturated(mark.arrow == "soon")
	o.arrow:SetSize(place[1], place[2])
	o.arrow:ClearAllPoints()
	o.arrow:SetPoint(place[3], o, place[4], place[5], place[6])

	o.text:SetText(mark.text or "")
	o.text:ClearAllPoints()
	o.text:SetPoint(mark.at or "BOTTOM", mark.x or 0, mark.y or 0)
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

---------------------------------------------------------------------------------------------------------------------
-- Places

local slotButtons, bagFrames = {}, {}

local function markSlot(button, slot)
	local link = GetInventoryItemLink("player", slot)
	local level = UnitLevel("player")
	if ns.Secret(link) or ns.Secret(level) then return show("character", button) end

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
		show("ah", row, icon, Arrows.Upgrade(v) and UP or nil)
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
		if button and type(slot) == "number" then show("loot", button, nil, upgradeMark(GetLootSlotLink(slot))) end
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
	if not on() then hideGroup() end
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
