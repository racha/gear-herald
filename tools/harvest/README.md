# Item harvester (dev only)

`GearHerald_Dev` is a second addon folder that asks the game client about every equippable item and saves the answers.
It proves which items exist on Forever, and that the stats we compute equal the live ones. It is never packaged:
`.pkgmeta` ignores the folder, the main TOC does not know it, and it has its own SavedVariables (`GearHeraldDevDB`).

Files: `GearHerald_Dev/` (`.toc`, `Harvest.lua`, `Ids.lua` generated), `tools/harvest-ids.lua`, `tools/harvest-import.lua`, `tools/harvest/spec.lua`.
Output: `tools/harvest/wowf-<build>.tsv`, committed.

## Install (once)

The folder has to sit in the game's AddOns directory. A symlink keeps it in step with the repo (run once, from the repo root; `<WoW>` is the game folder):

```bash
ln -s "$PWD/GearHerald_Dev" "<WoW>/_forever_/Interface/AddOns/GearHerald_Dev"
```

Disable it again after the run (AddOns screen, or remove the symlink); it does nothing until you type `start`, but it needs no place in a normal session.

## Run

1. Log in on any character, in a city or the open world (it pauses by itself in combat and in instances).
2. `/ghdev harvest start`. Nothing is requested before this.
3. Watch the progress line every 1,000 items: `N done, N ok, N refused, N blank`. `/ghdev harvest status` shows it on demand.
4. When it prints `finished: ...`, run `/reload` (writes the SavedVariables file), then log out.
5. Import:

```bash
lua tools/harvest-import.lua "<WoW>/_forever_/WTF/Account/<ACCOUNT>/SavedVariables/GearHerald_Dev.lua"
```

   Writes `tools/harvest/wowf-<build>.tsv`. Same input gives byte-identical output. Commit it.

Commands: `/ghdev harvest start | stop | status | reset`.

- **How long:** 40 requests per second (20 ids every 0.5 s), about 19,000 ids: roughly 8-10 minutes. The client caches answers, so a second run is near instant.
- **Resume:** `stop`, `/reload`, a crash or a relog all keep the rows and the cursor (rows are written to disk on `/reload` and logout only, so `/reload` now and then on a long run). After a reload type `/ghdev harvest start`: it continues at the cursor, skips every id already saved, and reads ids that were in flight from the client cache instead of asking again.
- **Reset:** `/ghdev harvest reset` wipes the saved rows. Use it after a client update (the addon refuses to continue rows from another build until you do; import them first).
- **Limits:** at most 400 unanswered requests outstanding. An id unanswered for 30 s is asked once more, then saved blank. Stats come from the logged-in client; no class dependence is expected, any character works. A full `/reload` of the UI during the run is safe, the addon only reads item data and sets no frames or hooks.

## Row format

One line per item, sorted by id, tab separated, no header:

`id ok name quality ilvl reqLevel equipLoc classID subclassID bind setID stats dps speed fx`

- `ok`: `1` loaded, `0` the client refused the id (it does not exist there), blank never answered.
- `stats`: `KEY=value;KEY=value` as the client names them (`ITEM_MOD_STAMINA_SHORT=3`), sorted by key.
- `dps`, `speed`: from the stats key when there is one, else read off the tooltip (Forever's stats have no DPS key).
- `fx`: the tooltip's green lines (`Equip:`, `Use:`, `Chance on hit:`, set bonuses) joined with `|`.
- A value the client hands back as a secret value is left blank.

## Ids

`lua tools/harvest-ids.lua <wago-hotfix dir>` rewrites `GearHerald_Dev/Ids.lua` from the hotfix-applied `Item` table (armor and weapons with an equippable slot, bags and ammo excluded). Rerun it when the wago download is refreshed.

## Before a new build is harvested

```bash
python3 -I tools/harvest/carry.py <old wago-hotfix dir> <new wago-hotfix dir>
```

Writes `tools/harvest/wowf-<new build>.carried.tsv`: the last harvest without the items that are new or changed. `tools/build-data.lua` reads it only while there is no real harvest of that build; delete it when you import one.

## Check

```bash
lua tools/harvest/spec.lua
```
