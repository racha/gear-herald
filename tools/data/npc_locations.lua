-- Places for NPCs and objects that QuestieDB Forever cannot place (no spawns, no zoneID) or places wrongly, from web research on
-- 2026-11-25 and 2026-11-26 (Wowhead Forever NPC pages, Warcraft Tavern, Method, warcraft.wiki.gg, wowhandbook; docs/DATA.md
-- "Dungeon locations", "Where a source is"). Drop, vendor and quest NPCs and objects read them alike. The build reads a row only
-- for one QuestieDB has no place for: QuestieDB wins, unless the row says override = true (QuestieDB places it wrongly, e.g. a
-- Forever dungeon mob logged at its entrance zone's coordinates, or on a continent map) or its spawns span dungeon wings.
--   npcs[npcId] / objects[objectId] = { area = areaId, x = n?, y = n?, boss = true?, override = true?, conf = "high" | "medium", src = "url" }
--     area: an outdoor zone or an instance, resolved like a QuestieDB zoneID (an instance gives inst = true, no x/y; a PvP hall
--     its entrance); x, y: a point in that zone; boss: the source calls it a boss (otherwise only QuestieDB rank 3 is one); src:
--     the page the place comes from.
--   instances[areaId] = { ent = { outdoor areaId, x, y } }: Forever dungeons that QuestieDB's dungeons.lua lacks. The area id
--     is the client AreaTable row whose ContinentID is the dungeon's Map row (InstanceType 1); the name is that Map row's.
-- Left out: Sabella No-Eyes 269151 (no place found anywhere, confidence low); Grunnda Wolfheart 13218 (sells the items she is
-- listed as dropping: the build's vendor rule); Lokholar the Ice Lord 13256 (Alterac Valley, a battleground with no UiMap
-- row in the client, so no zone to name).
return {
	-- Entrances from the research notes; each outdoor zone matches the client's AreaTable exterior row (Blackmaw Hold 1216 in
	-- Azshara, The Shaper's Terrace 16985 in Un'Goro Crater, Alcaz Island 2079 in Dustwallow Marsh, Krol'dok Stronghold 17780
	-- in Riverglades). City of Dalaran (16544) and Excavation Site: Wetlands (16732) are already in dungeons.lua.
	instances = {
		[16550] = { ent = { 33, 21.4, 27.9 } }, -- The Drowned City, off Stranglethorn Vale
		[16554] = { ent = { 16, 38.7, 33.4 } }, -- Blackmaw Hold, Azshara
		[16620] = { ent = { 15, 75, 15 } }, -- Alcaz Prison, Dustwallow Marsh
		[16667] = { ent = { 490, 48, 6 } }, -- The Shaper's Terrace, Un'Goro Crater
		[16842] = { ent = { 16591, 37.5, 37.5 } }, -- Krol'dok Stronghold, Riverglades
	},
	npcs = {
	[1063] = { area = 8, conf = "high", src = "https://www.wowhead.com/forever/npc=1063" }, -- Jade, Swamp of Sorrows
	[1849] = { area = 28, conf = "medium", src = "https://www.wowhead.com/forever/npc=1849" }, -- Dreadwhisper, Western Plaguelands
	[3671] = { area = 718, boss = true, conf = "high", src = "https://www.wowhead.com/forever/npc=3671" }, -- Lady Anacondra, Wailing Caverns
	[4627] = { area = 209, conf = "high", src = "https://www.wowhead.com/forever/npc=4627" }, -- Arugal's Voidwalker, Shadowfang Keep
	[8206] = { area = 440, conf = "high", src = "https://www.wowhead.com/forever/npc=8206" }, -- Soul of Tanaris, Tanaris
	[11497] = { area = 357, conf = "medium", src = "https://www.wowhead.com/forever/npc=11497" }, -- The Razza, Feralas
	[14235] = { area = 15, conf = "high", src = "https://www.wowhead.com/forever/npc=14235" }, -- The Rot, Dustwallow Marsh
	[15989] = { area = 3456, boss = true, conf = "high", src = "https://www.wowhead.com/forever/npc=15989" }, -- Sapphiron, Naxxramas
	[245999] = { area = 16544, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Arcane Anomaly, City of Dalaran
	[246664] = { area = 16544, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Fragmented Sentry, City of Dalaran
	[247126] = { area = 16544, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Atrexis the Grave Knight, City of Dalaran
	-- City of Dalaran bosses and trash: QuestieDB's traces log them at Alterac Mountains points (the entrance zone), so these rows
	-- override them; medium = only Wowhead's zone label names the dungeon.
	[246003] = { area = 16544, override = true, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Fel Ancient, City of Dalaran
	[246008] = { area = 16544, override = true, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Mana Devourer, City of Dalaran
	[246016] = { area = 16544, override = true, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Arcanic Enigma, City of Dalaran
	[246017] = { area = 16544, override = true, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Unstable Sentinel, City of Dalaran
	[246020] = { area = 16544, override = true, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Shade of the Archmage, City of Dalaran
	[247032] = { area = 16544, override = true, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Lyn the Ignored, City of Dalaran
	[246600] = { area = 16544, override = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/city-of-dalaran/" }, -- Mana Echo, City of Dalaran
	[246888] = { area = 16544, override = true, conf = "medium", src = "https://www.wowhead.com/forever/npc=246888" }, -- Arcane Elemental, City of Dalaran
	[246990] = { area = 16544, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Phantasm, City of Dalaran
	[246992] = { area = 16544, override = true, conf = "medium", src = "https://www.wowhead.com/forever/npc=246992" }, -- Arcane Echo, City of Dalaran
	[246993] = { area = 16544, override = true, conf = "medium", src = "https://www.wowhead.com/forever/npc=246993" }, -- Mana Stalker, City of Dalaran
	[247001] = { area = 16544, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Saturated Remnant, City of Dalaran
	[247003] = { area = 16544, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Seeking Remnant, City of Dalaran
	[255066] = { area = 16544, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Fallen Mage, City of Dalaran
	[255068] = { area = 16544, override = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/city-of-dalaran/" }, -- Mindless Horror, City of Dalaran
	[255069] = { area = 16544, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Fallen Warrior, City of Dalaran
	[255070] = { area = 16544, override = true, conf = "medium", src = "https://www.wowhead.com/forever/npc=255070" }, -- Skeletal Warder, City of Dalaran
	[255072] = { area = 16544, override = true, conf = "medium", src = "https://www.wowhead.com/forever/npc=255072" }, -- Dark Caster, City of Dalaran
	[269134] = { area = 16544, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/city-of-dalaran" }, -- Kirin Tor Necromancer, City of Dalaran
	[247195] = { area = 16554, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Withermaw, Blackmaw Hold
	[247198] = { area = 16554, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Bonesnout the Unbroken, Blackmaw Hold
	[247206] = { area = 16554, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Impaan the Imprisoner, Blackmaw Hold
	[247207] = { area = 16554, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Blackmaw Behemoth, Blackmaw Hold
	[247209] = { area = 16554, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Elder Shaman Bloodmane, Blackmaw Hold
	[247231] = { area = 16554, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Unbound Spirit, Blackmaw Hold
	[247234] = { area = 16554, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Varrox Bleakhoof, Blackmaw Hold
	[247412] = { area = 16554, conf = "medium", src = "https://www.wowhead.com/forever/npc=247412" }, -- Mopes, Blackmaw Hold
	[250034] = { area = 16554, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Tunnelweb Matriarch, Blackmaw Hold
	[269104] = { area = 16554, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Moontouched Wanderer, Blackmaw Hold
	[269111] = { area = 16554, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/blackmaw-hold/" }, -- Gortek the Apprentice, Blackmaw Hold
	[253201] = { area = 16667, boss = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Shaper%27s_Terrace_(instance)" }, -- Titanosaur, The Shaper's Terrace
	[253214] = { area = 16667, conf = "medium", src = "https://wowhandbook.com/zones/dungeons/shapers-terrace/" }, -- Ravasaur Hunter, The Shaper's Terrace
	[253215] = { area = 16667, conf = "high", src = "https://www.wowhead.com/forever/npc=253215" }, -- Ravasaur Matriarch, The Shaper's Terrace
	[261750] = { area = 16667, conf = "medium", src = "https://www.wowhead.com/forever/npc=261750" }, -- Tyranosaur, The Shaper's Terrace
	[261785] = { area = 16667, conf = "medium", src = "https://www.wowhead.com/forever/npc=261785" }, -- Plated Stegodon, The Shaper's Terrace
	[261809] = { area = 16667, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/shapers-terrace/" }, -- Nanaya, The Shaper's Terrace
	[261811] = { area = 16667, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/shapers-terrace/" }, -- Tor'Rel, The Shaper's Terrace
	[261812] = { area = 16667, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/shapers-terrace/" }, -- Thunderhoof, The Shaper's Terrace
	[261813] = { area = 16667, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/shapers-terrace/" }, -- Venomridge, The Shaper's Terrace
	[261974] = { area = 16667, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/shapers-terrace/" }, -- Cinder, The Shaper's Terrace
	[261993] = { area = 16667, conf = "medium", src = "https://wowhandbook.com/zones/dungeons/shapers-terrace/" }, -- King Op, The Shaper's Terrace
	[262081] = { area = 16667, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/shapers-terrace/" }, -- Bolt, The Shaper's Terrace
	[262127] = { area = 16667, boss = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/shapers-terrace/" }, -- Direhorn Matriarch, The Shaper's Terrace
	[262167] = { area = 16667, conf = "medium", src = "https://www.wowhead.com/forever/npc=262167" }, -- Emerald Seedling, The Shaper's Terrace
	[262689] = { area = 16667, conf = "medium", src = "https://www.wowhead.com/forever/npc=262689" }, -- Ravasaur Juvenile, The Shaper's Terrace
	[250187] = { area = 16550, conf = "medium", src = "https://www.wowhead.com/forever/npc=250187" }, -- Bladetooth Frenzy, The Drowned City
	[258792] = { area = 16550, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/the-drowned-city" }, -- Risen Sentry, The Drowned City
	[258905] = { area = 16550, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/the-drowned-city" }, -- Zul'Alai, The Drowned City
	[258924] = { area = 16550, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/the-drowned-city" }, -- Var'Taka, The Drowned City
	[260042] = { area = 16550, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/the-drowned-city" }, -- Captain Dreadrise, The Drowned City
	[260202] = { area = 16550, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/the-drowned-city" }, -- Deathless Marrow, The Drowned City
	[260243] = { area = 16550, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/the-drowned-city" }, -- Min'loth the Serpent, The Drowned City
	[260468] = { area = 16550, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/the-drowned-city/" }, -- "Pyromancer" Braxton, The Drowned City
	[263886] = { area = 16550, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/the-drowned-city" }, -- Primeval Elemental, The Drowned City
	[264172] = { area = 16550, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/the-drowned-city" }, -- Umbra, The Drowned City
	[264177] = { area = 16550, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/the-drowned-city" }, -- Gill, The Drowned City
	[255262] = { area = 16620, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/alcaz-prison" }, -- Alcaz Chaplain, Alcaz Prison
	[255271] = { area = 16620, conf = "high", src = "https://www.wowhead.com/forever/npc=255271" }, -- Defias Truthfinder, Alcaz Prison
	[255373] = { area = 16620, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/alcaz-prison" }, -- Strashaz Enchantress, Alcaz Prison
	[255391] = { area = 16620, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/alcaz-prison" }, -- Overseer Wrex, Alcaz Prison
	[255702] = { area = 16620, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/alcaz-prison" }, -- Blazeroar, Alcaz Prison
	[255997] = { area = 16620, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/alcaz-prison" }, -- Tidemistress Ca'zass, Alcaz Prison
	[256236] = { area = 16620, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/alcaz-prison" }, -- The Questioner, Alcaz Prison
	[257016] = { area = 16620, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/alcaz-prison" }, -- Katerina the Cleaner, Alcaz Prison
	[257885] = { area = 16842, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/kroldok-stronghold" }, -- Krol'dok Centurion, Krol'dok Stronghold
	[258102] = { area = 16842, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/kroldok-stronghold" }, -- Twilight Outrider, Krol'dok Stronghold
	[258964] = { area = 16842, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/kroldok-stronghold" }, -- Nar'gurk, Krol'dok Stronghold
	[258966] = { area = 16842, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/kroldok-stronghold" }, -- Slavecrusher Grox, Krol'dok Stronghold
	[258968] = { area = 16842, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/kroldok-stronghold" }, -- Overlord Mugg, Krol'dok Stronghold
	[258972] = { area = 16842, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/kroldok-stronghold" }, -- Twilight Commander Zarmok, Krol'dok Stronghold
	[259281] = { area = 16842, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/kroldok-stronghold" }, -- War Handler Ashka, Krol'dok Stronghold
	[262716] = { area = 16842, conf = "medium", src = "https://www.wowhead.com/forever/npc=262716" }, -- Kroog, Krol'dok Stronghold
	[264773] = { area = 16842, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/kroldok-stronghold" }, -- Bossman Toof, Krol'dok Stronghold
	[260322] = { area = 16732, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Saltspine, Excavation Site: Wetlands
	[260326] = { area = 16732, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Relic Guardian, Excavation Site: Wetlands
	[275045] = { area = 16732, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/excavation-site-wetlands/" }, -- Dragonmaw Saboteur, Excavation Site: Wetlands
	-- Excavation Site: Wetlands trash and Highland Horror: QuestieDB's traces log the dungeon's spawns as Wetlands (11) points, so
	-- these rows override them. One shared loot table (Mark of the Marsh 286984, Thicket Bindings 286985 …); medium = named by
	-- that loot table and the npc id block, not by a guide.
	[260796] = { area = 16732, override = true, conf = "medium", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Marsh Crocolisk, Excavation Site: Wetlands
	[260797] = { area = 16732, override = true, conf = "medium", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Elder Crocolisk, Excavation Site: Wetlands
	[260798] = { area = 16732, override = true, conf = "medium", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Young Crocolisk, Excavation Site: Wetlands
	[260799] = { area = 16732, override = true, conf = "medium", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Young Riptooth, Excavation Site: Wetlands
	[260800] = { area = 16732, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Thicket Lurker, Excavation Site: Wetlands
	[260801] = { area = 16732, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Thicket Hunter, Excavation Site: Wetlands
	[260802] = { area = 16732, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Thicket Matriarch, Excavation Site: Wetlands
	[260803] = { area = 16732, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Highland Spider, Excavation Site: Wetlands
	[260804] = { area = 16732, override = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Highland Lurker, Excavation Site: Wetlands
	[260807] = { area = 16732, override = true, conf = "medium", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Highland Creeper, Excavation Site: Wetlands
	[260808] = { area = 16732, override = true, boss = true, conf = "high", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Highland Horror, Excavation Site: Wetlands
	[260809] = { area = 16732, override = true, conf = "medium", src = "https://www.warcrafttavern.com/forever/guides/excavation-site-wetlands/" }, -- Highland Tortoise, Excavation Site: Wetlands
	[260810] = { area = 16732, override = true, conf = "high", src = "https://www.warcrafttavern.com/forever/guides/excavation-site-wetlands/" }, -- Highland Snapper, Excavation Site: Wetlands
	[274715] = { area = 16732, override = true, conf = "medium", src = "https://www.method.gg/wow-forever/dungeons/excavation-site-wetlands" }, -- Marsh Skulker, Excavation Site: Wetlands
	-- R3: the Alliance PvP quartermasters QuestieDB has neither spawns nor a zone for; Champions' Hall (2918) resolves to its
	-- dungeons.lua entrance in Stormwind City.
	[12777] = { area = 2918, conf = "high", src = "https://warcraft.wiki.gg/wiki/Captain_Dirgehammer" }, -- Captain Dirgehammer, Champions' Hall
	[12782] = { area = 2918, conf = "high", src = "https://warcraft.wiki.gg/wiki/Captain_O%27Neal" }, -- Captain O'Neal, Champions' Hall
	-- R4: the library NPCs and the Capital Gardens boss QuestieDB spawns in both Dire Maul North (10022) and West (10025); the
	-- Athenaeum is Dire Maul West's library.
	[11486] = { area = 10025, override = true, boss = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Prince_Tortheldrin" }, -- Prince Tortheldrin, Dire Maul - West
	[14368] = { area = 10025, override = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Lorekeeper_Lydros" }, -- Lorekeeper Lydros, Dire Maul - West
	[14381] = { area = 10025, override = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Lorekeeper_Javon" }, -- Lorekeeper Javon, Dire Maul - West
	[14382] = { area = 10025, override = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Lorekeeper_Mykos" }, -- Lorekeeper Mykos, Dire Maul - West
	[14383] = { area = 10025, override = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Lorekeeper_Kildrath" }, -- Lorekeeper Kildrath, Dire Maul - West
	[16032] = { area = 10025, override = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Falrin_Treeshaper" }, -- Falrin Treeshaper, Dire Maul - West
	-- R6: QuestieDB spawns these on the Eastern Kingdoms continent map (synthetic area 10074). They are in Blackrock Mountain, which
	-- has no uiMap in the client: Burning Steppes at the mountain's entrance (dungeons.lua's Blackrock Spire / Depths point).
	[16033] = { area = 46, x = 29.4, y = 38.3, override = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Bodley" }, -- Bodley, Blackrock Mountain
	[9046] = { area = 46, x = 29.4, y = 38.3, override = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Scarshield_Quartermaster" }, -- Scarshield Quartermaster, Blackrock Mountain
	},
	objects = {
	[179517] = { area = 10025, override = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Treasure_of_the_Shen%27dralar" }, -- Treasure of the Shen'dralar, Dire Maul - West (R4)
	-- R6: QuestieDB spawns it on the Azeroth world map (synthetic area 10089); it is on an island off Tanaris's south coast that
	-- no map shows, so no point.
	[180652] = { area = 440, override = true, conf = "high", src = "https://warcraft.wiki.gg/wiki/Freshly_Dug_Dirt" }, -- Freshly Dug Dirt, Tanaris
	-- R10: chests QuestieDB has no spawns for. The heirlooms appear in Stratholme once Sothos and Jarien die; Artifact Storage
	-- (zoneID Mulgore) is at Bael'dun Digsite.
	[181083] = { area = 2017, conf = "high", src = "https://warcraft.wiki.gg/wiki/Sothos_and_Jarien%27s_Heirlooms" }, -- Sothos and Jarien's Heirlooms, Stratholme
	[404352] = { area = 215, x = 31.6, y = 49.5, override = true, conf = "medium", src = "https://www.warcrafttavern.com/wow-classic/guides/season-of-discovery-sod-where-to-find-the-molten-blast-rune/" }, -- Artifact Storage, Mulgore
	},
}
