-- Gear Herald core: namespace, events and messages, chat log, debug ring, SavedVariables (defaults, migrations, repair),
-- slash commands and the combat-start message. Nothing here touches a Blizzard frame.
--
--   ns.db                    GearHeraldDB, ready from ADDON_LOADED on (EG_READY fires then).
--   ns.On(event, fn)         fn(...) on a WoW event or an internal message (any name starting EG_). EG_READY registered
--                            after the db is ready runs fn at once.
--   ns.Fire(msg, ...)        sends an internal message; one listener's error never stops the others.
--   ns.log(msg)              one chat line, prefixed "Gear Herald:".
--   ns.debug(fmt, ...)       appends to the debug ring while /gh debug is on; saved to db.debugLog only then.
--   ns.Secret(v)             true when v is a secret value (never test or compare one).
--   ns.Ago(seconds)          "5 min ago" (at least 1), "3 h ago" under two days, else "4 days ago".
--   ns.Char()                this character's store { spec = "auto"|specKey, alerted = { [slotID] = level },
--                            collapsed = { [slotID 1..18] = true } (character page slot groups),
--                            tracked = { { id, slot, src = "t:id", added = time, gain?, spec } } (the "Get Item" list: Track.lua,
--                            oldest first; each spec keeps its own), ignored = { [itemID] = true } (hidden from suggestions),
--                            bank = { item link strings } (the gear the character bank held when it was last open: Suggest.lua,
--                            at most 200), weights = { use = { [specKey] = "default" | a db.profiles name } } (Weights.lua
--                            ns.StatWeights; a spec without an entry uses Default), offspec = "none" | a Spec.List key (the
--                            off-spec tooltip line, OffSpec.lua), offspecSet = "auto" | "owned" | an Equipment Manager set id,
--                            tips = { state = { [key] = "told" | "seen" | "gone" }, last?, level?, deaths?, deathAt?,
--                            collapsed? = { [group id] = true } (UI/Tips.lua) } (Tips.lua) }.
--   ns.DEFAULT_WEIGHTS       the base table Default scores with ("leveling").
--   ns.ProfileName(name, reserve?)  name trimmed and cut to 32 characters (less reserve, for a suffix), nil when empty; a
--                            valid db.profiles key is its own result.
--   ns.DEFAULT_PREFS         the prefs a fresh install gets; the repair pass puts back any missing or damaged one.
--   ns.SOURCES               the source kinds a preference exists for.
--   EG_PREFS_CHANGED         fired by whoever writes ns.db.prefs, and when a needed reputation standing (Suggest.lua) or a late
--                            level (below) moved; the engine's caches clear and the open page refreshes on it.
--   ns.OnBlocked(ev, addon, func)  the one ADDON_ACTION_BLOCKED/FORBIDDEN reporter.
--   ns.commands.<name>(args, rest) /gh <name>; rest is the raw text after the name (item links keep their spaces).
--                            /gh alone fires EG_TOGGLE_WINDOW, as does GearHerald_OnCompartmentClick.
--   EG_COMBAT_START          fired synchronously on PLAYER_REGEN_DISABLED, before the lockdown, so windows can close.
--
-- db = { version, debug = bool, debugLog = { lines }, prefs = { src = { [kind] = "prefer"|"normal"|"avoid"|"never" },
--   maxEffort = 1..5, onlyZone, alertZone, solo, tooltip = bool, behind = 1..59, perSlot = 1..10, ahead = 0..5,
--   ahAuto = bool (AH.lua scans when the Auction House opens), arrows = bool, rollAdvice = bool (Need/Greed line on loot rolls),
--   slotBehind = bool (levels-behind marks on the Character window slots), arrowCorner = "TOPLEFT"|"TOPRIGHT"|"BOTTOMLEFT",
--   arrowSize = "normal"|"small" (UI/Arrows.lua), tips = "off"|"casual"|"detailed", tipReplace = 10..50 (% better that ends "good until"), tipNow, tipDungeon, tipQuest, tipBuy (tip kinds),
--   tipOnLevel, tipOnZone, tipOnDeath, tipOnLeave, tipOutgrown (tip triggers) = bool (Tips.lua) },
--   profiles = { [name] = { stats = { [stat] = 0..20 } } } (account-wide custom stat weights, Weights.lua),
--   chars = { ["Name-Realm"] = ... },
--   ah = AH.lua's own table, lastTest = Debug.lua's last command output, news = WhatsNew.lua's { seen, never },
--   guide = UI/Guide.lua's { done }, tipsIntro = UI/TipsIntro.lua's { done } }. Other keys are dropped by the repair pass.
local addonName, ns = ...

