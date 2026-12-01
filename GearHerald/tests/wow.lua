-- WoW stubs for the engine specs. Not a spec itself.
-- local W = dofile(here .. "/wow.lua")(here .. "/..", { db = ..., items = ..., zones = ..., class = "WARRIOR", level = 20,
--   skillInfo?, reputation?, questLog?, item?, timer? })   the last five replace C_SkillInfo … C_Timer.
return function(dir, opts)
	opts = opts or {}
	local W = { lines = {}, frames = {}, class = opts.class or "WARRIOR", level = opts.level or 20, points = opts.points or { 0, 0, 0 } }

	function print(msg) W.lines[#W.lines + 1] = tostring(msg) end
	function date() return "12:00:00 " end
	function GetBuildInfo() return "1.60.1", "70959", "", 16001 end
	function UnitClass() return W.class, W.class end
	function UnitLevel() return W.level end
	function UnitName() return "Ann" end
	function UnitFactionGroup() return "Alliance" end
	function GetNormalizedRealmName() return "Realm" end
	function GetMoney() return 10000 end
	function GetInventoryItemLink() return nil end
	issecretvalue = nil
	SlashCmdList = {}
	-- One class tree, Forever style: the three classic trees side by side on posX (1020..10880, like Paladin tree 1100),
	-- two nodes per tree; W.points[tab] sits on the tree's first node. W.traits = false drops the API.
	W.traits = opts.traits ~= false
	local X = { 1020, 3000, 4500, 6800, 8000, 10880 }
	C_ClassTalents = { GetActiveConfigID = function() return W.traits and 7 or nil end }
	C_Traits = {
		GetConfigInfo = function() return { treeIDs = { 1100 } } end,
		GetTreeNodes = function() return { 1, 2, 3, 4, 5, 6 } end,
		GetNodeInfo = function(_, id) return { posX = X[id], ranksPurchased = id % 2 == 1 and W.points[(id + 1) / 2] or 0 } end,
	}
	C_Container = { GetContainerNumSlots = function() return 0 end, GetContainerItemLink = function() return nil end }
	C_Map = { GetBestMapForUnit = function() return opts.zone end }
	-- Client lookups for Suggest.Context and the warm-up queue; each replaceable through opts. C_Timer runs at once.
	C_SkillInfo = opts.skillInfo or { GetNumSkillLines = function() return 0 end, GetSkillLineInfoByID = function() end }
	C_Reputation = opts.reputation or { GetFactionDataByID = function() return nil end }
	C_QuestLog = opts.questLog or { IsQuestFlaggedCompleted = function() return false end, IsOnQuest = function() return false end }
	C_Item = opts.item or { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
	C_Timer = opts.timer or { After = function(_, fn) fn() end }

	function CreateFrame()
		local f = { events = {}, scripts = {} }
		function f:RegisterEvent(e) self.events[e] = true end
		function f:SetScript(name, fn) self.scripts[name] = fn end
		W.frames[#W.frames + 1] = f
		return f
	end

	GearHeraldDB = opts.db
	W.ns = { Items = opts.items or {}, Zones = opts.zones or {} }
	-- Opt-in: the real effect table is keyed by real item ids, which spec fixtures reuse with made-up stats.
	if opts.effects then assert(loadfile(dir .. "/Data/Effects.lua"))("GearHerald", W.ns) end
	for _, file in ipairs({ "Core.lua", "Data/WeightsLeveling.lua", "Weights.lua", "Spec.lua", "Score.lua", "Effort.lua", "Suggest.lua", "Debug.lua" }) do
		assert(loadfile(dir .. "/" .. file))("GearHerald", W.ns)
	end

	function W.fire(event, ...)
		for _, f in ipairs(W.frames) do
			if f.events[event] then f.scripts.OnEvent(f, event, ...) end
		end
	end

	function W.login()
		W.fire("ADDON_LOADED", "GearHerald")
		W.fire("PLAYER_LOGIN")
	end

	-- Bound now: a later instance replaces these globals.
	W.slash, W.compartment = SlashCmdList.GEARHERALD, GearHerald_OnCompartmentClick

	function W.said(pattern)
		for _, line in ipairs(W.lines) do if line:find(pattern) then return true end end
		return false
	end

	return W
end
