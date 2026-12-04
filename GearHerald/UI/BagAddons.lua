-- Gear Herald upgrade arrows in other bag addons. Only their public hooks are used; our arrow is a child of their
-- button (Arrows.Mark, or a texture Baganator places), and nothing is written into their tables. Every call into them
-- is pcall'd. Set up on ADDON_LOADED (theirs) and PLAYER_LOGIN, once per addon.
--   Baganator  its upgrade plugin (search and categories) and a corner widget, top right by default; players move it in
--              Baganator's Icons settings. Callbacks answer true, false or nil (item loading; asked again on refresh).
--   Bagnon     each item button's Update, hooked as Bagnon.Item:Bind makes it, plus the ones made before. Only the
--              player's own (and guild) items: an alt's bags Bagnon shows are never marked.
--   AdiBags    its AceEvent message AdiBags_UpdateButton. Untested in game.
--   BagAddons.Upgrade(link)  the callback answer: Arrows.IsUpgrade, false while prefs.arrows is off or on an error.
--   BagAddons.Report()       "Baganator active, Bagnon absent, AdiBags (untested in game) registered" for /gh arrows.
local _, ns = ...
local BagAddons = {}
ns.BagAddons = BagAddons

local ID, LABEL = "gearherald", "Gear Herald"
local ADDONS = { "Baganator", "Bagnon", "AdiBags" }
-- [addon] = "registered" once hooked, "active" once it has asked about an item.
local state = {}
-- The Bagnon and AdiBags buttons marked so far, with their link reader, re-marked on every arrows refresh.
local buttons = setmetatable({}, { __mode = "k" })

local function try(label, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then ns.debug("bag addons %s: %s", label, tostring(err)) end
	return ok
end

function BagAddons.Upgrade(link)
	if not (ns.db and ns.db.prefs.arrows ~= false) then return false end

	local ok, up = pcall(ns.Arrows.IsUpgrade, link)
	if ok then return up end
	ns.debug("bag addons upgrade: %s", tostring(up))
	return false
end

local function mark(group, button, linkOf)
	buttons[button] = { group = group, linkOf = linkOf }
	state[group] = "active"
	ns.Arrows.Mark(group, button, linkOf(button))
end

---------------------------------------------------------------------------------------------------------------------
-- Baganator

local function baganator()
	local api = type(Baganator) == "table" and Baganator.API
	if type(api) == "table" and type(api.RegisterUpgradePlugin) == "function" then return api end
end

local function upgrade(link)
	state.Baganator = "active"
	return BagAddons.Upgrade(link)
end

-- Baganator asks the plugin again on its own bag updates; a full redraw is needed only when our verdicts change, so
-- looting never redraws every button.
local queued = false
local function redraw()
	if queued or not state.Baganator then return end

	queued = true
	C_Timer.After(0, function()
		queued = false
		local api = baganator()
		if api and type(api.RequestItemButtonsRefresh) == "function" then try("Baganator refresh", api.RequestItemButtonsRefresh) end
	end)
end

local function corner(arrow, details)
	local _, w, h = ns.Arrows.Place(nil, ns.db and ns.db.prefs.arrowSize)
	arrow:SetSize(w, h)
	return upgrade(type(details) == "table" and details.itemLink or nil)
end

local function cornerInit(button)
	local arrow = button:CreateTexture(nil, "OVERLAY")
	arrow:SetAtlas("bags-greenarrow")
	return arrow
end

local function hookBaganator(api)
	api.RegisterUpgradePlugin(LABEL, ID, upgrade)
	if type(api.RegisterCornerWidget) == "function" then api.RegisterCornerWidget(LABEL, ID, corner, cornerInit, { corner = "top_right", priority = 1 }) end
end

---------------------------------------------------------------------------------------------------------------------
-- Bagnon

local function bagnonLink(button)
	local owner = button.GetOwner and button:GetOwner()
	local mine = owner == nil or owner == Bagnon.player or owner == Bagnon.guild
	return mine and type(button.info) == "table" and button.info.hyperlink or nil
end

local hookedBagnon = setmetatable({}, { __mode = "k" })

local function bagnonUpdate(button) try("Bagnon", mark, "Bagnon", button, bagnonLink) end

local function attach(button)
	if type(button) ~= "table" or hookedBagnon[button] or type(button.Update) ~= "function" then return end

	hookedBagnon[button] = true
	hooksecurefunc(button, "Update", bagnonUpdate)
	if button.info then bagnonUpdate(button) end
end

local function bagnonItem()
	local item = type(Bagnon) == "table" and rawget(Bagnon, "Item")
	if type(item) == "table" and type(rawget(item, "Bind")) == "function" then return item end
end

local function hookBagnon(item)
	hooksecurefunc(item, "Bind", function(_, button) try("Bagnon bind", attach, button) end)
	-- Bagnon's class pools: [button] = true in use, [n] = button spare.
	for _, class in ipairs({ item, Bagnon.ContainerItem, Bagnon.VaultItem, Bagnon.GuildItem }) do
		local made = type(class) == "table" and rawget(class, "__frames")
		for k, v in pairs(type(made) == "table" and made or {}) do attach(type(k) == "table" and k or v) end
	end
end

---------------------------------------------------------------------------------------------------------------------
-- AdiBags

local function adiLink(button)
	if type(button.itemLink) == "string" then return button.itemLink end
	if button.bag and button.slot then return C_Container.GetContainerItemLink(button.bag, button.slot) end
end

local function adiBags()
	local ace = LibStub("AceAddon-3.0", true)
	if ace and ace:GetAddon("AdiBags", true) then return LibStub("AceEvent-3.0", true) end
end

local listener = {}

local function hookAdiBags(events)
	events.RegisterMessage(listener, "AdiBags_UpdateButton", function(_, button)
		if type(button) == "table" then try("AdiBags", mark, "AdiBags", button, adiLink) end
	end)
end

---------------------------------------------------------------------------------------------------------------------
-- Setup and refresh

-- find() errors or returns nil while the addon is not loaded.
local function hook(addon, find, install)
	if state[addon] then return end

	local ok, found = pcall(find)
	-- Bagnon's existing buttons may have made it active already.
	if ok and found and try(addon, install, found) then state[addon] = state[addon] or "registered" end
end

local function setup()
	hook("Baganator", baganator, hookBaganator)
	hook("Bagnon", bagnonItem, hookBagnon)
	hook("AdiBags", adiBags, hookAdiBags)
end

ns.On("PLAYER_LOGIN", setup)
ns.On("ADDON_LOADED", function(name)
	for _, addon in ipairs(ADDONS) do if name == addon then return setup() end end
end)

for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "EG_SPEC_CHANGED", "EG_ITEMS_LOADED", "EG_PREFS_CHANGED", "EG_BAGS_CHANGED" }) do ns.On(event, redraw) end

ns.Arrows.OnRefresh(function()
	for button, b in pairs(buttons) do
		if button:IsVisible() then try(b.group, ns.Arrows.Mark, b.group, button, b.linkOf(button)) end
	end
end)

function BagAddons.Report()
	local out = {}
	for _, addon in ipairs(ADDONS) do
		out[#out + 1] = addon .. (addon == "AdiBags" and " (untested in game) " or " ") .. (state[addon] or "absent")
	end
	return table.concat(out, ", ")
end