local VERSION, DEBUG_CAP = 4, 500
local PREFIX = "|cff33ff99Gear Herald:|r "

ns.commands = {}

local handlers, NONE, errorTold = {}, {}, {}
local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(_, event, ...) ns.Fire(event, ...) end)

function ns.Secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end

-- True on the mouse stroke a SecureActionButton acts on: down when the ActionButtonUseKeyDown cvar is 1, else up
-- (SecureActionButton_OnClick). Our secure buttons register both strokes and run their own code on this one only.
function ns.ActsOn(down)
	local ok, keyDown = pcall(GetCVarBool, "ActionButtonUseKeyDown")
	return (not not down) == (ok and keyDown == true)
end

-- Shift-click links the item in chat, Ctrl-click opens the dressing room: Blizzard's own handler, like any item button.
-- True when a modifier was held, so the caller skips its plain click.
function ns.ItemClick(itemID, link)
	if not (IsModifiedClick and IsModifiedClick()) then return false end
	link = link or select(2, C_Item.GetItemInfo(itemID))
	if link and not ns.Secret(link) then HandleModifiedItemClick(link) end
	return true
end

function ns.Ago(seconds)
	if seconds < 3600 then return string.format("%d min ago", math.max(1, math.floor(seconds / 60))) end
	if seconds < 172800 then return string.format("%d h ago", math.floor(seconds / 3600)) end
	return string.format("%d days ago", math.floor(seconds / 86400))
end

function ns.log(msg) print(PREFIX .. msg) end

local function run(msg, fn, ...)
	local ok, err = pcall(fn, ...)
	if ok then return end

	ns.debug("%s listener error: %s", msg, tostring(err))
	if not errorTold[fn] then ns.log("an error in " .. msg .. " was skipped, please /reload and report: " .. tostring(err)) end
	errorTold[fn] = true
end

-- Registering an event the client lacks throws and would stop the file loading.
local function validEvent(event)
	local check = C_EventUtils and C_EventUtils.IsEventValid
	return not check or check(event)
end

