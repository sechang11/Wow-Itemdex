"""The in-game addon's data file (Data.lua) and the addon itself as a download.

Addons can't reach the internet, so the website writes the file and you put it in the addon's
folder; the game reads it when you log in or type /reload. It holds:
  prices    the average price of every item on one auction house, for the addon's selling rules:
            the average sale price over the last 7 days when at least 5 sold (estimated, sales.py),
            else the regular price (median of the hourly market price over 14 days), else the
            long-term average. Keyed "itemID" or "itemID:suffixBonusID".
  shopping  the list you picked on the website: what to buy, at most at what price each, how many
  budget    the most to spend on the whole list, in copper (0 = no cap)
  targets   optional sell plan per item key: the most to post at each (`price`), optionally the
            least (`floor`), and a note saying why. The addon posts an item that has one at that
            price, or just under the cheapest other seller when that's lower, never under the floor,
            instead of using its selling rules
  cut       the share of a sale the auction house keeps, for the addon's "a vendor pays more" check
  similar   random-suffix gear grouped the way the addon compares an item with similar ones: same
            suffix stats, slot, armor or weapon type and quality (similar_table), per required level
  same_stats  suffix bonus IDs whose stats a lower one already has -> that one, for the grouping
  listed    when the house's snapshot behind `similar` was taken: its cheapest listings go stale
It is Blizzard API data, so the addon stops using it 29 days after it was made (retention.py).
Version 2 added targets and cut; the addon still reads version 1 files. Addon 2.1 added similar and
listed, still version 2: older addons skip them. Addon 2.2 groups similar gear by suffix stats
instead of suffix name: 2.1 finds no group in a newer file, so it skips those comparisons.
"""
from __future__ import annotations

import io
import time
import zipfile
from pathlib import Path

from . import analyze, sales, stats, suffixes

ADDON_DIR = Path(__file__).with_name("addon") / "Itemdex"
DATA_VERSION = 2
MAX_ITEMS = 2000  # most entries one shopping list (or sell plan) may have
MAX_NOTE = 200    # longest note a sell plan entry may carry
SIMILAR_CLASSES = (2, 4)  # weapons and armor, where random suffixes are
# The game's item quality numbers (Enum.ItemQuality), by Blizzard's API names
QUALITY_IDS = {"POOR": 0, "COMMON": 1, "UNCOMMON": 2, "RARE": 3, "EPIC": 4, "LEGENDARY": 5, "ARTIFACT": 6,
               "HEIRLOOM": 7}


def lua_string(text: str) -> str:
    """A Lua string literal (WoW reads the file as UTF-8)."""
    out = ['"']
    for ch in str(text):
        if ch in '\\"':
            out.append("\\" + ch)
        elif ch == "\n":
            out.append("\\n")
        elif ord(ch) < 32:
            out.append(f"\\{ord(ch):03d}")
        else:
            out.append(ch)
    out.append('"')
    return "".join(out)


def price_key(item_id: int, bonus_key: str | None) -> str:
    sid = suffixes.suffix_id(bonus_key)
    return f"{item_id}:{sid}" if sid else str(item_id)


def price_table(conn, source_id: int) -> dict[str, int]:
    """Average price per item key on one house: what it sold for over the week when enough sold,
    else the regular price, else the long-term average."""
    out: dict[str, int] = {}
    for item_id, bonus_key, normal, longterm, sale_price, sold in conn.execute("""
            SELECT v.item_id, v.bonus_key, c.normal, l.price, c.sale_price, c.sold7
            FROM variants v
            LEFT JOIN current c ON c.source_id = :source AND c.variant_id = v.id
            LEFT JOIN longterm l ON l.source_id = :source AND l.variant_id = v.id
            WHERE v.pet_species = 0 AND (c.normal IS NOT NULL OR l.price IS NOT NULL OR c.sale_price IS NOT NULL)
            ORDER BY c.normal IS NULL""", {"source": source_id}):
        average = sale_price if sale_price and (sold or 0) >= sales.MIN_SALES else (normal or longterm)
        key = price_key(item_id, bonus_key)
        if average and key not in out:  # several variants can share a key (non-suffix bonus IDs): the first wins
            out[key] = int(average)
    return out


def equip_slot(inventory_type: str | None) -> str | None:
    """The game's name for where an item is worn (INVTYPE_CHEST) from Blizzard's API one (CHEST),
    robes counting as chests; None for what isn't worn."""
    if not inventory_type or inventory_type == "NON_EQUIP":
        return None
    return "INVTYPE_" + {"TWOHWEAPON": "2HWEAPON", "ROBE": "CHEST"}.get(inventory_type, inventory_type)


