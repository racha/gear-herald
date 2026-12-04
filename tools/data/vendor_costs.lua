-- Vendors that sell for a token instead of copper. pay is a list of { c = currencyId } or { i = itemId }, each with n, the count.
-- vendors[npcId].pay is what every item of that vendor costs when items has no row (n unknown); copper = false drops the client
-- BuyPrice, which such a vendor never charges. items[itemId].pay holds the counts, typed in by hand from Wowhead (why names the
-- page). currencies names every currency used here (ns.CurrencyNames).
local W = "wowhead forever npc=227853 sells, 2026-12-04"
return {
	currencies = { [3469] = "Tarnished Undermine Real" },
	vendors = {
		[227853] = { pay = { { c = 3469 } }, copper = false }, -- Pix Xizzix, Undermine Trader, Booty Bay
	},
	items = {
		[13518] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Recipe: Flask of Petrification
		[13519] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Recipe: Flask of the Titans
		[13520] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Recipe: Flask of Distilled Wisdom
		[13521] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Recipe: Flask of Supreme Power
		[13522] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Recipe: Flask of Chromatic Resistance
		[17010] = { pay = { { c = 3469, n = 15 } }, why = W }, -- Fiery Core
		[17011] = { pay = { { c = 3469, n = 15 } }, why = W }, -- Lava Core
		[17012] = { pay = { { c = 3469, n = 10 } }, why = W }, -- Core Leather
		[226405] = { pay = { { c = 3469, n = 5 } }, why = W }, -- Damaged Undermine Supply Crate
		[228175] = { pay = { { c = 3469, n = 15 } }, why = W }, -- Libram of Holy Alacrity
		[228176] = { pay = { { c = 3469, n = 15 } }, why = W }, -- Totem of Thunder
		[228189] = { pay = { { c = 3469, n = 25 } }, why = W }, -- Gift of Gob
		[232454] = { pay = { { c = 3469, n = 5 } }, why = W }, -- Emblem of the Wild Gods
		[232455] = { pay = { { c = 3469, n = 5 } }, why = W }, -- Emblem of Dishonor
		[232456] = { pay = { { c = 3469, n = 5 } }, why = W }, -- Emblem of the Violet Eye
		[232457] = { pay = { { c = 3469, n = 5 } }, why = W }, -- Emblem of the Worldcore
		[236414] = { pay = { { c = 3469, n = 10 } }, why = W }, -- Damaged Undermine Supply Crate
		[272151] = { pay = { { c = 3469, n = 5 } }, why = W }, -- Damaged Undermine Supply Crate
		[272393] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Magician's Cord
		[272394] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Penitent's Cinch
		[272395] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Assassin's Waistguard
		[272396] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Shifter's Belt
		[272397] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Ranger's Belt
		[272398] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Caretaker's Cord
		[272399] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Stormseeker's Girdle
		[272401] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Elunite Cord
		[272402] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Prophet's Waistcord
		[272403] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Valiant's Waistguard
		[272404] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Vindicator's Belt
		[272405] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Redeemer's Waistcord
		-- Wowhead also lists 1 Blessed Band of Light (272407) as a second price; the currency one is kept.
		[272406] = { pay = { { c = 3469, n = 75 } }, why = W }, -- Channeler's Ring
		[272407] = { pay = { { c = 3469, n = 75 } }, why = W }, -- Blessed Band of Light
		[272408] = { pay = { { c = 3469, n = 75 } }, why = W }, -- Cutthroat's Signet
		[272409] = { pay = { { c = 3469, n = 75 } }, why = W }, -- Ring of Awareness
		[272410] = { pay = { { c = 3469, n = 100 } }, why = W }, -- Windseeker's Belt
		[272411] = { pay = { { c = 3469, n = 75 } }, why = W }, -- Arcanoweave Cloak
		[272413] = { pay = { { c = 3469, n = 75 } }, why = W }, -- Drape of Recovery
		[272414] = { pay = { { c = 3469, n = 75 } }, why = W }, -- Howler's Furs
		[272415] = { pay = { { c = 3469, n = 75 } }, why = W }, -- Stalwart Cloak
		[272427] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Howling Idol
		[272428] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Enraged Idol
		[272429] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Idol of Synthesis
		[272430] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Swarming Idol
		[272431] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Tidal Totem
		[272432] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Totem of the Maelstrom (Totem of the Storm in the client data)
		[272433] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Burning Totem
		[272434] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Sentinel's Libram
		[272435] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Libram of Law
		[272436] = { pay = { { c = 3469, n = 50 } }, why = W }, -- Libram of Economy
		[272437] = { pay = { { c = 3469, n = 125 } }, why = W }, -- Adaptive Combat Assistant
		[272438] = { pay = { { c = 3469, n = 125 } }, why = W }, -- Weakness Analyzer
		[272439] = { pay = { { c = 3469, n = 125 } }, why = W }, -- Serenity Field
		[272440] = { pay = { { c = 3469, n = 125 } }, why = W }, -- Defender's Grip Stabilizer
	},
}
