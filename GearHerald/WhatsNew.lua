-- What's new (docs/handoff/whats-new): version compare, the news state, when the window opens, /gh whatsnew. The
-- window itself is UI/WhatsNew.lua (ns.WhatsNewUI).
--
--   WhatsNew.compare(a, b)        -1 / 0 / 1, or nil when either is a dev build (anything that is not x.y.z[-pre]).
--   WhatsNew.Entries(seen, run)   the ns.NEWS entries newer than seen and not newer than run, newest first, at most 5.
--   WhatsNew.Closed(ticked)       the window's close action (X, Escape, B): stores seen, and never when ticked.
--   WhatsNew.Hidden(combat)       the window went away without a close: nothing stored; combat re-opens it once.
--   WhatsNew.Skip()               nothing opens this session; seen becomes the running version (never on a dev build).
--   EG_WINDOW_SHOWN(frame, on)    any other window of ours fires it, so What's new waits until they close.
local addonName, ns = ...

local BASELINE, MAX_SHOWN, ARM_DELAY, RETRY_DELAY = "0.0.0", 5, 3, 2

local L = {
	TITLE = "Gear Herald · What's new",
	VERSION = "Version %s",
	UPDATED = "Version %s · updated from %s",
	DEV = "Development build · notes for %s",
	NEVER = "Never show again",
	NEVER_TIP = "What's new won't open after updates.\nType /gh whatsnew to see it again.",
	EMPTY = "Nothing new for players in this version.",
	ON = "What's new is on again: it opens after each update.",
	COMBAT = "What's new opens out of combat only.",
	SCROLL = "Scroll",
	SELECT = "Select",
	CLOSE = "Close",
}

local WhatsNew = { L = L }
ns.WhatsNew = WhatsNew

local function parse(v)
	if type(v) ~= "string" then return nil end

	local major, minor, patch, rest = v:gsub("^v", "", 1):match("^(%d+)%.(%d+)%.(%d+)(.*)$")
	if not major then return nil end

	local out = { tonumber(major), tonumber(minor), tonumber(patch), pre = {} }
	if rest == "" then return out end

	-- A git-describe tail (-3-gabc1234) fails here too: "-" is not an identifier character.
	local ids = rest:match("^%-(.+)$")
	if not ids then return nil end
	for id in (ids .. "."):gmatch("([^.]*)%.") do
		if not id:find("^[0-9A-Za-z]+$") then return nil end
		out.pre[#out.pre + 1] = id:find("^%d+$") and tonumber(id) or id
	end
	return out
end

-- Numbers below words, numbers as numbers, words as strings.
local function compareId(x, y)
	if x == y then return 0 end
	if type(x) ~= type(y) then return type(x) == "number" and -1 or 1 end
	return x < y and -1 or 1
end

function WhatsNew.compare(a, b)
	local x, y = parse(a), parse(b)
	if not (x and y) then return nil end

	for i = 1, 3 do
		if x[i] ~= y[i] then return x[i] < y[i] and -1 or 1 end
	end
	local px, py = x.pre, y.pre
	-- A release beats any pre-release of the same core.
	if #px == 0 or #py == 0 then return #px == #py and 0 or #px == 0 and 1 or -1 end
	for i = 1, math.max(#px, #py) do
		if px[i] == nil then return -1 end
		if py[i] == nil then return 1 end
		local c = compareId(px[i], py[i])
		if c ~= 0 then return c end
	end
	return 0
end

local compare = WhatsNew.compare

function WhatsNew.Entries(seen, running)
	local out = {}
	for _, entry in ipairs(ns.NEWS or {}) do
		if #out == MAX_SHOWN then break end
		if compare(entry.version, seen) == 1 and compare(entry.version, running) ~= 1 then out[#out + 1] = entry end
	end
	return out
end

---------------------------------------------------------------------------------------------------------------------
-- State and gates

-- "idle" until the first PLAYER_ENTERING_WORLD, "waiting" for the gates, "shown", "done" for this session.
local state, reopened, loading, current = "idle", false, false, nil
local others = {}

ns.On("EG_READY", function()
	WhatsNew.running = C_AddOns.GetAddOnMetadata(addonName, "Version")
	-- A dev build never writes.
	if not parse(WhatsNew.running) then return end

	local db = ns.db
	if db.news and db.news.seen then return end
	db.news = db.news or {}
	db.news.seen = ns.freshDB and WhatsNew.running or BASELINE
end)

local function blocked() return InCombatLockdown() or loading or next(others) ~= nil end

local function open(spec)
	current = spec
	ns.WhatsNewUI.Open(spec)
end

local function check()
	if state ~= "waiting" then return end

	local news, running = ns.db.news, WhatsNew.running
	-- Dev build, same version, downgrade or never: nothing, and seen is left as it is.
	if not news or news.never or compare(running, news.seen) ~= 1 then
		state = "done"
		return
	end
	local entries = WhatsNew.Entries(news.seen, running)
	if #entries == 0 then
		news.seen, state = running, "done"
		return
	end
	if blocked() then return end

	state = "shown"
	open({ entries = entries, header = L.UPDATED:format(running, news.seen), store = true, auto = true })
end

local function retry()
	if state == "waiting" then C_Timer.After(RETRY_DELAY, check) end
end

ns.On("PLAYER_ENTERING_WORLD", function()
	if state ~= "idle" then return end

	state = "waiting"
	C_Timer.After(ARM_DELAY, check)
end)
ns.On("LOADING_SCREEN_ENABLED", function() loading = true end)
ns.On("LOADING_SCREEN_DISABLED", function()
	loading = false
	retry()
end)
ns.On("PLAYER_REGEN_ENABLED", retry)
ns.On("EG_WINDOW_SHOWN", function(frame, on)
	others[frame] = on and true or nil
	if not on then retry() end
end)

function WhatsNew.Closed(ticked)
	local spec, news = current, ns.db.news
	current = nil
	if state == "shown" then state = "done" end
	if not (spec and spec.store and news) then return end

	news.seen = WhatsNew.running
	if ticked then news.never = true end
end

-- The welcome (UI/Guide.lua) takes the first login, so the two never show in a row.
function WhatsNew.Skip()
	local news = ns.db.news
	if news and parse(WhatsNew.running) then news.seen = WhatsNew.running end
	state = "done"
end

function WhatsNew.Hidden(combat)
	local spec = current
	current = nil
	if not (spec and spec.auto) then return end

	state = combat and not reopened and "waiting" or "done"
	reopened = true
end

function ns.commands.whatsnew()
	if InCombatLockdown() then return ns.log(L.COMBAT) end

	local news, running = ns.db.news, WhatsNew.running
	if news and news.never then
		news.never = nil
		ns.log(L.ON)
	end

	local newest = (ns.NEWS or {})[1]
	if not parse(running) then
		return open({ entries = { newest }, header = L.DEV:format(newest and newest.version or "?"), store = false })
	end
	local entries = {}
	for _, entry in ipairs(ns.NEWS or {}) do
		if compare(entry.version, running) == 0 then entries[1] = entry end
	end
	open({ entries = entries, header = L.VERSION:format(running), store = true })
end