def similar_group(class_id, subclass_id, inventory_type, quality, suffix_id) -> str | None:
    """"class:subclass:INVTYPE_slot:quality:suffix stats", the suffix stats being the lowest suffix
    bonus ID with the same stats and shares (suffixes.stat_group): what the addon builds from the
    game's item info and the link's suffix. None for what doesn't group (no suffix, details unknown)."""
    slot, q = equip_slot(inventory_type), QUALITY_IDS.get(quality or "")
    stats_id = suffixes.stat_group(suffix_id)
    if class_id is None or subclass_id is None or slot is None or q is None or stats_id is None:
        return None
    return f"{class_id}:{subclass_id}:{slot}:{q}:{stats_id}"


def similar_table(conn, source_id: int, prices: dict[str, int]) -> dict[str, dict[int, dict]]:
    """Random-suffix gear for the addon's comparisons, per group (similar_group) and required level:
    {"avg": the median of the items' average prices (price_table), "n": how many have one, "low": the
    cheapest listed at the house's last snapshot, with its "key" and "name"}. The addon pools the
    levels near its item's. In a group the suffix adds the same stats with the same shares of the
    item's stat budget, and the slot, armor or weapon type and quality are the same, so items of
    about the same level carry about the same stats: a Gypsy Tunic and a Scouting Robe of the
    Eagle, but not a cloth one, or a smaller "of the Eagle"."""
    members: dict = {}  # (group, level) -> {key: [average, cheapest listed, name]}
    for item_id, bonus_key, item_name, class_id, subclass_id, inv, quality, level, low in conn.execute(f"""
            SELECT v.item_id, v.bonus_key, i.name, i.class_id, i.subclass_id, i.inventory_type, i.quality,
                   i.required_level, c.min_price
            FROM variants v JOIN items i ON i.id = v.item_id
            LEFT JOIN current c ON c.source_id = ? AND c.variant_id = v.id
            WHERE v.pet_species = 0 AND v.bonus_key != '' AND i.required_level IS NOT NULL
              AND i.class_id IN ({', '.join(map(str, SIMILAR_CLASSES))})""", (source_id,)):
        key = price_key(item_id, bonus_key)
        average = prices.get(key)
        if average is None and low is None:
            continue  # nothing known on this house
        group = similar_group(class_id, subclass_id, inv, quality, suffixes.suffix_id(bonus_key))
        if group is None:
            continue
        cell = members.setdefault((group, int(level)), {})
        known = cell.get(key)
        if known is None:
            cell[key] = [average, low, analyze.display_name(item_name, item_id, bonus_key=bonus_key)]
        elif low is not None and (known[1] is None or low < known[1]):  # variants sharing a key
            known[1] = low
    out: dict[str, dict[int, dict]] = {}
    for (group, level), cell in members.items():
        averages = sorted(a for a, _, _ in cell.values() if a)
        entry: dict = {"n": len(averages)}
        if averages:
            entry["avg"] = round(stats.median(averages))
        listed = [(low, key, name) for key, (_, low, name) in cell.items() if low]
        if listed:
            entry["low"], entry["key"], entry["name"] = min(listed)
        out.setdefault(group, {})[level] = entry
    return out


def _variant(conn, vid: int):
    """The item behind a variant id, or None when it's gone or a battle pet (not supported by the addon)."""
    row = conn.execute("""
        SELECT v.item_id, v.bonus_key, v.pet_species, i.name FROM variants v
        LEFT JOIN items i ON i.id = v.item_id
        WHERE v.id = ?""", (vid,)).fetchone()
    return None if row is None or row["pet_species"] else row


def shopping_list(conn, items: list) -> list[dict]:
    """Validated entries for the variants picked on the website. Every entry needs a count: the
    addon never buys without a limit."""
    out = []
    for entry in items[:MAX_ITEMS]:
        try:
            vid, max_price, units = int(entry["variant_id"]), int(entry["max"]), int(entry.get("units") or 0)
        except (KeyError, TypeError, ValueError):
            raise ValueError("each item needs a variant_id, a max price and a count (units)") from None
        if max_price <= 0 or units <= 0:
            raise ValueError("max prices and counts (units) must be positive whole numbers")
        row = _variant(conn, vid)
        if row is None:
            continue  # gone since the page loaded, or a battle pet
        out.append({"key": price_key(row["item_id"], row["bonus_key"]), "item": row["item_id"],
                    "suffix": suffixes.suffix_id(row["bonus_key"]),
                    "name": analyze.display_name(row["name"], row["item_id"], bonus_key=row["bonus_key"]),
                    "base": row["name"] or "",  # what to type in the auction house search
                    "max": max_price, "units": units})
    return out


