-- Seasonal and world-event content (docs/DATA.md "Seasonal and event sources"). Every source this matches carries evt = true;
-- the addon hides those sources unless the player allows events. Seeded from tools/audit/out/seasonal.md (U2 review, 2026-11-20).
return {
	-- QuestieDB quest sorts: -22 Seasonal (Winter Veil, Hallow's End, Love is in the Air), -364 Darkmoon Faire, -366 Lunar Festival,
	-- -368 Scourge Invasion, -369 Midsummer Fire Festival. -284 (Special) is not here: it holds Children's Week beside the
	-- year-round Library quests (78150, 79536, 82208).
	sorts = { [-22] = true, [-364] = true, [-366] = true, [-368] = true, [-369] = true },
	-- Single event quests in a sort that is not seasonal as a whole.
	quests = {},
	-- Items an event drops that no quest sort catches: Red and Green Winter Hat (Winter Veil boss drops), Forever-Lovely Rose.
	items = { [21524] = true, [21525] = true, [49715] = true },
	-- NPCs of an event whose loot is Forever-new copies of older items (the build follows the copies to the mobs and item sets
	-- that share them, docs/DATA.md). 278863 Infernal, level 30 elite in Elwynn and Teldrassil: the level-30 epic copies of
	-- the raid sets and raid rings (Lawbringer, Nightslayer, Arcanist, Cauterizing Band...). Decision (user, 2026-11-20): event.
	copyNpcs = { [278863] = true },
}