function ns.On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		if not event:find("^EG_") and validEvent(event) then eventFrame:RegisterEvent(event) end
	end
	local list = handlers[event]
	list[#list + 1] = fn
	if event == "EG_READY" and ns.db then run(event, fn) end
end

function ns.Fire(msg, ...)
	for _, fn in ipairs(handlers[msg] or NONE) do run(msg, fn, ...) end
end

-- A ring of DEBUG_CAP lines in memory; debugAt is the newest line once full. Unrolled into the db at logout.
local ring, debugAt = {}, 0

function ns.debug(fmt, ...)
	if not (ns.db and ns.db.debug) then return end

	local line = date("%H:%M:%S ") .. string.format(fmt, ...)
	if #ring < DEBUG_CAP then
		ring[#ring + 1] = line
		return
	end
	debugAt = debugAt % DEBUG_CAP + 1
	ring[debugAt] = line
end

local function unroll()
	if debugAt == 0 then return ring end

	local out = {}
	for i = 1, DEBUG_CAP do out[i] = ring[(debugAt + i - 1) % DEBUG_CAP + 1] end
	return out
end

local blockedTold

function ns.OnBlocked(event, addon, func)
	ns.debug("%s addon=%s func=%s", tostring(event), tostring(addon), tostring(func))
	if addon ~= addonName or blockedTold then return end

	blockedTold = true
	ns.log("Blizzard blocked " .. tostring(func) .. ", please /reload and report")
end

ns.On("ADDON_ACTION_BLOCKED", function(addon, func) ns.OnBlocked("ADDON_ACTION_BLOCKED", addon, func) end)
ns.On("ADDON_ACTION_FORBIDDEN", function(addon, func) ns.OnBlocked("ADDON_ACTION_FORBIDDEN", addon, func) end)
ns.On("PLAYER_REGEN_DISABLED", function() ns.Fire("EG_COMBAT_START") end)

-- UnitLevel may still answer the old level while PLAYER_LEVEL_UP runs; what a listener cached then goes a frame later.
ns.On("PLAYER_LEVEL_UP", function(level)
	local now = UnitLevel("player")
	if type(level) ~= "number" or ns.Secret(level) or ns.Secret(now) or level == now then return end

	C_Timer.After(0, function() ns.Fire("EG_PREFS_CHANGED") end)
end)

---------------------------------------------------------------------------------------------------------------------
-- SavedVariables

local SOURCES = { "quest", "vendor", "ah", "bank", "world", "rare", "dungeon", "raid", "craft", "rep", "pvp", "event", "unknown" }
local PREF = { prefer = true, normal = true, avoid = true, never = true }
local TOP = { version = true, debug = true, debugLog = true, prefs = true, profiles = true, chars = true, ah = true, lastTest = true, news = true, guide = true, tipsIntro = true }
local CHAR_KEYS = { spec = true, alerted = true, collapsed = true, tracked = true, ignored = true, bank = true, weights = true, offspec = true, offspecSet = true, tips = true }
local TIPS_KEYS, TIP_STATES = { state = true, last = true, level = true, deaths = true, deathAt = true, collapsed = true }, { told = true, seen = true, gone = true }
local TRACKED_KEYS = { id = true, slot = true, src = true, added = true, gain = true, spec = true }
local BANK_CAP = 200
ns.SOURCES = SOURCES
-- Leveling won the gate on 2026-11-25: refbench fitness 79.3 -> 87.3, every source up, AI top-1 68.8 -> 70.6 (cached rulings).
ns.DEFAULT_WEIGHTS = "leveling"
local NAME_MAX, WEIGHT_MAX = 32, 20

function ns.ProfileName(name, reserve)
	if type(name) ~= "string" then return nil end

	name = name:match("^%s*(.-)%s*$")
	local n = 0
	for at in name:gmatch("()[^\128-\191]") do
		n = n + 1
		if n > NAME_MAX - (reserve or 0) then
			name = name:sub(1, at - 1):match("^(.-)%s*$")
			break
		end
	end
	return name ~= "" and name or nil
end

-- Reputation vendors count as a plain vendor once the standing is earned (Effort.Kind); until then they are hard.
-- Seasonal and event sources stay hidden until the player allows them (user decision 2026-11-20).
local DEFAULT_SRC = { rep = "avoid", pvp = "never", event = "never", unknown = "avoid" }
for _, kind in ipairs(SOURCES) do DEFAULT_SRC[kind] = DEFAULT_SRC[kind] or "normal" end
ns.DEFAULT_PREFS = { perSlot = 3, ahead = 0, tooltip = true, maxEffort = 5, behind = 8, onlyZone = false, alertZone = true, solo = false, ahAuto = false, arrows = true, rollAdvice = true, slotBehind = false, arrowCorner = "BOTTOMLEFT", arrowSize = "normal", src = DEFAULT_SRC }
local TIP_BOOLS = { "tipNow", "tipDungeon", "tipQuest", "tipBuy", "tipOnLevel", "tipOnZone", "tipOnDeath", "tipOnLeave", "tipOutgrown" }
ns.DEFAULT_PREFS.tips, ns.DEFAULT_PREFS.tipReplace = "casual", 15
for _, key in ipairs(TIP_BOOLS) do ns.DEFAULT_PREFS[key] = true end
-- No bottom right: the stack count sits there.
local ARROW_CORNERS, ARROW_SIZES = { TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true }, { normal = true, small = true }
local TIP_MODES = { off = true, casual = true, detailed = true }
local PREF_KEYS = { src = true }
for key in pairs(ns.DEFAULT_PREFS) do PREF_KEYS[key] = true end

-- Migrations keyed by the version they upgrade to; each runs once, on a repaired db. Version 2 changed collapsed from
-- section names to slot ids; loadDB empties it before the repair pass so the old keys are no repair. Version 3 (1.1.0)
-- made stat weights account-wide profiles: a character's 1.0.x custom multipliers become profiles on its own login
-- (StatWeights.Adopt in Weights.lua), the only time its class and level are known, so the repair pass keeps them until then.
-- Version 4 (1.1.0) made solo (Extra survival) off by default; the old default true is turned off once, a later choice stays.
local MIGRATIONS = { [2] = function() end, [3] = function() end, [4] = function(db) db.prefs.solo = false end }

local function int(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end

local function dropUnknown(t, known, path, fix)
	for k in pairs(t) do
		if not known[k] then
			t[k] = nil
			fix(path .. tostring(k))
		end
	end
end

-- Puts t[key] into a table, counting a fix when something else was there.
local function tableAt(t, key, path, fix)
	if type(t[key]) == "table" then return t[key] end
	if t[key] ~= nil then fix(path .. key) end
	t[key] = {}
	return t[key]
end

local function default(t, key, ok, value, path, fix)
	if ok(t[key]) then return end
	if t[key] ~= nil then fix(path .. key) end
	t[key] = value
end

local function isBool(v) return type(v) == "boolean" end

local function trackedOk(e)
	if type(e) ~= "table" or not (int(e.id, 1, math.huge) and int(e.slot, 1, 18)) then return false end
	return (e.src == nil or type(e.src) == "string") and type(e.added) == "number" and (e.gain == nil or type(e.gain) == "number") and (e.spec == nil or type(e.spec) == "string")
end

local function charKey()
	local name, realm = UnitName("player"), GetNormalizedRealmName and GetNormalizedRealmName()
	if not name or not realm or ns.Secret(name) or ns.Secret(realm) then return nil end
	return name .. "-" .. realm
end

-- current: the logged-in character, whose class is known.
local function repairChar(char, path, fix, profiles, current)
	dropUnknown(char, CHAR_KEYS, path, fix)
	default(char, "spec", function(v) return type(v) == "string" end, "auto", path, fix)
	-- An unknown off-spec key needs the class: another character's waits for its own login, like tracked.
	local specs = current and ns.Spec and ns.Spec.List(select(2, UnitClass("player")))
	default(char, "offspec", function(v)
		if v == "none" or type(v) == "string" and not specs then return true end
		for _, key in ipairs(specs or NONE) do if key == v then return true end end
		return false
	end, "none", path, fix)
	default(char, "offspecSet", function(v) return v == "auto" or v == "owned" or int(v, 0, math.huge) end, "auto", path, fix)
	local alerted = tableAt(char, "alerted", path, fix)
	for slot, level in pairs(alerted) do
		if not (int(slot, 1, 19) and int(level, 1, 60)) then
			alerted[slot] = nil
			fix(path .. "alerted." .. tostring(slot))
		end
	end
	local collapsed = tableAt(char, "collapsed", path, fix)
	for key, on in pairs(collapsed) do
		if not (int(key, 1, 18) and on == true) then
			collapsed[key] = nil
			fix(path .. "collapsed." .. tostring(key))
		end
	end

	-- Rebuilt in place: the list is an array, oldest first, and Track.lua holds the same table. An entry from before 1.1.0
	-- has no spec: it gets the saved spec, silently. On "auto" it stays without: talents are not readable yet, and Track
	-- counts such an entry as the current spec's.
	local tracked, keep, seen = tableAt(char, "tracked", path, fix), {}, {}
	local spec = char.spec ~= "auto" and char.spec or nil
	for i, e in ipairs(tracked) do
		local ok = trackedOk(e)
		if ok then e.spec = e.spec or spec end
		local key = ok and e.id .. ":" .. tostring(e.spec)
		if key and not seen[key] then
			seen[key] = true
			dropUnknown(e, TRACKED_KEYS, path .. "tracked." .. i .. ".", fix)
			keep[#keep + 1] = e
		else
			fix(path .. "tracked." .. i)
		end
	end
	local n = #tracked
	for key in pairs(tracked) do
		if not int(key, 1, n) then fix(path .. "tracked." .. tostring(key)) end
		tracked[key] = nil
	end
	for i, e in ipairs(keep) do tracked[i] = e end

	-- An array of link strings, rebuilt in place like tracked.
	local bank, links = tableAt(char, "bank", path, fix), {}
	for _, link in ipairs(bank) do if type(link) == "string" and #links < BANK_CAP then links[#links + 1] = link end end
	local damaged = false
	for key in pairs(bank) do if not int(key, 1, #links) then damaged = true end end
	if damaged then fix(path .. "bank") end
	for key in pairs(bank) do bank[key] = nil end
	for i, link in ipairs(links) do bank[i] = link end

	local ignored = tableAt(char, "ignored", path, fix)
	for id, on in pairs(ignored) do
		if not (int(id, 1, math.huge) and on == true) then
			ignored[id] = nil
			fix(path .. "ignored." .. tostring(id))
		end
	end

	local weights, wpath = tableAt(char, "weights", path, fix), path .. "weights."
	-- 1.0.x fields, retired silently: base at once, a custom store's multipliers once StatWeights.Adopt has taken them.
	weights.base = nil
	if weights.profile ~= "custom" or type(weights.mult) ~= "table" or not next(weights.mult) then weights.profile, weights.mult = nil, nil end
	dropUnknown(weights, { use = true, profile = true, mult = true }, wpath, fix)
	local use = tableAt(weights, "use", wpath, fix)
	for specKey, name in pairs(use) do
		if type(specKey) ~= "string" or not (name == "default" or type(name) == "string" and profiles[name]) then
			use[specKey] = nil
			fix(wpath .. "use." .. tostring(specKey))
		end
	end

	local tips, tpath = tableAt(char, "tips", path, fix), path .. "tips."
	dropUnknown(tips, TIPS_KEYS, tpath, fix)
	local state = tableAt(tips, "state", tpath, fix)
	for key, v in pairs(state) do
		if type(key) ~= "string" or not TIP_STATES[v] then
			state[key] = nil
			fix(tpath .. "state." .. tostring(key))
		end
	end
	local closed = tableAt(tips, "collapsed", tpath, fix)
	for key, on in pairs(closed) do
		if type(key) ~= "string" or on ~= true then
			closed[key] = nil
			fix(tpath .. "collapsed." .. tostring(key))
		end
	end
	for key, ok in pairs({ last = type(tips.last) == "number" and tips.last >= 0, deathAt = type(tips.deathAt) == "number" and tips.deathAt >= 0, level = int(tips.level, 1, 60) }) do
		if tips[key] ~= nil and not ok then
			tips[key] = nil
			fix(tpath .. key)
		end
	end
	-- An array of death times, rebuilt in place like bank.
	if tips.deaths ~= nil then
		local deaths, times = tableAt(tips, "deaths", tpath, fix), {}
		for _, t in ipairs(deaths) do if type(t) == "number" then times[#times + 1] = t end end
		local bad = false
		for key in pairs(deaths) do if not int(key, 1, #times) then bad = true end end
		if bad then fix(tpath .. "deaths") end
		for key in pairs(deaths) do deaths[key] = nil end
		for i, t in ipairs(times) do deaths[i] = t end
	end
end

local function repair(db, fix)
	dropUnknown(db, TOP, "", fix)
	default(db, "debug", isBool, false, "", fix)
	if db.debugLog ~= nil and type(db.debugLog) ~= "table" then db.debugLog = nil end
	if db.ah ~= nil and type(db.ah) ~= "table" then db.ah = nil end
	if db.lastTest ~= nil and type(db.lastTest) ~= "table" then db.lastTest = nil end

	-- news stays nil when missing: WhatsNew.lua tells an existing player (baseline) from a first install by it.
	if db.news ~= nil then
		local news = tableAt(db, "news", "", fix)
		dropUnknown(news, { seen = true, never = true }, "news.", fix)
		for key, ok in pairs({ seen = type(news.seen) == "string", never = news.never == true }) do
			if news[key] ~= nil and not ok then
				news[key] = nil
				fix("news." .. key)
			end
		end
	end

	-- guide stays nil until the welcome closes once: UI/Guide.lua shows the welcome while done is not true.
	if db.guide ~= nil then
		local guide = tableAt(db, "guide", "", fix)
		dropUnknown(guide, { done = true }, "guide.", fix)
		if guide.done ~= nil and guide.done ~= true then
			guide.done = nil
			fix("guide.done")
		end
	end

	-- tipsIntro stays nil until the Herald Tips setup closes once: UI/TipsIntro.lua shows it while done is not true.
	if db.tipsIntro ~= nil then
		local intro = tableAt(db, "tipsIntro", "", fix)
		dropUnknown(intro, { done = true }, "tipsIntro.", fix)
		if intro.done ~= nil and intro.done ~= true then
			intro.done = nil
			fix("tipsIntro.done")
		end
	end

	local prefs = tableAt(db, "prefs", "", fix)
	-- Retired in 1.0.1 (nothing read them): dropped without a repair line.
	prefs.alertOutdated, prefs.alertBags = nil, nil
	dropUnknown(prefs, PREF_KEYS, "prefs.", fix)
	local src = tableAt(prefs, "src", "prefs.", fix)
	for _, kind in ipairs(SOURCES) do default(src, kind, function(v) return PREF[v] end, DEFAULT_SRC[kind], "prefs.src.", fix) end
	dropUnknown(src, DEFAULT_SRC, "prefs.src.", fix)
	local D = ns.DEFAULT_PREFS
	default(prefs, "maxEffort", function(v) return int(v, 1, 5) end, D.maxEffort, "prefs.", fix)
	default(prefs, "behind", function(v) return int(v, 1, 59) end, D.behind, "prefs.", fix)
	default(prefs, "perSlot", function(v) return int(v, 1, 10) end, D.perSlot, "prefs.", fix)
	default(prefs, "ahead", function(v) return int(v, 0, 5) end, D.ahead, "prefs.", fix)
	default(prefs, "arrowCorner", function(v) return ARROW_CORNERS[v] end, D.arrowCorner, "prefs.", fix)
	default(prefs, "arrowSize", function(v) return ARROW_SIZES[v] end, D.arrowSize, "prefs.", fix)
	default(prefs, "tips", function(v) return TIP_MODES[v] end, D.tips, "prefs.", fix)
	default(prefs, "tipReplace", function(v) return int(v, 10, 50) end, D.tipReplace, "prefs.", fix)
	for _, key in ipairs({ "onlyZone", "alertZone", "solo", "tooltip", "ahAuto", "arrows", "rollAdvice", "slotBehind" }) do default(prefs, key, isBool, D[key], "prefs.", fix) end
	for _, key in ipairs(TIP_BOOLS) do default(prefs, key, isBool, D[key], "prefs.", fix) end

	local profiles = tableAt(db, "profiles", "", fix)
	for name, p in pairs(profiles) do
		if ns.ProfileName(name) ~= name or type(p) ~= "table" or type(p.stats) ~= "table" then
			profiles[name] = nil
			fix("profiles." .. tostring(name))
		else
			local ppath = "profiles." .. name .. "."
			dropUnknown(p, { stats = true }, ppath, fix)
			for stat, x in pairs(p.stats) do
				local clamped = type(x) == "number" and x == x and math.max(0, math.min(WEIGHT_MAX, x)) or nil
				if type(stat) ~= "string" or clamped ~= x then
					p.stats[stat] = type(stat) == "string" and clamped or nil
					fix(ppath .. "stats." .. tostring(stat))
				end
			end
		end
	end

	local chars, me = tableAt(db, "chars", "", fix), charKey()
	for key, char in pairs(chars) do
		if type(key) ~= "string" or type(char) ~= "table" then
			chars[key] = nil
			fix("chars." .. tostring(key))
		else
			repairChar(char, "chars." .. key .. ".", fix, profiles, key == me)
		end
	end
end

-- Never errors: anything the SavedVariables hold becomes the current shape.
local function loadDB()
	local db = type(GearHeraldDB) == "table" and GearHeraldDB or {}
	local fresh = next(db) == nil
	if not int(db.version, 1, math.huge) then db.version = fresh and VERSION or 1 end
	if db.version == 1 and type(db.chars) == "table" then
		for _, char in pairs(db.chars) do if type(char) == "table" then char.collapsed = {} end end
	end

	local fixes = {}
	repair(db, function(what) fixes[#fixes + 1] = what end)
	if db.version > VERSION then
		ns.log("these settings were saved by a newer version of Gear Herald; some may be ignored")
	else
		for v = db.version + 1, VERSION do MIGRATIONS[v](db) end
		db.version = VERSION
	end
	GearHeraldDB = db
	ns.freshDB = fresh
	return db, fixes
end
ns.LoadDB = loadDB

ns.On("ADDON_LOADED", function(name)
	if name ~= addonName then return end

	local db, fixes = loadDB()
	ns.db = db
	if db.debug then ring = db.debugLog or {} end
	db.debugLog = nil
	for _, fix in ipairs(fixes) do ns.debug("db repaired %s", fix) end
	if #fixes > 0 then ns.log(string.format("repaired %d damaged saved setting%s", #fixes, #fixes == 1 and "" or "s")) end
	ns.Fire("EG_READY")
end)

ns.On("PLAYER_LOGOUT", function()
	if not ns.db then return end

	ns.db.debugLog = ns.db.debug and unroll() or nil
end)

function ns.Char()
	local key, chars = charKey(), ns.db.chars
	if not key then return nil end

	if not chars[key] then chars[key] = { spec = "auto", offspec = "none", offspecSet = "auto", alerted = {}, collapsed = {}, tracked = {}, ignored = {}, bank = {}, weights = { use = {} }, tips = { state = {} } } end
	return chars[key]
end

---------------------------------------------------------------------------------------------------------------------
-- Commands

local HELP = "/gh (or /gearherald) opens the window. Commands: spec | suggest [all|slot] [level] | equipped | why <item link> (what it adds over what you wear)"
	.. " | whatsnew (what's new in this version; turns it back on) | tour (the Gear Herald tour) | tips [reset|onboard] (Herald Tips; reset forgets"
	.. " which tips this character was shown, onboard opens the Herald Tips setup) | selftest | debug on|off | help"

function ns.commands.help() ns.log(HELP) end

function ns.commands.debug(args)
	local on = args[1] == "on"
	if not on and args[1] ~= "off" then return ns.log("debug log is " .. (ns.db.debug and "on" or "off")) end

	ns.db.debug = on
	if not on then ring, debugAt = {}, 0 end
	ns.log("debug log " .. (on and "on (saved in GearHeraldDB.debugLog at logout)" or "off"))
end

-- Pcall'd: a bug report line must not break on a missing API or another file's error.
local function safe(fn, ...)
	if type(fn) ~= "function" then return "n/a" end
	local ok, value = pcall(fn, ...)
	return ok and tostring(value) or "error: " .. tostring(value)
end

-- Addons whose bags, tooltips, auctions or waypoints overlap ours: the first suspects in a bug report.
local OTHER_ADDONS = { "Baganator", "Bagnon", "BetterBags", "ElvUI", "EllesmereUI", "Auctionator", "TradeSkillMaster", "Questie", "TomTom", "AdiBags", "Pawn", "TipTac", "CanIMogIt" }

function ns.commands.selftest()
	local version, build, _, interface = GetBuildInfo()
	local _, class = UnitClass("player")
	ns.log(string.format("selftest: build %s.%s, interface %s", tostring(version), tostring(build), tostring(interface)))
	ns.log(string.format("selftest: %s level %s, spec %s, db version %d", tostring(class), safe(UnitLevel, "player"), safe(ns.Spec and ns.Spec.Current), ns.db.version))
	local addons = C_AddOns or NONE
	ns.log(string.format("selftest: Gear Herald %s, locale %s", safe(addons.GetAddOnMetadata, addonName, "Version"), safe(GetLocale)))
	local loaded = {}
	for _, name in ipairs(OTHER_ADDONS) do
		if safe(addons.IsAddOnLoaded, name) == "true" then loaded[#loaded + 1] = name end
	end
	ns.log("selftest: loaded " .. (loaded[1] and table.concat(loaded, ", ") or "none"))
end

function GearHerald_OnCompartmentClick() ns.Fire("EG_TOGGLE_WINDOW") end

SLASH_GEARHERALD1 = "/gh"
SLASH_GEARHERALD2 = "/gearherald"
SlashCmdList.GEARHERALD = function(msg)
	if not ns.db then return ns.log("not loaded yet") end

	local args = {}
	for word in (msg or ""):gmatch("%S+") do args[#args + 1] = word end
	local name = (table.remove(args, 1) or ""):lower()
	if name == "" then return ns.Fire("EG_TOGGLE_WINDOW") end

	local handler = ns.commands[name] or ns.commands.help
	handler(args, (msg or ""):match("^%s*%S+%s*(.-)%s*$"))
end
