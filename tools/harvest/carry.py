"""Carries the last harvest over to a newer client build nobody has harvested yet (tools/harvest/README.md).

python3 -I tools/harvest/carry.py <old wago-hotfix dir> <new wago-hotfix dir>

Keeps the harvest row of every item whose client row says the same in both builds. An item that is new, or whose stats
changed, gets no row, so build-data.lua computes it from the new tables. Output: tools/harvest/wowf-<new>.carried.tsv
"""
import csv
import sys

COSMETIC = {
    "PriceRandomValue", "SellPrice", "BuyPrice", "Flags_0", "Flags_1", "Flags_2", "Flags_3", "SheatheType", "RequiredTransmogHoliday",
    "OppositeFactionItemID", "DurationInInventory", "Bonding", "AllowableClass", "RequiredSkillRank", "RequiredAbility", "Display_lang", "ItemRange",
}


def build(d):
    return dict(l.strip().split("=", 1) for l in open(f"{d}/BUILDS"))["wowf"]


def sparse(d):
    with open(f"{d}/ItemSparse.csv", encoding="utf-8", newline="") as f:
        # DmgVariance also moves on armor, where it means nothing: only a weapon has an ItemDelay.
        return {r["ID"]: {k: v for k, v in r.items() if k not in COSMETIC and (k != "DmgVariance" or r["ItemDelay"] != "0")} for r in csv.DictReader(f)}


old_dir, new_dir = sys.argv[1:3]
old, new = sparse(old_dir), sparse(new_dir)
kept = left = 0
with open(f"tools/harvest/wowf-{build(old_dir)}.tsv", encoding="utf-8", newline="") as src, \
        open(f"tools/harvest/wowf-{build(new_dir)}.carried.tsv", "w", encoding="utf-8", newline="") as out:
    for line in src:
        item = line.split("\t", 1)[0]
        same = old.get(item) == new.get(item)
        kept, left = kept + same, left + (not same)
        if same:
            out.write(line)
print(f"{kept} rows carried, {left} left out (new or changed in {build(new_dir)})")
