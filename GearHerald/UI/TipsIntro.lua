-- Herald Tips setup: a one-time window per account that says what tips do in the stored mode, with an optional sample, and
-- keeps them or turns them off (on, when they are off). Mode choice and tip kinds live in Settings. Opening and closing
-- change no setting. Own frame on UIParent on SettingsFrameTemplate, like the welcome card (UI/Guide.lua): Escape by
-- OnKeyDown, a pad layer, hidden in combat and back once after. Tips.lua says nothing before it is done. On a new install
-- it waits for the welcome and the tour (EG_GUIDE_DONE); What's new waits for it (EG_WINDOW_SHOWN).
--
--   TipsIntro.ShouldAuto(db, combat, loading)  pure: true when the setup may open on its own.
--   TipsIntro.Open()           shows it for the stored mode, the sample collapsed; /gh tips onboard.
--   TipsIntro.Close()          Keep, X, Escape, pad B: stores done, hides; the prefs stay as they are.
--   db.tipsIntro = { done = true }   set by Close and both buttons; per account.
local _, ns = ...

local AUTO_DELAY, RETRY_DELAY = 1, 2
local W, X, TEXT_W, TOP, BOTTOM = 420, 24, 372, 40, 20
local BAND_H, TOGGLE_H, BUTTON_W, BUTTON_H, BUTTON_GAP = 28, 20, 180, 24, 12
local GAP, BOX_GAP, ACTIONS_GAP, BOX_PAD = 12, 6, 16, 10

local GREEN, GOLD, PREFIX = "|cff1eff00", "|cffffd100", "|cff33ff99Gear Herald:|r "
local function item(name) return GREEN .. "[" .. name .. "]|r" end

-- Tips.lua's own templates, filled with sample names.
local DUNGEON = PREFIX .. "You just levelled enough to give The Deadmines a shot; 4 items there can help you gear up, like " .. item("Smelting Pants") .. ". %s for your tips."
local LEVEL = PREFIX .. "Level 18. 1 upgrade you can go get:\n   Neck " .. item("Roadwatcher's Confidence")
	.. " +14% · Quest: Watching the Roads, Silverpine Forest · good until ~L24 · " .. GOLD .. "[Track]|r"

local L = {
	TITLE = "Gear Herald",
	MODES = {
		casual = { heading = "Herald Tips · Casual", text = "Easy upgrades, every few levels and when a dungeon opens for you. Tips appear in chat." },
		detailed = { heading = "Herald Tips · Detailed", text = "Tips every level and in each new zone, with exact gains. Tips appear in chat." },
		off = { heading = "Herald Tips · Off", text = "No tips or alerts. Your upgrade list still works." },
	},
	KEEP_ON = "Keep tips on",
	KEEP_OFF = "Keep tips off",
	TURN_ON = "Turn tips on",
	TURN_OFF = "Turn tips off",
	SHOW_SAMPLE = "Show a sample",
	HIDE_SAMPLE = "Hide sample",
	PRESS_C = "Press C",
	PRESS_C_PAD = "Open your Character window",
	SETTINGS = "More detail and tip kinds: Gear Herald > Settings.",
	CLOSE = "Close",
	OFF = "Herald Tips are off. Turn them on in Gear Herald > Settings.",
}

local TipsIntro = { L = L }
ns.TipsIntro = TipsIntro

function TipsIntro.ShouldAuto(db, combat, loading)
	return not (db.tipsIntro and db.tipsIntro.done) and not not (db.guide and db.guide.done) and not combat and not loading
end

local function finished() return ns.db.tipsIntro ~= nil and ns.db.tipsIntro.done == true end

