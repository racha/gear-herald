-- The pad engine (UI/Pad.lua), the pure parts: spatial pick, press routing, and Push with the Gamepad UI off:
-- lua GearHerald/tests/pad_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."

local W = dofile(here .. "/wow.lua")(here .. "/..", {})
local combat, style = false, "0"
function InCombatLockdown() return combat end
function GetCVar(name) return name == "InputDeviceInterfaceStyle" and style or nil end
InputUtil = nil
assert(loadfile(here .. "/../UI/Pad.lua"))("GearHerald", W.ns)
local Pad = W.ns.Pad

---------------------------------------------------------------------------------------------------------------------
-- Pick: a 3 x 3 grid, 100 apart across, 50 apart down (y up), cells 80 x 40.

local grid = {}
for row = 0, 2 do
	for col = 0, 2 do grid[#grid + 1] = { x = col * 100, y = -row * 50, w = 80, h = 40 } end
end
local centre = grid[5]
local others = {}
for i, c in ipairs(grid) do if i ~= 5 then others[#others + 1] = c end end
local function at(i) return others[i] end
assert(at(Pad.Pick(centre, others, 0, 1)) == grid[2], "up")
assert(at(Pad.Pick(centre, others, 0, -1)) == grid[8], "down")
assert(at(Pad.Pick(centre, others, -1, 0)) == grid[4], "left")
assert(at(Pad.Pick(centre, others, 1, 0)) == grid[6], "right")

-- Nothing in that direction.
assert(Pad.Pick(grid[1], { grid[2], grid[4], grid[5] }, 0, 1) == nil, "top row, up")
assert(Pad.Pick(grid[1], { grid[2], grid[4], grid[5] }, -1, 0) == nil, "left column, left")
assert(Pad.Pick(grid[1], {}, 1, 0) == nil, "no candidates")

-- Row band: a far cell on the same row beats a near one on the next row.
local from = { x = 0, y = 0, w = 80, h = 40 }
local far, near = { x = 300, y = 0, w = 80, h = 40 }, { x = 50, y = -45, w = 80, h = 40 }
assert(Pad.Pick(from, { near, far }, 1, 0) == 2, "row band keeps left/right on the row")
assert(Pad.Pick(from, { near }, 1, 0) == 1, "off the band only when nothing is level")

-- noSide: skipped for left/right, still reached with up/down.
local side = { x = 100, y = 0, w = 80, h = 40, noSide = true }
assert(Pad.Pick(from, { side }, 1, 0) == nil, "noSide skipped for right")
assert(Pad.Pick(from, { side, far }, 1, 0) == 2, "noSide skipped, the next one picked")
assert(Pad.Pick({ x = 100, y = 50, w = 80, h = 40 }, { side }, 0, -1) == 1, "noSide reached with down")

---------------------------------------------------------------------------------------------------------------------
-- Route

local node = { region = {} }
local layer = { focus = node, keys = {}, nodes = function() return { node } end }
assert(Pad.Route(layer, "PAD1", true) == "pass", "paused")
assert(Pad.Route({ keys = {} }, "PADDDOWN", false) == "pass", "no nodes: the D-pad passes")
combat = true
assert(Pad.Route(layer, "PAD1", false) == "pass", "combat")
combat = false
assert(Pad.Route(layer, "PAD2", false) == "pass", "B with no handler")
layer.keys.PAD2 = function() return true end
assert(Pad.Route(layer, "PAD2", false) == "key", "B with a handler")
assert(Pad.Route(layer, "PAD1", false) == "select", "A on a node")
assert(Pad.Route({ keys = {} }, "PAD1", false) == "pass", "A with no node")
for _, key in ipairs({ "PADDUP", "PADDDOWN", "PADDLEFT", "PADDRIGHT" }) do assert(Pad.Route(layer, key, false) == "move", key) end
node.onDir = function() return true end
assert(Pad.Route(layer, "PADDLEFT", false) == "dir", "onDir takes left")
assert(Pad.Route(layer, "PADDRIGHT", false) == "dir", "onDir takes right")
assert(Pad.Route(layer, "PADDUP", false) == "move", "onDir leaves up")
for _, key in ipairs({ "PADLSHOULDER", "PADRSHOULDER", "PADLTRIGGER", "PADRTRIGGER" }) do assert(Pad.Route(layer, key, false) == "pass", key) end
-- The character page's L1/R1 reach keys like any button (its handler returning false still passes the press on).
layer.keys.PADLSHOULDER, layer.keys.PADRSHOULDER = function() end, function() return false end
assert(Pad.Route(layer, "PADLSHOULDER", false) == "key" and Pad.Route(layer, "PADRSHOULDER", false) == "key", "shoulders with a handler")
assert(Pad.Route(nil, "PAD1", false) == "pass", "no layer")

---------------------------------------------------------------------------------------------------------------------
-- Away: Blizzard's focus on another panel (the bags) hands every press back; a modal layer takes the native panel below it.
local char, bags = {}, {}
local function nav(active) return { GetActiveFrame = function() return active end } end
assert(Pad.Away({ { native = char } }, nav(bags)), "bags focused: away")
assert(not Pad.Away({ { native = char } }, nav(char)), "own panel focused")
assert(not Pad.Away({ { native = char } }, nav(nil)), "no panel focused")
assert(Pad.Away({ { native = char }, { modal = true } }, nav(bags)), "a modal layer inherits the native panel")
assert(not Pad.Away({ {} }, nav(bags)) and not Pad.Away({ { native = char } }, nil), "no native panel or no SmartNavigation: never away")

-- On and Push with the Gamepad UI off

assert(Pad.On() == false)
Pad.Push({ owner = {}, nodes = function() return {} end })
assert(Pad.Top() == nil, "Push is a no-op with the Gamepad UI off")
style = "1"
assert(Pad.On() == true, "CVar fallback")
InputUtil = { IsGamepadUIEnabled = function() return false end }
assert(Pad.On() == false, "InputUtil wins over the CVar")
InputUtil = nil

---------------------------------------------------------------------------------------------------------------------
-- Presses on fake frames: a through layer (the tour's callout on a page step) hands what it would pass to the layer
-- below; what it takes stays its own.
local savedFrame, savedParent = CreateFrame, UIParent
local frames = {}
local function frame()
	local f
	f = setmetatable({ scripts = {}, shown = false }, { __index = function(_, k)
		if not k:match("^%u") then return nil end
		if k == "GetFontString" then return frame end
		if k:match("^Get") then return function() return 10 end end
		if k:match("^Is") then return function() return false end end
		return function() end
	end })
	function f.SetScript(_, name, fn) f.scripts[name] = fn end
	function f.Show() f.shown = true end
	function f.Hide() f.shown = false end
	function f.IsShown() return f.shown end
	function f.CreateTexture() return frame() end
	function f.CreateFontString() return frame() end
	function f.CreateAnimationGroup() return frame() end
	function f.CreateAnimation() return frame() end
	frames[#frames + 1] = f
	return f
end
CreateFrame, UIParent = frame, frame()
style = "1"
local pressed = {}
local tabLayer = { owner = frame(), keys = { PADRSHOULDER = function() pressed[#pressed + 1] = "R1" end } }
local callout = { owner = frame(), modal = true, through = true, keys = { PAD2 = function() pressed[#pressed + 1] = "B" return true end } }
Pad.Push(tabLayer)
Pad.Push(callout)
assert(Pad.Top() == callout)
local catcher
for _, f in ipairs(frames) do if f.scripts.OnGamePadButtonDown then catcher = f end end
local down = catcher.scripts.OnGamePadButtonDown
assert(down(catcher, "PADRSHOULDER") == false and pressed[1] == "R1", "R1 reaches the tab layer")
assert(down(catcher, "PAD2") == false and pressed[2] == "B", "B stays the callout's")
callout.through = nil
assert(down(catcher, "PADRSHOULDER") == true and #pressed == 2, "not through: R1 passes to the game")
Pad.Pop(callout)
Pad.Pop(tabLayer)

-- Turning the Gamepad UI on or off tells the pages (EG_PAD_CHANGED); other CVars do not.
local changed = 0
W.ns.On("EG_PAD_CHANGED", function() changed = changed + 1 end)
W.fire("CVAR_UPDATE", "gamePadEnable")
assert(changed == 0)
W.fire("CVAR_UPDATE", "InputDeviceInterfaceStyle")
assert(changed == 1, "EG_PAD_CHANGED on the Gamepad UI CVar")

-- The AH Upgrades page open while the Gamepad UI was off gets its layer when it is turned on, and loses it when turned off.
local STUBS = {
	"AuctionHouseFrame", "SOUNDKIT", "PlaySound", "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab", "CreateScrollBoxListLinearView",
	"ScrollUtil", "NineSliceUtil", "hooksecurefunc", "GameTooltip", "C_AuctionHouse",
}
local stubbed = {}
for _, name in ipairs(STUBS) do stubbed[name] = _G[name] end
W.ns.AH = { SLOTS = {}, Scanning = function() return false end, LastScan = function() return nil end, Rows = function() return {} end, Sort = function(rows) return rows end }
AuctionHouseFrame, SOUNDKIT, GameTooltip = frame(), {}, frame()
AuctionHouseFrame.Tabs = {}
function AuctionHouseFrame.IsShown() return true end
PlaySound, PanelTemplates_SelectTab, PanelTemplates_DeselectTab, hooksecurefunc = function() end, function() end, function() end, function() end
CreateScrollBoxListLinearView, ScrollUtil, NineSliceUtil, C_AuctionHouse = frame, frame(), frame(), {}
style = "0"
assert(loadfile(here .. "/../UI/AHTab.lua"))("GearHerald", W.ns)
W.fire("AUCTION_HOUSE_SHOW")
local ahPage
for _, f in ipairs(frames) do if f.scan and f.box then ahPage = f end end
assert(ahPage, "AH page built")
ahPage:Show()
assert(Pad.Top() == nil, "Gamepad UI off: no layer")
style = "1"
W.fire("CVAR_UPDATE", "InputDeviceInterfaceStyle")
assert(Pad.Top() and Pad.Top().owner == ahPage, "turned on: the page layer")
style = "0"
W.fire("CVAR_UPDATE", "InputDeviceInterfaceStyle")
assert(Pad.Top() == nil, "turned off: the layer goes")
for _, name in ipairs(STUBS) do _G[name] = stubbed[name] end
CreateFrame, UIParent, style = savedFrame, savedParent, "0"
