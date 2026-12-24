-- Gear Herald tour: a welcome card on the first login of the account, then gold callouts on the character page, one at a
-- time. Own frames on UIParent only, anchored with SetPoint to the page's frames (CharPage.Anchors) or to
-- CharacterMicroButton, which is only read. Blizzard's HelpTip:Show is not used: it writes into Blizzard's pool. We never
-- open CharacterFrame from our code (taint), so /gh tour asks for C and waits; the welcome's Show me opens it with a
-- secure button of ours over it that clicks CharacterMicroButton (on UIParent, not anchored, so the card stays unprotected).
--
--   Guide.STEPS                   in order: { key, anchor = CharPage.Anchors() key or "micro", point = "below"|"right"|"left"|
--                                 "rightBottom", width? (the box's, default 226), text, padText? (text with the Gamepad UI on),
--                                 advance = "page" (moves on when the page shows) | "next" | "done" }.
--   Guide.ShouldAuto(db, combat, loading)   pure: true when the welcome may show on its own.
--   Guide.NextIndex(i, n, dir)    pure: i + dir (dir = 1 or -1), clamped to 1..n.
--   Guide.Resolve(step, anchors)  the frame the step points at while it is visible (detail falls back to list); nil = wait.
--   Guide.Start()                 the tour from the start, without the welcome; /gh tour and the settings Tour button.
--   Guide.Welcome(auto)           shows the welcome card; auto also skips What's new for this session.
--   Guide.Stop()                  hides the callout and ends the tour.
--   Guide.Running()               true while the tour is on.
--   Guide.PadKey(key, i, n, advance)  pure: "next" | "done" | "back" | "close" | nil (the press passes) for a pad key
--                                 on step i of n; A waits on an advance = "page" step, Back from the step the Back button shows.
--   db.guide = { done = true }    set when the welcome closes by any route; per account, the tour position is not kept.
--   EG_GUIDE_DONE                 fired when the welcome closes without Show me and when the tour ends or stops.
local _, ns = ...

local AUTO_DELAY, RETRY_DELAY, TICK = 2, 2, 0.2
-- Below this (px from the screen bottom) a "below" callout would leave the screen, so it goes above instead.
local FLIP_BOTTOM = 200
local WIDTH, TEXT_WIDTH, PAD, BUTTON_ROW = 226, 190, 30, 30
-- The welcome card at CENTER (0, CARD_Y); Show me at its BOTTOM (SHOW_X, BUTTON_Y). Its height follows the text: the
-- footnote ends FOOT_BOTTOM above the card's bottom, CARD_MIN_H keeps the title bar and buttons clear.
local CARD_W, CARD_MIN_H, CARD_Y, SHOW_X, BUTTON_Y, BUTTON_W, FOOT_GAP, FOOT_BOTTOM = 420, 140, 80, -66, 24, 120, 10, 56

local L = {
	TITLE = "Gear Herald · Welcome",
	INTRO = "Gear Herald finds gear upgrades for your level and spec, and shows how to get each one.",
	BULLETS = {
		"Your upgrades: a new tab in the Character window (C).",
		"Item tooltips, green arrows in bags, quests and vendors, and Need/Greed on loot rolls.",
		"An Upgrades tab at the Auction House.",
	},
	FOOTNOTE = "You can see this tour again with /gh tour.",
	SHOW_ME = "Show me",
	NOT_NOW = "Not now",
	NEXT = "Next",
	DONE = "Done",
	BACK = "Back",
	CLOSE = "Close",
	COUNT = "%d/%d",
	HINT = "type /gh tour any time to see the tour.",
	PRESS_C = "press C to start the tour.",
	NO_PAGE = "the tour needs the Character window, press C.",
	PRESS_C_PAD = "open the Character window to start the tour.",
	NO_PAGE_PAD = "the tour needs the Character window, open it.",
}

local Guide = { L = L }
ns.Guide = Guide

local NONE = {}

local function padOn() return ns.Pad ~= nil and ns.Pad.On() end

local function finished() return (ns.db.guide or NONE).done == true end

local function safe(fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then ns.debug("guide: %s", tostring(err)) end
	end
end

Guide.STEPS = {
	{ key = "micro", anchor = "micro", point = "below", advance = "page", text = "Press C or click here to open your character window.", padText = "Open your character window." },
	{ key = "tab", anchor = "tab", point = "right", advance = "page", text = "Your upgrades live here. Click the Gear Herald tab.", padText = "Your upgrades live here. Press R1 on the last tab to open Gear Herald." },
	{ key = "chip", anchor = "chip", point = "below", advance = "next", text = "Upgrades are scored for this spec. Auto follows your talents; click to pick another." },
	{ key = "list", anchor = "list", point = "rightBottom", width = 200, advance = "next", text = "Each slot lists its best upgrades: the gain over what you wear, and how hard each is to get. Click one to see why it is better." },
	{ key = "detail", anchor = "detail", point = "left", advance = "next", text = "Why it is better, and every way to get it. Get Item tracks it, with steps and map waypoints; the eye hides an item you don't want." },
	{ key = "track", anchor = "tracking", point = "below", advance = "next", text = "Tracking: the items you picked with Get Item and the next step for each. A toast says when you have one." },
	{ key = "zone", anchor = "zone", point = "below", advance = "next", text = "Tick Only this zone to list just what you can get here. In a dungeon, what drops inside." },
	{ key = "cog", anchor = "settings", point = "below", advance = "done", text = "Settings: max effort, how many per slot, and which sources to prefer or avoid. The Tour button here shows this again." },
}
local STEPS = Guide.STEPS
-- Step 1 (micro) is the "0" of the tour: it has no count, the rest read 1/7 … 7/7. Back starts at 3/7.
local FIRST_COUNTED, FIRST_BACK = 2, 4

-- HelpTip.lua with center alignment: box point and the anchor's point, DistanceOffsets, the arrow's rotation, ArrowOffsets
-- from the box edge and ArrowGlowOffsets from the arrow, each already turned by HelpTip.Rotations.
local POINTS = {
	below = { at = "TOP", to = "BOTTOM", x = 0, y = -20, deg = 180, ax = 0, ay = 5, gx = 0, gy = 4 },
	above = { at = "BOTTOM", to = "TOP", x = 0, y = 20, deg = 0, ax = 0, ay = -5, gx = 0, gy = -4 },
	right = { at = "LEFT", to = "RIGHT", x = 20, y = 0, deg = 90, ax = -5, ay = 0, gx = -4, gy = 0 },
	-- Right of the list, bottoms aligned: the detail pane's header and "Why it's better" above stay uncovered.
	rightBottom = { at = "BOTTOMLEFT", to = "BOTTOMRIGHT", x = 20, y = 0, deg = 90, ax = -5, ay = 30, gx = -4, gy = 0 },
	left = { at = "RIGHT", to = "LEFT", x = -20, y = 0, deg = 270, ax = 5, ay = 0, gx = 4, gy = 0 },
}

function Guide.ShouldAuto(db, combat, loading) return not (db.guide and db.guide.done) and not combat and not loading end

function Guide.NextIndex(i, n, dir) return math.max(1, math.min(n, i + dir)) end

function Guide.PadKey(key, i, n, advance)
	if key == "PAD1" and advance ~= "page" then return i >= n and "done" or "next" end
	if key == "PADDLEFT" and i >= FIRST_BACK then return "back" end
	if key == "PAD2" then return "close" end
end

local function visible(frame) return frame ~= nil and frame:IsVisible() end

function Guide.Resolve(step, anchors)
	local name = step.anchor
	local frame = name == "micro" and CharacterMicroButton or anchors and anchors[name]
	if name == "detail" and not visible(frame) then frame = anchors and anchors.list end
	return visible(frame) and frame or nil
end

---------------------------------------------------------------------------------------------------------------------
-- The callout: one reused frame on GlowBoxTemplate (Blizzard_HelpPlate) with HelpTip's layout.

local box, arrow, driver, index, shownIndex, shownFrame, wait

local function rotate(texture, deg)
	-- HelpTip's own turn (texcoords, clockwise); SetRotation turns the other way.
	if SetClampedTextureRotation then return SetClampedTextureRotation(texture, deg) end
	texture:SetRotation(-math.rad(deg))
end

local function button(parent, label, w, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 22)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	return b
end

local render

local function move(dir)
	PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
	index = Guide.NextIndex(index, #STEPS, dir)
	-- The checkbox shows on the List tab only, and the Tour button sits on Settings: the step would wait for ever.
	if STEPS[index].anchor == "zone" and ns.CharPage then ns.CharPage.ShowList() end
	render()
end

local PAD_LABELS = { next = L.NEXT, done = L.DONE, back = L.BACK, close = L.CLOSE }
local PAD_KEYS = { "PAD1", "PADDLEFT", "PAD2" }

local function padAction(key) return index and Guide.PadKey(key, index, #STEPS, STEPS[index].advance) end

local function padPress(key)
	local action = padAction(key)
	if not action then return false end

	if action == "next" then move(1) elseif action == "back" then move(-1) else Guide.Stop() end
	return true
end

-- Modal with no nodes: the page layer underneath keeps its focus while the callout is up.
local calloutLayer = {
	modal = true,
	keys = {
		PAD1 = function() return padPress("PAD1") end,
		PADDLEFT = function() return padPress("PADDLEFT") end,
		PAD2 = function() return padPress("PAD2") end,
	},
	prompts = function()
		local list = {}
		for _, key in ipairs(PAD_KEYS) do
			local action = padAction(key)
			if action then list[#list + 1] = { key, PAD_LABELS[action] } end
		end
		return list
	end,
}

local function buildBox()
	local ok, frame = pcall(CreateFrame, "Frame", nil, UIParent, "GlowBoxTemplate")
	if not ok then
		frame = CreateFrame("Frame", nil, UIParent)
		pcall(function() NineSliceUtil.ApplyLayoutByName(frame, "TooltipDefaultLayout") end)
	end
	box = frame
	box:Hide()
	calloutLayer.owner, calloutLayer.footer = box, box
	box:SetWidth(WIDTH)
	box:SetFrameStrata("DIALOG")
	box:SetToplevel(true)
	box:EnableMouse(true)

	box.text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightLeft")
	box.text:SetWidth(TEXT_WIDTH)
	box.text:SetJustifyH("LEFT")
	box.text:SetPoint("TOPLEFT", 15, -15)
	box.count = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	box.count:SetPoint("BOTTOMLEFT", 15, 14)
	box.next = button(box, L.NEXT, 90, function()
		if STEPS[index].advance == "done" then return Guide.Stop() end
		move(1)
	end)
	box.next:SetPoint("BOTTOMRIGHT", -12, 10)
	box.back = button(box, L.BACK, 70, function() move(-1) end)
	box.back:SetPoint("RIGHT", box.next, "LEFT", -6, 0)

	-- HelpTipCloseButtonMixin's art on our own button.
	local close = CreateFrame("Button", nil, box)
	close:SetSize(18, 18)
	close:SetPoint("TOPRIGHT", -2, -2)
	close:SetFrameLevel(box:GetFrameLevel() + 10)
	close.texture = close:CreateTexture(nil, "ARTWORK")
	close.texture:SetPoint("TOPLEFT")
	close.texture:SetAtlas("common-icon-yellowx", true)
	close:SetScript("OnMouseDown", function(self) self.texture:SetAtlas("common-icon-yellowx-down", true) end)
	close:SetScript("OnMouseUp", function(self) self.texture:SetAtlas("common-icon-yellowx", true) end)
	close:SetScript("OnClick", function() Guide.Stop() end)

	if not ok then return end
	local made, a = pcall(CreateFrame, "Frame", nil, box, "GlowBoxArrowTemplate")
	if not (made and a.Arrow and a.Glow) then return end
	arrow = a
	arrow:SetSize(53, 21)
	arrow.Arrow:ClearAllPoints()
	arrow.Arrow:SetPoint("CENTER")
	arrow.Glow:ClearAllPoints()
end

local function pageAnchors()
	local page = ns.CharPage
	return page and page.Anchors and page.Anchors()
end

local function place(step, frame)
	local point = step.point
	local bottom = frame:GetBottom()
	if point == "below" and bottom and not ns.Secret(bottom) and bottom < FLIP_BOTTOM then point = "above" end
	local p = POINTS[point]
	box:ClearAllPoints()
	box:SetPoint(p.at, frame, p.to, p.x, p.y)
	if not arrow then return end

	local tip, glow = arrow.Arrow, arrow.Glow
	rotate(tip, p.deg)
	rotate(glow, p.deg)
	glow:ClearAllPoints()
	glow:SetPoint("CENTER", tip, "CENTER", p.gx, p.gy)
	arrow:ClearAllPoints()
	arrow:SetPoint("CENTER", box, p.at, p.ax, p.ay)
end

local function fill(step)
	local w = step.width or WIDTH
	box:SetWidth(w)
	box.text:SetWidth(w - WIDTH + TEXT_WIDTH)
	box.text:SetText(padOn() and step.padText or step.text)
	local counted = index >= FIRST_COUNTED
	box.count:SetShown(counted)
	box.count:SetText(L.COUNT:format(index - 1, #STEPS - 1))
	box.next:SetShown(step.advance ~= "page")
	box.next:SetText(step.advance == "done" and L.DONE or L.NEXT)
	box.back:SetShown(index >= FIRST_BACK)
	-- The count and the buttons share the bottom row; step 0 has neither.
	box:SetHeight(box.text:GetStringHeight() + PAD + ((counted or step.advance ~= "page") and BUTTON_ROW or 0))
end

-- Read-only: our page's frames and CharacterFrame / CharacterMicroButton shown states.
render = function()
	if not index then return end

	local anchors = pageAnchors()
	local characterOpen = CharacterFrame ~= nil and CharacterFrame:IsShown()
	if index == 1 and characterOpen then index = 2 end
	if index == 2 and anchors and anchors.page:IsShown() then index = 3 end

	local step = STEPS[index]
	local frame = Guide.Resolve(step, anchors)
	if not frame then
		shownIndex, shownFrame = nil, nil
		return box:Hide()
	end
	if shownIndex == index and shownFrame == frame then return end

	if shownIndex ~= index then PlaySound(SOUNDKIT.IG_QUEST_LIST_OPEN) end
	shownIndex, shownFrame = index, frame
	fill(step)
	place(step, frame)
	box:Show()
	-- Push, not Refresh: the page layer pushed when the page opened mid-tour would otherwise sit on top. On a page step
	-- the presses the callout does not take (R1 on the last tab) reach the tab layer under it.
	calloutLayer.through = step.advance == "page"
	if ns.Pad then ns.Pad.Push(calloutLayer) end
end

local onUpdate = safe(function(_, elapsed)
	wait = wait - elapsed
	if wait > 0 then return end

	wait = TICK
	render()
end)

function Guide.Start()
	if not box then buildBox() end
	if not driver then driver = CreateFrame("Frame") end

	local anchors = pageAnchors()
	local pad = padOn()
	if not anchors then
		ns.log(pad and L.NO_PAGE_PAD or L.NO_PAGE)
	elseif not (CharacterFrame and CharacterFrame:IsShown()) then
		ns.log(pad and L.PRESS_C_PAD or L.PRESS_C)
	end
	index, shownIndex, shownFrame, wait = 1, nil, nil, TICK
	driver:SetScript("OnUpdate", onUpdate)
	render()
end

function Guide.Stop()
	index, shownIndex, shownFrame = nil, nil, nil
	if driver then driver:SetScript("OnUpdate", nil) end
	if box then box:Hide() end
	ns.Fire("EG_GUIDE_DONE")
end

function Guide.Running() return index ~= nil end

function ns.commands.tour() Guide.Start() end

---------------------------------------------------------------------------------------------------------------------
-- The welcome card: our own frame on SettingsFrameTemplate, like UI/WhatsNew.lua.

local window, cover, cardH, combatHidden, reshown = nil, nil, CARD_MIN_H, false, false

local function close(how)
	ns.db.guide = { done = true }
	window:Hide()
	if how == "show" then return Guide.Start() end
	ns.log(L.HINT)
	ns.Fire("EG_GUIDE_DONE")
end

-- Escape is taken by the window itself (no global close list), every other key passes through.
local function onKeyDown(self, key)
	if InCombatLockdown() then return end

	self:SetPropagateKeyboardInput(key ~= "ESCAPE")
	if key == "ESCAPE" then close("notnow") end
end

-- The secure Show me: clicks CharacterMicroButton while the window is closed (type1 cleared while it is open, a click would
-- close it), then starts the tour in PostClick, when the window is up and the tour goes straight to the tab step.
local function buildCover()
	if not CharacterMicroButton then return end

	cover = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	cover:Hide()
	-- Both strokes: the action fires on down or up by the ActionButtonUseKeyDown cvar (CharTracked's ns.ActsOn).
	cover:RegisterForClicks("LeftButtonDown", "LeftButtonUp")
	cover:SetAttribute("clickbutton1", CharacterMicroButton)
	cover:SetSize(BUTTON_W, 22)
	cover:SetPoint("BOTTOM", UIParent, "CENTER", SHOW_X, CARD_Y - cardH / 2 + BUTTON_Y)
	cover:SetFrameStrata("DIALOG")
	cover:SetFrameLevel(window.showMe:GetFrameLevel() + 5)
	cover:SetScript("PreClick", function(self)
		if not InCombatLockdown() then self:SetAttribute("type1", not (CharacterFrame and CharacterFrame:IsShown()) and "click" or nil) end
	end)
	cover:SetScript("PostClick", safe(function(_, _, down) if ns.ActsOn(down) then close("show") end end))
	cover:SetScript("OnEnter", function() window.showMe:LockHighlight() end)
	cover:SetScript("OnLeave", function() window.showMe:UnlockHighlight() end)
end

local function buildWelcome()
	window = CreateFrame("Frame", nil, UIParent, "SettingsFrameTemplate")
	window:Hide()
	window:SetPoint("CENTER", 0, CARD_Y)
	window:SetFrameStrata("DIALOG")
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:EnableKeyboard(true)
	window.NineSlice.Text:SetText(L.TITLE)
	window.ClosePanelButton:SetScript("OnClick", function() close("notnow") end)

	local intro = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	intro:SetJustifyH("LEFT")
	intro:SetWidth(370)
	intro:SetPoint("TOPLEFT", 24, -40)
	intro:SetText(L.INTRO)
	local above, gap, y = intro, 8, 40 + intro:GetStringHeight()
	for _, text in ipairs(L.BULLETS) do
		local line = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		line:SetJustifyH("LEFT")
		line:SetWidth(370)
		line:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -gap)
		line:SetText("• " .. text)
		above, y, gap = line, y + gap + line:GetStringHeight(), 4
	end
	local footnote = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	footnote:SetJustifyH("LEFT")
	footnote:SetWidth(370)
	footnote:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -FOOT_GAP)
	footnote:SetText(L.FOOTNOTE)
	cardH = math.max(CARD_MIN_H, y + FOOT_GAP + footnote:GetStringHeight() + FOOT_BOTTOM)
	window:SetSize(CARD_W, cardH)

	window.showMe = button(window, L.SHOW_ME, BUTTON_W, function() close("show") end)
	window.showMe:SetPoint("BOTTOM", SHOW_X, BUTTON_Y)
	window.notNow = button(window, L.NOT_NOW, BUTTON_W, function() close("notnow") end)
	window.notNow:SetPoint("BOTTOM", -SHOW_X, BUTTON_Y)

	window:SetScript("OnKeyDown", onKeyDown)
	local layer = {
		owner = window,
		nodes = function()
			return {
				{ region = window.ClosePanelButton, key = "close" },
				{ region = window.showMe, key = "show" },
				{ region = window.notNow, key = "notnow" },
			}
		end,
		first = function(list)
			for _, node in ipairs(list) do if node.key == "show" then return node end end
		end,
		keys = { PAD2 = function() close("notnow") return true end },
		prompts = function() return { { "PAD1", ns.Pad.L.SELECT }, { "PAD2", L.NOT_NOW } } end,
	}
	window:SetScript("OnShow", function(self)
		ns.Fire("EG_WINDOW_SHOWN", self, true)
		if cover and not InCombatLockdown() then cover:Show() end
		if ns.Pad then ns.Pad.Push(layer) end
	end)
	-- Combat hides the card on EG_COMBAT_START, before the lockdown, so the secure button can still go with it.
	window:SetScript("OnHide", function(self)
		ns.Fire("EG_WINDOW_SHOWN", self, false)
		if cover and not InCombatLockdown() then cover:Hide() end
	end)
	buildCover()
end

function Guide.Welcome(auto)
	if not window then buildWelcome() end
	if auto and ns.WhatsNew and ns.WhatsNew.Skip then ns.WhatsNew.Skip() end
	window:Show()
end

-- Own frame, so it could stay; it hides for the fight and comes back once after it, storing nothing.
ns.On("EG_COMBAT_START", function()
	if not (window and window:IsShown()) then return end

	combatHidden = true
	window:Hide()
end)

---------------------------------------------------------------------------------------------------------------------
-- When the welcome opens on its own: once per session, AUTO_DELAY after the first world entry, out of combat and loading.

-- "idle" until the first PLAYER_ENTERING_WORLD, "waiting" for the gates, "done" for this session.
local state, loading = "idle", false

local check = safe(function()
	if state ~= "waiting" or not ns.db then return end
	if finished() then
		state = "done"
		return
	end
	if not Guide.ShouldAuto(ns.db, InCombatLockdown(), loading) then return end

	state = "done"
	Guide.Welcome(true)
end)

local function retry()
	if state == "waiting" then C_Timer.After(RETRY_DELAY, check) end
end

ns.On("PLAYER_ENTERING_WORLD", function()
	if state ~= "idle" then return end

	state = "waiting"
	-- Skipped now, not when the welcome shows: combat can hold the welcome past What's new's own 3 s check.
	if ns.db and not finished() and ns.WhatsNew then ns.WhatsNew.Skip() end
	C_Timer.After(AUTO_DELAY, check)
end)
ns.On("LOADING_SCREEN_ENABLED", function() loading = true end)
ns.On("LOADING_SCREEN_DISABLED", function()
	loading = false
	retry()
end)
ns.On("PLAYER_REGEN_ENABLED", function()
	retry()
	if not combatHidden then return end

	combatHidden = false
	if reshown or finished() then return end
	reshown = true
	window:Show()
end)
