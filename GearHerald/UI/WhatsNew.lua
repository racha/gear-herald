-- The What's new window (docs/handoff/whats-new/09-whats-new-window.md section 7): our own frame on
-- SettingsFrameTemplate (pure NineSlice, flat background, title, close button) with native art by atlas name.
-- Mouse-first: X, Escape, wheel, scrollbar, a click on the box. The pad parts (button and stick input, D-pad focus,
-- footer, portrait glow) are switched on per opening, only while the Gamepad UI is on.
--
--   ns.WhatsNewUI.Open(spec)   spec = { entries = ns.NEWS entries, header = version line, ... } (WhatsNew.lua).
local _, ns = ...

local WhatsNew = ns.WhatsNew
local L = WhatsNew.L

local W, H, COLUMN, NOTES_H = 560, 520, 490, 436
local LINE = 43 -- three 14.4 lines: one wheel notch, arrow click or D-pad press
local REPEAT_DELAY, REPEAT_EVERY = 0.38, 0.11
local BAR_END, BAR_THUMB = 19, 23
local GLOW_COLOR = { [1] = { 1, 0.9, 0.4 }, [2] = { 0, 0, 0 }, [3] = { 0.3, 0.5, 1 } }
local KEY_AS_PAD = { UP = "PADDUP", DOWN = "PADDDOWN", ENTER = "PAD1", SPACE = "PAD1" }

local window, scroll, child, bar, row, box, version, glow, hint, footer
local ticked, pad, focus, closing, combatHide = false, false, "notes", false, false
local offset, maxOffset = 0, 0
local strings, headers, usedStrings, usedHeaders = {}, {}, 0, 0

local function padUI()
	local ok, on = pcall(InputUtil and InputUtil.IsGamepadUIEnabled)
	if ok then return not not on end
	return GetCVar("InputDeviceInterfaceStyle") == "1"
end

local function glyphAtlas(key)
	local util = InputIconTextureSetUtility
	local ok, textures = pcall(util and util.GetActiveInputIconButtonTextures, key)
	return ok and type(textures) == "table" and textures[1] or nil
end

local function setGlyph(texture, key)
	local atlas = glyphAtlas(key)
	texture:SetShown(atlas ~= nil)
	if atlas then texture:SetAtlas(atlas) end
end

local function setScroll(value)
	offset = math.max(0, math.min(maxOffset, math.floor(value + 0.5)))
	scroll:SetVerticalScroll(offset)
	bar:Set()
end

---------------------------------------------------------------------------------------------------------------------
-- Scrollbar: MinimalScrollBar's art and geometry on our own frames (the template's scroll controller is Blizzard code).

