# Weight fit: the "Leveling" profile

Fits Gear Herald's Leveling stat weights against a target and writes the generated `GearHerald/Data/WeightsLeveling.lua` (`ns.WeightsLeveling`, registered as `ns.WeightProfiles.leveling` by `Weights.lua`).

The primary target is `tools/refbench`'s fitness. That is a quality-weighted consensus of six sources (FLBiS, GearQuest, SimGear, Pawn, wowsims, Pathwise), with an AI-test guard. Forever Leveling BiS alone is the second target.

```bash
# <args> = a file holding refbench's run arguments: the key=value words of a `lua tools/refbench/run.lua GearHerald ...` line
lua tools/weightfit/fit.lua GearHerald <args> fit      # fit, write the data file and out/fit.txt
lua tools/weightfit/fit.lua GearHerald <args> compare  # real engine, Gear Herald vs Leveling: fitness, sources, AI, gate; out/compare.txt
lua tools/weightfit/fit.lua GearHerald <args> check    # the fast model against the real engine
lua tools/weightfit/fit.lua GearHerald <FLBiS dir> compare --target tools/weightfit/target_flbis.lua   # lbisbench modes
```

Options:
- `--target <file>`: default `target_refbench.lua`. `target_sim.lua` runs the sim-direct fit (below).
- `--objective raw|pool`: default `raw`. `pool` ranks only the items the target's rules allow; use it with the FLBiS target.
- `--lambda <x>`: L2 strength, default 2. On FLBiS's held-out cases, 2 beat 6 (79.1% vs 77.2%).
- `--guard <points>`: default 3.
- `--only CLASS/spec[,CLASS/spec…]`: `fit` refits those specs only. Every other spec, and any spec that fails the real-engine check, keeps its line in the data file byte for byte, and so does the header. `compare` reports those specs only.
- `--start easygear|leveling`: default `easygear`. `leveling` starts each bracket from the shipped Leveling bracket, which is also the L2 anchor, and fits only that spec's shipped suffix rule. A spec with no shipped entry starts from Gear Herald. The real-engine check's baseline is still the shipped profile, and a revert goes back to the shipped bracket.
- `--dry` (no data file), `--tag <s>` (writes `out/fit<s>.txt`).
- `sim=tools/simval/out` in `<args>` adds the sim truth to the target, as in `tools/refbench/run.lua`. Its prior follows its trust level per spec and bracket (high ×2, medium ×1, low ×0.25), SimGear leaves the consensus unless `prior.simgear` is given, and the sim is a guard source like the others.

Timings: a full refbench fit takes about 30 minutes, about 1 per spec plus a 2-minute load. `compare` takes about 1 minute.

## How it fits

