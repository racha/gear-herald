# Changelog

## 1.2.0-beta.1 — 2026-12-07

### New

- **Off-spec on tooltips** (Settings, off by default): a second tooltip line for another spec, compared with its Equipment Manager set or the best gear you own.

### Fixes

- **The Gear Herald tab no longer covers another addon's tab** on the Character window, such as Talents Forever's. It now goes under the last one.

## 1.1.0 — 2026-12-04

### New

- **Checked against over a billion simulated fights.** Gear picks for 20 damage specs at levels 30 to 60 were tested in combat sims, and the weights for Fury, Retribution, Marksmanship, Enhancement, Affliction and Demonology were learned from them.
- **Sim-checked or Estimated:** the detail pane says how sure each pick is. Hover it to see why.
- **Bag addon arrows** in Baganator and Bagnon (AdiBags too, not yet tested in game). `/gh arrows` shows which one is hooked.
- **Arrow corner and size** in Settings. Arrows now sit bottom left by default, clear of Pawn's and Blizzard's icons.
- **Track as many items as you like**, with a list per spec. Switch with the spec chip.
- **Stat weights with real numbers.** Make your own profiles, pick one per spec, and import or export Pawn strings.
- **Token prices:** Pix Xizzix's gear shows its Tarnished Undermine Real price, how many you have, and a Collect step.
- **Upgrades sorted by gain**, biggest first. Auction House rows show a green "+12%".

### Fixes

- **No more stutter while looting.** Gear Herald only recounts when the gear you carry changes.
- **Hunters** no longer get thrown weapons for the ranged slot, and melee weapons count for their stats only.
- **Quest rewards** show once you can do every quest in the chain; a chain that goes higher gets a "Chain reaches level N" note.
- **Alliance quest chains** no longer show Horde steps (29 chains).
- **Closed raids and world bosses** (Molten Core, Blackwing Lair, Ahn'Qiraj, Naxxramas) and their quest rewards are gone, as are Blizzard test items.
- **Rogues** get one-handed axes. **Bear tanks** are recognised from their talents.
- **Item effects** come from the game client: real proc triggers and cooldowns. Felstriker, Heart of Wyrmthalak, Trueaim Gauntlets and Kindling Stave are valued right.
- **Weapon speed** counts for warriors, Retribution and Enhancement: slow two-handers score higher.
- **Plate and mail wearers** no longer mark down good leather or mail for its armor type.
- **Tooltips** no longer show Gear Herald's lines twice with TipTac or Pawn.
- **The Ignore confirmation** shows on top and can be clicked.

### Changes

- **Tabs:** List, Tracking and Settings, with an Only this zone checkbox on the List.
- **Extra survival** (Stamina and armor while levelling) is off by default. Turn it on in Settings for safer pulls.
- **Level marks** on Character window slots are off by default, and worn-item tooltips drop the "levels behind" line.
- **Gain %** has a hover: how much more the item is worth than what you wear in that slot. It is not a DPS increase.

### Build

- 125,163 gear simulations, 20 damage specs, levels 30, 40, 50 and 60: over a billion fights and over 700 years of simulated combat across all runs. Casters are scored on kills per hour over a full fight, rest and drink cycle.
- A pick only counts as truth when it wins clearly and stays on top under faster and slower levelling. Raid gear not open on Forever is left out.
- The 500 locked test cases are now built from sim results and checked blind by an AI judge.

## 1.0.1 — 2026-12-02

### Fixes

- **Character window keys:** pressing U, the PvP key or another Character window key while Gear Herald is open now switches pages cleanly instead of drawing that page under ours.
- **Leveling picks:** armor and stamina always count, so plain armor upgrades are no longer missed at low level (Shadow priest, Combat rogue, Restoration druid), and tank shield picks no longer flip from one level to the next.
- **Tracked items** with a random suffix ("of the Bear") keep the gain they were suggested with.
- **Loot-roll advice and tooltips** update once an item has finished loading.
- **Dual wield:** rogues from level 10, warriors and hunters from 20; druids are no longer offered an off-hand weapon.
- **Hit rating** past the cap no longer counts for hunters or while you hold a two-hander.
- The same ring, trinket or one-hander is no longer suggested for both of its slots.
- **Enchant advice** near the hit cap counts the hit you really have.
- **Auction House:** prices are kept per realm and faction, one character's scan no longer wipes another's prices, and a long list cut short by the page limit keeps its older prices.
- **Special effects** are scored for eight more items, among them Spire of Hakkar, Iceblade Hacker and Princess Theradras' Scepter. Lion Horn of Stormwind now counts its armor.
- **Controller:** the tour's "open the Gear Herald tab" step works with R1, the page keeps working when you turn the Gamepad UI on or off, and chat hints name the controller route.

### Smoother

- **In combat** the page and tooltips pause and catch up when the fight ends.
- **Bag arrows** check ten times a second instead of every frame, and not at all while nothing is marked.
- **/gh selftest** also prints the addon version, your client language and the bag, Auction House and map addons you run, for bug reports.

### Build

- Golden set rebuilt (488/500, strict), the data build stops without a harvest for the current client build, stale AI estimates are found by hash, and the public repo carries the data generators.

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