local function newBar()
	local frame = CreateFrame("Frame", nil, window)
	frame:SetSize(8, NOTES_H)
	frame:SetPoint("TOPLEFT", W - 32, -68)
	local track = CreateFrame("Slider", nil, frame)
	track:SetOrientation("VERTICAL")
	track:SetPoint("TOPLEFT", 0, -BAR_END)
	track:SetPoint("BOTTOMRIGHT", 0, BAR_END)
	local function art(region, layer, name, tile)
		local first, last, middle = track:CreateTexture(nil, layer), track:CreateTexture(nil, layer), track:CreateTexture(nil, layer)
		first:SetAtlas(name .. "-top", true)
		first:SetPoint("TOPLEFT", region)
		last:SetAtlas(name .. "-bottom", true)
		last:SetPoint("BOTTOMLEFT", region)
		middle:SetAtlas((tile or "") .. name .. "-middle", true)
		middle:SetPoint("TOPLEFT", first, "BOTTOMLEFT")
		middle:SetPoint("BOTTOMRIGHT", last, "TOPRIGHT")
	end
	art(track, "BACKGROUND", "minimal-scrollbar-track", "!")
	local thumb = track:CreateTexture(nil, "ARTWORK")
	thumb:SetColorTexture(0, 0, 0, 0)
	thumb:SetSize(8, BAR_THUMB)
	track:SetThumbTexture(thumb)
	art(thumb, "ARTWORK", "minimal-scrollbar-small-thumb")
	track:SetScript("OnValueChanged", function(_, value) if not frame.quiet then setScroll(value) end end)
	local arrows = {}
	for step, name in pairs({ [-1] = "top", [1] = "bottom" }) do
		local button = CreateFrame("Button", nil, frame)
		button:SetSize(17, 11)
		button:SetPoint(step < 0 and "TOP" or "BOTTOM")
		button.icon = button:CreateTexture(nil, "BACKGROUND")
		button.icon:SetAtlas("minimal-scrollbar-arrow-" .. name)
		button.icon:SetAllPoints()
		button:SetHighlightAtlas("minimal-scrollbar-arrow-" .. name .. "-over", "BLEND")
		button:SetPushedAtlas("minimal-scrollbar-arrow-" .. name .. "-down")
		button:SetScript("OnClick", function() setScroll(offset + step * LINE) end)
		arrows[step] = button
	end

	function frame.Set()
		frame:SetShown(maxOffset > 0)
		if maxOffset == 0 then return end

		frame.quiet = true
		track:SetMinMaxValues(0, maxOffset)
		track:SetValue(offset)
		frame.quiet = nil
		thumb:SetHeight(math.max(BAR_THUMB, (NOTES_H - 2 * BAR_END) * NOTES_H / (NOTES_H + maxOffset)))
		for step, button in pairs(arrows) do
			local live = step < 0 and offset > 0 or step > 0 and offset < maxOffset
			button:SetEnabled(live)
			button.icon:SetDesaturated(not live)
		end
	end
	return frame
end

---------------------------------------------------------------------------------------------------------------------
-- Notes (fct-whats-new-design.md 3.1): FontStrings and version headers from pools, each under the previous one.

local function fontString(font, justify)
	usedStrings = usedStrings + 1
	local fs = strings[usedStrings] or child:CreateFontString(nil, "OVERLAY")
	strings[usedStrings] = fs
	fs:SetFontObject(font)
	fs:SetJustifyH(justify or "LEFT")
	fs:SetSpacing(2)
	fs:SetWidth(0)
	fs:ClearAllPoints()
	fs:Show()
	return fs
end

local function layout(entries)
	for _, fs in ipairs(strings) do fs:Hide() end
	for _, header in ipairs(headers) do header:Hide() end
	usedStrings, usedHeaders = 0, 0
	local y = 0

	local function text(font, x, gap, str)
		local fs = fontString(font)
		fs:SetPoint("TOPLEFT", child, "TOPLEFT", x, -(y + gap))
		fs:SetWidth(COLUMN - x)
		fs:SetText(str)
		y = y + gap + fs:GetStringHeight()
		return fs
	end

	for i, entry in ipairs(entries) do
		usedHeaders = usedHeaders + 1
		local header = headers[usedHeaders] or child:CreateTexture(nil, "ARTWORK")
		headers[usedHeaders] = header
		header:SetAtlas("UI-Character-Info-Title")
		header:SetSize(201, 32)
		header:ClearAllPoints()
		header:SetPoint("TOP", child, "TOP", 0, -(y + (i == 1 and 4 or 18)))
		header:Show()
		local label = fontString("GameFontHighlight", "CENTER")
		label:SetPoint("TOP", header, "TOP", 0, -8)
		label:SetText(entry.date ~= "" and entry.version .. "  ·  " .. entry.date or entry.version)
		y = y + (i == 1 and 4 or 18) + 32 + 6

		for _, block in ipairs(entry.blocks) do
			local kind, str, depth = block[1], block[2], block[3]
			if kind == "h" then
				text("GameFontNormal", 4, 9, str)
				y = y + 3
			elseif kind == "p" then
				text("GameFontHighlight", 4, 2, str)
			else
				local x = depth == 2 and 24 or 8
				local top = y + 3
				text("GameFontHighlight", x + 10, 3, str)
				local dot = fontString("GameFontHighlight")
				dot:SetPoint("TOPLEFT", child, "TOPLEFT", x, -top)
				dot:SetText("•")
			end
		end
	end
	if #entries == 0 then text("GameFontHighlight", 4, 4, L.EMPTY) end
	child:SetHeight(y + 8)
	maxOffset = math.max(0, math.floor(y + 8 - NOTES_H))
