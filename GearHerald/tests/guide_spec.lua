-- The tour (UI/Guide.lua): the auto gate, index clamping, the step table, anchor resolving, and on fake frames and a
-- fake clock the welcome at first login, Not now / Escape, a second session, /gh tour through the callout steps and
-- the combat wait, and the welcome's secure Show me: lua GearHerald/tests/guide_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local harness = dofile(here .. "/wow.lua")

-- Globals this spec stubs, put back at the end for the specs after it.
local SAVED = {
	"CreateFrame", "UIParent", "InCombatLockdown", "PlaySound", "SOUNDKIT", "CharacterFrame", "CharacterMicroButton", "NineSliceUtil",
	"SetClampedTextureRotation", "C_AddOns", "C_Timer",
}
local saved = {}
for _, name in ipairs(SAVED) do saved[name] = _G[name] end

-- Frames that take any call; Show/Hide run OnShow/OnHide, IsVisible follows the parent chain, SetText, sizes and the last
-- point are kept; a font string wraps 6 px a character into 12 px lines at its width.
local MOCK, made = {}, {}
local function mock(parent, template)
	local m = { scripts = {}, shown = true, parent = parent, template = template }
	function m:SetScript(name, fn) self.scripts[name] = fn end
	function m:SetText(v) self.text = v end
	function m:SetWidth(w) self.width = w end
	function m:SetHeight(h) self.height = h end
	function m:SetSize(w, h) self.width, self.height = w, h end
	function m:SetPoint(...) self.point = { ... } end
	function m:GetStringHeight() return 12 * math.max(1, math.ceil(#(self.text or "") * 6 / (self.width or 200))) end
	function m:SetAttribute(k, v)
		self.attrs = rawget(self, "attrs") or {}
		self.attrs[k] = v
	end
	function m:SetShown(v) if v then self:Show() else self:Hide() end end
	function m:IsShown() return self.shown end
	function m:IsVisible() return self.shown and (self.parent == nil or self.parent:IsVisible()) end
	function m:Show()
		local was = self.shown
		self.shown = true
		if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
	end
	function m:Hide()
		local was = self.shown
		self.shown = false
		if was and self.scripts.OnHide then self.scripts.OnHide(self) end
	end
	function m:CreateFontString() return mock(self) end
	function m:CreateTexture() return mock(self) end
	if template == "SettingsFrameTemplate" then
		m.NineSlice = mock(m)
		m.NineSlice.Text = mock(m.NineSlice)
		m.ClosePanelButton = mock(m)
	end
	if template == "GlowBoxArrowTemplate" then m.Arrow, m.Glow = mock(m), mock(m) end
	made[#made + 1] = m
	return setmetatable(m, MOCK)
end
MOCK.__index = function(_, k)
	if not k:find("^%u") then return nil end
	if k:find("^Get") then return function() return 12 end end
	return function() end
end

local function find(test)
	for _, m in ipairs(made) do if test(m) then return m end end
end

-- A harness with WhatsNew.lua and UI/Guide.lua loaded, fake frames, a fake clock (W.tick) and the callout poll (W.poll).
local function new(db, version)
	local W = harness(here .. "/..", { db = db })
	local now, timers = 0, {}
	W.combat, W.opened = false, {}
	function InCombatLockdown() return W.combat end
	C_Timer = { After = function(s, fn) timers[#timers + 1] = { at = now + s, fn = fn } end }
	C_AddOns = { GetAddOnMetadata = function(_, key) return key == "Version" and version or nil end }
	function W.tick(s)
		now = now + s
		for i = 1, #timers do
			local t = timers[i]
			if t and t.at <= now then
				timers[i] = false
				t.fn()
			end
		end
	end
	made = {}
	CreateFrame = function(_, _, parent, template) return mock(parent, template) end
	UIParent, NineSliceUtil, SetClampedTextureRotation = mock(), nil, nil
	SOUNDKIT = { IG_QUEST_LIST_OPEN = 875, U_CHAT_SCROLL_BUTTON = 1115 }
	W.sounds = {}
	function PlaySound(id) W.sounds[#W.sounds + 1] = id end
	W.ns.NEWS = { { version = "1.0.0", date = "", blocks = {} } }
	assert(loadfile(here .. "/../WhatsNew.lua"))("GearHerald", W.ns)
	assert(loadfile(here .. "/../UI/Guide.lua"))("GearHerald", W.ns)
	W.ns.WhatsNewUI = { Open = function(spec) W.opened[#W.opened + 1] = spec end }
	function W.poll()
		for _, m in ipairs(made) do if m.scripts.OnUpdate then m.scripts.OnUpdate(m, 0.2) end end
	end
	function W.welcome() return find(function(m) return m.template == "SettingsFrameTemplate" end) end
	function W.box() return find(function(m) return m.template == "GlowBoxTemplate" end) end
	W.login()
	return W
end

---------------------------------------------------------------------------------------------------------------------
-- Pure parts

local W = new(nil, "1.0.0")
local Guide = W.ns.Guide
assert(Guide.ShouldAuto({}, false, false), "fresh")
assert(not Guide.ShouldAuto({ guide = { done = true } }, false, false), "done")
assert(not Guide.ShouldAuto({}, true, false), "combat")
assert(not Guide.ShouldAuto({}, false, true), "loading")

assert(Guide.NextIndex(1, 8, -1) == 1 and Guide.NextIndex(8, 8, 1) == 8 and Guide.NextIndex(3, 8, 1) == 4 and Guide.NextIndex(4, 8, -1) == 3)

-- The welcome card is as tall as its text: one more bullet adds its gap and its lines, the footnote follows the last one.
local function card(extra)
	local w = new(nil, "1.0.0")
	if extra then w.ns.Guide.L.BULLETS[#w.ns.Guide.L.BULLETS + 1] = extra end
	w.ns.Guide.Welcome()
	local window = w.welcome()
	local foot = find(function(m) return m.text == w.ns.Guide.L.FOOTNOTE end)
	return window.height, foot
end
local plain, foot = card()
local h = 40
for _, m in ipairs(made) do if m.text and m.parent and m.parent.template == "SettingsFrameTemplate" and m.width == 370 then h = h + m:GetStringHeight() end end
assert(plain == h + 8 + 4 + 4 + 10 + 56 and plain < 230, "card fits its text: " .. plain)
assert(foot.point[2].text:find("^• An Upgrades tab") and foot.point[5] == -10, "footnote under the last bullet")
local long = string.rep("word ", 30)
assert(card(long) == plain + 4 + 12 * math.ceil(#("• " .. long) * 6 / 370), "one more bullet")
assert(card() == plain, "same text, same height")

local KEYS = { "micro", "tab", "chip", "list", "detail", "track", "zone", "cog" }
assert(#Guide.STEPS == #KEYS)
for i, step in ipairs(Guide.STEPS) do
	assert(step.key == KEYS[i], "step " .. i .. " is " .. KEYS[i])
	assert(type(step.text) == "string" and #step.text > 0 and #step.text < 200, step.key .. " text")
	assert(step.point and step.advance, step.key .. " point and advance")
end
assert(Guide.STEPS[1].advance == "page" and Guide.STEPS[2].advance == "page" and Guide.STEPS[8].advance == "done")

-- Pad keys on the callout: A Next (Done on the last step, waits on a page step), D-pad left Back, B Close.
local key = Guide.PadKey
assert(key("PAD1", 3, 8, "next") == "next" and key("PADDLEFT", 4, 8, "next") == "back" and key("PADDLEFT", 3, 8, "next") == nil and key("PAD2", 3, 8, "next") == "close")
assert(key("PADDLEFT", 1, 8, "page") == nil, "no back before the mouse Back shows")
assert(key("PAD1", 8, 8, "done") == "done", "last step: done")
assert(key("PAD1", 2, 8, "page") == nil and key("PAD2", 2, 8, "page") == "close", "page step: A passes")
assert(key("PADDRIGHT", 3, 8, "next") == nil and key("PAD3", 3, 8, "next") == nil, "unknown key passes")

local page = mock()
local anchors = { page = page, list = mock(page), detail = mock(page), chip = mock(page) }
local step = { detail = Guide.STEPS[5], chip = Guide.STEPS[3] }
assert(Guide.Resolve(step.detail, anchors) == anchors.detail)
anchors.detail:Hide()
assert(Guide.Resolve(step.detail, anchors) == anchors.list, "detail hidden: the list")
anchors.chip:Hide()
assert(Guide.Resolve(step.chip, anchors) == nil, "hidden anchor: wait")
anchors.chip:Show()
page:Hide()
assert(Guide.Resolve(step.chip, anchors) == nil and Guide.Resolve(step.detail, anchors) == nil, "page closed: wait")
assert(Guide.Resolve(step.chip, nil) == nil, "no anchors yet")

---------------------------------------------------------------------------------------------------------------------
-- First login: the welcome 2 s after the first world entry, What's new skipped; Not now stores done and says the hint.

W = new({ version = 2, news = { seen = "0.0.1" } }, "1.0.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(1.9)
assert(not W.welcome(), "not before 2 s")
W.tick(0.1)
local welcome = W.welcome()
assert(welcome and welcome.shown and welcome.NineSlice.Text.text == "Gear Herald · Welcome", "welcome shows")
assert(W.ns.db.news.seen == "1.0.0", "What's new skipped")
W.tick(5)
assert(#W.opened == 0, "What's new does not follow")
local notNow = find(function(m) return m.text == "Not now" end)
notNow.scripts.OnClick(notNow)
assert(not welcome.shown and W.ns.db.guide.done == true and W.said("type /gh tour any time"), "Not now")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(5)
assert(not welcome.shown, "once per session")

-- A second session with done stored: nothing.
local stored = { version = 2, guide = { done = true } }
W = new(stored, "1.0.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(5)
assert(not W.welcome(), "done: no welcome")

-- Escape is Not now; other keys pass through.
W = new(nil, "@project-version@")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(2)
welcome = W.welcome()
assert(welcome and welcome.shown, "dev build shows the welcome too")
welcome.scripts.OnKeyDown(welcome, "W")
assert(welcome.shown and W.ns.db.guide == nil)
welcome.scripts.OnKeyDown(welcome, "ESCAPE")
assert(not welcome.shown and W.ns.db.guide.done == true and W.ns.db.news == nil, "Escape; dev build writes no news")

-- Combat at login: it waits for the fight; combat while shown hides it, stores nothing, and it comes back once.
W = new(nil, "1.0.0")
W.combat = true
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
assert(not W.welcome(), "combat: waits")
W.combat = false
W.fire("PLAYER_REGEN_ENABLED")
W.tick(2)
welcome = W.welcome()
assert(welcome and welcome.shown, "after the fight")
W.fire("PLAYER_REGEN_DISABLED")
assert(not welcome.shown and W.ns.db.guide == nil, "combat hides it, nothing stored")
W.fire("PLAYER_REGEN_ENABLED")
assert(welcome.shown, "back once")
W.fire("PLAYER_REGEN_DISABLED")
W.fire("PLAYER_REGEN_ENABLED")
assert(not welcome.shown and W.ns.db.guide == nil, "only once")

---------------------------------------------------------------------------------------------------------------------
-- /gh tour: the micro button while the Character window is closed, then the tab, then the page steps with Next/Back.

W = new({ version = 2, guide = { done = true } }, "1.0.0")
CharacterFrame, CharacterMicroButton = mock(), mock()
CharacterFrame:Hide()
page = mock()
page:Hide()
anchors = { page = page, tab = mock(), list = mock(page), detail = mock(page), chip = mock(page), tracking = mock(page), zone = mock(page), settings = mock(page) }
local listShown = 0
W.ns.CharPage = { Anchors = function() return anchors end, ShowList = function()
	listShown = listShown + 1
	anchors.zone:Show()
end }
W.slash("tour")
assert(W.said("press C to start the tour"))
local box = W.box()
local text, count = box.text, box.count
assert(box.shown and text.text == Guide.STEPS[1].text and not count.shown, "step 0: micro button, no count")
assert(box.height == text:GetStringHeight() + 30 and box.width == 226, "step 0: no button row")
CharacterFrame:Show()
W.poll()
assert(box.shown and text.text == Guide.STEPS[2].text and count.text == "1/7", "C opens: the tab")
page:Show()
W.poll()
assert(text.text == Guide.STEPS[3].text and count.text == "2/7" and not box.back.shown and box.next.text == "Next", "tab clicked: the chip")
box.next.scripts.OnClick(box.next)
assert(text.text == Guide.STEPS[4].text and count.text == "3/7" and box.back.shown, "Next: list, Back from here on")
assert(box.width == 200 and text.width == 164 and box.height == text:GetStringHeight() + 60, "list: narrow box with its button row")
assert(box.point[1] == "BOTTOMLEFT" and box.point[2] == anchors.list and box.point[3] == "BOTTOMRIGHT", "list: right of it, bottoms aligned")
box.back.scripts.OnClick(box.back)
assert(count.text == "2/7" and box.width == 226 and text.width == 190, "Back; the default width again")
box.next.scripts.OnClick(box.next)
box.next.scripts.OnClick(box.next)
assert(count.text == "4/7")

-- The page closes: the box waits and comes back on the same step; step 0 does not return.
CharacterFrame:Hide()
page:Hide()
W.poll()
assert(not box.shown, "page closed: hidden")
CharacterFrame:Show()
W.poll()
assert(not box.shown, "no step 0 or tab callout mid-tour")
page:Show()
W.poll()
assert(box.shown and count.text == "4/7", "same step")
-- The zone checkbox hides off the List tab (the Tour button is on Settings): its step selects List first.
anchors.zone:Hide()
box.next.scripts.OnClick(box.next)
assert(listShown == 0 and box.point[2] == anchors.tracking, "tracking step: the tab")
box.next.scripts.OnClick(box.next)
assert(listShown == 1 and box.shown and count.text == "6/7" and box.point[2] == anchors.zone, "zone step: List selected, the checkbox")
box.next.scripts.OnClick(box.next)
assert(count.text == "7/7" and box.next.text == "Done" and box.point[2] == anchors.settings)
box.next.scripts.OnClick(box.next)
assert(not box.shown, "Done closes it")
W.poll()
assert(not box.shown, "and it stays closed")

-- With the page already open, /gh tour starts at the chip; no page module yet: the chat line, then it waits.
W.slash("tour")
assert(box.shown and count.text == "2/7", "page open: starts at 2/7")
W.ns.CharPage = nil
CharacterFrame:Hide()
W.slash("tour")
assert(W.said("the tour needs the Character window"))
CharacterMicroButton:Hide()
W.poll()
assert(not box.shown, "no micro button: no box")

---------------------------------------------------------------------------------------------------------------------
-- Show me: a secure button of ours on UIParent clicks CharacterMicroButton while the window is closed, nothing secure
-- while it is open; its PostClick starts the tour, straight on the tab step once the window is up. It shows and hides
-- with the card, combat included.

W = new(nil, "1.0.0")
CharacterFrame, CharacterMicroButton = mock(), mock()
CharacterFrame:Hide()
page = mock()
page:Hide()
anchors = { page = page, tab = mock(), list = mock(page), detail = mock(page), chip = mock(page), tracking = mock(page), zone = mock(page), settings = mock(page) }
W.ns.CharPage = { Anchors = function() return anchors end }
W.fire("PLAYER_ENTERING_WORLD")
W.tick(2)
welcome = W.welcome()
local cover = find(function(m) return m.template == "SecureActionButtonTemplate" end)
assert(welcome.shown and cover and cover.parent == UIParent and cover.shown, "secure Show me on UIParent, shown with the card")
assert(cover.attrs.clickbutton1 == CharacterMicroButton, "clicks the micro button")
cover.scripts.PreClick(cover, "LeftButton")
assert(cover.attrs.type1 == "click", "window closed: the secure click")
CharacterFrame:Show()
cover.scripts.PostClick(cover, "LeftButton")
box = W.box()
assert(not welcome.shown and not cover.shown and W.ns.db.guide.done == true, "the card closes, done stored")
assert(box.shown and box.text.text == W.ns.Guide.STEPS[2].text and not W.said("press C"), "the tour on the tab step")
W.ns.Guide.Stop()
W.ns.Guide.Welcome()
assert(cover.shown, "back with the card")
cover.scripts.PreClick(cover, "LeftButton")
assert(cover.attrs.type1 == nil, "window open: no secure action")
W.fire("PLAYER_REGEN_DISABLED")
assert(not welcome.shown and not cover.shown, "combat hides both before the lockdown")

---------------------------------------------------------------------------------------------------------------------
-- Gamepad UI on: controller hints; on the page steps the callout lets the presses it does not take (R1 on the last tab)
-- through to the tab layer under it, and B still closes the tour.

W = new({ version = 2, guide = { done = true } }, "1.0.0")
CharacterFrame, CharacterMicroButton = mock(), mock()
CharacterFrame:Hide()
page = mock()
page:Hide()
anchors = { page = page, tab = mock(), list = mock(page), detail = mock(page), chip = mock(page), tracking = mock(page), zone = mock(page), settings = mock(page) }
W.ns.CharPage = { Anchors = function() return anchors end }
local pushed
W.ns.Pad = { On = function() return true end, Push = function(layer) pushed = layer end }
W.slash("tour")
box = W.box()
assert(W.said("open the Character window to start the tour") and not W.said("press C"), "controller hint")
assert(box.text.text == Guide.STEPS[1].padText and pushed.through, "step 0: controller text, presses pass through")
CharacterFrame:Show()
W.poll()
assert(box.text.text == Guide.STEPS[2].padText and pushed.through and pushed.keys.PADRSHOULDER == nil, "tab step: R1 left to the tab layer")
page:Show()
W.poll()
assert(box.text.text == Guide.STEPS[3].text and not pushed.through, "page steps: the callout keeps its presses")
CharacterFrame:Hide()
page:Hide()
W.ns.Guide.Start()
assert(pushed.through and pushed.keys.PAD2() == true and not box.shown, "B closes the tour on a page step")

for _, name in ipairs(SAVED) do _G[name] = saved[name] end
io.stdout:write("guide_spec: all checks passed\n")
