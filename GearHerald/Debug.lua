-- Gear Herald chat test commands: read-only views of the engine for testing in game before the UI exists. Each run's
-- output also goes to GearHeraldDB.lastTest = { cmd, at, lines } (overwritten per run, links as plain text), so
-- it can be read from SavedVariables after /quit. Nothing here touches a frame.
--   /gh spec                         auto spec, ranks per classic tree, override.
--   /gh suggest [all|slot] [level]   the top ROWS rows per slot from Suggest.For; slot = name or id 1..18.
--   /gh equipped                     every equipped item with its score value, and the caps.
--   /gh why <item link>              Score.Why rows (what it adds over what it replaces), and the Judge verdict.
local _, ns = ...
local Score, Suggest, Effort, Spec = ns.Score, ns.Suggest, ns.Effort, ns.Spec

local ROWS, SAVE_CAP = 5, 300
local NONE = {}
local SLOT = { "head", "neck", "shoulder", "shirt", "chest", "waist", "legs", "feet", "wrist", "hands", "finger1", "finger2", "trinket1", "trinket2", "back", "mainhand", "offhand", "ranged" }
local ALIAS = { ring = 11, trinket = 13, cloak = 15, mh = 16, oh = 17, weapon = 16, gloves = 10, boots = 8, belt = 6, bracers = 9, shoulders = 3 }
for id, name in ipairs(SLOT) do ALIAS[name] = id end
-- Rings and trinkets are judged against the weaker of the pair, so slot 11 and 13 already cover 12 and 14.
local ALL = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 13, 15, 16, 17, 18 }

---------------------------------------------------------------------------------------------------------------------
-- Output

local run = 0

