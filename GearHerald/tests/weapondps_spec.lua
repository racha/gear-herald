-- Worn weapon DPS on Forever: GetItemStats has no DPS key, so FromLink reads it off the tooltip: lua tests/weapondps_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local W = dofile(here .. "/wow.lua")(here .. "/..", { class = "PALADIN", level = 26 })
local Score = W.ns.Score

-- Wolfsbane (2H sword, Forever custom, not in ns.Items) against the Taskmaster Axe (2H axe, caster stats).
local LINKS = {
	["|Hitem:900001|h"] = { 900001, 8, { ITEM_MOD_STAMINA_SHORT = 9, ITEM_MOD_INTELLECT_SHORT = 10 }, { { leftText = "Wolfsbane" }, { leftText = "69 - 105 Damage", rightText = "Speed 3.40" }, { leftText = "(25.6 damage per second)" } } },
	["|Hitem:900002|h"] = { 900002, 1, { ITEM_MOD_STAMINA_SHORT = 8, ITEM_MOD_SPIRIT_SHORT = 8, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 45, ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15 }, { { leftText = "Taskmaster Axe" }, { leftText = "37 - 56 Damage", rightText = "Speed 3,20" }, { leftText = "(14,6 damage per second)" } } },
}
local tips = 0
DPS_TEMPLATE, SPEED = "(%s damage per second)", "Speed"
C_Item = {
	GetItemInfoInstant = function(link) local f = LINKS[link] return f[1], "Weapon", "", "INVTYPE_2HWEAPON", 0, 2, f[2] end,
	GetItemStats = function(link) return LINKS[link][3] end,
	GetItemInfo = function() return "name", "link", 3, 31, 18 end,
}
C_TooltipInfo = { GetHyperlink = function(link) tips = tips + 1 return { lines = LINKS[link][4] } end }

local wolfsbane, axe = Score.FromLink("|Hitem:900001|h"), Score.FromLink("|Hitem:900002|h")
assert(wolfsbane.dps == 25.6 and wolfsbane.spd == 3.4, tostring(wolfsbane.dps))
assert(axe.dps == 14.6 and axe.spd == 3.2, "decimal comma")
Score.FromLink("|Hitem:900001|h")
assert(tips == 2, "tooltip read once per link")

local function gain(worn)
	local st = Score.Build({ class = "PALADIN", spec = "ret", level = 26, equipped = { [16] = worn }, totals = {} })
	return Score.Judge(axe, st), Score.Value(worn, st, 16), Score.Value(axe, st, 16)
end
local blind = {}
for k, v in pairs(wolfsbane) do blind[k] = v end
blind.dps = nil
local before, wornBefore, axeBefore = gain(blind)
local after, wornAfter, axeAfter = gain(wolfsbane)
io.stdout:write(string.format("weapondps_spec: Taskmaster Axe vs Wolfsbane, Ret 26: before %s%.1f%% (worn %.2f, new %.2f); after %+.1f%% (worn %.2f, new %.2f)\n",
	before.gain >= 0 and "+" or "", before.gain, wornBefore, axeBefore, after.gain, wornAfter, axeAfter))
assert(before.upgrade, "the old reading offered the axe")
assert(not after.upgrade and after.gain < 0, "a 14.6-DPS caster axe is no upgrade over 25.6-DPS Wolfsbane")

-- No tooltip DPS line and no data: DPS stays nil rather than a guess; a known item falls back to its data.
C_TooltipInfo = { GetHyperlink = function() return { lines = { { leftText = "nothing" } } } end }
LINKS["|Hitem:753|h"] = { 753, 7, { ITEM_MOD_STAMINA_SHORT = 4 }, {} }
W.ns.Items[753] = { slot = 13, cls = 2, sub = 7, rl = 23, stats = { sta = 4 }, dps = 14.55, spd = 2.2 }
local known = Score.FromLink("|Hitem:753|h")
assert(known.dps == 14.55 and known.spd == 2.2)
DPS_TEMPLATE, SPEED, C_Item, C_TooltipInfo = nil, nil, nil, nil

io.stdout:write("weapondps_spec: all checks passed\n")