local function safe(fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then ns.debug("tipsintro: %s", tostring(err)) end
	end
end

local window, heading, explanation, toggle, box, sample, settings, left, right, layer
local expanded, combatHidden, reshown = false, false, false

local function mode() return ns.db.prefs.tips or "casual" end

local function sampleText()
	if mode() == "detailed" then return LEVEL end
	return DUNGEON:format(ns.Pad and ns.Pad.On() and L.PRESS_C_PAD or L.PRESS_C)
end

local function layout()
	local copy, off = L.MODES[mode()], mode() == "off"
	heading:SetText(copy.heading)
	explanation:SetText(copy.text)
	left:SetText(off and L.TURN_ON or L.KEEP_ON)
	right:SetText(off and L.KEEP_OFF or L.TURN_OFF)
	toggle:SetText(expanded and L.HIDE_SAMPLE or L.SHOW_SAMPLE)
	toggle:SetSize(toggle:GetTextWidth(), math.max(TOGGLE_H, toggle:GetTextHeight()))
	sample:SetText(sampleText())
	box:SetHeight(sample:GetStringHeight() + 2 * BOX_PAD)
	box:SetShown(expanded)
	settings:SetPoint("TOPLEFT", expanded and box or toggle, "BOTTOMLEFT", 0, -GAP)

	local boxH = expanded and BOX_GAP + box:GetHeight() or 0
	local textH = explanation:GetStringHeight() + GAP + toggle:GetHeight() + boxH + GAP + settings:GetStringHeight()
	window:SetHeight(TOP + BAND_H + GAP + textH + ACTIONS_GAP + BUTTON_H + BOTTOM)
	if ns.Pad and ns.Pad.Top and ns.Pad.Top() == layer then ns.Pad.Refresh(layer) end
end

function TipsIntro.Close()
	if not window then return end

	ns.db.tipsIntro = { done = true }
	window:Hide()
end

local function choose(tips)
	ns.db.prefs.tips = tips
	ns.Fire("EG_PREFS_CHANGED")
	TipsIntro.Close()
	if tips == "off" then ns.log(L.OFF) end
end

-- Escape is taken by the window itself (no global close list), every other key passes through.
local function onKeyDown(self, key)
	if InCombatLockdown() then return end

	self:SetPropagateKeyboardInput(key ~= "ESCAPE")
	if key == "ESCAPE" then TipsIntro.Close() end
end

local function text(parent, font, width)
	local fs = parent:CreateFontString(nil, "OVERLAY", font)
	fs:SetJustifyH("LEFT")
	fs:SetWidth(width)
	return fs
end

local function button(onClick)
	local b = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
	b:SetSize(BUTTON_W, BUTTON_H)
	b:SetScript("OnClick", onClick)
	return b
end

local function build()
	window = CreateFrame("Frame", nil, UIParent, "SettingsFrameTemplate")
	window:Hide()
	window:SetWidth(W)
	window:SetPoint("CENTER", 0, 60)
	window:SetFrameStrata("DIALOG")
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:EnableKeyboard(true)
	window.NineSlice.Text:SetText(L.TITLE)
	window.ClosePanelButton:SetScript("OnClick", TipsIntro.Close)

	local band = window:CreateTexture(nil, "ARTWORK")
	band:SetAtlas("common-button-list-collapseExpand")
	band:SetSize(TEXT_W, BAND_H)
	band:SetPoint("TOPLEFT", X, -TOP)
	heading = window:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	heading:SetPoint("LEFT", band, "LEFT", 10, 0)
	explanation = text(window, "GameFontHighlight", TEXT_W)
	explanation:SetPoint("TOPLEFT", band, "BOTTOMLEFT", 0, -GAP)

	toggle = CreateFrame("Button", nil, window)
	toggle:SetNormalFontObject(GameFontNormal)
	toggle:SetHighlightFontObject(GameFontHighlight)
	toggle:SetPoint("TOPLEFT", explanation, "BOTTOMLEFT", 0, -GAP)
	toggle:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.U_CHAT_SCROLL_BUTTON)
		expanded = not expanded
		layout()
	end)
	box = CreateFrame("Frame", nil, window)
	box:SetWidth(TEXT_W)
	box:SetPoint("TOPLEFT", toggle, "BOTTOMLEFT", 0, -BOX_GAP)
	local bg = box:CreateTexture(nil, "BACKGROUND")
	bg:SetColorTexture(0, 0, 0, 0.5)
	bg:SetAllPoints()
	sample = text(box, "GameFontHighlightSmall", TEXT_W - 2 * BOX_PAD)
	sample:SetPoint("TOPLEFT", BOX_PAD, -BOX_PAD)

	settings = text(window, "GameFontDisableSmall", TEXT_W)
	settings:SetText(L.SETTINGS)
	left = button(function() if mode() == "off" then choose("casual") else TipsIntro.Close() end end)
	left:SetPoint("TOPLEFT", settings, "BOTTOMLEFT", 0, -ACTIONS_GAP)
	right = button(function() if mode() == "off" then TipsIntro.Close() else choose("off") end end)
	right:SetPoint("LEFT", left, "RIGHT", BUTTON_GAP, 0)

	window:SetScript("OnKeyDown", onKeyDown)
	layer = {
		owner = window,
		nodes = function()
			return {
				{ region = window.ClosePanelButton, key = "close" },
				{ region = toggle, key = "sample" },
				{ region = left, key = "left" },
				{ region = right, key = "right" },
			}
		end,
		first = function(list)
			for _, node in ipairs(list) do if node.key == "left" then return node end end
		end,
		keys = { PAD2 = function()
			TipsIntro.Close()
			return true
		end },
		prompts = function() return { { "PAD1", ns.Pad.L.SELECT }, { "PAD2", L.CLOSE } } end,
	}
	window:SetScript("OnShow", function(self)
		ns.Fire("EG_WINDOW_SHOWN", self, true)
		if ns.Pad then ns.Pad.Push(layer) end
	end)
	window:SetScript("OnHide", function(self) ns.Fire("EG_WINDOW_SHOWN", self, false) end)
end

function TipsIntro.Open()
	if not window then build() end
	expanded = false
	-- The pad engine keeps a layer's focus across pushes; every Open starts on the left button.
	layer.focus = nil
	layout()
	window:Show()
end

-- It hides for the fight and comes back once after it, storing nothing.
ns.On("EG_COMBAT_START", function()
	if not (window and window:IsShown()) then return end

	combatHidden = true
	window:Hide()
end)

---------------------------------------------------------------------------------------------------------------------
-- When it opens on its own: once per session, AUTO_DELAY after the first world entry (before What's new's own check) or
-- after the welcome and tour end, out of combat and loading.

-- "idle" until the first PLAYER_ENTERING_WORLD, "waiting" for the gates, "done" for this session.
local state, loading = "idle", false

local check = safe(function()
	if state ~= "waiting" or not ns.db then return end
	if finished() then
		state = "done"
		return
	end
	if not TipsIntro.ShouldAuto(ns.db, InCombatLockdown(), loading) then return end
	-- Show me marks the welcome done as the tour starts; the tour's own end (EG_GUIDE_DONE) brings the setup.
	if ns.Guide and ns.Guide.Running() then return end

	state = "done"
	TipsIntro.Open()
end)

local function retry()
	if state == "waiting" then C_Timer.After(RETRY_DELAY, check) end
end

ns.On("PLAYER_ENTERING_WORLD", function()
	if state ~= "idle" then return end

	state = "waiting"
	C_Timer.After(AUTO_DELAY, check)
end)
ns.On("EG_GUIDE_DONE", function()
	if state == "waiting" then C_Timer.After(AUTO_DELAY, check) end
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
