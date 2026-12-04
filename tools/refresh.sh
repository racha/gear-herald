#!/usr/bin/env bash
# One command per step of the validation pipeline (docs/validation-plan.md). From the repo root:
#   tools/refresh.sh all                      data, simval, mechanics, trust, refbench, test, summary (no network)
#   tools/refresh.sh import <SavedVariables>  re-harvest import: GearHerald_Dev.lua -> tools/harvest/wowf-<build>.tsv
#   tools/refresh.sh wago                     download every wago.tools table the builders read, pinned (network; only when asked)
#   tools/refresh.sh data                     rebuild GearHerald/Data from QuestieDB + wago (build-data, build-effects)
#   tools/refresh.sh refbench                 combined benchmark with the sim truth as a source -> tools/refbench/out/
#   tools/refresh.sh simval [force]           sim truth per case -> tools/simval/out/ (resumes from checkpoints; L60 in wowsims with EG_WOWSIMCLI)
#   tools/refresh.sh mechanics                check the sim engine against the Forever client (needs EG_WOWSIMS = a wowsims/forever clone)
#   tools/refresh.sh trust                    sim trust per spec and bracket -> tools/simval/out/trust.txt, GearHerald/Data/Confidence.lua
#   tools/refresh.sh fit                      the weight fitter (tools/weightfit), when it is merged
#   tools/refresh.sh golden                   rebuild tests/golden/cases.lua from the sim truth and the sources
#   tools/refresh.sh test                     every spec, the golden set included
#   tools/refresh.sh summary                  one screen: fitness, sim agreement, golden pass rate
# Reference data lives in the main checkout's reference/ (git-ignored); EG_REF overrides it. EG_WOWSIMS is a local clone of
# github.com/wowsims/forever, read as text only; without it the mechanics step keeps its last result. EG_WOWSIMCLI is a
# wowsimcli built from that clone (bin/wowsimcli; the clone is its parent's parent unless EG_WOWSIMS says otherwise): with
# it, simval also re-sims level 60 in the engine (about two hours the first time, then from checkpoints).
set -euo pipefail
cd "$(dirname "$0")/.."
REPO=GearHerald
REF="${EG_REF:-$(cd "$(git rev-parse --git-common-dir)/.." && pwd)/reference}"
SRC="$REF/addons/refsrc"
AI="${EG_AITEST:-$(cd "$(git rev-parse --git-common-dir)/.." && pwd)/tools/aitest/out}"
JOBS="${JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 4)}"

# Fills A with the source arguments that exist (bash 3.2: no mapfile).
A=()
sources() {
	A=()
	if [ -d "$SRC/flbis" ]; then A+=("flbis=$SRC/flbis"); fi
	if [ -d "$SRC/gearquest/x" ]; then A+=("gq=$SRC/gearquest/x"); fi
	if [ -d "$SRC/simgear/x" ]; then A+=("simgear=$SRC/simgear/x"); fi
	if [ -f "$SRC/pawn/ClassicHawsJon.lua" ]; then A+=("pawn=$SRC/pawn/ClassicHawsJon.lua"); fi
	if [ -d "$SRC/wowsims" ]; then A+=("wowsims=$SRC/wowsims"); fi
	if [ -f "$SRC/pathwise/Weights.lua" ]; then A+=("pathwise=$SRC/pathwise/Weights.lua"); fi
	if [ -f "$AI/judged.json" ]; then A+=("ai=$AI"); fi
}

step_import() {
	[ -n "${1:-}" ] || { echo "usage: tools/refresh.sh import <path to GearHerald_Dev.lua SavedVariables>" >&2; exit 2; }
	lua tools/harvest-import.lua "$1"
}

# Every client table build-data.lua and build-effects.lua read, pinned to the builds in $REF/wago/BUILDS (EG_WOWF and EG_ERA
# override them for a new build; current builds: https://wago.tools/api/builds). The Era list is exactly what the builders
# expect there: an Era table left out falls back to the Forever one.
step_wago() {
	local F E t
	F="${EG_WOWF:-$(sed -n 's/^wowf=//p' "$REF/wago/BUILDS" 2>/dev/null)}"
	E="${EG_ERA:-$(sed -n 's/^era=//p' "$REF/wago/BUILDS" 2>/dev/null)}"
	[ -n "$F" ] && [ -n "$E" ] || { echo "no builds: set EG_WOWF and EG_ERA (https://wago.tools/api/builds)" >&2; exit 2; }
	mkdir -p "$REF/wago/era" "$REF/wago-hotfix"
	for t in Item ItemSparse ItemEffect ItemXItemEffect SpellEffect SkillLineAbility SpellItemEnchantment SpellEquippedItems SpellName \
		RandPropPoints ItemArmorQuality ItemArmorShield ItemArmorTotal ArmorLocation ItemDamageOneHand ItemDamageOneHandCaster \
		ItemDamageTwoHand ItemDamageTwoHandCaster ItemDamageRanged ItemDamageWand ItemDamageThrown UiMap AreaTable Map; do
		curl -sSf -o "$REF/wago/$t.csv" "https://wago.tools/db2/$t/csv?build=$F"
	done
	for t in ItemSparse ItemEffect SpellEffect Spell SpellName SpellAuraOptions SpellCooldowns SpellDuration SpellMisc \
		SpellProcsPerMinute ItemSet ItemSetSpell; do
		curl -sSf -o "$REF/wago/era/$t.csv" "https://wago.tools/db2/$t/csv?build=$E"
	done
	for t in Item ItemSparse ItemEffect ItemXItemEffect SpellEffect SpellItemEnchantment SpellEquippedItems SpellName LFGDungeons \
		ContentTuning MapDifficulty ItemBonus ItemBonusTreeNode ItemXBonusTree ItemNameDescription Spell SpellAuraOptions \
		SpellCooldowns SpellDuration SpellMisc SpellProcsPerMinute SpellShapeshift SpellTargetRestrictions ItemSet ItemSetSpell Hotfixes; do
		curl -sSf -o "$REF/wago-hotfix/$t.csv" "https://wago.tools/db2/$t/csv?build=$F&useHotfixes=true"
	done
	printf 'wowf=%s\nera=%s\n' "$F" "$E" > "$REF/wago/BUILDS"
	printf 'wowf=%s\nhotfix=%s\n' "$F" "$(cut -d, -f5 "$REF/wago-hotfix/Hotfixes.csv" | sort -n | tail -1)" > "$REF/wago-hotfix/BUILDS"
}