end

---------------------------------------------------------------------------------------------------------------------
-- Focus, footer and close

local function showTip()
	GameTooltip:SetOwner(row, "ANCHOR_NONE")
	GameTooltip:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", 0, -4)
	GameTooltip:SetText(L.NEVER)
	GameTooltip:AddLine(L.NEVER_TIP, 1, 1, 1, true)
	GameTooltip:Show()
end

local function hideTip()
	if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
end

local function paintFooter()
	local prompts = {}
	if focus == "box" then prompts[#prompts + 1] = { "PAD1", L.SELECT } end
	if maxOffset > 0 then prompts[#prompts + 1] = { "GAMEPAD_STICK_RIGHT_VERTICAL", L.SCROLL } end
	prompts[#prompts + 1] = { "PAD2", L.CLOSE }
	for _, prompt in ipairs(footer.prompts) do prompt:Hide() end

	local x = 10
	for i, entry in ipairs(prompts) do
		local prompt = footer.prompts[i]
		if not prompt then
			prompt = CreateFrame("Frame", nil, footer)
			prompt:SetHeight(24)
			prompt.glyph = prompt:CreateTexture(nil, "ARTWORK")
			prompt.glyph:SetSize(24, 24)
			prompt.glyph:SetPoint("LEFT")
			prompt.label = prompt:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			prompt.label:SetPoint("LEFT", 28, 0)
			footer.prompts[i] = prompt
		end
		setGlyph(prompt.glyph, entry[1])
		prompt.label:SetText(entry[2])
		prompt:SetWidth(28 + prompt.label:GetStringWidth())
		prompt:SetPoint("TOPLEFT", x, -10)
		prompt:Show()
		x = x + prompt:GetWidth() + 15
	end
	footer:SetWidth(x - 5)
end

local function setFocus(to)
	focus = to
	row.wash:SetShown(pad and to == "box")
	if pad then setGlyph(hint, to == "box" and "PAD1" or "PADDUP") end
	if pad and to == "box" then showTip() else hideTip() end
	if pad then paintFooter() end
end

local function setTicked(on)
	ticked = on
	box.check:SetShown(on)
end

local function close()
	local was = ticked
	closing = true
	window:Hide()
	closing = false
	WhatsNew.Closed(was)
end

local function press(key)
	if key == "PAD2" then return close() end
	if key == "PAD1" then
		if focus == "box" then setTicked(not ticked) end
		return
	end
	if key == "PADDDOWN" then
		if focus == "box" then return setFocus("notes") end
		return setScroll(offset + LINE)
	end
	if key ~= "PADDUP" or focus == "box" then return end
	if offset == 0 then return setFocus("box") end
	setScroll(offset - LINE)
end

local function onUpdate(self, elapsed)
	if self.repeatKey and GetTime() >= self.repeatAt then
		self.repeatAt = GetTime() + REPEAT_EVERY
		press(self.repeatKey)
	end
	-- The native SmartNavigation scroll rule; the CVar is only read.
	if self.stickY and self.stickY ~= 0 then setScroll(offset - self.stickY * GetCVarNumberOrDefault("SmartNavigationScrollSpeed") * elapsed) end
end

local function onPadDown(self, key)
	if InCombatLockdown() then return end

	self:SetPropagateKeyboardInput(false)
	if key == "PADDUP" or key == "PADDDOWN" then self.repeatKey, self.repeatAt = key, GetTime() + REPEAT_DELAY end
	press(key)
end

local function onPadUp(self, key)
	if key == self.repeatKey then self.repeatKey = nil end
end

-- Escape is taken by the window itself (no global close list), every other key passes through.
local function onKeyDown(self, key)
	if InCombatLockdown() then return end

	local mine = key == "ESCAPE" or pad and KEY_AS_PAD[key]
	self:SetPropagateKeyboardInput(not mine)
	if key == "ESCAPE" then return close() end
	if mine then press(KEY_AS_PAD[key]) end
end

---------------------------------------------------------------------------------------------------------------------
-- The frame

local function newGlow()
	local frame = CreateFrame("Frame", nil, window)
	frame:SetPoint("TOPLEFT", window.NineSlice, "TOPLEFT", -20, 24)
	frame:SetPoint("BOTTOMRIGHT", window.NineSlice, "BOTTOMRIGHT", 14, -14)
	frame:SetFrameLevel(window:GetFrameLevel() + 5)
	local texture = frame:CreateTexture(nil, "BACKGROUND")
	texture:SetAtlas("gamepad-uiframemetal-largeportrait-focus")
	texture:SetScale(0.5)
	texture:SetAllPoints()
	-- FrameGlowTemplate registers with CVarCallbackRegistry, so the tint is read here on show.
	frame:SetScript("OnShow", function(self)
		local color = GLOW_COLOR[tonumber(GetCVar("GamepadFocusStateColor") or "")] or { 1, 1, 1 }
		texture:SetVertexColor(color[1], color[2], color[3])
		self:SetAlpha(tonumber(GetCVar("GamepadFocusStateOpacity") or "") or 1)
	end)
	frame:Hide()
	return frame
end

local function newFooter()
	local frame = CreateFrame("Frame", nil, window)
	frame:SetPoint("TOPRIGHT", window, "BOTTOMRIGHT", 0, 0)
	frame:SetSize(44, 44)
	frame:SetFrameLevel(window:GetFrameLevel() + 10)
	local slot = frame:CreateTexture(nil, "BACKGROUND")
	slot:SetAtlas("gamepad-footer-slot-bg")
	slot:SetAllPoints()
	local border = frame:CreateTexture(nil, "BORDER")
	border:SetAtlas("gamepad-footer-slot-frameneutral")
	border:SetAllPoints()
	frame.prompts = {}
	return frame
end

local function newRow()
	local frame = CreateFrame("Button", nil, window)
	frame:SetSize(176, 29)
	frame:SetPoint("TOPRIGHT", -24, -24)
	local art = CreateFrame("Frame", nil, frame)
	art:SetSize(30, 29)
	art:SetPoint("RIGHT")
	local bg = art:CreateTexture(nil, "BACKGROUND")
	bg:SetAtlas("checkbox-minimal")
	bg:SetAllPoints()
	art.check = art:CreateTexture(nil, "ARTWORK")
	art.check:SetAtlas("checkmark-minimal")
	art.check:SetAllPoints()
	local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	label:SetPoint("RIGHT", art, "LEFT", -6, 0)
	label:SetText(L.NEVER)
	hint = frame:CreateTexture(nil, "ARTWORK")
	hint:SetSize(20, 20)
	hint:SetPoint("RIGHT", label, "LEFT", -4, 0)
	frame.wash = frame:CreateTexture(nil, "BACKGROUND")
	frame.wash:SetColorTexture(1, 1, 1, 0.1)
	frame.wash:SetPoint("TOPLEFT", -10, 0)
	frame.wash:SetPoint("BOTTOMRIGHT", 5, 0)
	frame:SetScript("OnClick", function() setTicked(not ticked) end)
	frame:SetScript("OnEnter", showTip)
	frame:SetScript("OnLeave", function() if not (pad and focus == "box") then hideTip() end end)
	box = art
	return frame
end

local function build()
	window = CreateFrame("Frame", nil, UIParent, "SettingsFrameTemplate")
	window:Hide()
	window:SetSize(W, H)
	window:SetPoint("CENTER")
	window:SetFrameStrata("FULLSCREEN_DIALOG")
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:EnableKeyboard(true)
	NineSliceUtil.ApplyLayoutByName(window.NineSlice, "PortraitFrameTemplate")
	window.NineSlice.Text:SetText(L.TITLE)
	window.ClosePanelButton:SetScript("OnClick", close)

	-- Frame alpha applies per region, so the body is see-through at 0.75 with no opaque underlay behind it.
	local bg = window.Bg or window
	local body = bg:CreateTexture(nil, "BACKGROUND", nil, 1)
	body:SetAtlas("bank-frame-background")
	body:SetHorizTile(true)
	body:SetVertTile(true)
	body:SetAllPoints()
	body:SetAlpha(0.5)
	body:SetDesaturation(0.6)
	if window.Bg then window.Bg:SetAlpha(0.75) end

	-- ARTWORK under the NineSlice's OVERLAY ring, as the Character window's portrait.
	local portrait = window:CreateTexture(nil, "ARTWORK")
	portrait:SetSize(62, 62)
	portrait:SetPoint("TOPLEFT", -5, 7)
	portrait:SetTexture("Interface\\AddOns\\GearHerald\\Art\\icon")
	local mask = window:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetPoint("TOPLEFT", portrait, "TOPLEFT", 2, 0)
	mask:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", -2, 4)
	portrait:AddMaskTexture(mask)

	version = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	version:SetPoint("TOPLEFT", 62, -31)
	row = newRow()

	local divider = window:CreateTexture(nil, "ARTWORK")
	divider:SetAtlas("Options_HorizontalDivider", true)
	divider:SetPoint("TOPLEFT", 24, -60)
	divider:SetPoint("TOPRIGHT", -24, -60)

	scroll = CreateFrame("ScrollFrame", nil, window)
	scroll:SetPoint("TOPLEFT", 24, -68)
	scroll:SetSize(W - 48, NOTES_H)
	child = CreateFrame("Frame", nil, scroll)
	child:SetSize(COLUMN, 1)
	scroll:SetScrollChild(child)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta) setScroll(offset - delta * LINE) end)
	bar = newBar()
	bar:EnableMouseWheel(true)
	bar:SetScript("OnMouseWheel", function(_, delta) setScroll(offset - delta * LINE) end)

	glow = newGlow()
	footer = newFooter()

	window:SetScript("OnKeyDown", onKeyDown)
	window:SetScript("OnGamePadButtonDown", onPadDown)
	window:SetScript("OnGamePadButtonUp", onPadUp)
	window:SetScript("OnGamePadStick", function(self, stick, _, y) if stick == "Right" then self.stickY = y end end)
	window:SetScript("OnUpdate", onUpdate)
	window:SetScript("OnHide", function(self)
		hideTip()
		self.repeatKey, self.stickY = nil, nil
		self:EnableGamePadButton(false)
		self:EnableGamePadStick(false)
		if closing then return end

		-- Hidden with UIParent (Alt+Z, a cinematic) or by combat: hide it for real, store nothing.
		if self:IsShown() then
			closing = true
			self:Hide()
			closing = false
		end
		WhatsNew.Hidden(combatHide)
	end)
end

ns.On("EG_COMBAT_START", function()
	if not (window and window:IsShown()) then return end

	combatHide = true
	window:Hide()
	combatHide = false
end)

ns.WhatsNewUI = {}

function ns.WhatsNewUI.Open(spec)
	if not window then build() end

	pad = padUI()
	version:SetText(spec.header)
	setTicked(false)
	layout(spec.entries)
	offset = 0
	setScroll(0)
	-- Centred, so each half must fit: half the window plus the footer below and a margin (Steam Deck 1280 x 800).
	window:SetScale(math.min(1, UIParent:GetWidth() / (W + 16), UIParent:GetHeight() / (H + 2 * (pad and 44 or 0) + 16)))
	hint:SetShown(pad)
	glow:SetShown(pad)
	footer:SetShown(pad)
	window:EnableGamePadButton(pad)
	window:EnableGamePadStick(pad)
	setFocus("notes")
	window:Show()
end