def target_table(conn, targets: list | None) -> dict[str, dict]:
    """The sell plan: {key: {"price": copper each, "floor": copper each or None, "note": why}} from
    [{"variant_id", "price", "floor" (optional), "note"}], validated like the shopping list. Several
    variants can share a key: the first one wins."""
    if targets is None:
        return {}
    if not isinstance(targets, list):
        raise ValueError("targets must be a list")
    out: dict[str, dict] = {}
    for entry in targets[:MAX_ITEMS]:
        try:
            vid, price = int(entry["variant_id"]), int(entry["price"])
        except (KeyError, TypeError, ValueError):
            raise ValueError("each target needs a variant_id and a price") from None
        if vid <= 0 or price <= 0:
            raise ValueError("target variant ids and prices must be positive whole numbers")
        try:
            floor = None if entry.get("floor") is None else int(entry["floor"])
        except (TypeError, ValueError):
            raise ValueError("a target's floor must be a whole number of copper") from None
        if floor is not None and not 0 < floor <= price:
            raise ValueError("a target's floor must be positive and at most its price")
        row = _variant(conn, vid)
        if row is None:
            continue
        key = price_key(row["item_id"], row["bonus_key"])
        if key not in out:
            out[key] = {"price": price, "floor": floor, "note": str(entry.get("note") or "")[:MAX_NOTE]}
    return out


def data_file(conn, source_id: int, items: list, budget: int, *, now: int | None = None,
              targets: list | None = None) -> str:
    """Data.lua for one auction house: its prices, plus a shopping list and a sell plan (either
    may be empty)."""
    src = conn.execute("SELECT name, faction, last_taken_at FROM sources WHERE id = ?", (source_id,)).fetchone()
    if src is None:
        raise LookupError("unknown auction house")
    now = int(now or time.time())
    shopping = shopping_list(conn, items)
    plan = target_table(conn, targets)
    prices = price_table(conn, source_id)
    similar = similar_table(conn, source_id, prices)
    made = time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(now))
    lines = [
        f"-- Itemdex addon data for {src['name']}, made {made}.",
        "-- Put this file in Interface\\AddOns\\Itemdex\\ as Data.lua (replacing the one there), then type /reload in game.",
        "-- Prices come from the Blizzard Developer API: the addon stops using them 29 days after this date.",
        "ItemdexData = {",
        f" version = {DATA_VERSION},",
        f" generated = {now},",
        f" house = {lua_string(src['name'])},",
        f" cut = {analyze.ah_cut(src['faction'])},",
        f" budget = {max(0, int(budget))},",
        " suffixes = {",
    ]
    lines += [f"  [{bonus}] = {lua_string(name)}," for bonus, name in sorted(suffixes.names().items(), key=lambda kv: int(kv[0]))]
    lines += [" },", " shopping = {"]
    for e in shopping:
        suffix = f", suffix = {e['suffix']}" if e["suffix"] else ""
        lines.append(f"  {{ key = {lua_string(e['key'])}, item = {e['item']}{suffix}, name = {lua_string(e['name'])}, "
                     f"base = {lua_string(e['base'])}, max = {e['max']}, units = {e['units']} }},")
    lines += [" },", " targets = {"]
    lines += [f"  [{lua_string(key)}] = {{ price = {t['price']}"
              + (f", floor = {t['floor']}" if t["floor"] else "") + f", note = {lua_string(t['note'])} }},"
              for key, t in plan.items()]
    lines += [" },", " prices = {"]
    lines += [f"  [{lua_string(key)}] = {price}," for key, price in prices.items()]
    lines += [" },", f" listed = {int(src['last_taken_at'] or 0)},", " same_stats = {"]
    lines += [f"  [{bonus}] = {group}," for bonus, group in sorted(suffixes.twins().items())]
    lines += [" },", " similar = {"]
    for group, levels in sorted(similar.items()):
        cells = []
        for level, e in sorted(levels.items()):
            fields = [f"n = {e['n']}"] + ([f"avg = {e['avg']}"] if "avg" in e else [])
            if "low" in e:
                fields += [f"low = {e['low']}", f"key = {lua_string(e['key'])}", f"name = {lua_string(e['name'])}"]
            cells.append(f"[{level}] = {{ {', '.join(fields)} }}")
        lines.append(f"  [{lua_string(group)}] = {{ {', '.join(cells)} }},")
    lines += [" },", "}", ""]
    return "\n".join(lines)


def zip_bytes() -> bytes:
    """The addon folder as a zip, ready to extract into Interface\\AddOns."""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for path in sorted(ADDON_DIR.iterdir()):
            if path.is_file():
                z.write(path, f"Itemdex/{path.name}")
    return buf.getvalue()