step_data() {
	lua tools/build-data.lua "$REF/repos/questiedb" "$REF/wago" "$REF/wago-hotfix"
	lua tools/build-effects.lua "$REF/wago-hotfix" "$REF/wago" tools/fxai/approved.json
}

step_simval() {
	lua tools/simval/run.lua "$REPO" simgear="$SRC/simgear/x" wago="$REF/wago-hotfix" jobs="$JOBS" ${@+"$@"}
	if [ -n "${EG_WOWSIMCLI:-}" ] && [ -x "$EG_WOWSIMCLI" ]; then
		local W=()
		if [ -d "$SRC/flbis" ]; then W+=("flbis=$SRC/flbis"); fi
		if [ -d "$SRC/gearquest/x" ]; then W+=("gq=$SRC/gearquest/x"); fi
		if [ -f "$SRC/pawn/ClassicHawsJon.lua" ]; then W+=("pawn=$SRC/pawn/ClassicHawsJon.lua"); fi
		if [ -f "$SRC/pathwise/Weights.lua" ]; then W+=("pathwise=$SRC/pathwise/Weights.lua"); fi
		if [ -d "$SRC/wowsims" ]; then W+=("wowsimsep=$SRC/wowsims"); fi
		lua tools/simval/run.lua "$REPO" simgear="$SRC/simgear/x" wago="$REF/wago-hotfix" backend=wowsims wowsimcli="$EG_WOWSIMCLI" \
			wowsims="${EG_WOWSIMS:-$(dirname "$(dirname "$EG_WOWSIMCLI")")}" ${W[@]+"${W[@]}"} ${@+"$@"}
	fi
}

step_mechanics() {
	if [ -n "${EG_WOWSIMS:-}" ] && [ -d "$EG_WOWSIMS/sim" ]; then
		lua tools/simval/mechanics.lua "$REPO" wowsims="$EG_WOWSIMS" wago="$REF/wago-hotfix" simgear="$SRC/simgear/x"
	else echo "EG_WOWSIMS is not set to a wowsims/forever clone: mechanics check skipped (last result kept)" >&2; fi
}

step_trust() {
	[ -f tools/simval/out/truth.lua ] || step_simval
	sources
	lua tools/simval/trust.lua "$REPO" sim=tools/simval/out ${A[@]+"${A[@]}"}
	lua tools/simval/confidence.lua "$REPO" sim=tools/simval/out
}

step_refbench() {
	[ -f tools/simval/out/truth.lua ] || step_simval
	sources
	lua tools/refbench/run.lua "$REPO" ${A[@]+"${A[@]}"} geared="$SRC/geared/x/GearedForever" sim=tools/simval/out ${@+"$@"}
}

step_fit() {
	if [ -f tools/weightfit/run.lua ]; then
		sources
		lua tools/weightfit/run.lua "$REPO" ${A[@]+"${A[@]}"} sim=tools/simval/out ${@+"$@"}
	else echo "tools/weightfit is not merged on this branch: skipped" >&2; fi
}

step_golden() {
	[ -f tools/simval/out/trust.lua ] || step_trust
	sources
	lua tools/simval/golden.lua "$REPO" sim=tools/simval/out ${A[@]+"${A[@]}"} ${@+"$@"}
}

step_test() { lua "$REPO/tests/run.lua"; }

step_summary() {
	echo "== refbench";  grep -m1 '^FITNESS' tools/refbench/out/summary.txt 2>/dev/null || echo "(not run)"
	echo "== simval";    sed -n '/^ALL /p;/^tier /p' tools/simval/out/report.txt 2>/dev/null || echo "(not run)"
	echo "== trust";     grep -m1 ' high, ' tools/simval/out/trust.txt 2>/dev/null || echo "(not run)"
	echo "== golden";    lua "$REPO/tests/golden_spec.lua" || true
}

cmd="${1:-all}"; shift || true
case "$cmd" in
	import) step_import "${1:-}" ;;
	wago) step_wago ;;
	data) step_data ;;
	simval) step_simval ${@+"$@"} ;;
	mechanics) step_mechanics ;;
	trust) step_trust ;;
	refbench) step_refbench ${@+"$@"} ;;
	fit) step_fit ${@+"$@"} ;;
	golden) step_golden ${@+"$@"} ;;
	test) step_test ;;
	summary) step_summary ;;
	all) step_data; step_simval; step_mechanics; step_trust; step_refbench; step_test; step_summary ;;
	*) sed -n '2,18p' "$0"; exit 2 ;;
esac
