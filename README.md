# Gear Herald

Your next gear upgrade for every slot, and step by step how to get it. For WoW Forever.

[CurseForge](https://www.curseforge.com/wow/addons/gear-herald) · [Releases](https://github.com/racha/gear-herald/releases) · [Issues](https://github.com/racha/gear-herald/issues)

![Gear Herald](media/00-overview.jpg)

**Gear Herald finds the gear upgrades for your level and spec, and tells you exactly how to get them.**

Press **C** and open the Gear Herald tab in the Character window. Every slot lists its best upgrades with the gain over what you wear, where each one comes from and how much effort it takes. Click one to see why it's better and how to get it: the quest chain step by step, who drops it and where, the vendor, the recipe or the Auction House. **Show on map** sets a waypoint.

## Features

- **Upgrades per slot** for your level and spec. Switch spec with the spec chip.
- **How to get it:** quest chains step by step, dungeon drops with the dungeon, entrance and level range, vendors, crafting and the Auction House.
- **Effort rating** for every source. In Settings, set Prefer, Normal, Avoid or Never for quests, dungeons, raids, PvP, crafting and more. Upgrades are listed biggest gain first.
- **Track as many items as you like** with Get Item, separately for each spec. Their steps tick off as you go, and you get an alert when you enter a zone where one can be got.
- **Tooltips** say when an item is an upgrade and by how much, with a line for each worn ring, trinket or one-hander. They can also compare items for a second spec.
- **Herald Tips** point out upgrades you can go get when you level up, enter a zone or leave a dungeon. Never in combat; turn them off in Settings.
- **Green arrows** on upgrades in your bags, bank, quest rewards, vendors, loot and the Auction House.
- **Slots falling behind** are marked on the Gear Herald page; turn on level marks for the Character window slots in Settings.
- **Need/Greed advice** on group loot rolls. It never rolls for you.
- **Best enchant** for your level on your worn items' tooltips.
- **Auction House Upgrades tab:** scans for upgrades in every slot, cheapest first. Optionally scans each time the Auction House opens.
- **Bank items** count: an upgrade in your bank is listed as "In your bank".
- **Random-suffix items** ("of the Bear") are scored from Forever's own suffix tables.
- **Ignore** an item with the eye icon in its detail; restore it from Settings.
- **Controller support** for the Gamepad UI: R1 from the last Character tab, the D-pad, A/B/X/Y and the right stick.
- **Only this zone:** shows what you can get where you are, or what drops in the dungeon you're in.
- **Stat weights:** a Default set tuned against six gear guides and sims, or your own profiles with real numbers. Import and export them as Pawn strings, and pick one per spec.

## Why Gear Herald

- **Small and native.** One addon folder and a zip under 1 MB, with no per-class data packs. It lives as a tab in your Character window and uses Blizzard's own look.
- **It tells you how to get it, not just what.** Quest chains step by step, who drops it and where, vendors, recipes and the Auction House, each with an effort rating you can tune.
- **Real stat value, not item level.** Upgrades are scored for your spec and level, with hit caps, weapon speed and DPS, random suffixes and special effects.
- **Open source** (GPL-3), including the tools that build the item data.

## How it's tested

| | |
|---|---|
| Simulated fights | **over 1.9 billion** |
| Simulated combat | **over 1,250 years** |
| Gear simulations | **117,097** in the current data, 20 damage specs, levels 30 · 40 · 50 · 60 |
| AI tokens of analysis and review | **over 3 billion** |

Gear Herald's picks are checked from several sides, not taken from one hand-made list:

- **Against the game client.** Item stats, levels and suffixes come from the Forever client's own tables, and all 19,047 item ids were read back in game to confirm what the client really returns.
- **Against combat simulations.** 117,097 gear simulations ran in a patched wowsims engine at levels 30, 40, 50 and 60 for 20 damage specs: 614 million fights in the current data, over 1.9 billion across all runs. Mana classes are scored on kills per hour over a whole levelling cycle (fight, rest, drink), not a target dummy. Each level setup was first checked against SimGear's stat order, and a pick only counts when it wins clearly and stays on top under faster and slower levelling.
- **Weights learned from the sims, checked on cases they never saw.** Stat weights are fitted to those results and only kept for a spec when they do better on a frozen 20% of cases, on a level they weren't trained on, and on level-60 slots left out one at a time. Where no sim exists (tanks, healers, below level 30) the detail pane says "Estimated".
- **A locked test set of 500 cases** taken from the simulations and checked blind by an AI judge runs before every release.
- **Against an AI judge.** About 1,000 random characters (class, spec, level and worn gear) each got 6–7 candidates for one slot: our top 3, random items near their level and a wrong-armor trap. An AI judged them blind, every disagreement was reviewed a second time, and the real bugs it found were fixed: caster weapon stats, damage versus healing spell power, proc rates, hunter and bear attack power.
- **AI only where a formula can't reach.** Procs and "Use:" effects have no simple stat value, so an AI estimated them per spec for about 450 items. Those numbers show "est." in game, so you always know which ones are estimates.
- **Automated tests** cover every part of the addon, and a release can't ship when they fail.

## Screenshots

![Upgrades for every slot](media/01-upgrades.jpg)

![How to get it, step by step](media/02-how-to-get-it.jpg)

![Track it and follow the steps](media/03-track.jpg)

![Upgrades on every tooltip](media/04-tooltips.jpg)

![Auction House Upgrades tab](media/05-auction-house.jpg)

![Show on map](media/06-show-on-map.jpg)

![A short tour to start](media/07-tour.jpg)

![Your rules](media/08-settings.jpg)

## How to use

1. Press **C**, then click the **Gear Herald** tab (the last tab on the right). On a controller, press **R1** from the last tab.
2. Click an upgrade to see why it's better and how to get it.
3. Press **Get Item** to track it. The Tracking tab lists your tracked items and their steps.
4. `/gh help` lists the chat commands; `/gh tour` replays the tour.

## Install

Get it from CurseForge, or download the zip from Releases and unzip it into `World of Warcraft/_forever_/Interface/AddOns`. Restart the game.

## FAQ

**Why isn't an item listed?** It may be above your max effort, from a source set to Never, outside your zone with Only this zone on, past the per-slot limit, on a quest chain that needs a higher level than yours, or ignored (restore it in Settings).

**How is my spec picked?** From your talents. Change it with the spec chip.

**What does "est." mean?** The item has a special effect that can't be scored by formula, so its value is an AI estimate.

**What is effort?** How hard an item is to get, from Easy (in your bags, a vendor, the Auction House) to Hard (a raid). Max effort and Never in Settings decide what you see; Prefer and Avoid break ties between upgrades of the same size.

**I use a bag addon.** Arrows show in Blizzard's bags, Baganator and Bagnon; tooltips work everywhere.

## Bug reports

Open an [issue](https://github.com/racha/gear-herald/issues) and paste the output of `/gh selftest`.

## Data

The generators are in `tools/` (Lua 5.1+). Blizzard tables are downloaded, see `docs/DATA.md`.

## Credits

Where items come from: [QuestieDB](https://github.com/Questie/QuestieDB) (Forever), by the Questie team, used under GPL-3. Gear Herald is GPL-3 for that reason. Item stats come from the game client's own tables.

This addon was designed by HouseLegend and written with [Claude Code](https://claude.com/claude-code), Anthropic's AI coding assistant.

GPL-3 licensed, see `LICENSE`.