- **Cases.** For each class, spec and bracket (10-14 … 55-59), it builds cases at three levels per bracket (for example 10, 12 and 14) and 15 slots: a fresh Alliance character, nothing worn, every source allowed. For refbench it builds the consensus at those levels (`RB.LEVELS`) once at load.
- **Level 60** keeps Gear Herald's table here. FLBiS's pick model leaves out the level 60 hit caps and set bonuses, and the sources have one level of 15 slots there. `fit --level 60` (below) fits a 60 bracket against the wowsims sims instead.
- **Holdout.** 20% of the cases are held out with a fixed seed and are never used to fit. `out/fit.txt` reports, per spec, train and held-out agreement and the target score (for refbench, mean nDCG@3 against the consensus).
- **Candidates.** For each case, every row `Suggest.For` would list is collected with no gain threshold. Each row becomes a linear model:
  - its value per stat with every weight set to 1 (from `Score.Why`, so armor-type and slow-2H factors, caps and off-hand rules are the engine's own);
  - its effect value at the start weights;
  - its effort and its required level.

  A random-suffix item gets one model per suffix in its pool. Its value is its base stats plus the best suffix (the Leveling rule below).
- **Start.** Gear Herald's weights in use at the bracket's first level: `Score.Resolve`, the level 60 table with the leveling modifiers.
- **Survey leads** (`LEADS` in `fit.lua`, from refbench's `weights.txt` LEAN list). Each is tried as one move from the start and kept only when the objective, with its L2 cost, rises:
  - hybrid spell power and Intellect up (Ret, Prot Paladin, Enhancement);
  - caster and healer Intellect down and Spirit up;
  - mp5 at the main stat's weight (casters, healers, hunters, Ret);
  - tank Defense up;
  - Bear Strength down;
  - damage-dealer Stamina and armor floors cut to a third;
  - hunter AP up.

  `out/fit.txt` counts the brackets that tried and kept each lead.
- **Search.** Coordinate descent over every stat the bracket's items carry. For each stat it tries a set of steps (×0.5 to ×2, ±0.1 and +0.3 of the main stat, 0), keeps the best, and makes up to 4 passes. The objective is `target.score` on the training cases minus `lambda · Σ ((w - w0) / main)² / n`, an L2 pull toward the start.
- **Guards.** A move that drops any of `target.guards` (refbench: each source's #1-in-our-top-3) by more than `--guard` points below the bracket's start is refused.
- **Real-engine spec check** (targets with `real`). After a spec is fitted, refbench runs it on its own cases: Gear Herald as shipped against the fit as the default profile. The spec passes when:
  - its fitness rises;
  - no source drops by more than the guard;
  - the AI-test top-1 does not fall.

  While a rule fails, the bracket whose revert to its start helps most goes back to the start. If every bracket goes back and it still fails, the spec keeps Gear Herald's weights.
- **Suffix rule.** Every spec is fitted twice, once with the pool mean and once with the best suffix (`variant`). The real-engine check picks between them; without `real`, the training score picks. `out/fit.txt` lists both.
- **Rules kept.**
  - A weight never goes negative.
  - The main stat keeps at least 50% of its start, and any other primary attribute at least 25%.
  - A stat Gear Herald sets to 0 stays 0.
  - Forms ignore weapon DPS.
  - Casters and healers get nothing from melee stats or a melee weapon.
  - Warriors and rogues get nothing from spell stats, and only tanks get Defense, avoidance and block.
- **Main stat vs secondaries.** If a secondary stat (hit, crit, haste, expertise, defense, avoidance, block, AP, mp5, hp5) ends above the main stat, it is clamped to the main stat, unless keeping it is worth 2 or more training cases. Each case is listed in `out/fit.txt`.
- **Ranking.** Rows rank as `Suggest` ranks them: by gain, then effort, required level and item id. (Before 2026-12-04 the fit ranked by gain over (1 + effort · K), which `Suggest` dropped in ccb157c.)

`check` compares the fast model's verdicts with the real engine (`Suggest.For` under the Leveling profile) at the bench levels. It fails if fewer than 97% agree.

The numbers in the data file come from our optimiser, starting from our own weights. No source's weight table is copied; the fit only reads how each source ranks.

## The Leveling scoring rule

The best-suffix rule is per spec. A fitted spec with `suffix = "best"` scores an unrolled random-suffix item as its base stats plus the suffix of its pool worth most to the spec. This is how Forever Leveling BiS ranks. It applies to data rows (`rsMean`: the list, AH browse rows, and the detail view).

Every other spec, and Gear Herald, keeps the pool mean. A rolled item from a link always keeps its real roll (`Score.lua`, `suffixed`).

The fit tries both rules for every spec and keeps the one with the higher real-engine fitness that passes the guards. Against FLBiS alone, best suffix raised agreement from 47% to 65% with no weight change. Against the refbench consensus it cost most specs heavily: Holy Paladin fell from 80.6 to 42.4. The weights sources rank by the mean, and so do several picks sources.

The rule needs `ns.SuffixPools` and `ns.Suffixes`. `tests/wow.lua` engines get only `ns.Items`, so tools set both themselves (`fit.lua` does so in its engines and its refbench hook). `tools/refbench/run.lua profile=leveling` does not set them yet, so it scores Leveling without the rule.

Fitted brackets are the weights in use, so `Score.Resolve` adds no leveling floors or wand weight to them. Solo mode and custom multipliers still apply on top.

## Plugging in another target

A target is a Lua file that returns a module:

```lua
local M = { name = "My reference" }
function M.load(source, opts) end             -- opts.levels: the levels cases are needed at; opts.repo
function M.cases(specs, levels, slots) end    -- { { class, spec, level, slot, slotName, ... } }; slots = { { name, slot id } }
function M.filter(case, id) end               -- pool rule: may our row count? (only with --objective pool)
function M.score(caseResults) end             -- fitness, higher is better
function M.agree(caseResults) end             -- headline share (0..1) and the case count
function M.guards(caseResults) end            -- optional: { [name] = share }, none may drop past --guard
function M.real(hook, specs) end              -- optional: real-engine { fitness, sources, ai, aiLoss, cons, consensus, perSpec }
return M
```

`caseResults` is `{ { case = <a case from M.cases>, ranked = { our item ids, best first, at least 10 } } }`. A case with nothing ranked should not count.

- `target_refbench.lua` scores nDCG@3 against refbench's pool consensus. That is refbench's FITNESS per case, before its per-spec mean and AI term.
- `target_flbis.lua` scores 1 when their #1 is in our top 3, else 0.9 divided by its place, down to our 10th row. That gradient lets the search see a step toward the top 3.

## Sim-guided refit (2026-11-25)

Ret, Fury, Arms and Arcane were refitted with `sim=` and the defaults (lambda 2, guard 3). None was kept:
- Ret, Arms and Arcane failed the real-engine check even with every bracket reverted.
- Fury passed the check, but its sim #1-in-top-3 fell from 81.6% to 78.6%.

The cause is that the fit starts from Gear Herald's table, which scores well below the shipped Leveling fit once the sim is in the consensus.

A rerun with `--start leveling` (a warm start from the shipped brackets) passed the check for all four specs. Ret (sim 86.5% → 87.6%) and Arcane (sim 88.6% → 89.5%) were kept. Fury and Arms were not kept because their sim agreement stayed flat. Details are in `docs/scoring-research.md`.

## Level 60 against the wowsims sims (`--level 60`)

```bash
lua tools/weightfit/fit.lua GearHerald <args> fit --level 60 [--only CLASS/spec,...] [--dry] [--tag s] [--verbose 1]
```

`<args>` is the refbench args file. Its `sim=` names `tools/simval/out`, and the `cases/wowsims/*.lua` there (simval `backend=wowsims`) are the truth. The target is `target_wowsims.lua`. Nine specs take under a minute, with no re-sim.

- **Cases.** One per simmed slot: the candidates and their simulated ΔDPS. Candidates the engine's database lacks (`nodb`) were not simmed. They are left out of our ranking, so they neither help nor hurt. The report counts the clear cases where one is listed above the sim #1.
- **Procs.** A candidate is dropped from the case when it has an effect or a set and its sim gain beats sgw's stat-only gain by more than half of the sim gain. Its two deltas are listed as `proc lead`: effect-value leads for `Data/Effects.lua`. After a drop, the case's clear flag is recomputed with simval's rule.
- **Score.** Mean nDCG@3 of our ranking of the simmed items against the sim ΔDPS, with gains max(Δ, 0). A case with a clear #1 weighs 1, any other case 0.5. `ours` is the share of clear cases with the sim #1 in our top 3.
- **Real engine.** Each move is scored through `Score.Judge` under the Leveling profile, with the candidate as the spec's `upTo = 60` bracket. That includes caps, set marginals and effects, and rows are ranked as Suggest ranks them (by gain, then effort). The rows come from `Suggest.For` once per case, for a fresh character. The report checks this ranking against `Suggest.For` itself at the start and at the fit; the first run had 0 mismatches.
- **Search.** It starts from Gear Herald's 60 table (`spec.max`), which is also the anchor. Step set, floors, cap, lambda 2 and the "Rules kept" are as above. The wand weight stays `Score.Resolve`'s own.
- **No main-vs-secondary clamp.** Gear Herald's 60 table already puts Ret's hit and expertise above Strength, and with about 14 cases a 2-case rule is a seventh of the spec. Secondaries that end above the main stat are listed instead.
- **Accept** a spec only if all of these hold:
  - the leave-one-slot-out CV score rises by 2 points or more;
  - `ours` (simmed items, `Suggest.For` at the fit) rises;
  - the AI-test top-1 on the spec's L55-60 cases does not fall;
  - no refbench source at L55 drops by more than `--guard`;
  - golden passes no fewer cases than before the fit (`tests/run.lua`).

  An accepted spec gets `{upTo=60,stats=...}` appended to its line in the data file. Every other line stays byte for byte, and a rerun replaces the 60 bracket. A refbench `fit` keeps a shipped 60 bracket.
- **Lookup.** `StatWeights.Get` reads brackets at 60 too, so an `upTo = 60` bracket replaces `max` there. At 60, `Score.Resolve` still adds no leveling modifiers, and casters keep the 60 wand weight.

Results are in `out/fit60.txt` and `docs/scoring-research.md`.

## Sim-direct fit with holdouts (`--target target_sim.lua`)

Agreement with other addons is a check, not a target: the truth order is in-game, then validated sims, then AI. This mode fits the Leveling brackets straight to the validated wowsims cells and adopts a spec only when holdouts improve.

```bash
lua tools/weightfit/fit.lua GearHerald tools/simval/out fit --target tools/weightfit/target_sim.lua [--only CLASS/spec,...] [--dry] [--tag s] [--smooth 1] [--agree <refbench args file>] [--verbose 1|2]
```

The second argument is the simval out dir, or a refbench args file whose `sim=` names it. A run of two specs takes about a second (20 s with `--agree`). The report goes to `out/fitsim<tag>.txt`.

- **Cells** (`target_sim.lua`). These are the `backend = "wowsims"` cells of `out/truth.lua`: level 60, plus levels 30, 40 and 50 where `out/levelcheck.lua` passed the spec and level (run.lua only merges those).
  - Only clear cells are used, and only robust ones when a cell carries `robust` (W7).
  - A cell whose sim #1 has a mob-type bonus is left out. That is the cell's `mobtype`, else the engine's `mobTypeStats` read from `reference/repos/wowsims-forever` in the main checkout.
  - A cell whose #1 has an effect or set stays in, priced by `Data/Effects.lua`. It is counted in the report. truth.lua keeps no stat-only gain per item, so `target_wowsims.lua`'s half-gain proc rule cannot apply here.
  - Tanks, healers and specs without cells keep their shipped line.
- **Objective.** Rank the simmed items of each cell, with the fast model on a fresh character. The cell scores (top1 + in3 + keep) / 3:
  - top1: our #1 is the sim #1;
  - in3: the sim #1 is in our top 3;
  - keep: the share of the sim #1's gain our #1 delivers, from -1 to 1, as simval's report computes it.
- **Brackets.** The brackets are 10-14 … 55-59, plus 60 when the spec ships a 60 bracket or has L60 cells. Cells go to the bracket that holds their level. Three Gauss-Seidel sweeps over the brackets:
  - A bracket with cells is coordinate-descended on its training cells. It uses fit's step set, its floors (from the prior), its cap and its main-vs-secondary clamp (below 60 only). The L2 pull is `--smooth` toward each adjacent bracket, with no prior.
  - A bracket with no cell is the closed-form minimum of `--lambda` (2) toward its prior plus `--smooth` (1) toward each neighbour. The prior is the shipped bracket (the refbench-consensus fit), else Gear Herald's weights in use. At 60 the prior is Gear Herald's 60 table.
- **Rules kept** as in fit:
  - zeros stay zero;
  - the role rules apply;
  - no wand weight is fitted.
  - Sta, armor and hp5 are not searched, because solo DPS sims see no survival. They keep the prior, or a no-cell bracket's blend.
  - Feral cat and bear may weigh weapon DPS (`dps`, from 0): `wowsims-forever` `sim/druid/forms.go` `feralWeapon` prices the paw on it.
  - The fast model ranks with `Score.Resolve`'s survival floors on fitted brackets, as the engine does.
- **Holdouts.**
  - Frozen: the cells in `tools/simval/holdout.lua` are never fitted.
  - Level: a second fit without the L40 cells, scored on the non-frozen L40 cells with its 40-44 bracket.
  - L60 leave-one-slot-out: the 60 bracket is refitted without each training L60 cell and scored on it, with the other brackets as fitted.
- **Measured on the real engine.** Every number comes from `Suggest.For` with the spec's Leveling entry swapped in, shipped -> fit. The columns are training, frozen holdout, level holdout, L60 LOSO and the pooled holdouts (the last three), each for in3, keep and top1.
  - The report also counts the fast model's top-3 mismatches against `Suggest.For` on the fitted weights.
  - With `--agree`, it adds refbench nDCG@3 and the consensus #1-in-top-3. These are for information only.
- **Adopt gate**, per spec:
  - pooled holdout in3 hits rise;
  - pooled keep does not fall;
  - no golden case of the spec newly fails (`tests/golden_spec.lua`'s rule: in our top 3, known failures excepted, no suffix pools).
  - Adopted specs get their whole line rewritten: the fitted brackets, with the shipped suffix rule. Every other line stays byte for byte. `--dry` writes nothing.

The first runs on 2026-12-04 used partial farm data. Arms (holdout keep 54.7 -> 54.4, one new golden failure) and Beast Mastery (holdout in3 11 -> 10 of 35, two new golden failures) were both kept shipped.

## Inputs

All source files are the player's own downloads, unpacked outside this repo. They are read only through refbench's and lbisbench's sandboxed loaders. Several licences forbid copying their data (see `tools/refbench/README.md`). Nothing of them goes into the repo or into `out/`. Output goes to `tools/weightfit/out/` (gitignored).
