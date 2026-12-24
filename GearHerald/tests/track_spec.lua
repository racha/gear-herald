-- Tracker store: add / remove (no cap, per spec), source keys, source choice, blocks and the done check (in bags or worn).
-- lua tests/track_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local bags, worn, combat = {}, {}, false
function time() return 1000 end
function InCombatLockdown() return combat end
local item = {
	GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end,
	GetItemCount = function(id, bank)
		assert(bank == false, "the bank is not the bags")
		return bags[id] or 0
	end,
	IsEquippedItem = function(id) return worn[id] == true end,
}
local items = {
	[10] = { src = { { t = "drop", id = 644, zone = 1 }, { t = "quest", id = 166, lvl = 20 } } },
	[11] = { src = { { t = "vendor", id = 167 } } },
}
local W = dofile(here .. "/wow.lua")(here .. "/..", { item = item, items = items })
assert(loadfile(here .. "/../Track.lua"))("GearHerald", W.ns)
W.login()
local ns = W.ns
local Track = ns.Track

local changed, obtained = 0, {}
ns.On("EG_TRACK_CHANGED", function() changed = changed + 1 end)
ns.On("EG_GEAR_OBTAINED", function(id, entry) obtained[#obtained + 1] = { id = id, entry = entry } end)
local function row(id, slot, gain) return { itemID = id, slot = slot or 1, src = { t = "quest", id = 166 }, gain = gain or 24.4 } end

-- Add: one entry, stored on the character with the current spec, one message; again is refused; no cap.
assert(Track.CAP == nil and Track.Full == nil and not Track.Has(1))
assert(Track.Add(row(1)) == true and changed == 1 and Track.Has(1))
local first = Track.List()[1]
assert(first.id == 1 and first.slot == 1 and first.src == "quest:166" and first.added == 1000 and first.gain == 24 and first.spec == "arms")
assert(Track.List() == ns.Char().tracked, "saved with the character")
local ok, why = Track.Add(row(1))
assert(ok == false and why == "tracked" and changed == 1, "no second entry, no message")
for id = 2, 6 do assert(Track.Add(row(id)) == true) end
assert(Track.Has(6) and #Track.List() == 6 and changed == 6, "a sixth item is tracked: no cap")
assert(Track.Remove(6) == true and changed == 7)

-- Remove: by id, once, oldest stay on top.
assert(Track.Remove(3) == true and changed == 8 and not Track.Has(3))
assert(Track.Remove(3) == false and changed == 8)
local ids = {}
for i, e in ipairs(Track.List()) do ids[i] = e.id end
assert(table.concat(ids, ",") == "1,2,4,5")

-- An item already in the bags or worn is not tracked, and the answer says so.
bags[7] = 1
ok, why = Track.Add(row(7))
assert(ok == false and why == "owned" and not Track.Has(7))
bags[7], worn[8] = nil, true
ok, why = Track.Add(row(8))
assert(ok == false and why == "owned" and not Track.Has(8))
worn[8] = nil
-- The saved bank snapshot counts as owned too (the client's own count leaves the bank out).
ns.Char().bank = { "|Hitem:12|h" }
ns.Fire("EG_BANK_CHANGED")
ok, why = Track.Add(row(12))
assert(ok == false and why == "owned" and not Track.Has(12), "in the bank")
ns.Char().bank = {}
ns.Fire("EG_BANK_CHANGED")
assert(Track.Add(row(12)) and Track.Remove(12), "bank emptied")
-- An empty slot stores no gain.
Track.Remove(1)
Track.Add({ itemID = 9, slot = 2, src = { t = "vendor", id = 167 }, gain = 99, empty = true })
assert(Track.List()[#Track.List()].gain == nil and Track.List()[#Track.List()].src == "vendor:167")
Track.Remove(9)
for _, e in ipairs({ 2, 4, 5 }) do Track.Remove(e) end
assert(#Track.List() == 0)

-- Key: type and id (npc, quest giver, object, profession), 0 without one.
assert(Track.Key({ t = "quest", id = 166 }) == "quest:166" and Track.Key({ t = "drop", id = 644 }) == "drop:644")
assert(Track.Key({ t = "vendor", id = 167 }) == "vendor:167" and Track.Key({ t = "object", id = 50 }) == "object:50")
assert(Track.Key({ t = "craft", prof = 164 }) == "craft:164" and Track.Key({ t = "ah", cost = 5 }) == "ah:0")
assert(Track.Key({ t = "world" }) == "world:0" and Track.Key({ t = "bag" }) == "bag:0" and Track.Key({ t = "unknown" }) == "unknown:0")

-- Pick.
local function ctx(o)
	o = o or {}
	return { level = 20, playerLevel = 20, faction = "Alliance", done = o.done or {}, owned = o.owned, skills = {}, standing = {} }
end
local quest, drop, vendor = { t = "quest", id = 166, lvl = 20 }, { t = "drop", id = 644, zone = 1 }, { t = "vendor", id = 167 }
local pick, moved = Track.Pick({ src = "drop:644" }, { quest, drop, vendor }, ctx())
assert(pick == drop and moved == false, "the tracked source is kept though the vendor is easier")

ns.db.prefs.src.quest = "never"
pick, moved = Track.Pick({ src = "quest:166" }, { quest, vendor }, ctx())
assert(pick == quest and moved == false, "Never in the settings does not unpick a tracked source")
ns.db.prefs.src.quest = "normal"

pick, moved = Track.Pick({ src = "quest:166" }, { quest, drop }, ctx({ done = { [166] = true } }))
assert(pick.t == "drop" and moved == true, "the quest was turned in without the item: the next valid source")

local horde = { t = "vendor", id = 1, fac = 2 }
pick, moved = Track.Pick({ src = "vendor:1" }, { horde, drop }, ctx())
assert(pick.t == "drop" and moved == true, "other faction skipped, though it was the tracked one")
pick = Track.Pick({}, { horde, vendor }, ctx())
assert(pick.id == 167, "other faction never picked")

pick, moved = Track.Pick({ src = "ah:0" }, { drop }, ctx())
assert(pick.t == "drop" and moved == true, "the AH listing is gone from the cache")
pick, moved = Track.Pick({ src = "ah:0" }, {}, ctx())
assert(pick.t == "unknown" and moved == true, "nothing at all")
pick, moved = Track.Pick({ src = "ah:0" }, {}, ctx({ owned = true }))
assert(pick.t == "bag" and moved == true, "nothing, but owned")
pick, moved = Track.Pick({ src = "unknown:0" }, {}, ctx())
assert(pick.t == "unknown" and moved == false, "already on the fallback")
pick, moved = Track.Pick({ src = "quest:166" }, { quest }, ctx({ done = { [166] = true } }))
assert(pick.t == "unknown" and moved == true, "the only source is a done quest")

-- Blocks: none without entries; steps = {} without CharDetail; gain text; the old way dying re-picks once.
assert(#Track.Blocks() == 0)
ns.CharPage = { SlotName = function(slot) return slot == 1 and "Head" or "Neck" end }
changed = 0
Track.Add({ itemID = 10, slot = 1, src = { t = "ah", cost = 50 }, gain = 24 })
Track.Add({ itemID = 11, slot = 2, src = { t = "vendor", id = 167 }, gain = 0, empty = true })
changed = 0
local blocks = Track.Blocks()
assert(#blocks == 2 and blocks[1].id == 10 and blocks[2].id == 11, "tracking order")
assert(blocks[1].gainText == "Head +24%" and blocks[2].gainText == "Neck New" and blocks[1].stale == false)
assert(blocks[1].steps and #blocks[1].steps == 0 and blocks[1].owned == false and blocks[1].equipped == false and blocks[1].complete == false)
assert(Track.List()[1].src == "quest:166" and changed == 1, "the AH key died with the cache: re-picked, announced once")
assert(blocks[1].kind == "quest", blocks[1].kind)
assert(W.said("An item: the old way is gone, now via"), "told once")
local told = #W.lines
Track.Blocks()
assert(changed == 1 and #W.lines == told, "stable on the second look")

-- With CharDetail: its steps and label are used; the live verdict drives the gain text and "no longer an upgrade".
local seen
ns.CharDetail = {
	Env = function(r) return { for_item = r.itemID } end,
	Steps = function(src, r, e)
		seen = { src = src, row = r, env = e }
		return { kind = "dungeon", label = "Dungeon", steps = { { text = "Kill it", state = "current" } } }
	end,
}
blocks = Track.Blocks()
assert(blocks[1].kind == "dungeon" and blocks[1].label == "Dungeon" and blocks[1].steps[1].text == "Kill it")
assert(seen.row.itemID == 11 and seen.env.for_item == 11 and seen.src.t == "vendor", "steps built per entry")
ns.CharDetail.Steps = function() error("boom") end
blocks = Track.Blocks()
assert(#blocks == 2 and #blocks[1].steps == 0, "a failing builder never breaks the list")
ns.CharDetail = nil
local verdict = { upgrade = false, gain = -3 }
ns.Score.ForLink = function() return verdict end
assert(Track.Blocks()[1].stale == true and Track.Blocks()[1].gainText == "Head +24%", "stale keeps the stored gain")
verdict = { upgrade = true, gain = 31.6, empty = false }
assert(Track.Blocks()[1].gainText == "Head +32%" and not Track.Blocks()[1].stale)
bags[10] = 1
verdict = { upgrade = false }
assert(Track.Blocks()[1].stale == false and Track.Blocks()[1].owned == true and Track.Blocks()[1].complete == true, "owned is never stale")
bags[10] = nil
ns.Score.ForLink = function() return nil end

-- Check: nothing to do while the items are elsewhere; in bags = done: removed at once, event once, no chat line.
local lines = #W.lines
changed = 0
ns.Fire("EG_BAGS_CHANGED")
assert(#obtained == 0 and changed == 0 and #Track.List() == 2)
bags[10] = 1
ns.Fire("EG_BAGS_CHANGED")
assert(not Track.Has(10) and Track.Has(11) and changed == 1 and #obtained == 1 and #W.lines == lines)
assert(obtained[1].id == 10 and obtained[1].entry.id == 10 and obtained[1].entry.slot == 1 and obtained[1].entry.gain == 24 and obtained[1].entry.gainText == "Head +24%")
ns.Fire("EG_BAGS_CHANGED")
assert(#obtained == 1 and changed == 1, "once")

-- Worn directly (never in the bags) counts the same; so does a login with the item already there.
worn[11] = true
W.fire("PLAYER_EQUIPMENT_CHANGED", 2)
assert(#Track.List() == 0 and #obtained == 2 and obtained[2].id == 11 and obtained[2].entry.gainText == "Neck New")
Track.Add(row(12))
bags[12] = nil
bags[13] = 1
Track.List()[#Track.List() + 1] = { id = 13, slot = 3, added = 1 }
W.fire("PLAYER_ENTERING_WORLD")
assert(#Track.List() == 1 and Track.Has(12) and #obtained == 3 and obtained[3].id == 13)
Track.Remove(12)

-- Bags -> gone before the next check: the item is still tracked (the check only looks at now).
Track.Add(row(14))
bags[14] = nil
ns.Fire("EG_BAGS_CHANGED")
assert(Track.Has(14) and #obtained == 3)
Track.Remove(14)

-- In combat the announcement waits for the end of it, in order; the entries leave the list at once.
combat = true
Track.Add(row(15))
Track.Add(row(16, 2))
bags[15], bags[16] = 1, 1
ns.Fire("EG_BAGS_CHANGED")
assert(#Track.List() == 0 and #obtained == 3, "held")
combat = false
W.fire("PLAYER_REGEN_ENABLED")
assert(#obtained == 5 and obtained[4].id == 15 and obtained[5].id == 16 and obtained[5].entry.gainText == "Neck +24%")
W.fire("PLAYER_REGEN_ENABLED")
assert(#obtained == 5, "sent once")

-- Per spec: each spec has its own list; the same item may be tracked for two specs; Has, Of and Blocks follow the spec
-- shown (Spec.Current); Remove with a spec takes only that one, without one every spec's; an entry saved without a spec
-- belongs to the current spec; Check covers every spec and announces an item once.
assert(#Track.List() == 0 and ns.Spec.Current() == "arms")
Track.Add(row(40))
assert(ns.Spec.Set("fury") and ns.Spec.Current() == "fury")
assert(not Track.Has(40) and Track.Has(40, "arms") and #Track.Of() == 0 and #Track.Blocks() == 0, "fury sees an empty list")
assert(Track.Add(row(41)) == true and Track.Add(row(40)) == true, "the same item again, for fury")
assert(#Track.List() == 3 and Track.List()[3].spec == "fury")
local function idsOf(list)
	local out = {}
	for i, e in ipairs(list) do out[i] = e.id end
	return table.concat(out, ",")
end
assert(idsOf(Track.Of()) == "41,40" and idsOf(Track.Of("arms")) == "40" and idsOf(Track.Blocks()) == "41,40")
ns.Spec.Set("arms")
assert(idsOf(Track.Of()) == "40" and idsOf(Track.Blocks()) == "40" and not Track.Has(41), "switching back shows arms' list")
assert(Track.Remove(40, "fury") and Track.Has(40) and not Track.Has(40, "fury"), "only fury's entry goes")
Track.Add({ itemID = 42, slot = 1 })
Track.List()[#Track.List()].spec = nil
assert(Track.Has(42) and idsOf(Track.Of()) == "40,42", "no spec: the current spec's")
ns.Spec.Set("fury")
assert(Track.Has(42) and idsOf(Track.Of()) == "41,42", "and still the current one after a switch")
Track.Remove(42)
Track.Add(row(40))
local got = #obtained
bags[40] = 1
ns.Fire("EG_BAGS_CHANGED")
assert(#obtained == got + 1 and obtained[#obtained].id == 40 and not Track.Has(40) and not Track.Has(40, "arms"), "both specs' entries go, one announcement")
bags[40] = nil
assert(Track.Remove(41) and #Track.List() == 0)
ns.Spec.Set("auto")

-- A secret character name has no saved store: the list lives for the session.
issecretvalue = function(v) return v == "Ann" end
assert(ns.Char() == nil)
assert(Track.Add(row(20)) == true and Track.Has(20) and #Track.List() == 1 and Track.Remove(20) and #Track.List() == 0)
issecretvalue = nil

-- Zone alerts: Track.Here is pure; the events announce once per item per visit, in chat and as EG_TRACKED_HERE; several
-- items at once are one alert. A Shaman: 30 is tracked for Enhancement, 31 for Elemental; both count wherever you are.
local Z = dofile(here .. "/wow.lua")(here .. "/..", {
	class = "SHAMAN",
	items = {
		[30] = { src = { { t = "quest", id = 5, lvl = 10 }, { t = "drop", id = 100, zone = 1 } } },
		[31] = { src = { { t = "drop", id = 101, zone = 291 } } },
		[32] = { src = { { t = "drop", id = 102, zone = 2 } } },
		[33] = { src = { { t = "drop", id = 103, zone = 1, fac = 2 } } },
		[34] = { src = { { t = "drop", id = 104, zone = 1, cls = 2 } } },
	},
	zones = { [1] = { cont = 1 }, [2] = { cont = 1 }, [291] = { cont = 1, inst = true, ent = { 1 } } },
})
local at, zcombat = 1, false
C_Map = { GetBestMapForUnit = function() return at end }
function InCombatLockdown() return zcombat end
C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end, GetItemCount = function() return 0 end, IsEquippedItem = function() return false end }
Z.ns.Npcs = { [100] = { n = "Edwin VanCleef" }, [102] = { n = "Hogger" } }
assert(loadfile(here .. "/../Track.lua"))("GearHerald", Z.ns)
Z.login()
local zns, zTrack = Z.ns, Z.ns.Track
local alerts = {}
zns.On("EG_TRACKED_HERE", function(id, entry, src, text) alerts[#alerts + 1] = { id = id, entry = entry, src = src, text = text } end)
local function inZone(zone, faction) return { zone = zone, faction = faction or "Alliance", class = "WARRIOR", done = {} } end
local function ids(hits)
	local out = {}
	for i, h in ipairs(hits) do out[i] = h.entry.id end
	return table.concat(out, ",")
end
for id = 30, 34 do zTrack.List()[#zTrack.List() + 1] = { id = id, slot = 1, added = 1, src = id == 30 and "quest:5" or nil, spec = id == 31 and "ele" or "enh" } end
zTrack.List()[#zTrack.List() + 1] = { id = 30, slot = 1, added = 2, spec = "ele" }
assert(zns.Spec.Current() == "enh" and #zTrack.Of() == 4 and #zTrack.Of("ele") == 2)

assert(ids(zTrack.Here(inZone(1))) == "30,31", "zone 1: the drop there and the instance entered from it (every spec, 30 once); the other faction and the class-locked drop miss")
assert(zTrack.Here(inZone(1))[1].src.id == 100 and zTrack.Here(inZone(1))[1].entry == zTrack.List()[1], "a tracked quest source with no place does not hide the drop here")
assert(ids(zTrack.Here(inZone(2))) == "32", "another zone lists only what is there")
assert(ids(zTrack.Here(inZone(291))) == "31", "inside the instance")
assert(ids(zTrack.Here(inZone(1, "Horde"))) == "30,31,33", "other faction swaps")
assert(zTrack.Here(inZone(nil))[1] == nil and zTrack.Here(inZone(99))[1] == nil, "no zone or an unlisted one: nothing")
local done = inZone(1)
done.done = { [5] = true }
assert(ids(zTrack.Here(done)) == "30,31", "a done quest source is skipped, the drop still counts")

-- Events: once per visit; leaving clears it; the pref off silences it; combat waits.
at, alerts = 1, {}
zns.Fire("PLAYER_ENTERING_WORLD")
zns.Fire("ZONE_CHANGED_NEW_AREA")
assert(#alerts == 1 and alerts[1].id == 30 and alerts[1].text == "2 tracked items here", "the Enhancement and the Elemental item: one alert, not two")
assert(alerts[1].entry.id == 30 and alerts[1].src.zone == 1, "the first item's entry and source ride along")
assert(Z.said("Tracked gear here: item 30, item 31$"), "one chat line naming both")
local said = #Z.lines
zns.Fire("ZONE_CHANGED_NEW_AREA")
assert(#alerts == 1 and #Z.lines == said, "still in the zone: nothing more")

at = 291
zns.Fire("ZONE_CHANGED_NEW_AREA")
assert(#alerts == 1, "entrance to inside the instance is the same visit")
at = 2
zns.Fire("ZONE_CHANGED_NEW_AREA")
assert(#alerts == 2 and alerts[2].id == 32 and alerts[2].text == "drops from Hogger", "another zone: its own item, with its source")
assert(Z.said("Tracked gear here: item 32 %(drops from Hogger%)") and #Z.lines == said + 1, "one chat line")
at = 1
zns.Fire("ZONE_CHANGED_NEW_AREA")
assert(#alerts == 3, "left and came back: announced again")

zns.db.prefs.alertZone = false
at = 2
zns.Fire("ZONE_CHANGED_NEW_AREA")
at = 1
zns.Fire("ZONE_CHANGED_NEW_AREA")
assert(#alerts == 3, "pref off: silent")
zns.db.prefs.alertZone = true

at = nil
zns.Fire("PLAYER_ENTERING_WORLD")
at = 1
zns.Fire("ZONE_CHANGED_NEW_AREA")
assert(#alerts == 3, "a load screen with no map does not forget the visit")

at = 2
zns.Fire("ZONE_CHANGED_NEW_AREA")
at, zcombat = 1, true
alerts, said = {}, #Z.lines
zns.Fire("ZONE_CHANGED_NEW_AREA")
assert(#alerts == 0 and #Z.lines == said, "held in combat")
zcombat = false
Z.fire("PLAYER_REGEN_ENABLED")
assert(#alerts == 1 and alerts[1].text == "2 tracked items here" and #Z.lines == said + 1, "announced after combat, as one")
Z.fire("PLAYER_REGEN_ENABLED")
assert(#alerts == 1, "once")

-- Never a frame: this file builds none.
local frames = #W.frames
assert(loadfile(here .. "/../Track.lua"))("GearHerald", { On = function() end, Fire = function() end })
assert(#W.frames == frames)

-- EG_SHOW_ITEM on the character page: a fake CharacterFrame with every frame method a no-op.
local P = dofile(here .. "/wow.lua")(here .. "/..", {})
local shown, calls = {}, {}
local function fake(on)
	local f = {}
	shown[f] = on or false
	local own = {
		Show = function(self) shown[self] = true end, Hide = function(self) shown[self] = false end,
		SetShown = function(self, v) shown[self] = not not v end, IsShown = function(self) return shown[self] end,
		IsMouseOver = function() return false end, IsRightPaneCollapsed = function() return false end,
		CreateTexture = function() return fake() end, CreateFontString = function() return fake() end, CreateMaskTexture = function() return fake() end,
		GetFrameStrata = function() return "HIGH" end, GetNumPoints = function() return 0 end, GetChildren = function() end,
	}
	return setmetatable(f, { __index = function(_, k) return own[k] or function() return 0 end end })
end
local character = fake(true)
character.LeftPaneHost, character.RightPaneHost, character.TitleContainer = fake(true), fake(true), fake(true)
character.ModeTabs = false
CharacterFrame, PaperDollFrame, CharacterStatsPaneScrollBox, PaperDollSidebarTabs = character, fake(), fake(), fake()
CreateFrame = function() return fake() end
hooksecurefunc = function() end
CreateScrollBoxListLinearView, CreateAnchor, CreateDataProvider = function() return fake() end, function() return {} end, function(t) return t end
ScrollUtil, ScrollBoxConstants = { InitScrollBoxListWithScrollBar = function() end, AddManagedScrollBarVisibilityBehavior = function() end }, {}
SOUNDKIT, PlaySound, GameTooltip = {}, function() end, fake()
local colour = { GetRGB = function() return 1, 1, 1 end, WrapTextInColorCode = function(_, t) return t end }
NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR, GRAY_FONT_COLOR, ORANGE_FONT_COLOR, RED_FONT_COLOR = colour, colour, colour, colour, colour
ToggleCharacter = function() calls[#calls + 1] = "ToggleCharacter" end
ShowUIPanel = function() calls[#calls + 1] = "ShowUIPanel" end
local listed, hidden = { itemID = 50, slot = 5, gain = 20, src = { t = "quest" }, srcs = {}, rl = 10 }, { itemID = 51, slot = 5, gain = 9, src = { t = "quest" }, srcs = {}, rl = 10 }
P.ns.Suggest.Top = function(slot, n) return slot == 5 and { listed } or {} end
P.ns.Suggest.All = function() return { [5] = { listed, hidden } } end
local detailShown = {}
P.ns.CharDetail = { Build = function() return fake() end, Place = function() end, Clear = function() detailShown[#detailShown + 1] = false end, Help = function() end, Show = function(r) detailShown[#detailShown + 1] = r end }
P.ns.CharSettings = { Build = function() end }
assert(loadfile(here .. "/../UI/CharPage.lua"))("GearHerald", P.ns)
P.login()
local page = P.ns.CharPage
local function lastShown() return detailShown[#detailShown] end

-- Frame shown: the page opens and selects a listed row, and a row the per-slot cap hid but that is still an upgrade.
P.ns.Fire("EG_SHOW_ITEM", 50, 5)
assert(lastShown() == listed, "listed row selected")
P.ns.Fire("EG_SHOW_ITEM", 51, 5)
assert(lastShown() == hidden, "an upgrade past the cap still shows its detail")
local lines = #P.lines
P.ns.Fire("EG_SHOW_ITEM", 52, 5)
assert(P.said("That item is no longer an upgrade") and #P.lines == lines + 1, "not an upgrade: said once")
assert(lastShown() ~= nil and lastShown() ~= hidden, "the pane falls back to the first upgrade")

-- Frame closed: nothing opens, the item waits for the next show.
shown[character] = false
P.lines = {}
P.ns.Fire("EG_SHOW_ITEM", 51, 5)
assert(P.said("Press C to open Gear Herald") and #calls == 0, "asks for C, opens nothing itself")
assert(not P.said("no longer"))
assert(#calls == 0, "never ToggleCharacter / ShowUIPanel")

-- Random suffixes: only an upgrade roll ends the entry. Chest 50 rolls (average 10 Agility); a Rogue wears 5 Agility.
do
	local count, on, held = 0, false, {}
	local R = dofile(here .. "/wow.lua")(here .. "/..", { class = "ROGUE", level = 20, item = {
		GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end,
		GetItemCount = function() return count end, IsEquippedItem = function() return on end,
	}, items = { [50] = { slot = 5, cls = 4, sub = 2, rl = 10, rs = true, stats = {}, rsMean = { agi = 10 }, src = { { t = "drop", id = 1 } } } } })
	assert(loadfile(here .. "/../Track.lua"))("GearHerald", R.ns)
	R.login()
	local n, S = R.ns, R.ns.Score
	local T, toasts = n.Track, {}
	n.On("EG_GEAR_OBTAINED", function(_, e) toasts[#toasts + 1] = e.gainText end)
	local function chest(link) return { itemID = 50, link = link, slot = 5, cls = 4, sub = 2, rl = 10, stats = { agi = tonumber(link:match("roll(%d+)")) or 10 } } end
	local equipped = { [5] = { itemID = 1, slot = 5, stats = { agi = 5 } } }
	S.FromLink = function(link) return chest(link), true end
	S.Equipped = function() return equipped end
	n.Suggest.Bags = function() return held end
	local env
	local function pct(link) return ("+%d%%"):format(math.floor(S.ForLink(link).gain + 0.5)) end
	n.CharDetail = { Env = function() return { count = function() return count end, equipped = function() return on end } end, Steps = function(_, _, e) env = e return { steps = {} } end }
	local function got(...)
		held = {}
		for i, link in ipairs({ ... }) do held[i] = chest(link) end
		count = #held
		n.Fire("EG_BAGS_CHANGED")
	end

	got("roll4")
	assert(T.Add(row(50, 5)) == true, "a bad roll in the bags does not stop tracking another")
	got("roll4")
	assert(T.Has(50) and #toasts == 0, "a bad roll: still tracked, no toast")
	local b = T.Blocks()[1]
	assert(not b.owned and not b.complete and not b.stale and b.gainText == "5 " .. pct("item:50"), "judged as not owned, by the average roll: " .. b.gainText)
	assert(env.count(50) == 0 and env.count(51) == 1 and env.equipped(50) == false, "its steps too")
	n.Spec.Set("assa")
	got("roll4", "roll20")
	assert(T.Has(50, "combat") and #toasts == 0, "another spec's entry waits for that spec")
	n.Spec.Set("combat")
	assert(not T.Has(50) and #toasts == 1 and toasts[1] == "5 " .. pct("roll20"), "the good roll ends it, with its own gain: " .. tostring(toasts[1]))
	assert(select(2, T.Add(row(50, 5))) == "owned")

	-- Worn: a roll the average would beat keeps the entry, a good one ends it.
	held, count = {}, 0
	T.Add(row(50, 5))
	equipped, count, on = { [5] = chest("roll4") }, 1, true
	R.fire("PLAYER_EQUIPMENT_CHANGED", 5)
	assert(T.Has(50) and not T.Blocks()[1].equipped, "a bad roll worn")
	equipped = { [5] = chest("roll20") }
	R.fire("PLAYER_EQUIPMENT_CHANGED", 5)
	assert(not T.Has(50) and #toasts == 2, "a good roll worn")
end

io.stdout:write("track_spec: all checks passed\n")
