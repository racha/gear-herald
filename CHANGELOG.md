# Changelog

## 1.0.0 — 2026-12-02

First release. Gear Herald finds gear upgrades for your level and spec, and tells you where to get them.

### Gear Herald page

- **A new tab in the Character window** (press C). It lists upgrades for every slot, with the gain over what you wear, where each one comes from and how hard it is to get.
- Click an upgrade to see why it is better and how to get it: quest chains step by step, who drops it and where, vendors, crafting, the Auction House. **Show on map** sets a waypoint.
- **Spec chip:** scores for your current spec, or pick another one.
- **Only this zone** (the map icon in the header): lists only gear you can get where you are. In a dungeon, that is what drops inside.
- **Settings** (the cog): upgrades per slot, how far ahead to look, max effort, when a slot counts as behind, and Prefer, Normal, Avoid or Never for each kind of source.
- **Ignore** an item with the eye icon; restore it from settings.
- **Tour:** a short welcome on first login, then callouts on the page. Type /gh tour to see it again.
- **Stat weights** (settings): Default, tuned against six other gear guides and sims, or Custom: **Edit weights** lets you raise or lower any stat for your spec (×0 to ×3).

### Tracking

- **Get Item** tracks up to 5 items. The Track button shows each one with its steps, ticks them off as you go, and a toast says **Gear obtained** when you have it.
- **Tracked gear here:** a toast and a chat line when you enter a zone where a tracked item can be got, once per visit. Turn it off in settings.
- **Click a toast** to open the item in Gear Herald, even with the Character window closed.

### Everywhere else

- **Tooltips** say when an item is an upgrade, by how much, and whether it is on the Auction House.
- **Green arrows** on upgrades in your bags, bank, quest rewards, vendors, the loot window and the Auction House list. A red "12 lv" on Character window slots that are falling behind.
- **Need/Greed advice** above the item on group loot rolls. It never rolls for you.
- **Enchants:** your worn items' tooltips suggest the best enchant for your level, and where to get it.
- **Bank items** count: an upgrade sitting in your bank is listed as "In your bank".
- **Random-suffix items** ("of the Bear") are scored from Forever's own suffix tables, and Auction House rows get an arrow for a good roll.
- **Fewer dead ends:** profession gear only for crafters with the skill, quests far above your level hidden until you get close, and dungeon drops named with their dungeon, entrance and level range.

### Controller

- **Works with the Gamepad UI.** In the Character window, **R1** from the last tab opens Gear Herald (**L1** goes back); at the Auction House, **R3** opens it. The D-pad moves, A selects, B goes back, X shows your tracked gear, Y opens settings, and the right stick scrolls. The footer shows each button. In combat your presses go to the game, as usual.

### Auction House

- **Upgrades tab:** scans the Auction House for upgrades in every slot, cheapest first, with Blizzard's own price columns. **Search** opens the item in Blizzard's Buy list; you buy it there yourself.
- Optional scan each time the Auction House opens, at most every 15 minutes.

### Build

- Where items come from: QuestieDB (Forever), by the Questie team, under GPL-3. Item stats from the client's own tables, checked against the live 1.60.1 client. Item effects are scored by formula where possible; the rest are AI estimates, marked "est.".
