-- Dungeon and raid level ranges (docs/DATA.md "Zones"), from web research on 2026-11-25. The build takes min from the client
-- (LFGDungeons.ContentTuningID -> ContentTuning.MinLevelSquish, the "16+" the game shows) and max from this table; the client
-- has no max. None of these instances scale.
--   [zone name in Zones.lua] = { lfg = "LFGDungeons Name_lang"?, min = n?, max = n, conf = "high" | "medium" | "low", src = "codes" }
--     lfg: the client row whose recommended level is min (LFG names differ from ours: "Deadmines", "Zul'Farak" [sic]...);
--     min: only for an instance with no LFGDungeons row (the build stops if a row has both or neither).
-- Original dungeons: max is the median of Warcraft Tavern, pokde and Gameleap/Wowhead "Easy" (no official max on Forever;
-- RankedBoost, allthings.how and Zockify confirm the client min). Forever's new dungeons: Blizzard's dungeon post and forum table.
-- Sources:
--   BN https://news.blizzard.com/en-us/article/24301455            BF https://eu.forums.blizzard.com/en/wow/t/628618
--   BR https://news.blizzard.com/en-us/article/24303009/           KL https://kami-labs.fr/en/wow-forever/interview-raids-jcj-wow-forever/
--   RB https://rankedboost.com/world-of-warcraft/forever/dungeons/ RR https://rankedboost.com/world-of-warcraft/forever/raids/
--   WT https://www.warcrafttavern.com/forever/guides/dungeons/      PK https://pokde.net/gaming/pc-master-race/wow-forever-dungeons-and-raids-by-level-complete-list
--   GL https://www.gameleap.com/articles/wow-forever-dungeon-list-by-level  LF https://lfcarry.com/guides/wow-forever-dungeons
--   ZK https://www.zockify.com/forever/dungeons/                   AT https://allthings.how/?p=342940
local CLASSIC = "RB AT ZK WT PK GL"
local NEW = "BN BF WT PK LF RB"
return {
	["Ragefire Chasm"] = { lfg = "Ragefire Chasm", max = 18, conf = "medium", src = CLASSIC },
	["The Deadmines"] = { lfg = "Deadmines", max = 24, conf = "low", src = CLASSIC },
	["Wailing Caverns"] = { lfg = "Wailing Caverns", max = 24, conf = "medium", src = CLASSIC },
	["Shadowfang Keep"] = { lfg = "Shadowfang Keep", max = 28, conf = "low", src = CLASSIC },
	["Blackfathom Deeps"] = { lfg = "Blackfathom Deeps", max = 30, conf = "low", src = CLASSIC },
	["The Stockade"] = { lfg = "Stormwind Stockades", max = 30, conf = "low", src = CLASSIC },
	["Razorfen Kraul"] = { lfg = "Razorfen Kraul", max = 38, conf = "medium", src = CLASSIC },
	["Gnomeregan"] = { lfg = "Gnomeregan", max = 38, conf = "medium", src = CLASSIC },
	-- One zone for all four wings (Graveyard 30-38 up to Cathedral 38-46 on Warcraft Tavern).
	["Scarlet Monastery"] = { lfg = "Scarlet Monastery", max = 46, conf = "medium", src = CLASSIC },
	["Razorfen Downs"] = { lfg = "Razorfen Downs", max = 46, conf = "medium", src = CLASSIC },
	["Uldaman"] = { lfg = "Uldaman", max = 47, conf = "low", src = CLASSIC },
	["Zul'Farrak"] = { lfg = "Zul'Farak", max = 50, conf = "low", src = CLASSIC },
	["Maraudon"] = { lfg = "Maraudon", max = 51, conf = "medium", src = CLASSIC },
	["The Temple of Atal'Hakkar"] = { lfg = "Sunken Temple", max = 55, conf = "medium", src = CLASSIC },
	["Blackrock Depths"] = { lfg = "Blackrock Depths", max = 60, conf = "high", src = CLASSIC },
	-- One zone for Lower and Upper Blackrock Spire; both LFG rows share ContentTuning 5239 (53).
	["Blackrock Spire"] = { lfg = "Lower Blackrock Spire", max = 60, conf = "high", src = CLASSIC },
	-- The main Dire Maul zone and its wings; the three LFG rows share ContentTuning 5241 (54).
	["Dire Maul"] = { lfg = "Dire Maul - North", max = 60, conf = "high", src = CLASSIC },
	["Dire Maul - East"] = { lfg = "Dire Maul - East", max = 60, conf = "high", src = CLASSIC },
	["Dire Maul - West"] = { lfg = "Dire Maul - West", max = 60, conf = "high", src = CLASSIC },
	["Dire Maul - North"] = { lfg = "Dire Maul - North", max = 60, conf = "high", src = CLASSIC },
	["Stratholme"] = { lfg = "Stratholme", max = 60, conf = "high", src = CLASSIC },
	["Scholomance"] = { lfg = "Scholomance", max = 60, conf = "high", src = CLASSIC },

	["The Hall of Thanes"] = { lfg = "Hall of Thanes", max = 18, conf = "high", src = NEW },
	["Ruins of Lordaeron"] = { lfg = "Ruins of Lordaeron", max = 20, conf = "high", src = NEW },
	-- Blizzard lists 24-29; the client recommends 26 (RankedBoost and Zockify show 26). Warcraft Tavern says 26-33.
	["Excavation Site: Wetlands"] = { lfg = "Excavation Site: Wetlands", max = 29, conf = "medium", src = NEW },
	["City of Dalaran"] = { lfg = "City of Dalaran", max = 33, conf = "high", src = NEW },
	["The Drowned City"] = { lfg = "The Drowned City", max = 40, conf = "high", src = NEW },
	-- Blizzard corrected 40-55 to 40-45 on 2026-09-15; games.gg still shows 40-55.
	["Krol'dok Stronghold"] = { lfg = "Krol'dok Stronghold", max = 45, conf = "high", src = NEW },
	["Alcaz Prison"] = { lfg = "Alcaz Prison", max = 53, conf = "high", src = NEW },
	["Blackmaw Hold"] = { lfg = "Blackmaw Hold", max = 60, conf = "high", src = NEW },
	-- Blizzard lists 58-60 (every web guide repeats it); the client's ContentTuning 7033 recommends 60.
	["The Shaper's Terrace"] = { lfg = "The Shaper's Terrace", max = 60, conf = "medium", src = NEW },

	["Onyxia's Lair"] = { lfg = "Onyxia", max = 60, conf = "high", src = "BR RR PK" },
	["Molten Core"] = { lfg = "Molten Core", max = 60, conf = "medium", src = "RR KL" },
	["Blackwing Lair"] = { lfg = "Blackwing Lair", max = 60, conf = "medium", src = "RR" },
	["Zul'Gurub"] = { lfg = "Zul'Gurub", max = 60, conf = "medium", src = "KL" },
	["The Barrow Deeps"] = { min = 60, max = 60, conf = "high", src = "BR PK" },
	["Hyjal Summit"] = { min = 60, max = 60, conf = "high", src = "BR PK" },
	["Ruins of Ahn'Qiraj"] = { min = 60, max = 60, conf = "medium", src = "RR" },
	["Temple of Ahn'Qiraj"] = { min = 60, max = 60, conf = "medium", src = "RR" },
	["Naxxramas"] = { min = 60, max = 60, conf = "low", src = "KL" },
}
