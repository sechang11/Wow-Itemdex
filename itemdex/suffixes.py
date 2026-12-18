"""Random suffix names ("of the Tiger") for WoW: Forever's bonus IDs.

On WoW: Forever, random-suffix gear carries its suffix as a bonus ID in the auction data (12727),
and the API doesn't say what that suffix is called. The game client's own tables do: an ItemBonus
row of type 5 points a bonus list at an ItemNameDescription, whose text is the suffix. wago.tools
publishes those tables for every client build. suffixes.json holds the names, and
`python dex.py suffixes` rebuilds it from the newest WoW: Forever build when Blizzard adds more.

One name comes in several sizes: "of the Eagle" is six bonus IDs, each adding Intellect and
Stamina with its own share of the item's stat budget (rows of type 2: the stat, and its share in
1/100 of a percent). The game scales that share by the item's level, quality and slot, so two
items share their suffix stats only when the bonus IDs share stats and shares (stat_group).
"""
from __future__ import annotations

import csv
import io
import json
import urllib.request
from functools import lru_cache
from pathlib import Path

PATH = Path(__file__).with_name("suffixes.json")
WAGO = "https://wago.tools"
PRODUCT = "wowf"    # WoW: Forever's client on wago.tools
SUFFIX_TYPE = "5"   # ItemBonus.Type of a name suffix; its Value_0 is an ItemNameDescription id
STAT_TYPE = "2"     # ItemBonus.Type of a stat the bonus adds; Value_0 is the stat
# The stats random suffixes use, by the game's stat ids (checked against the suffix names: "of the
# Tiger" adds 3 and 4, Agility and Strength; "of Fire Resistance" adds 51).
STAT_NAMES = {
    3: "Agility", 4: "Strength", 5: "Intellect", 6: "Spirit", 7: "Stamina", 12: "Defense", 38: "Attack Power",
    41: "Healing", 42: "Spell Damage", 43: "Mana Regen", 45: "Spell Power", 46: "Health Regen",
    51: "Fire Resistance", 52: "Frost Resistance", 53: "Holy Resistance", 54: "Shadow Resistance",
    55: "Nature Resistance", 56: "Arcane Resistance", 84: "Holy Spell Damage", 85: "Fire Spell Damage",
    86: "Nature Spell Damage", 87: "Frost Spell Damage", 88: "Shadow Spell Damage", 89: "Arcane Spell Damage",
}


@lru_cache(maxsize=1)
def _data() -> dict:
    try:
        return json.loads(PATH.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


@lru_cache(maxsize=1)
def names() -> dict[str, str]:
    """Bonus ID (a string, as in variant keys) -> suffix name."""
    return {str(k): str(v) for k, v in (_data().get("suffixes") or {}).items()}


@lru_cache(maxsize=1)
def _stat_groups() -> dict[int, int]:
    """Suffix bonus ID -> the lowest one adding the same stats with the same shares."""
    budgets = _data().get("budgets") or {}
    first: dict = {}
    out: dict[int, int] = {}
    for bonus in sorted(int(k) for k in names()):
        shares = budgets.get(str(bonus))
        sig = tuple(sorted(tuple(s) for s in shares)) if shares else ("name", names()[str(bonus)])
        out[bonus] = first.setdefault(sig, bonus)
    return out


def stat_group(bonus_id: int | None) -> int | None:
    """The suffix bonus ID that stands for a suffix's stats: the lowest one adding the same stats with
    the same shares of the item's budget (13202, an "of the Owl", is 12691's twin). Other sizes of the
    same name are other groups. None for what isn't a suffix."""
    return None if bonus_id is None else _stat_groups().get(int(bonus_id))


def twins() -> dict[int, int]:
    """Suffix bonus IDs whose stats a lower one already has -> that one (for the addon's Data.lua)."""
    return {bonus: group for bonus, group in _stat_groups().items() if bonus != group}


def stats_of(bonus_key: str | None) -> list[str]:
    """The stats a variant's random suffix adds ("of the Tiger": Agility, Strength)."""
    table = _data().get("stats") or {}
    return next((list(table[part]) for part in (bonus_key or "").split(":") if part in table), [])


def of_key(bonus_key: str | None) -> str | None:
    """The suffix that one of a variant's bonus IDs stands for ("12727", "5250:12727"), or None."""
    if not bonus_key:
        return None
    table = names()
    return next((table[part] for part in bonus_key.split(":") if part in table), None)


def suffix_id(bonus_key: str | None) -> int | None:
    """The bonus ID in a variant's key that is a random suffix (12727), or None."""
    table = names()
    return next((int(part) for part in (bonus_key or "").split(":") if part in table), None)


def other_ids(bonus_key: str | None) -> list[str]:
    """The parts of a variant's bonus key that aren't suffixes."""
    table = names()
    return [part for part in (bonus_key or "").split(":") if part and part not in table]


def _get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "itemdex/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp:
        return resp.read()


def rebuild(*, path: Path = PATH, fetch=_get, log=print) -> int:
    """Read the newest WoW: Forever client's tables from wago.tools and rewrite suffixes.json.
    Returns how many suffix bonus IDs it found."""
    builds = json.loads(fetch(f"{WAGO}/api/builds"))[PRODUCT]
    build = max(builds, key=lambda b: b.get("created_at") or "")["version"]

    def rows(table: str) -> list[dict]:
        text = fetch(f"{WAGO}/db2/{table}/csv?build={build}").decode("utf-8")
        return list(csv.DictReader(io.StringIO(text)))

    texts = {r["ID"]: r["Description_lang"] for r in rows("ItemNameDescription")}
    bonuses = rows("ItemBonus")
    found = {}
    for r in bonuses:
        text = texts.get(r["Value_0"], "")
        if r["Type"] == SUFFIX_TYPE and text.lower().startswith("of "):  # skips placeholders such as "Test"
            found[int(r["ParentItemBonusListID"])] = text
    stats: dict[int, list] = {}
    budgets: dict[int, list] = {}
    for r in sorted(bonuses, key=lambda r: int(r["OrderIndex"] or 0)):
        bonus = int(r["ParentItemBonusListID"])
        if r["Type"] == STAT_TYPE and bonus in found:
            stat = int(r["Value_0"])
            stats.setdefault(bonus, []).append(STAT_NAMES.get(stat, f"stat {stat}"))
            budgets.setdefault(bonus, []).append([stat, int(r["Value_1"] or 0)])  # its share, 1/100 of a percent
    data = {"source": f"wago.tools, WoW: Forever client {build}: ItemBonus type {SUFFIX_TYPE} -> ItemNameDescription",
            "suffixes": {str(k): found[k] for k in sorted(found)},
            "stats": {str(k): stats[k] for k in sorted(stats)},
            "budgets": {str(k): budgets[k] for k in sorted(budgets)}}
    path.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    _data.cache_clear()
    names.cache_clear()
    _stat_groups.cache_clear()
    log(f"{len(found)} suffix bonus IDs ({len(set(found.values()))} names) from client build {build}, written to {path}")
    return len(found)
