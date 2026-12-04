-- Upgrade arrows in Baganator, Bagnon and AdiBags (UI/BagAddons.lua), with fake addons: lua tests/bagaddons_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."

local W = dofile(here .. "/wow.lua")(here .. "/..", { class = "WARRIOR", level = 30 })
local ns = W.ns
-- Frames: any capitalised method is a no-op returning the frame; size and the fields we set are kept.
local made = {}
local function frame()
	local f
	f = setmetatable({}, { __index = function(_, k) if k:match("^%u") then return function() return f end end end })
	function f.SetSize(_, w, h) f.w, f.h = w, h end
	function f.CreateTexture() return frame() end
	function f.SetScript(_, name, fn) f[name] = fn end
	made[#made + 1] = f
	return f
end
function CreateFrame() return frame() end
-- hooksecurefunc on a table: the original runs, then the hook.
function hooksecurefunc(t, method, fn)
	if type(t) ~= "table" then return end
	local orig = t[method]
	t[method] = function(...)
		orig(...)
		fn(...)
	end
end
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function nextFrame()
	local run = timers
	timers = {}
	for _, fn in ipairs(run) do fn() end
end

W.login()
for _, file in ipairs({ "UI/Arrows.lua", "UI/BagAddons.lua" }) do assert(loadfile(here .. "/../" .. file))("GearHerald", ns) end
local B = ns.BagAddons

-- Verdicts: "item:up" an upgrade, "item:side" not, "item:loading" not cached yet.
C_Item.GetItemInfo = function(link) if link ~= "item:loading" then return "Name", link end end
ns.Score.ForLink = function(link) return { canUse = true, upgrade = link == "item:up", gain = 12 } end

-- None loaded: setup at login and on their ADDON_LOADED finds nothing and never errors.
W.fire("PLAYER_LOGIN")
for _, name in ipairs({ "Baganator", "Bagnon", "AdiBags" }) do W.fire("ADDON_LOADED", name) end
assert(B.Report() == "Baganator absent, Bagnon absent, AdiBags (untested in game) absent", B.Report())
assert(not W.said("error"), "nothing reported")

-- An overlay of ours on a button, or nil.
local function overlayOn(button)
	for _, f in ipairs(made) do if f.button == button then return f end end
end
local function button(link, owner)
	local b = { info = { hyperlink = link }, IsVisible = function() return true end, GetFrameLevel = function() return 3 end }
	function b.Update() end
	function b.GetOwner() return owner end
	return b
end

-- Fakes, each registering once however often login and ADDON_LOADED fire.
local calls = { plugin = 0, corner = 0, refresh = 0, message = 0 }
local plugin, cornerUpdate, cornerInit, cornerAt, onButton
Baganator = { API = {
	RegisterUpgradePlugin = function(label, id, fn)
		calls.plugin, plugin = calls.plugin + 1, fn
		assert(label == "Gear Herald" and id == "gearherald")
	end,
	RegisterCornerWidget = function(_, _, update, init, at) calls.corner, cornerUpdate, cornerInit, cornerAt = calls.corner + 1, update, init, at end,
	RequestItemButtonsRefresh = function() calls.refresh = calls.refresh + 1 end,
} }
local player, alt = {}, {}
local existing, altButton = button("item:up", player), button("item:up", alt)
Bagnon = { player = player, Item = { Bind = function() end, __frames = { [existing] = true, altButton } } }
local listener
local aceEvent = { RegisterMessage = function(self, msg, fn)
	calls.message, listener, onButton = calls.message + 1, self, fn
	assert(msg == "AdiBags_UpdateButton")
end }
local libs = { ["AceAddon-3.0"] = { GetAddon = function(_, name) return name == "AdiBags" and {} or nil end }, ["AceEvent-3.0"] = aceEvent }
LibStub = setmetatable({}, { __call = function(_, name) return libs[name] end })

W.fire("ADDON_LOADED", "Baganator")
W.fire("ADDON_LOADED", "Bagnon")
W.fire("ADDON_LOADED", "AdiBags")
W.fire("PLAYER_LOGIN")
W.fire("ADDON_LOADED", "Baganator")
assert(calls.plugin == 1 and calls.corner == 1 and calls.message == 1, "registered once each")
assert(cornerAt.corner == "top_right" and cornerAt.priority == 1 and listener ~= aceEvent, "Baganator's top right; AdiBags on a table of ours")
assert(B.Report() == "Baganator registered, Bagnon active, AdiBags (untested in game) registered", B.Report())

-- Baganator: the plugin and the corner widget answer true, false, or nil while the item loads; arrows off is false.
assert(plugin("item:up") == true and plugin("item:side") == false and plugin("item:loading") == nil)
local arrow = cornerInit(frame())
assert(cornerUpdate(arrow, { itemLink = "item:up" }) == true and arrow.w == 20 and arrow.h == 22, "normal size")
ns.db.prefs.arrowSize = "small"
assert(cornerUpdate(arrow, { itemLink = "item:side" }) == false and arrow.w == 14, "the size follows the setting")
assert(cornerUpdate(arrow, {}) == false and cornerUpdate(arrow, nil) == false, "no link")
ns.db.prefs.arrowSize = "normal"
ns.db.prefs.arrows = false
assert(plugin("item:up") == false and plugin("item:loading") == false, "arrows off")
-- A refresh asks Baganator to redraw once a frame, however many refreshes come in it.
ns.Fire("EG_PREFS_CHANGED")
ns.Fire("EG_PREFS_CHANGED")
assert(calls.refresh == 0)
nextFrame()
assert(calls.refresh == 1, "one redraw per frame")
-- Looting is not a verdict change: Baganator re-asks the plugin on its own bag updates, so no full redraw.
ns.Fire("BAG_UPDATE_DELAYED")
nextFrame()
assert(calls.refresh == 1, "no redraw on a bag update")
ns.db.prefs.arrows = nil
ns.Fire("EG_PREFS_CHANGED")
made[1].OnUpdate(made[1], 0.1)
nextFrame()
assert(calls.refresh == 2, "the refresh after arrows came back on")

-- Bagnon: buttons made before the hook are marked; an alt's never; later ones through Bind, then on their own Update.
assert(overlayOn(existing).want == true, "an existing button with an upgrade")
assert(not (overlayOn(altButton) and overlayOn(altButton).want), "an alt's button is not marked")
local later = button("item:side", player)
Bagnon.Item.Bind(Bagnon.Item, later)
assert(not (overlayOn(later) and overlayOn(later).want), "not an upgrade")
later.info.hyperlink = "item:up"
later:Update()
assert(overlayOn(later).want == true, "marked on its Update")
local unowned = button("item:up", nil)
Bagnon.Item.Bind(Bagnon.Item, unowned)
assert(overlayOn(unowned).want == true, "no owner reads as the player")
-- Arrows off hides them, on again marks them again (the arrows refresh reaches Bagnon's buttons).
ns.db.prefs.arrows = false
ns.Fire("EG_PREFS_CHANGED")
assert(overlayOn(later).want == false, "arrows off")
ns.db.prefs.arrows = nil
made[1].OnUpdate(made[1], 0.1)
assert(overlayOn(later).want == true, "redrawn after the refresh")

-- AdiBags: its message with the button; the link, else the bag and slot.
local adi = { itemLink = "item:up", GetFrameLevel = function() return 3 end }
onButton("AdiBags_UpdateButton", adi)
assert(overlayOn(adi).want == true)
local slotOnly = { bag = 1, slot = 4, GetFrameLevel = function() return 3 end }
C_Container.GetContainerItemLink = function(bag, slot) return bag == 1 and slot == 4 and "item:up" or nil end
onButton("AdiBags_UpdateButton", slotOnly)
assert(overlayOn(slotOnly).want == true, "the container link")
onButton("AdiBags_UpdateButton", nil)
assert(B.Report() == "Baganator active, Bagnon active, AdiBags (untested in game) active", B.Report())

-- A broken addon API: the error stays in the debug log, nothing is registered, and the rest still sets up.
local W2 = dofile(here .. "/wow.lua")(here .. "/..", { class = "WARRIOR", level = 30 })
W2.login()
CreateFrame = frame
for _, file in ipairs({ "UI/Arrows.lua", "UI/BagAddons.lua" }) do assert(loadfile(here .. "/../" .. file))("GearHerald", W2.ns) end
Baganator = { API = { RegisterUpgradePlugin = function() error("boom") end } }
Bagnon, LibStub = nil, function() error("no libs") end
W2.fire("PLAYER_LOGIN")
assert(W2.ns.BagAddons.Report() == "Baganator absent, Bagnon absent, AdiBags (untested in game) absent", W2.ns.BagAddons.Report())

io.stdout:write("bagaddons_spec: all checks passed\n")
