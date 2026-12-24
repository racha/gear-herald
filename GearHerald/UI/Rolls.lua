-- Gear Herald Need/Greed advice on Blizzard's group loot roll frames (GroupLootFrame1..4): one line above the item name,
-- "Need · +14%", "Need · New", "Need · +31% at 27", "Greed" or "Greed · not for you", from the same verdict as the tooltip. A FontString on a
-- child frame of ours (no mouse), so it draws and hides with the roll frame; no Blizzard frame property is changed. Refreshed
-- from hooksecurefunc hooks (each body in pcall) and our events. The addon never rolls and calls no roll API but the three
-- read-only getters.
--   Rolls.Advice(v, o)                 pure: { text, color (a global colour name) } for a Score.ForLink verdict, or nil for no
--                                      verdict or a non-gear item (reason "slot"). o = { canNeed, ignored, level, ahead? }. Needs
--                                      canNeed and an upgrade (or an empty slot) to say Need, whatever its source settings
--                                      (Arrows.Counts); one wearable soon (Arrows.Later) says at which level. An ignored item
--                                      always reads "Greed".
--   Rolls.Update(frame)                shows, refreshes or hides the label of one roll frame.
--   Rolls.Install()                    installs the hooks (at PLAYER_LOGIN, when the Blizzard UI has loaded).
--   prefs.rollAdvice                   false hides every label; nil reads as on.
local _, ns = ...
local Rolls = {}
ns.Rolls = Rolls

local FRAMES = 4
local GREEN, GREY = "GREEN_FONT_COLOR", "GRAY_FONT_COLOR"

local function whole(n) return math.floor(n + 0.5) end

function Rolls.Advice(v, o)
	if not v or v.reason == "slot" then return nil end
	if o.ignored then return { text = "Greed", color = GREY } end

	local later = o.canNeed and ns.Arrows.Later(v, o.level, o.ahead)
	if not (v.canUse or later) then return { text = "Greed · not for you", color = GREY } end
	if not (o.canNeed and ns.Arrows.Counts(v)) then return { text = "Greed", color = GREY } end

	return { text = "Need · " .. (v.empty and "New" or "+" .. whole(v.gain or 0) .. "%") .. (later and " at " .. later or ""), color = GREEN }
end

local function on() return ns.db ~= nil and ns.db.prefs.rollAdvice ~= false end

---------------------------------------------------------------------------------------------------------------------
-- Labels

local labels = {}

local function label(frame)
	local o = labels[frame]
	if o then return o end

	o = CreateFrame("Frame", nil, frame)
	o:EnableMouse(false)
	o:SetAllPoints(frame)
	o.text = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	o.text:SetPoint("BOTTOMLEFT", frame.Name, "TOPLEFT", 0, 1)
	o.text:SetJustifyH("LEFT")
	labels[frame] = o
	return o
end

local function hide(frame)
	local o = labels[frame]
	if o then o:Hide() end
end

local function itemID(link) return tonumber(link:match("item:(%d+)")) end

function Rolls.Update(frame)
	if not (on() and frame and frame.Name and frame:IsShown()) then return hide(frame) end

	local rollID = frame.rollID
	if type(rollID) ~= "number" or ns.Secret(rollID) then return hide(frame) end

	local link = GetLootRollItemLink(rollID)
	local _, name, _, _, _, canNeed = GetLootRollItemInfo(rollID)
	if type(link) ~= "string" or ns.Secret(link) or not name or ns.Secret(canNeed) then return hide(frame) end

	local id, level = itemID(link), UnitLevel("player")
	if ns.Secret(level) then level = nil end
	local advice = Rolls.Advice(ns.Score.ForLink(link), { canNeed = canNeed, ignored = id ~= nil and ns.Suggest.Ignored()[id] == true, level = level, ahead = ns.db.prefs.ahead })
	if not advice then return hide(frame) end

	local o = label(frame)
	local above = frame:GetFrameLevel() + 5
	if o:GetFrameLevel() ~= above then o:SetFrameLevel(above) end
	o.text:SetText(advice.text)
	o.text:SetTextColor(_G[advice.color]:GetRGB())
	o:Show()
end

local function updateAll()
	for i = 1, FRAMES do
		local frame = _G["GroupLootFrame" .. i]
		if frame then
			local ok, err = pcall(Rolls.Update, frame)
			if not ok then ns.debug("rolls update: %s", tostring(err)) end
		end
	end
end

---------------------------------------------------------------------------------------------------------------------
-- Hooks

local mine = {}

function Rolls.Install()
	for i = 1, FRAMES do
		local frame = _G["GroupLootFrame" .. i]
		if frame then mine[frame] = true end
	end

	for _, name in ipairs({ "GroupLootFrame_OnShow", "GroupLootFrame_SetupItemDisplay", "GroupLootFrame_OnHide" }) do
		if type(_G[name]) == "function" then
			hooksecurefunc(name, function(frame)
				if not mine[frame] then return end

				local ok, err = pcall(Rolls.Update, frame)
				if not ok then ns.debug("rolls %s: %s", name, tostring(err)) end
			end)
		else
			ns.debug("rolls: no %s", name)
		end
	end
end

ns.On("PLAYER_LOGIN", Rolls.Install)
-- Blizzard assigns rollID in its own START_LOOT_ROLL handling; the hooks cover the show, this covers a frame already up.
for _, event in ipairs({ "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "EG_PREFS_CHANGED", "EG_SPEC_CHANGED", "EG_ITEMS_LOADED", "PLAYER_EQUIPMENT_CHANGED" }) do ns.On(event, updateAll) end
