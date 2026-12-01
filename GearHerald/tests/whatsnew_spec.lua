-- What's new: version compare, news state repair, first install vs update, the open gates on a fake clock and
-- /gh whatsnew: lua GearHerald/tests/whatsnew_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local harness = dofile(here .. "/wow.lua")

local NEWS = {
	{ version = "1.2.0", date = "2026-12-01", blocks = { { "p", "two" } } },
	{ version = "1.1.0", date = "2026-11-25", blocks = { { "p", "one-one" } } },
	{ version = "1.0.0", date = "", blocks = { { "p", "one" } } },
}

-- A harness with WhatsNew.lua loaded, a fake clock (C_Timer.After queue, W.tick(s)), a combat flag and a fake window.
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
	W.ns.NEWS = NEWS
	assert(loadfile(here .. "/../WhatsNew.lua"))("GearHerald", W.ns)
	W.ns.WhatsNewUI = { Open = function(spec) W.opened[#W.opened + 1] = spec end }
	W.login()
	return W
end

---------------------------------------------------------------------------------------------------------------------
-- compare

local compare = new({}, "1.0.0").ns.WhatsNew.compare
local order = { "1.0.0-beta.1", "1.0.0-beta.2", "1.0.0-beta.10", "1.0.0-rc.0", "1.0.0", "1.0.1", "1.1.0", "1.9.0", "1.10.0", "2.0.0" }
for i = 1, #order do
	for j = 1, #order do
		local want = i < j and -1 or i > j and 1 or 0
		assert(compare(order[i], order[j]) == want, order[i] .. " vs " .. order[j])
	end
end
assert(compare("v1.2.0", "1.2.0") == 0 and compare("1.10.0", "1.9.0") == 1)
assert(compare("1.0.0-1", "1.0.0-alpha") == -1, "numeric ids sort below words")
assert(compare("1.0.0-alpha", "1.0.0-alpha.1") == -1, "a prefix is lower")
for _, dev in ipairs({ "@project-version@", "1.4.0-3-gabc1234", "", "1.4", "1.4.0.1", "1.4.0-", "1.4.0-beta..1", "1.4.0+meta" }) do
	assert(compare(dev, "1.0.0") == nil and compare("1.0.0", dev) == nil, "dev build: " .. dev)
end
assert(compare(nil, "1.0.0") == nil)

---------------------------------------------------------------------------------------------------------------------
-- State: repair, first install, existing db

local W = new({ version = 1, news = { seen = 7, never = "yes", extra = 1 } }, "1.2.0")
assert(W.said("repaired 3 damaged saved settings"))
assert(W.ns.db.news.seen == "0.0.0" and W.ns.db.news.never == nil and W.ns.db.news.extra == nil, "garbage seen: baseline")

W = new({ version = 1, news = "junk" }, "1.2.0")
assert(W.ns.db.news.seen == "0.0.0")

W = new(nil, "1.2.0")
assert(W.ns.db.news.seen == "1.2.0", "first install: seen = running")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(5)
assert(#W.opened == 0, "first install shows nothing")

W = new(nil, "@project-version@")
assert(W.ns.db.news == nil, "dev build never writes")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(5)
assert(#W.opened == 0 and W.ns.db.news == nil)

---------------------------------------------------------------------------------------------------------------------
-- Gates

-- An existing player with no news key: baseline, every entry newer than it, opened 3 s after the first world entry.
W = new({ version = 1 }, "1.2.0")
local news = W.ns.db.news
assert(news.seen == "0.0.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(2.9)
assert(#W.opened == 0)
W.tick(0.2)
local spec = W.opened[1]
assert(spec and #spec.entries == 3 and spec.entries[1].version == "1.2.0" and spec.header == "Version 1.2.0 · updated from 0.0.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(10)
assert(#W.opened == 1, "once per session")
W.ns.WhatsNew.Closed(false)
assert(news.seen == "1.2.0" and news.never == nil)

-- Entries: newer than seen, not newer than running, at most 5.
W = new({ version = 1, news = { seen = "1.0.0" } }, "1.1.0")
local entries = W.ns.WhatsNew.Entries("1.0.0", "1.1.0")
assert(#entries == 1 and entries[1].version == "1.1.0")
W.ns.NEWS = {}
for i = 9, 1, -1 do W.ns.NEWS[#W.ns.NEWS + 1] = { version = "2." .. i .. ".0", blocks = {} } end
assert(#W.ns.WhatsNew.Entries("1.0.0", "3.0.0") == 5 and W.ns.WhatsNew.Entries("1.0.0", "3.0.0")[1].version == "2.9.0")
W.ns.NEWS = NEWS

-- Combat, a loading screen and another window of ours each hold it; the next clear event re-checks 2 s later.
W = new({ version = 1, news = { seen = "1.1.0" } }, "1.2.0")
W.combat = true
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
assert(#W.opened == 0)
W.combat = false
W.fire("LOADING_SCREEN_ENABLED")
W.fire("PLAYER_REGEN_ENABLED")
W.tick(2)
assert(#W.opened == 0, "loading screen")
local other = {}
W.ns.Fire("EG_WINDOW_SHOWN", other, true)
W.fire("LOADING_SCREEN_DISABLED")
W.tick(2)
assert(#W.opened == 0, "our other window")
W.ns.Fire("EG_WINDOW_SHOWN", other, false)
W.tick(1.9)
assert(#W.opened == 0)
W.tick(0.1)
assert(#W.opened == 1 and #W.opened[1].entries == 1 and W.opened[1].header:find("from 1.1.0", 1, true))

-- Combat while open: nothing stored, re-opened once after the fight; a second fight drops it for the session.
W.ns.WhatsNew.Hidden(true)
assert(W.ns.db.news.seen == "1.1.0")
W.fire("PLAYER_REGEN_ENABLED")
W.tick(2)
assert(#W.opened == 2, "re-opened after combat")
W.ns.WhatsNew.Hidden(true)
W.fire("PLAYER_REGEN_ENABLED")
W.tick(2)
assert(#W.opened == 2, "only once")

-- Ticked close: never; another update then shows nothing. A hide without a close (cinematic) waits for next login.
W = new({ version = 1, news = { seen = "1.0.0" } }, "1.2.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
W.ns.WhatsNew.Closed(true)
assert(W.ns.db.news.seen == "1.2.0" and W.ns.db.news.never == true)
W = new({ version = 1, news = { seen = "1.1.0", never = true } }, "1.2.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
assert(#W.opened == 0 and W.ns.db.news.seen == "1.1.0")

W = new({ version = 1, news = { seen = "1.0.0" } }, "1.2.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
W.ns.WhatsNew.Hidden(false)
W.fire("PLAYER_REGEN_ENABLED")
W.tick(2)
assert(#W.opened == 1 and W.ns.db.news.seen == "1.0.0")

-- Downgrade and same version: nothing, seen kept. Pre-release to its release: the release only.
for _, case in ipairs({ { "9.0.0", "1.2.0" }, { "1.2.0", "1.2.0" } }) do
	W = new({ version = 1, news = { seen = case[1] } }, case[2])
	W.fire("PLAYER_ENTERING_WORLD")
	W.tick(3)
	assert(#W.opened == 0 and W.ns.db.news.seen == case[1])
end
W = new({ version = 1, news = { seen = "1.2.0-beta.1" } }, "1.2.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
assert(#W.opened == 1 and #W.opened[1].entries == 1 and W.opened[1].entries[1].version == "1.2.0")

-- Nothing player-facing newer than seen: seen moves quietly.
W = new({ version = 1, news = { seen = "1.2.0" } }, "1.3.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(3)
assert(#W.opened == 0 and W.ns.db.news.seen == "1.3.0")

-- Skip (the welcome took this login): seen moves to the running version and the 3 s check then opens nothing; a dev
-- build writes nothing.
W = new({ version = 1, news = { seen = "1.0.0" } }, "1.2.0")
W.fire("PLAYER_ENTERING_WORLD")
W.tick(2)
W.ns.WhatsNew.Skip()
W.tick(5)
assert(W.ns.db.news.seen == "1.2.0" and #W.opened == 0, "Skip")
W.fire("PLAYER_REGEN_ENABLED")
W.tick(5)
assert(#W.opened == 0, "stays skipped")
W = new({ version = 1, news = { seen = "1.0.0" } }, "@project-version@")
W.ns.WhatsNew.Skip()
assert(W.ns.db.news.seen == "1.0.0", "dev build: Skip writes nothing")

---------------------------------------------------------------------------------------------------------------------
-- /gh whatsnew

W = new({ version = 1, news = { seen = "1.2.0", never = true } }, "1.1.0")
W.slash("whatsnew")
assert(W.said("on again") and W.ns.db.news.never == nil)
spec = W.opened[1]
assert(#spec.entries == 1 and spec.entries[1].version == "1.1.0" and spec.header == "Version 1.1.0" and spec.store)
W.ns.WhatsNew.Closed(true)
assert(W.ns.db.news.seen == "1.1.0" and W.ns.db.news.never == true)
W.combat = true
W.slash("whatsnew")
assert(#W.opened == 1 and W.said("out of combat only") and W.ns.db.news.never == true)
W.combat = false
W.slash("help")
assert(W.said("whatsnew"))

W = new({ version = 1, news = { seen = "1.0.0" } }, "@project-version@")
W.slash("whatsnew")
spec = W.opened[1]
assert(spec.entries[1].version == "1.2.0" and spec.header == "Development build · notes for 1.2.0" and not spec.store)
W.ns.WhatsNew.Closed(true)
assert(W.ns.db.news.seen == "1.0.0" and W.ns.db.news.never == nil, "dev build: closing stores nothing")

W = new({ version = 1, news = { seen = "1.0.0" } }, "1.5.0")
W.slash("whatsnew")
assert(#W.opened[1].entries == 0, "no entry for the running version: the empty line")

io.stdout:write("whatsnew_spec: all checks passed\n")