local function plain(line) return (line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H(item:%d+)[^|]*|h(.-)|h", "%2 (%1)")) end

local function start(cmd)
	run = run + 1
	ns.db.lastTest = { cmd = cmd, at = date("%Y-%m-%d %H:%M:%S"), lines = {} }
	return run
end

-- Lines of an older run (items loading late) still print but no longer go into lastTest.
local function say(id, line)
	ns.log(line)
	local test = ns.db.lastTest
	if id ~= run or not test or #test.lines >= SAVE_CAP then return end

	test.lines[#test.lines + 1] = plain(line)
end

local waiting = {}

-- fn(link) now when the client has the item; else after ITEM_DATA_LOAD_RESULT (link nil when the load failed).
-- Returns true when it had to wait.
local function withLink(itemID, link, fn)
	link = link or select(2, C_Item.GetItemInfo(itemID))
	if link then return fn(link) end

	if not waiting[itemID] then
		waiting[itemID] = {}
		C_Item.RequestLoadItemDataByID(itemID)
	end
	table.insert(waiting[itemID], fn)
	return true
end

ns.On("ITEM_DATA_LOAD_RESULT", function(itemID, success)
	local list = not ns.Secret(itemID) and waiting[itemID]
	if not list then return end

	waiting[itemID] = nil
	local link = success and select(2, C_Item.GetItemInfo(itemID)) or nil
	for _, fn in ipairs(list) do fn(link) end
end)

local function playerReady()
	local level = UnitLevel("player")
	return not ns.Secret(level) and type(level) == "number"
end

local function capsLines(id, st)
	for _, key in ipairs({ "hit", "expertise", "def" }) do
		local segments = st.caps[key]
		if segments then
			local parts = {}
			for _, seg in ipairs(segments) do parts[#parts + 1] = string.format("%.0f at %g", seg[1], seg[2]) end
			say(id, string.format("  %s: have %.0f rating, counts up to %s (weight factor)", key, st.totals[key] or 0, table.concat(parts, ", then ")))
		end
	end
end

---------------------------------------------------------------------------------------------------------------------
-- /gh spec

function ns.commands.spec()
	local id = start("spec")
	local _, class = UnitClass("player")
	local char, points = ns.Char(), Spec.Points()
	say(id, string.format("spec: %s (auto %s, override %s)", tostring(Spec.Current()), tostring(Spec.Auto(class)), char and char.spec or "n/a"))
	if not points then return say(id, "talent tree unreadable: the class default is used") end

	say(id, string.format("ranks per classic tree, left to right: %d / %d / %d", points[1], points[2], points[3]))
end

---------------------------------------------------------------------------------------------------------------------
-- /gh suggest

local function where(src)
	local zones = ns.Zones or NONE
	local zone = src.zone and zones[src.zone]
	if not zone then return "" end
	if src.x then return string.format(" %s %.1f, %.1f", zone.name, src.x, src.y or 0) end

	local ent = zone.ent
	if not ent then return " " .. zone.name end
	local outside = zones[ent[1]]
	return string.format(" %s (entrance %s %.1f, %.1f)", zone.name, outside and outside.name or tostring(ent[1]), ent[2], ent[3])
end

local function source(src)
	local text = Effort.Kind(src) .. (src.id and " #" .. src.id or "") .. where(src)
	if src.cost then text = text .. string.format(" %.2fg", src.cost / 10000) end
	return text
end

local function rowLine(row, link)
	local effort = row.effort
	return string.format("%s %s +%.1f%% %s (%d) %s, req %d%s", SLOT[row.slot] or tostring(row.slot), link or "[item " .. row.itemID .. "]", row.gain, Effort.Word(effort), effort, source(row.src), row.rl, row.reason and ", " .. row.reason or "")
end

function ns.commands.suggest(args)
	local which, level = (args[1] or "all"):lower(), tonumber(args[2])
	local slot = which == "all" and "all" or ALIAS[which] or tonumber(which)
	if slot ~= "all" and not SLOT[slot] then return ns.log("unknown slot; use all, an id 1-18 or one of: " .. table.concat(SLOT, " ")) end
	if level and (level < 1 or level > 60 or level % 1 ~= 0) then return ns.log("level must be 1-60") end
	if not playerReady() then return ns.log("player level unreadable right now") end

	local ctx = Suggest.Context(level)
	local id = start("suggest " .. table.concat(args, " "))
	say(id, string.format("suggest: %s level %d, spec %s, solo %s, top %d per slot", ctx.class, ctx.level, tostring(ctx.spec), tostring(ns.db.prefs.solo), ROWS))
	local shown, late = 0, 0
	for _, s in ipairs(slot == "all" and ALL or { slot }) do
		local rows = Suggest.For(s, ctx)
		for i = 1, math.min(ROWS, #rows) do
			local row = rows[i]
			if withLink(row.itemID, row.link, function(link) say(id, rowLine(row, link)) end) then late = late + 1 end
			shown = shown + 1
		end
	end
	if shown == 0 then return say(id, "no upgrades found") end
	if late > 0 then say(id, late .. " item(s) loading, their lines follow") end
end

---------------------------------------------------------------------------------------------------------------------
-- /gh equipped

function ns.commands.equipped()
	local st = playerReady() and Score.State()
	if not st then return ns.log("player state unreadable right now") end

	local id = start("equipped")
	say(id, string.format("equipped: %s level %d, spec %s (%s), solo %s", st.class, st.level, st.spec.label, tostring(Spec.Current()), tostring(ns.db.prefs.solo)))
	local total = 0
	for slot = 1, 18 do
		local entry = st.worn[slot]
		if entry then
			total = total + st.wornValue[slot]
			say(id, string.format("%s %s %.2f", SLOT[slot], entry.link or "?", st.wornValue[slot]))
		end
	end
	say(id, string.format("total %.2f", total))
	capsLines(id, st)
end

---------------------------------------------------------------------------------------------------------------------
-- /gh why


function ns.commands.why(_, rest)
	local link = rest and (rest:match("|c%x+|Hitem:.-|r") or rest:match("item:[%-%d:]+"))
	if not link then return ns.log("usage: /gh why <shift-click an item>") end
	local st = playerReady() and Score.State()
	if not st then return ns.log("player state unreadable right now") end

	local id = start("why " .. link)
	local item = Score.FromLink(link)
	if not item then
		pcall(C_Item.RequestLoadItemDataByID, link)
		return say(id, "not an equippable item, or the client has not loaded it yet: try again in a second")
	end

	say(id, string.format("why %s: %s level %d, spec %s, solo %s", link, st.class, st.level, st.spec.label, tostring(ns.db.prefs.solo)))
	local v = Score.Judge(item, st)
	if not v.slot then return say(id, "verdict: not judged, reason " .. tostring(v.reason) .. (v.fromLevel and " (usable from level " .. v.fromLevel .. ")" or "")) end

	local slot = v.slot
	local why = Score.Why(item, st, slot)
	if #why.over == 0 then say(id, "replaces: nothing (" .. SLOT[slot] .. " empty)") end
	for _, worn in ipairs(why.over) do say(id, "replaces: " .. (worn.link or "?")) end
	-- One line per stat: the amount it adds (minus what it replaces) × weight → value after caps and factors.
	for _, row in ipairs(why.rows) do
		say(id, string.format("  %s %+g × %g → %+.2f%s", row.key, row.amount, row.weight, row.value, st.caps[row.key] and " (capped)" or ""))
	end
	if why.factor < 1 then say(id, string.format("  armor type: counts %.0f%%", why.factor * 100)) end
	capsLines(id, st)

	local value, base = Score.Value(item, st, slot), Score.Base(item.slot, slot, st)
	say(id, string.format("verdict: %s %.2f vs %.2f = %+.1f%% (upgrade at %d%%): %s%s", SLOT[slot], value, base, v.gain, Score.THRESHOLD, v.upgrade and "UPGRADE" or "no", v.reason and ", note " .. v.reason or ""))
end
