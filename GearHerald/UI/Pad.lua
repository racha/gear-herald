-- The pad engine: our own D-pad focus for every Gear Herald frame while the Gamepad UI is on. Blizzard's SmartNavigation
-- only walks the focused UI panel, which our frames never are, and its footer and binding APIs are a taint path. One
-- stack of layers, one 1x1 input catcher on UIParent, spatial focus with a cursor and a wash, footer prompts and a
-- combat pause (every press goes to the game, the cursor dims, the footer says "Paused in combat"). With the Gamepad
-- UI off nothing enables pad input and nothing changes.
--
--   Pad.On() -> bool                      Gamepad UI on (InputUtil.IsGamepadUIEnabled, else CVar InputDeviceInterfaceStyle "1").
--   Pad.Glyph(texture, key)               the native glyph atlas for key on texture, hidden when the client has none.
--   Pad.Pick(from, cands, dx, dy) -> i?   pure: index of the nearest cand in direction dx, dy (y up). from and cands are
--                                         { x, y, w, h } centre rects; a cand with noSide is skipped for left/right.
--   Pad.Away(layers, nav) -> bool          pure: the nearest layer's native panel is not the one nav (SmartNavigation) serves.
--   Pad.Route(layer, key, paused) -> kind pure: "pass" | "move" | "select" | "key" | "dir" for one press on layer.
--   Pad.Push(layer)                       puts layer on top (moves it there when already pushed); no-op with the Gamepad
--                                         UI off. The layer pops itself when its owner hides.
--   Pad.Pop(layer)                        removes layer; the one below re-reads its nodes and keeps its focus if listed.
--   Pad.Refresh(layer?)                   re-reads the visible nodes of layer (default the top); focus kept by node.key,
--                                         then region, else layer.first(nodes) or nodes[1].
--   Pad.Top() -> layer?                   the layer that gets the presses.
--   Pad.Focus(layer, node)                focuses node; the region's own OnEnter runs (tooltip as on hover), OnLeave on leave.
--   Pad.Focused(layer) -> node?           the focused node of layer.
--   Pad.L                                 prompt strings: SELECT, BACK, CLOSE, SCROLL, PAUSED.
--   EG_PAD_CHANGED                        fired when the Gamepad UI setting changes; open pages push their layer again.
--
-- layer = { owner = frame, nodes = fn() -> { node }, keys = { [KEY] = fn(layer, node) -> false passes the press on },
--   prompts = fn(layer, node) -> { { key, label } } (default Select, then Back when keys.PAD2), footer = frame (footer
--   anchor, default owner), scroll = bool (right stick scrolls the focused node's box), modal = bool,
--   first = fn(nodes) -> node (default focus), native = the Blizzard panel the layer lives in (a layer without one takes the
--   nearest one below it), through = bool (a press this layer would pass goes to the layer below first) }. While
--   SmartNavigation serves another panel (the bags opened, L2/R2), the layers step aside: every press is the game's, the
--   cursor dims, the footer hides. The engine keeps layer.focus and layer.list (the visible nodes).
-- node = { region, key = stable id, select = fn (default region:Click()), onDir = fn(-1|1) -> false hands left/right
--   back to focus movement, noSide = bool (reached with up/down only), box = ScrollBox the region is in, index = its
--   data index }. A box with its own padScroll(box, index, alignment, offset, noInterpolation) is scrolled with that.
local _, ns = ...

local Pad = {}
ns.Pad = Pad

Pad.L = { SELECT = "Select", BACK = "Back", CLOSE = "Close", SCROLL = "Scroll", PAUSED = "Paused in combat" }
local L = Pad.L

local REPEAT_DELAY, REPEAT_EVERY = 0.38, 0.11
local OFF_BAND = 10000
local DIRS = { PADDUP = { 0, 1 }, PADDDOWN = { 0, -1 }, PADDLEFT = { -1, 0 }, PADDRIGHT = { 1, 0 } }

local stack, hooked, kept = {}, {}, {}
local paused = false
local catcher, cursor, wash, footer, entered, enteredKey

function Pad.On()
	local ok, on = pcall(InputUtil and InputUtil.IsGamepadUIEnabled)
	if ok then return not not on end
	return GetCVar("InputDeviceInterfaceStyle") == "1"
end

local function glyphAtlas(key)
	local util = InputIconTextureSetUtility
	local ok, textures = pcall(util and util.GetActiveInputIconButtonTextures, key)
	return ok and type(textures) == "table" and textures[1] or nil
end

function Pad.Glyph(texture, key)
	local atlas = key and glyphAtlas(key)
	texture:SetShown(not not atlas)
	if atlas then texture:SetAtlas(atlas) end
end

-- FCT Window:Move scoring: along the direction plus twice the distance across it.
function Pad.Pick(from, cands, dx, dy)
	local best, bestScore
	for i, c in ipairs(cands) do
		if not (dx ~= 0 and c.noSide) then
			local along = (c.x - from.x) * dx + (c.y - from.y) * dy
			local across = math.abs((c.x - from.x) * dy) + math.abs((c.y - from.y) * dx)
			if along > 1 then
				local score = along + across * 2
				-- Left/right stays in the focused element's row band when anything there is level with it.
				if dx ~= 0 and math.abs(c.y - from.y) >= (from.h + c.h) / 2 then score = score + OFF_BAND end
				if not bestScore or score < bestScore then best, bestScore = i, score end
			end
		end
	end
	return best
end

function Pad.Route(layer, key, isPaused)
	if not layer or isPaused or InCombatLockdown() then return "pass" end

	local node = layer.focus
	if node and node.onDir and (key == "PADDLEFT" or key == "PADDRIGHT") then return "dir" end
	if layer.keys and layer.keys[key] then return "key" end
	if key == "PAD1" and node then return "select" end
	-- A layer without nodes (an opener, a callout) leaves the D-pad to the game.
	if DIRS[key] and layer.nodes then return "move" end
	return "pass"
end

function Pad.Top() return stack[#stack] end

function Pad.Focused(layer) return layer and layer.focus end

---------------------------------------------------------------------------------------------------------------------
-- Nodes

local function find(list, field, value)
	if value == nil then return end
	for _, node in ipairs(list) do if node[field] == value then return node end end
end

local function read(layer)
	local list = {}
	for _, node in ipairs(layer.nodes and layer.nodes() or {}) do
		if node.region and node.region:IsVisible() then list[#list + 1] = node end
	end
	layer.list = list
	return list
end

-- Screen space, so regions under differently scaled parents compare.
local function rect(node)
	local region = node.region
	local x, y = region:GetCenter()
	if not x then return end

	local s = region:GetEffectiveScale()
	return { x = x * s, y = y * s, w = region:GetWidth() * s, h = region:GetHeight() * s, noSide = node.noSide }
end

local function hasData(box, index)
	local ok, data = pcall(box.FindElementData, box, index)
	return ok and data ~= nil
end

---------------------------------------------------------------------------------------------------------------------
-- Visuals: SmartNavigation's pointer (FCT UI.Cursor), the FCT wash, the WhatsNew footer.

local function newCursor()
	local frame = CreateFrame("Frame", nil, UIParent)
	frame:SetFrameStrata("TOOLTIP")
	frame:SetSize(33.6, 56)
	local texture = frame:CreateTexture(nil, "OVERLAY")
	texture:SetAllPoints()
	texture:SetAtlas("gamepad-largecursor-white")
	local color = GAMEPAD_SMARTNAV_CURSOR_COLOR
	if color and color.GetRGB then texture:SetVertexColor(color:GetRGB()) else texture:SetVertexColor(1, 230 / 255, 0) end
	local bob = texture:CreateAnimationGroup()
	bob:SetLooping("REPEAT")
	for order, x in ipairs({ 4, -4 }) do
		local step = bob:CreateAnimation("Translation")
		step:SetOffset(x, 0)
		step:SetDuration(1)
		step:SetSmoothing("IN_OUT")
		step:SetOrder(order)
	end
	frame.bob = bob
	frame:Hide()
	return frame
end

local function newWash()
	local frame = CreateFrame("Frame", nil, UIParent)
	local texture = frame:CreateTexture(nil, "OVERLAY")
	texture:SetColorTexture(1, 1, 1, 0.1)
	texture:SetAllPoints()
	frame:Hide()
	return frame
end

local function newFooter()
	local frame = CreateFrame("Frame", nil, UIParent)
	frame:SetSize(44, 44)
	local slot = frame:CreateTexture(nil, "BACKGROUND")
	slot:SetAtlas("gamepad-footer-slot-bg")
	slot:SetAllPoints()
	local border = frame:CreateTexture(nil, "BORDER")
	border:SetAtlas("gamepad-footer-slot-frameneutral")
	border:SetAllPoints()
	frame.prompts = {}
	frame:Hide()
	return frame
end

-- Blizzard's focus is on another panel than the one the top layers live in (SmartNavigation:GetActiveFrame, as
-- PaperDollFrame.lua:3634 reads it).
function Pad.Away(layers, nav)
	local native
	for i = #layers, 1, -1 do
		native = layers[i].native
		if native then break end
	end
	if not (native and nav and nav.GetActiveFrame) then return false end

	local ok, active = pcall(nav.GetActiveFrame, nav)
	return ok and active ~= nil and active ~= native
end

local function away() return Pad.Away(stack, SmartNavigation) end

local function promptsFor(layer, node)
	if paused then return { { nil, L.PAUSED } } end
	if away() then return {} end
	if layer.prompts then return layer.prompts(layer, node) or {} end

	local list = {}
	if node and (node.select or node.region.Click) then list[#list + 1] = { "PAD1", L.SELECT } end
	if layer.keys and layer.keys.PAD2 then list[#list + 1] = { "PAD2", L.BACK } end
	return list
end

local function paintFooter(layer, node)
	footer = footer or newFooter()
	for _, prompt in ipairs(footer.prompts) do prompt:Hide() end
	local prompts, target = promptsFor(layer, node), layer.footer or layer.owner
	if #prompts == 0 or not target then return footer:Hide() end

	footer:SetParent(target)
	footer:SetFrameLevel(target:GetFrameLevel() + 10)
	footer:ClearAllPoints()
	footer:SetPoint("TOPRIGHT", target, "BOTTOMRIGHT", 0, 0)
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
			footer.prompts[i] = prompt
		end
		Pad.Glyph(prompt.glyph, entry[1])
		local gap = prompt.glyph:IsShown() and 28 or 0
		prompt.label:SetPoint("LEFT", gap, 0)
		prompt.label:SetText(entry[2])
		prompt:SetWidth(gap + prompt.label:GetStringWidth())
		prompt:SetPoint("TOPLEFT", x, -10)
		prompt:Show()
		x = x + prompt:GetWidth() + 15
	end
	footer:SetWidth(x - 5)
	footer:Show()
end

local function leave()
	local region = entered
	entered, enteredKey = nil, nil
	local fn = region and region.GetScript and region:GetScript("OnLeave")
	if fn then pcall(fn, region, true) end
end

local function enter(node)
	local region = node.region
	if region == entered and node.key == enteredKey then return end

	leave()
	entered, enteredKey = region, node.key
	local fn = region.GetScript and region:GetScript("OnEnter")
	if fn then pcall(fn, region, true) end
end

local function clear()
	leave()
	if cursor then cursor:Hide() end
	if wash then wash:Hide() end
	if footer then footer:Hide() end
end

local function paint()
	local layer = Pad.Top()
	if not (layer and Pad.On()) then return clear() end

	local node = layer.focus
	local region = node and node.region
	if region then enter(node) else leave() end
	cursor, wash = cursor or newCursor(), wash or newWash()
	cursor:ClearAllPoints()
	wash:ClearAllPoints()
	cursor:SetShown(not not region)
	wash:SetShown(not not region)
	if region then
		cursor:SetPoint("LEFT", region, "LEFT", -22, 0)
		cursor:SetAlpha((paused or away()) and 0.4 or 1)
		if not cursor.bob:IsPlaying() then cursor.bob:Play() end
		wash:SetFrameStrata(region:GetFrameStrata())
		wash:SetFrameLevel(region:GetFrameLevel() + 5)
		wash:SetAllPoints(region)
	end
	paintFooter(layer, node)
end

---------------------------------------------------------------------------------------------------------------------
-- Focus, move, select

function Pad.Focus(layer, node)
	layer.focus = node
	if layer == Pad.Top() then paint() end
end

function Pad.Refresh(layer)
	layer = layer or Pad.Top()
	if not layer then return end

	local list, old = read(layer), layer.focus
	local keep = old and (find(list, "key", old.key) or find(list, "region", old.region))
	Pad.Focus(layer, keep or layer.first and layer.first(list) or list[1])
end

-- ScrollBox rows are recycled frames, so the row for a data index is looked up again after the scroll.
local function reveal(layer, box, index)
	pcall(box.padScroll or box.ScrollToElementDataIndex, box, index, ScrollBoxConstants.AlignNearest, nil, true)
	for _, node in ipairs(read(layer)) do
		if node.box == box and node.index == index then return Pad.Focus(layer, node) end
	end
	Pad.Refresh(layer)
end

local function move(layer, dx, dy)
	local list, focus = read(layer), layer.focus
	if not (focus and focus.region:IsVisible()) then return Pad.Focus(layer, layer.first and layer.first(list) or list[1]) end
	if dx ~= 0 and focus.noSide then return end

	local from = rect(focus)
	if not from then return end

	local cands, nodes = {}, {}
	for _, node in ipairs(list) do
		local r = node.region ~= focus.region and rect(node)
		if r then cands[#cands + 1], nodes[#nodes + 1] = r, node end
	end
	local best = nodes[Pad.Pick(from, cands, dx, dy) or 0]
	local box, index = focus.box, focus.index
	local nextIndex = index and index + (dy > 0 and -1 or 1)
	if dy ~= 0 and box and nextIndex and (not best or best.box ~= box) and hasData(box, nextIndex) then return reveal(layer, box, nextIndex) end
	if not best then return end
	if best.box and best.index then return reveal(layer, best.box, best.index) end

	Pad.Focus(layer, best)
end

local function choose(node)
	local region = node.region
	if node.select then node.select() elseif region.Click and region:IsEnabled() ~= false then region:Click() end
	C_Timer.After(0, function() Pad.Refresh() end)
end

local function act(layer, kind, key)
	local node = layer.focus
	if kind == "key" then return layer.keys[key](layer, node) end
	if kind == "select" then return choose(node) end
	-- FCT rule: a noSide node keeps left/right even when its onDir hands the press back.
	if kind == "dir" and (node.onDir(key == "PADDLEFT" and -1 or 1) ~= false or node.noSide) then return true end

	local dir = DIRS[key]
	move(layer, dir[1], dir[2])
end

local function press(layer, kind, key)
	local ok, result = pcall(act, layer, kind, key)
	if not ok then geterrorhandler()(result) end
	return ok and result ~= false
end

---------------------------------------------------------------------------------------------------------------------
-- The catcher. Per press: SetPropagateKeyboardInput(not used), and the script returns the same (reference-notes 01 (b)).

-- The native SmartNavigation right-stick rule (SmartNavigation.lua:557-565); the CVar is only read.
local function scrollBy(box, delta)
	local range = box:GetDerivedScrollRange()
	if range <= 0.01 then return end

	box:SetScrollPercentage(math.max(0, math.min(1, (box:GetDerivedScrollOffset() + delta) / range)), true)
end

local function onDown(self, key)
	if paused or InCombatLockdown() then return true end

	local layer = not away() and Pad.Top() or nil
	local kind = Pad.Route(layer, key, paused)
	if kind == "pass" and layer and layer.through then
		layer = stack[#stack - 1]
		kind = Pad.Route(layer, key, paused)
	end
	local used = kind ~= "pass" and press(layer, kind, key)
	kept[key] = used
	self:SetPropagateKeyboardInput(not used)
	if used and (kind == "move" or kind == "dir") then self.repeatKey, self.repeatAt = key, GetTime() + REPEAT_DELAY end
	return not used
end

-- The release goes where the press went, or Blizzard's navigation thinks a passed button is still held.
local function onUp(self, key)
	if key == self.repeatKey then self.repeatKey = nil end
	if paused or InCombatLockdown() then return true end

	local used = kept[key]
	kept[key] = nil
	self:SetPropagateKeyboardInput(not used)
	return not used
end

-- The left stick passes, so the player still walks; the right stick scrolls instead of turning the camera.
local function onStick(self, stick, _, y)
	if paused or InCombatLockdown() then return true end

	local mine = (stick == "Right" or stick == "Camera") and not away()
	if mine then self.stickY = y end
	self:SetPropagateKeyboardInput(not mine)
	return not mine
end

local function onUpdate(self, elapsed)
	if paused then return end

	local off = away()
	if off ~= self.away then
		self.away, self.repeatKey = off, nil
		paint()
	end
	if off then return end

	local layer = Pad.Top()
	if self.repeatKey and GetTime() >= self.repeatAt then
		self.repeatAt = GetTime() + REPEAT_EVERY
		local kind = Pad.Route(layer, self.repeatKey, paused)
		if kind == "move" or kind == "dir" then press(layer, kind, self.repeatKey) end
	end
	local y = self.stickY
	local node = layer and layer.scroll and y and y ~= 0 and layer.focus
	local box = node and node.box
	if not box then return end

	scrollBy(box, -y * GetCVarNumberOrDefault("SmartNavigationScrollSpeed") * elapsed)
	Pad.Refresh(layer)
	-- Focus scrolled out of view: stay in the list, so the stick keeps scrolling it.
	if layer.focus and layer.focus.box ~= box then Pad.Focus(layer, find(layer.list, "box", box) or layer.focus) end
end

local function newCatcher()
	local frame = CreateFrame("Frame", nil, UIParent)
	frame:SetFrameStrata("TOOLTIP")
	frame:SetSize(1, 1)
	frame:SetPoint("CENTER")
	frame:Hide()
	-- Enabled once: toggling it while a button is held froze the D-pad (reference-notes 13).
	frame:EnableGamePadButton(true)
	frame:SetScript("OnGamePadButtonDown", onDown)
	frame:SetScript("OnGamePadButtonUp", onUp)
	frame:SetScript("OnGamePadStick", onStick)
	frame:SetScript("OnUpdate", onUpdate)
	-- Also runs when UIParent hides (Alt+Z).
	frame:SetScript("OnHide", function(self)
		self.repeatKey, self.stickY = nil, nil
		wipe(kept)
	end)
	return frame
end

-- Never in combat: the state is read again on PLAYER_REGEN_ENABLED.
local function apply()
	if InCombatLockdown() then return end

	local layer = Pad.Top()
	local want = layer and Pad.On()
	if want and not catcher then catcher = newCatcher() end
	if not catcher then return end
	if not want then return catcher:Hide() end

	local stick = not not layer.scroll
	if catcher.stick ~= stick then
		catcher.stick = stick
		catcher:EnableGamePadStick(stick)
	end
	if catcher:IsShown() then return end

	catcher:SetPropagateKeyboardInput(true)
	catcher:Show()
end

---------------------------------------------------------------------------------------------------------------------
-- The stack

local function popOwner(owner)
	for i = #stack, 1, -1 do
		local layer = stack[i]
		if layer and layer.owner == owner then Pad.Pop(layer) end
	end
end

function Pad.Push(layer)
	if not Pad.On() then return end

	for i = #stack, 1, -1 do
		if stack[i] == layer then table.remove(stack, i) end
	end
	stack[#stack + 1] = layer
	local owner = layer.owner
	if owner and not hooked[owner] then
		hooked[owner] = true
		owner:HookScript("OnHide", function(self) pcall(popOwner, self) end)
	end
	apply()
	Pad.Refresh(layer)
end

function Pad.Pop(layer)
	for i = #stack, 1, -1 do
		if stack[i] == layer then table.remove(stack, i) end
	end
	apply()
	if Pad.Top() then return Pad.Refresh() end

	clear()
end

---------------------------------------------------------------------------------------------------------------------
-- Combat and the input device

-- EG_COMBAT_START fires before the lockdown, the last moment propagation can still be set.
ns.On("EG_COMBAT_START", function()
	paused = true
	if catcher and catcher:IsShown() then
		catcher:SetPropagateKeyboardInput(true)
		catcher.repeatKey, catcher.stickY = nil, nil
	end
	paint()
end)

ns.On("PLAYER_REGEN_ENABLED", function()
	paused = false
	apply()
	if Pad.Top() then Pad.Refresh() end
end)

ns.On("CVAR_UPDATE", function(name)
	if type(name) ~= "string" or name:lower() ~= "inputdeviceinterfacestyle" then return end

	apply()
	paint()
	ns.Fire("EG_PAD_CHANGED")
end)
