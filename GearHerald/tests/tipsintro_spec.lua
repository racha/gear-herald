-- Herald Tips setup (UI/TipsIntro.lua): the auto gate, on fake frames and a fake clock the first login after an update
-- (before What's new), a new install (after the welcome), each mode's copy, the sample, both buttons, X / Escape /
-- B (prefs untouched), pad nodes, combat, /gh tips onboard: lua GearHerald/tests/tipsintro_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local harness = dofile(here .. "/wow.lua")

local SAVED = { "CreateFrame", "UIParent", "InCombatLockdown", "PlaySound", "SOUNDKIT", "CharacterFrame", "CharacterMicroButton", "NineSliceUtil", "C_AddOns", "C_Timer" }
local saved = {}
for _, name in ipairs(SAVED) do saved[name] = _G[name] end

-- Frames that take any call; Show/Hide run OnShow/OnHide, text, sizes, points and the font are kept.
local MOCK, made = {}, {}
local function mock(parent, template, font)
	local m = { scripts = {}, shown = true, parent = parent, template = template, font = font, height = 12, points = {} }
	function m:SetScript(name, fn) self.scripts[name] = fn end
	function m:SetText(v) self.text = v end
	function m:SetWidth(w) self.width = w end
	function m:SetHeight(h) self.height = h end
	function m:GetHeight() return self.height end
	function m:SetSize(w, h) self.width, self.height = w, h end
	function m:GetStringHeight() return 12 * math.max(1, math.ceil(#(self.text or "") * 6 / (self.width or 200))) end
	function m:SetPoint(point, to, ...) self.points[point] = { to, ... } end
	function m:SetShown(v) if v then self:Show() else self:Hide() end end
	function m:IsShown() return self.shown end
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
	function m:CreateFontString(_, _, inherits) return mock(self, nil, inherits) end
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

-- WhatsNew.lua, UI/Guide.lua and UI/TipsIntro.lua on fake frames and a fake clock (W.tick).
local function new(db, version)
	local W = harness(here .. "/..", { db = db })
	local now, timers = 0, {}
	W.combat, W.opened, W.changed = false, {}, 0
	function InCombatLockdown() return W.combat end
	C_Timer = { After = function(s, fn) timers[#timers + 1] = { at = now + s, fn = fn } end }
	C_AddOns = { GetAddOnMetadata = function(_, key) return key == "Version" and version or nil end }
	function W.tick(s)
		local stop = now + s
		while now < stop do
			now = math.min(stop, now + 0.5)
			for i = 1, #timers do
				local t = timers[i]
				if t and t.at <= now then
					timers[i] = false
					t.fn()
				end
			end
		end
	end
	made = {}
	CreateFrame = function(_, _, parent, template) return mock(parent, template) end
	UIParent, NineSliceUtil, CharacterFrame, CharacterMicroButton = mock(), nil, nil, nil
	SOUNDKIT = { IG_QUEST_LIST_OPEN = 875, U_CHAT_SCROLL_BUTTON = 1115 }
	function PlaySound() end
	W.ns.NEWS = { { version = "1.2.0", date = "", blocks = {} }, { version = "1.1.0", date = "", blocks = {} } }
	for _, file in ipairs({ "WhatsNew.lua", "UI/Guide.lua", "UI/TipsIntro.lua" }) do assert(loadfile(here .. "/../" .. file))("GearHerald", W.ns) end
	W.ns.WhatsNewUI = { Open = function(spec) W.opened[#W.opened + 1] = spec end }
	W.ns.On("EG_PREFS_CHANGED", function() W.changed = W.changed + 1 end)
	function W.intro() return find(function(m) return m.template == "SettingsFrameTemplate" and m.NineSlice.Text.text == "Gear Herald" end) end
	function W.welcome() return find(function(m) return m.template == "SettingsFrameTemplate" and m.NineSlice.Text.text == "Gear Herald · Welcome" end) end
	function W.button(text) return find(function(m) return m.template == "UIPanelButtonTemplate" and m.text == text end) end
	function W.click(text)
		local b = find(function(m) return m.scripts.OnClick and m.text == text end)
		b.scripts.OnClick(b)
	end
	function W.text(text) return find(function(m) return m.text == text and m.shown and m.parent.shown end) end
	W.login()
	return W
end

---------------------------------------------------------------------------------------------------------------------
-- Pure gate

local W = new(nil, "1.2.0")
local should = W.ns.TipsIntro.ShouldAuto
assert(should({ guide = { done = true } }, false, false), "updater: welcome done, setup not")
assert(not should({}, false, false), "new install: the welcome first")
assert(not should({ guide = { done = true }, tipsIntro = { done = true } }, false, false), "done")
assert(not should({ guide = { done = true } }, true, false), "combat")
assert(not should({ guide = { done = true } }, false, true), "loading")

---------------------------------------------------------------------------------------------------------------------
-- An update from 1.1: the setup 1 s after the first world entry, What's new waits for it and opens after Done.

W = new({ version = 4, guide = { done = true }, news = { seen = "1.1.0" } }, "1.2.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(0.5)
assert(not W.intro(), "not before 1 s")
W.tick(0.5)
local intro = W.intro()
assert(intro and intro.shown, "setup shows")
W.tick(5)
assert(#W.opened == 0, "What's new waits while it is up")
assert(W.changed == 0 and W.ns.db.tipsIntro == nil and W.ns.db.prefs.tips == "casual", "opening writes nothing")

W.click("Keep tips on")
assert(not intro.shown and W.ns.db.tipsIntro.done == true and W.ns.db.prefs.tips == "casual" and W.changed == 0, "Keep: done, prefs untouched")
W.tick(3)
assert(#W.opened == 1, "What's new after the setup")

-- The next session with done stored: nothing.
W = new({ version = 4, guide = { done = true }, tipsIntro = { done = true } }, "1.2.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(5)
assert(not W.intro(), "done: no setup")

---------------------------------------------------------------------------------------------------------------------
-- Each mode: its copy, its sample, and what every way out does to the prefs.

local function open(tips)
	W = new({ version = 4, guide = { done = true }, prefs = { tips = tips, tipQuest = false } }, "@project-version@")
	W.fire("PLAYER_ENTERING_WORLD")
	W.tick(1)
	intro = W.intro()
	assert(intro and intro.shown, "dev build shows it")
end

local DUNGEON = "|cff33ff99Gear Herald:|r You just levelled enough to give The Deadmines a shot; 4 items there can help you gear up, like |cff1eff00[Smelting Pants]|r. Press C for your tips."
local LEVEL = "|cff33ff99Gear Herald:|r Level 18. 1 upgrade you can go get:\n   Neck |cff1eff00[Roadwatcher's Confidence]|r +14% · Quest: Watching the Roads, Silverpine Forest · good until ~L24 · |cffffd100[Track]|r"
local COPY = {
	casual = { "Herald Tips · Casual", "Easy upgrades, every few levels and when a dungeon opens for you. Tips appear in chat.", "Keep tips on", "Turn tips off", DUNGEON },
	detailed = { "Herald Tips · Detailed", "Tips every level and in each new zone, with exact gains. Tips appear in chat.", "Keep tips on", "Turn tips off", LEVEL },
	off = { "Herald Tips · Off", "No tips or alerts. Your upgrade list still works.", "Turn tips on", "Keep tips off", DUNGEON },
}
local SETTINGS = "More detail and tip kinds: Gear Herald > Settings."
for tips, copy in pairs(COPY) do
	open(tips)
	for i = 1, 4 do assert(W.text(copy[i]), tips .. ": " .. copy[i]) end
	assert(W.text(SETTINGS) and W.button(copy[3]).width == 180 and W.button(copy[4]).width == 180, tips .. ": settings line, buttons")
	assert(not find(function(m) return m.font == "ChatFontNormal" end), "one font family")

	local collapsed, line, toggle = intro.height, W.text(SETTINGS), W.text("Show a sample")
	assert(intro.width == 420 and toggle.height == 20 and not W.text(copy[5]) and line.points.TOPLEFT[1] == toggle, tips .. ": collapsed")
	W.click("Show a sample")
	local sample = W.text(copy[5])
	assert(sample and W.text("Hide sample") == toggle and line.points.TOPLEFT[1] == sample.parent, tips .. ": expanded")
	assert(intro.height == collapsed + 6 + 20 + sample:GetStringHeight(), tips .. ": the height grows by the sample")
	W.click("Hide sample")
	assert(intro.height == collapsed and not W.text(copy[5]) and line.points.TOPLEFT[1] == toggle, tips .. ": collapsed again")
	W.click("Show a sample")
	W.ns.TipsIntro.Open()
	assert(intro.height == collapsed and W.text("Show a sample") and not W.text(copy[5]), tips .. ": Open collapses it")
	assert(W.changed == 0 and W.ns.db.tipsIntro == nil and W.ns.db.prefs.tips == tips, tips .. ": nothing written")
end

local OFF_LINE = "Herald Tips are off. Turn them on in Gear Herald > Settings."
local EXITS = {
	{ "casual", "Keep tips on", "casual" },
	{ "detailed", "Keep tips on", "detailed" },
	{ "off", "Keep tips off", "off" },
	{ "casual", "Turn tips off", "off", true },
	{ "detailed", "Turn tips off", "off", true },
	{ "off", "Turn tips on", "casual", true },
}
for _, exit in ipairs(EXITS) do
	local from, label, to, writes = exit[1], exit[2], exit[3], exit[4]
	local name = from .. ", " .. label
	open(from)
	W.click(label)
	local prefs = W.ns.db.prefs
	assert(not intro.shown and W.ns.db.tipsIntro.done == true and prefs.tips == to, name)
	assert(W.changed == (writes and 1 or 0), name .. ": event count")
	assert(prefs.tipQuest == false and prefs.tipDungeon == true and prefs.tipBuy == true and prefs.tipNow == true, name .. ": kinds stay")
	assert(not not W.said(OFF_LINE) == (label == "Turn tips off"), name .. ": chat line")
end

for _, how in ipairs({ "x", "escape", "pad" }) do
	for tips in pairs(COPY) do
		open(tips)
		if how == "x" then
			intro.ClosePanelButton.scripts.OnClick(intro.ClosePanelButton)
		elseif how == "escape" then
			local passed
			function intro:SetPropagateKeyboardInput(v) passed = v end
			intro.scripts.OnKeyDown(intro, "W")
			assert(passed == true and intro.shown and W.ns.db.tipsIntro == nil, "other keys pass")
			intro.scripts.OnKeyDown(intro, "ESCAPE")
			assert(passed == false, "Escape is taken")
		else
			local layer
			W.ns.Pad = { On = function() return true end, Push = function(l) layer = l end, L = { SELECT = "Select" } }
			intro:Hide()
			W.ns.TipsIntro.Open()
			assert(layer.keys.PAD2() == true)
		end
		assert(not intro.shown and W.ns.db.tipsIntro.done == true and W.ns.db.prefs.tips == tips and W.changed == 0, how .. ": done, prefs untouched")
		assert(not W.said("Herald Tips are off"), how .. ": no chat line")
	end
end

---------------------------------------------------------------------------------------------------------------------
-- Pad: four nodes, focus on the left button at every Open, a refresh after the toggle, the pad wording in the sample.

open("casual")
intro:Hide()
local layer, refreshed = nil, 0
W.ns.Pad = { On = function() return true end, Push = function(l) layer = l end, Top = function() return layer end, Refresh = function() refreshed = refreshed + 1 end, L = { SELECT = "Select" } }
W.ns.TipsIntro.Open()
local nodes = layer.nodes()
assert(layer.owner == intro and #nodes == 4 and nodes[1].key == "close" and nodes[2].key == "sample" and nodes[3].key == "left" and nodes[4].key == "right", "pad nodes")
assert(layer.first(nodes) == nodes[3] and nodes[3].region == W.button("Keep tips on") and nodes[4].region == W.button("Turn tips off"), "first focus")
W.click("Show a sample")
assert(refreshed == 1, "the toggle refreshes the pad")
assert(W.text((DUNGEON:gsub("Press C", "Open your Character window"))), "pad wording")
layer.focus = nodes[4]
W.ns.TipsIntro.Open()
assert(layer.focus == nil, "Open starts on the first focus again")

---------------------------------------------------------------------------------------------------------------------
-- New install: the welcome takes the first login; the setup follows 1 s after it closes, never on top of it.

W = new(nil, "1.2.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
assert(W.welcome().shown and not W.intro(), "welcome first")
W.button("Not now").scripts.OnClick(W.button("Not now"))
assert(not W.intro(), "not at once")
W.tick(1)
assert(W.intro() and W.intro().shown, "after the welcome")
assert(#W.opened == 0, "no What's new on a new install")

-- Show me: the tour runs first; its end (Stop) brings the setup.
W = new(nil, "1.2.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
W.button("Show me").scripts.OnClick(W.button("Show me"))
W.tick(3)
assert(not W.intro(), "the tour is on")
W.ns.Guide.Stop()
W.tick(1)
assert(W.intro() and W.intro().shown, "after the tour")

---------------------------------------------------------------------------------------------------------------------
-- Combat: waits at login; hides while up, stores nothing, back once.

W = new({ version = 4, guide = { done = true } }, "1.2.0")
W.combat = true
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
assert(not W.intro(), "combat: waits")
W.combat = false
W.fire("PLAYER_REGEN_ENABLED")
W.tick(2)
intro = W.intro()
assert(intro and intro.shown, "after the fight")
W.click("Show a sample")
local tall = intro.height
W.fire("PLAYER_REGEN_DISABLED")
assert(not intro.shown and W.ns.db.tipsIntro == nil and W.ns.db.prefs.tips == "casual", "combat hides it, nothing stored")
W.fire("PLAYER_REGEN_ENABLED")
assert(intro.shown and intro.height == tall and W.text("Hide sample") and W.text(DUNGEON), "back once, still expanded")
W.fire("PLAYER_REGEN_DISABLED")
W.fire("PLAYER_REGEN_ENABLED")
assert(not intro.shown and W.ns.db.tipsIntro == nil, "only once")

---------------------------------------------------------------------------------------------------------------------
-- /gh tips onboard: any time out of combat, even when done; in combat a chat line.

W = new({ version = 4, guide = { done = true }, tipsIntro = { done = true } }, "1.2.0")
for _, file in ipairs({ "Track.lua", "Tips.lua" }) do assert(loadfile(here .. "/../" .. file))("GearHerald", W.ns) end
W.combat = true
W.slash("tips onboard")
assert(not W.intro() and W.said("Herald Tips setup opens out of combat."), "combat: the chat line")
W.combat = false
W.slash("tips onboard")
assert(W.intro() and W.intro().shown, "opens on demand")

for _, name in ipairs(SAVED) do _G[name] = saved[name] end
io.stdout:write("tipsintro_spec: all checks passed\n")
