"""Random suffix names ("of the Tiger") for WoW: Forever's bonus IDs.

On WoW: Forever, random-suffix gear carries its suffix as a bonus ID in the auction data (12727),
and the API doesn't say what that suffix is called. The game client's own tables do: an ItemBonus
row of type 5 points a bonus list at an ItemNameDescription, whose text is the suffix. wago.tools
publishes those tables for every client build. suffixes.json holds the names, and
`python dex.py suffixes` rebuilds it from the newest WoW: Forever build when Blizzard adds more.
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


@lru_cache(maxsize=1)
def names() -> dict[str, str]:
    """Bonus ID (a string, as in variant keys) -> suffix name."""
    try:
        data = json.loads(PATH.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return {str(k): str(v) for k, v in (data.get("suffixes") or {}).items()}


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
    found = {}
    for r in rows("ItemBonus"):
        text = texts.get(r["Value_0"], "")
        if r["Type"] == SUFFIX_TYPE and text.lower().startswith("of "):  # skips placeholders such as "Test"
            found[int(r["ParentItemBonusListID"])] = text
    data = {"source": f"wago.tools, WoW: Forever client {build}: ItemBonus type {SUFFIX_TYPE} -> ItemNameDescription",
            "suffixes": {str(k): found[k] for k in sorted(found)}}
    path.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    names.cache_clear()
    log(f"{len(found)} suffix bonus IDs ({len(set(found.values()))} names) from client build {build}, written to {path}")
    return len(found)
