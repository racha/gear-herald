# tools/fx: layer 1 effect formulas

Turns item effects (on-use, equip, chance on hit) and set bonuses into physical amounts for the engine (`Score.Fx`). It writes `GearHerald/Data/Effects.lua`, and it writes the effects no formula can value to `tools/fx/out/ai_queue.json` for `tools/fxai`. The addon never reads anything here except `Data/Effects.lua`.

```bash
lua tools/build-effects.lua <wago-hotfix dir> <wago dir> [tools/fxai/approved.json] [--strict]
lua tools/fx/spec.lua [<wago-hotfix dir> <wago dir>]      # golden data part skipped without the dirs
```

Inputs are the same wago.tools exports `tools/build-data.lua` reads (`docs/DATA.md`). The hotfix dir needs the spell tables listed in plan U5 (`Spell`, `SpellName`, `SpellAuraOptions`, `SpellProcsPerMinute`, `SpellCooldowns`, `SpellMisc`, `SpellDuration`, `SpellTargetRestrictions`, `SpellEquippedItems`, `SpellShapeshift`, `ItemSet`, `ItemSetSpell`). The wago dir needs `RandPropPoints` and the `era/` twins. The tool also reads `Data/Items.lua` for item ids, `era`, `set` and the carrier facts, so it never needs QuestieDB. It takes about 5 s, and the same inputs give byte-identical outputs.

## Files

| File | |
|---|---|
| `tables.lua` | Loads and normalises the CSVs. The CSV loader and build-data's stat/aura/budget tables come through `tools/audit/lib.lua`; nothing is copied. |
| `parse.lua` | Item and set sources, the trigger walk (up to 2 levels through auras 42/231/23/227 and effects 64/151/140/142/3), and the description resolver. |
| `formulas.lua` | Plan section 5.2: each leaf becomes entries, an AI reason, or a zero-value reason. Also handles the unmapped Forever stat types. |
| `overrides.lua` | Hand corrections (proc rate or whole entries), each with a `why`. |
| `spec.lua` | One test per taxonomy row, the resolver, the walk, sets, overrides, points, and the goldens. |
| `out/` | Git-ignored: `effects.json` (every source with its leaves, classes, resolved text and spell coefficients) and `ai_queue.json`. |

## Points: Forever vs Era (the extraction fix)

Forever (`EffectBasePointsF`) stores the **mean** of a roll plus a `Variance`. The range is `mean × (1 ∓ Variance / 2)`: Obsidian Armor's shield is 800 with Variance 0.5, so it absorbs 600 to 1000. Era stores `BasePoints + 1..DieSides` (599 + d401, the same range).

The old text printed the bare 800, and Wowhead showed "1000" at the top of the range. Now `$s` prints the range ("absorbs 600 to 1000"), the way the game's tooltip does, while the scored value stays the mean, 800. This applies to every effect row with a variance (3,260 in the hotfix SpellEffect table), Lifestone included (640 to 960).

Mana Spring (24853, the totem of Enamored Water Spirit) is **33** in Forever's client tables, in both the base and the hotfix export, with no hotfix row. Era has 27 (26 + d1). Forever also changed that item's cooldown from 3 to 10 min, and 1,657 effect values differ from Era. So this is a Forever retune, not a parse error, and the tool keeps Forever's 33. The spec pins both numbers. If the live game shows 27, the cause is server-side and the place to correct it is `overrides.lua`.

## Rates and confidence

As in the plan, with these build-time additions:

