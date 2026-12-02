-- Specs for the harvester: lua tools/harvest/spec.lua (repo root, Lua 5.4). Own minimal client stubs; no game, no data files.
local print = print
local here = arg[0]:match("^(.*)/[^/]*$") or "."
local root = here .. "/../.."
local Import = dofile(here .. "/../harvest-import.lua")
local Ids = dofile(here .. "/../harvest-ids.lua")

local function eq(a, b, msg) if a ~= b then error((msg or "") .. ": got " .. tostring(a) .. ", want " .. tostring(b), 2) end end
local function split(row)
	local out = {}
	for v in (row .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = v end
	return out
end

-- Importer --------------------------------------------------------------------------------------------------------

local blank, refused = string.rep("\t", 13), "0" .. string.rep("\t", 13)
local sv = [==[
GearHeraldDevDB = {
	["build"] = "1.60.1.70959",
	["at"] = "2026-11-20",
	["cursor"] = 5,
	["pending"] = {},
	["rows"] = {
		[20] = "1\tSword\t3\t20\t12\tINVTYPE_WEAPON\t2\t7\t1\t0\tITEM_MOD_STAMINA_SHORT=3\t21.5\t2.6\tEquip: x|Use: y",
		[3] = "0\t\t\t\t\t\t\t\t\t\t\t\t\t",
		[11] = "\t\t\t\t\t\t\t\t\t\t\t\t\t",
	},
}
]==]
local build, tsv, n = Import.convert(sv)
eq(build, "1.60.1.70959", "build")
eq(n, 3, "rows")
eq(tsv, "3\t" .. refused .. "\n11\t" .. blank .. "\n20\t" .. "1\tSword\t3\t20\t12\tINVTYPE_WEAPON\t2\t7\t1\t0\tITEM_MOD_STAMINA_SHORT=3\t21.5\t2.6\tEquip: x|Use: y\n", "tsv")
eq(select(2, Import.convert(sv)), tsv, "importer is deterministic")
assert(not pcall(Import.convert, (sv:gsub("12\\tINVTYPE", "INVTYPE"))), "a row with a missing field is rejected")
assert(not pcall(Import.convert, "GearHeraldDevDB = { rows = {} }"), "no build is rejected")

-- Id list ---------------------------------------------------------------------------------------------------------

local csv = "ID,ClassID,SubclassID,Material,InventoryType\n30,4,1,0,7\n10,2,7,0,13\n20,2,7,0,0\n40,4,0,0,18\n50,0,0,0,0\n60,4,6,0,14\n"
local ids = Ids.ids(csv)
eq(table.concat(ids, ","), "10,30,60", "equippable armor and weapons only, sorted")
eq(Ids.render(ids), Ids.render(Ids.ids(csv)), "ids render is deterministic")

-- Harvest.lua against a stub client ---------------------------------------------------------------------------------

local function session(opts)
	local W = { requests = {}, count = {}, loaded = opts.loaded or {}, timers = {}, now = opts.now or 1000, lines = {}, combat = false, auto = true }
	W.db = opts.db
	W.behave = opts.behave or function() return "ok" end
	W.log = opts.log or W.requests
	W.requests = W.log
	W.count = opts.count or {}

	DPS_TEMPLATE, SPEED = "(%s damage per second)", "Speed"
	ITEM_SPELL_TRIGGER_ONEQUIP, ITEM_SPELL_TRIGGER_ONUSE, ITEM_SPELL_TRIGGER_ONPROC = "Equip:", "Use:", "Chance on hit:"
	ITEM_SET_BONUS_GRAY, ITEM_SET_BONUS = "(%d) Set: %s", "Set: %s"
	issecretvalue = nil
	_G.print = function(msg) W.lines[#W.lines + 1] = tostring(msg) end
	function time() return math.floor(W.now) end
	function date() return "2026-11-20" end
	function GetBuildInfo() return "1.60.1", "70959" end
	function InCombatLockdown() return W.combat end
	function IsInInstance() return false end
	SlashCmdList = {}
	GearHeraldDevIds = opts.ids
	GearHeraldDevDB = opts.db

	C_Timer = { After = function(_, fn) W.timers[#W.timers + 1] = fn end }
	C_Item = {
		RequestLoadItemDataByID = function(id)
			W.log[#W.log + 1] = id
			W.count[id] = (W.count[id] or 0) + 1
			W.asked[id] = true
		end,
		IsItemDataCachedByID = function(id) return W.loaded[id] == true end,
		GetItemInfo = function(id)
			if not W.loaded[id] then return nil end
			return "Item" .. id, "link", 3, 20, 12, "Weapon", "Sword", 1, "INVTYPE_2HWEAPON", 1, 0, 2, 7, 1, 0, 0
		end,
		GetItemStats = function(link)
			local id = tonumber(link:match("item:(%d+)"))
			return { ITEM_MOD_STRENGTH_SHORT = id % 7 + 1, ITEM_MOD_STAMINA_SHORT = 3 }
		end,
	}
	C_TooltipInfo = { GetItemByID = function()
		return { lines = {
			{ leftText = "Two-Hand", rightText = "Speed 3.40" },
			{ leftText = "(55.3 damage per second)" },
			{ leftText = "|cff00ff00Equip: Increases attack power by 20.|r" },
			{ leftText = "Chance on hit: tab\tand|pipe" },
			{ leftText = "(2) Set: +10 Stamina" },
			{ leftText = "Plain text" },
		} }
	end }
	W.asked = opts.asked or {}

	local frame
	function CreateFrame() frame = { scripts = {}, RegisterEvent = function() end, SetScript = function(self, k, fn) self.scripts[k] = fn end } return frame end
	assert(loadfile(root .. "/GearHerald_Dev/Harvest.lua"))("GearHerald_Dev")
	function W.fire(event, ...) frame.scripts.OnEvent(frame, event, ...) end
	function W.slash(msg) SlashCmdList.EGDEV(msg) end
	W.fire("ADDON_LOADED", "GearHerald_Dev")
	W.db = GearHeraldDevDB

	-- The client answers every id it was asked for, once, per `behave`: ok / refused / silent.
	function W.deliver()
		for id in pairs(W.asked) do
			W.asked[id] = nil
			local what = W.behave(id)
			if what == "ok" then W.loaded[id] = true end
			if what ~= "silent" then W.fire("ITEM_DATA_LOAD_RESULT", id, what == "ok") end
		end
	end

	function W.tick(n)
		for _ = 1, n or 1 do
			W.now = W.now + 0.5
			local due = W.timers
			W.timers = {}
			for _, fn in ipairs(due) do fn() end
			if W.auto then W.deliver() end
		end
	end

	function W.outstanding()
		local n = 0
		for _ in pairs(W.db.pending) do n = n + 1 end
		return n
	end
	return W
end

local function range(from, to)
	local t = {}
	for i = from, to do t[#t + 1] = i end
	return t
end

-- Nothing is requested before `start`.
do
	local W = session({ ids = range(1001, 1050), db = nil })
	W.tick(10)
	eq(#W.requests, 0, "requests before start")
	eq(#W.timers, 0, "timers before start")
	W.slash("harvest status")
	eq(#W.requests, 0, "requests after status")
end

-- 50 ids: 3 refused, 2 never answered. Rows, cursor and fields.
do
	local refusedIds, silent = { [1005] = true, [1006] = true, [1007] = true }, { [1010] = true, [1011] = true }
	local W = session({ ids = range(1001, 1050), behave = function(id) return refusedIds[id] and "refused" or silent[id] and "silent" or "ok" end })
	W.slash("harvest start")
	eq(#W.requests, 20, "first batch at start")
	W.tick(1)
	eq(#W.requests, 40, "20 ids per tick, no more")
	W.tick(200)

	local ok, no, empty = 0, 0, 0
	for id = 1001, 1050 do
		local row = assert(W.db.rows[id], "row " .. id)
		eq(#split(row), 14, "fields of " .. id)
		if row == refused then no = no + 1 elseif row == blank then empty = empty + 1 else ok = ok + 1 end
		eq(W.count[id], silent[id] and 2 or 1, "requests of " .. id)
	end
	eq(ok, 45, "ok rows")
	eq(no, 3, "refused rows")
	eq(empty, 2, "blank rows (re-queued once, then blank)")
	eq(W.db.cursor, 51, "cursor is the next index, past the last id")
	eq(W.outstanding(), 0, "outstanding")
	assert(W.lines[#W.lines]:find("finished: 50 done, 45 ok, 3 refused, 2 blank", 1, true), "final progress line: " .. W.lines[#W.lines])

	local f = split(W.db.rows[1001])
	eq(f[1], "1")
	eq(f[2], "Item1001")
	eq(f[6], "INVTYPE_2HWEAPON")
	eq(f[11], "ITEM_MOD_STAMINA_SHORT=3;ITEM_MOD_STRENGTH_SHORT=" .. (1001 % 7 + 1), "stats sorted by key")
	eq(f[12], "55.3", "dps off the tooltip")
	eq(f[13], "3.4", "speed off the tooltip")
	eq(f[14], "Equip: Increases attack power by 20.|Chance on hit: tab and pipe|(2) Set: +10 Stamina", "green lines, colours and separators stripped")
end

-- Combat pause: nothing is sent while in combat, it resumes on its own.
do
	local W = session({ ids = range(1, 100) })
	W.slash("harvest start")
	W.tick(1)
	local sent = #W.requests
	W.combat = true
	W.tick(10)
	eq(#W.requests, sent, "no requests in combat")
	W.combat = false
	W.tick(1)
	assert(#W.requests > sent, "resumes after combat")
end

-- Back-pressure: with no answers it stops at 400 outstanding, and never goes over once answers trickle in.
do
	local W = session({ ids = range(1, 1000) })
	W.auto = false
	W.slash("harvest start")
	local peak = 0
	for _ = 1, 40 do
		W.tick(1)
		peak = math.max(peak, W.outstanding())
	end
	eq(#W.requests, 400, "stalls at 400 requests")
	eq(peak, 400, "peak outstanding")

	local rounds = 0
	while W.db.cursor <= 1000 or W.outstanding() > 0 do
		rounds = rounds + 1
		assert(rounds < 500, "run does not finish")
		W.deliver()
		W.tick(1)
		peak = math.max(peak, W.outstanding())
		assert(W.outstanding() <= 400, "over 400 outstanding")
	end
	eq(#W.requests, 1000, "every id requested once")
end

-- Reload mid-run: the saved cursor continues, nothing already saved or pending is requested again.
do
	local log, count, loaded = {}, {}, {}
	local first = session({ ids = range(1, 100), log = log, count = count, loaded = loaded })
	first.slash("harvest start")
	first.tick(3)
	local savedRows = 0
	for _ in pairs(first.db.rows) do savedRows = savedRows + 1 end
	assert(savedRows > 0 and savedRows < 100, "partial run before the reload")
	first.slash("harvest stop")

	-- SavedVariables round trip: a copy, not the same tables.
	local copy = { build = first.db.build, at = first.db.at, cursor = first.db.cursor, rows = {}, pending = {} }
	for id, row in pairs(first.db.rows) do copy.rows[id] = row end
	for id, at in pairs(first.db.pending) do copy.pending[id] = at end

	local second = session({ ids = range(1, 100), db = copy, log = log, count = count, loaded = loaded })
	eq(second.db.cursor, copy.cursor, "cursor survives")
	second.slash("harvest start")
	second.tick(60)

	for id = 1, 100 do
		assert(second.db.rows[id], "row " .. id)
		eq(count[id], 1, "requests of " .. id)
	end
	eq(#log, 100, "total requests")
end

-- Ids already in rows are skipped even when the cursor is behind them.
do
	local rows = {}
	for id = 1, 10 do rows[id] = "1" .. string.rep("\t", 13) end
	local W = session({ ids = range(1, 20), db = { build = "1.60.1.70959", rows = rows, pending = {}, cursor = 1 } })
	W.slash("harvest start")
	W.tick(3)
	eq(#W.requests, 10, "only the missing ids")
	eq(W.requests[1], 11, "first missing id")
end

-- A build change blocks `start` until reset.
do
	local W = session({ ids = range(1, 10), db = { build = "1.59.0.1", rows = {}, pending = {}, cursor = 1 } })
	W.slash("harvest start")
	W.tick(3)
	eq(#W.requests, 0, "no requests on another build")
	W.slash("harvest reset")
	W.slash("harvest start")
	W.tick(3)
	eq(#W.requests, 10, "runs after reset")
end

print("harvest spec: ok")
