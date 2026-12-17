"""The in-game addon's data file (Data.lua) and the addon itself as a download.

Addons can't reach the internet, so the website writes the file and you put it in the addon's
folder; the game reads it when you log in or type /reload. It holds:
  prices    the average price of every item on one auction house, for the addon's selling rules:
            the average sale price over the last 7 days when at least 5 sold (estimated, sales.py),
            else the regular price (median of the hourly market price over 14 days), else the
            long-term average. Keyed "itemID" or "itemID:suffixBonusID".
  shopping  the list you picked on the website: what to buy, at most at what price each, how many
  budget    the most to spend on the whole list, in copper (0 = no cap)
It is Blizzard API data, so the addon stops using it 29 days after it was made (retention.py).
"""
from __future__ import annotations

import io
import time
import zipfile
from pathlib import Path

from . import analyze, sales, suffixes

ADDON_DIR = Path(__file__).with_name("addon") / "Itemdex"
MAX_ITEMS = 2000  # most entries one shopping list may have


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


def shopping_list(conn, items: list) -> list[dict]:
    """Validated entries for the variants picked on the website."""
    out = []
    for entry in items[:MAX_ITEMS]:
        try:
            vid, max_price, units = int(entry["variant_id"]), int(entry["max"]), int(entry.get("units") or 0)
        except (KeyError, TypeError, ValueError):
            raise ValueError("each item needs a variant_id and a max price") from None
        if max_price <= 0 or units < 0:
            raise ValueError("max prices must be positive and units can't be negative")
        row = conn.execute("""
            SELECT v.item_id, v.bonus_key, v.pet_species, i.name, p.name AS pet_name FROM variants v
            LEFT JOIN items i ON i.id = v.item_id
            LEFT JOIN pets p ON v.pet_species != 0 AND p.species_id = v.pet_species
            WHERE v.id = ?""", (vid,)).fetchone()
        if row is None or row["pet_species"]:
            continue  # gone since the page loaded, or a battle pet (not supported by the addon)
        out.append({"key": price_key(row["item_id"], row["bonus_key"]), "item": row["item_id"],
                    "suffix": suffixes.suffix_id(row["bonus_key"]),
                    "name": analyze.display_name(row["name"], row["item_id"], bonus_key=row["bonus_key"]),
                    "base": row["name"] or "",  # what to type in the auction house search
                    "max": max_price, "units": units})
    return out


def data_file(conn, source_id: int, items: list, budget: int, *, now: int | None = None) -> str:
    """Data.lua for one auction house: its prices, plus a shopping list (which may be empty)."""
    src = conn.execute("SELECT name FROM sources WHERE id = ?", (source_id,)).fetchone()
    if src is None:
        raise LookupError("unknown auction house")
    now = int(now or time.time())
    shopping = shopping_list(conn, items)
    prices = price_table(conn, source_id)
    made = time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(now))
    lines = [
        f"-- Itemdex addon data for {src['name']}, made {made}.",
        "-- Put this file in Interface\\AddOns\\Itemdex\\ (replacing Data.lua), then type /reload in game.",
        "-- Prices come from the Blizzard Developer API: the addon stops using them 29 days after this date.",
        "ItemdexData = {",
        " version = 1,",
        f" generated = {now},",
        f" house = {lua_string(src['name'])},",
        f" budget = {max(0, int(budget))},",
        " suffixes = {",
    ]
    lines += [f"  [{bonus}] = {lua_string(name)}," for bonus, name in sorted(suffixes.names().items(), key=lambda kv: int(kv[0]))]
    lines += [" },", " shopping = {"]
    for e in shopping:
        suffix = f", suffix = {e['suffix']}" if e["suffix"] else ""
        lines.append(f"  {{ key = {lua_string(e['key'])}, item = {e['item']}{suffix}, name = {lua_string(e['name'])}, "
                     f"base = {lua_string(e['base'])}, max = {e['max']}, units = {e['units']} }},")
    lines += [" },", " prices = {"]
    lines += [f"  [{lua_string(key)}] = {price}," for key, price in prices.items()]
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