- **Always-proc** (`ProcChance` 100 or 101, no recovery): `pct = 100` at c 0.8 when the trigger is melee, ranged or spell and the text has no "chance". Example: "Adds 4 Fire damage to your weapon attack." Otherwise the effect goes to AI.
- **Dummy-only sources with no tooltip text** count as zero-value. They are invisible placeholders with nothing to estimate. Dummies with text still go to AI.
- **Damage aimed at the caster** goes to AI as a drawback (`damage to self`). Examples: Flee, Gneuro-Logical Shock.
- **Rating auras above 50%** go to AI. These are cast-time or special modifiers: Focus is -100000%.
- **Spell coefficients** (`EffectBonusCoefficient`, `BonusCoefficientFromAP`) are recorded in `effects.json` and not applied. Ceiling: proc damage ignores the carrier's spell power or attack power. Upgrade path: add `coef × totals.sp` once the engine tracks spell power.
- **Text vs data:** the proc chance comes from the data even when a static text disagrees. Firebolt's set text says "5%" while the data says 10.
- **Proc recovery under 1 s** (`ProcCategoryRecovery` 10 or 100 ms) is written as `cd` as is; the engine treats a `cd` under 1 s as no cooldown and caps a proc's rate at its trigger's (`Score.Fx`). When such a proc reads ProcChance 100 and its text says "chance" (Firebelch, Ignition), the client states no rate: `build-effects.lua` writes `ppm = 1.8` (the level of wowsims-forever's fitted rates) unless `overrides.lua` has a ppm row (Ignition 1.85). Sear has no "chance" and stays on every cast.
- **The harvest `fx` column is not proof that an item has no effect.** It misses spell lines the client had not cached (Earthstrike, Destiny and Hand of Justice's proc are blank there), so the build keeps every `ItemEffect` row. Searing Dagger, Firebelcher, Farraki Kris, Torch of Holy Flame and Cloak of Fire all have client `ItemEffect` spells with tooltip text.
- **Overrides in use:** Talisman of Ascendance (`s28200`) is averaged over its cooldown from the engine's cast rates (25 sp casters, 56.25 healing healers); Vaelorian's Clutches (`s1306681`) counts its off-hand hit as an off-hand share of plain hit, for dual wielders only; Rumination (`s1306682`) is valued from the white miss chance and its 6 s recovery; Swine Fists (`s1293783`) hits only swine, a creature family, and scores 0. 104 weapons take their proc rate from wowsims-forever (69a8deca43): 65 measured (c 1), 39 preliminary.

## Forever stat types (`ItemSparse`) that build-data leaves unmapped

| Types | Entry |
|---|---|
| 125-131 attack power vs a creature type (125 humanoid, 126 elemental, 127 demon, 128 undead, 129 dragonkin, 131 beast) | `ap` and `rap`, `up = 1`, `cond` |
| 133-139 spell damage vs a creature type (same order, +8) | `sp`, `up = 1`, `cond` |
| 90, 91, 93, 96, 103 weapon skill (2H axe, 2H mace, axe, dagger, sword) | `skill`, `c = 0.5`: the budget formula gives 1 point where Era had 7 |
| 112-123 profession skill, spell penetration | zero |
| others (83, 92, 94, 98, 100, 101, 124, 130, 132, 138) | AI, key `t<type>`, carriers carry `amount` |

127, 128, 131 and 136 are proven by Era twins (`tools/audit` `stat_types.md`). The other creature types follow the same layout and have `c = 0.8`. 83 is ambiguous: twins point to "+weapon damage", but Edgemaster's and Trueaim carry it beside weapon skills, so it goes to AI.

## Output

- `Data/Effects.lua`: `ns.Effects[itemID]`, `ns.SetEffects[setID] = { n, { at, entry... }... }` and `ns.FxLeft[itemID]`. Field order is `k,s,v,ppm,pct,cd,up,on,dur,sub,cond,by,c,est,n`, and numbers have at most 2 decimals. `n` is the source spell's name; set entries use `Set (<at>): <name>`; stat-type entries use `Attack Power vs Undead` and similar.
- `FxLeft`: items where at least one **own** effect is still unvalued (no approved AI value). Set bonuses do not put an item into `FxLeft`; they live in `SetEffects`.
- `ai_queue.json` follows the plan 6.2 record, which `tools/fxai` reads unchanged: one key per unique source spell (`s<spellID>`), or `t<type>` for stat types. The `spell` block lists the effects of the source and of its triggered spells. A source that is valued in part also carries `valued_by_formula` (those entries).
- **Approved merge:** the per-spec rows of `approved.json` become entries (`dps` → `dmg`, `hps` → `heal`, `stat` → `stat`, `ep` → `ep`), one per unit and stat, with `est = true`, `c` = the lowest confidence and `by` per spec. A role key replaces the specs of that role only when every queued spec of the role agrees. An approved key **replaces** the formula entries of that source. The build recomputes fxai.py's content hash of each used entry from the current queue record and spec weights; a mismatch with the entry's `hash` is printed as stale, and `--strict` fails on it.

## Coverage (wowf 1.60.1.70959, hotfix 114084)

The build prints coverage, the leaf balance (`parsed = valued + zero + queued + already stats + markers`, asserted) and the unknown aura and effect ids with counts. Of 1,381 items with an own effect, 501 (36.3%) are formula-complete, 777 wait for AI and 103 are zero-only. The plan's 65% target came from the pre-U3 audit, which counted the stat types U3 now maps into `stats`. The `tools/audit` effects report after U3 shows the same ~39%. The rest really need judgement: class-spell modifiers (aura 107/108, about 200 items), dummy auras with text (about 140), crowd control, movement speed and summons.
