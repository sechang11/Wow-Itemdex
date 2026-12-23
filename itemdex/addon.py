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
            suffix stats, slot, armor or weapon type and quality (similar_table), per item level
            (the same one means exactly the same added stats), then per required level
  similar_v 2: `similar` as above. Addons before 2.6 read version 1, keyed by required level only,
            and find nothing usable in this one, so they skip similar gear
  same_stats  suffix bonus IDs whose stats a lower one already has -> that one, for the grouping
  listed    when the house's snapshot behind `similar` was taken: its cheapest listings go stale
Files that Itemdex Sync fetches (the PC program in sync/, which puts a new one in the addon's folder
after every snapshot) also say, for addon 2.8 on:
  sync      true: newer prices come by themselves, a /reload loads them
  due       when Blizzard's next snapshot should be out
  daily     true: the budget is for a day, however many files come in it
  basket    the name of the ready-made list (buying.BASKETS) it was made from
  list      the shopping list's own id, when it's yours and outlives the file: what the addon bought
            from it counts across files. Without one, every snapshot's list starts at nothing bought
  hold      (in a shopping entry) the most worth having at once: the addon buys no more while what
            it bought before is unsold, or every hour's list could add another
and for addon 2.9 on:
  baskets   every list to buy from, for the game to switch between (the List button): each
            ready-made one (buying.BASKETS) and your own if you sent one, each with its key, name,
            text, budget, daily, list (your own's id) and shopping. `shopping`, `budget`, `daily`,
            `basket` and `list` above are the picked one's, which is all older addons read
  pick      the key of the one picked in Itemdex Sync ("none": nothing to buy)
and for addon 3.0 on:
  auto      (in one of the baskets) the automatic list (buying.quick): bought from the top as far as your
            gold and the room to sell go, both of which only the game knows, so it has no budget
  gain, sells  (in a shopping entry) what the whole lot should make, and what one should sell for
and for addon 3.3 on, in a ready-made list's entries, what it's cheap against (levels.py):
  usual     its usual price
  near      for a green with a suffix: the same suffix a level down and a level up: {level, what that sells for, level,
            what that sells for}
and for addon 3.4 on, for who corners a suffix (corner.py, the Lab's experiment E6; off unless switched on in Itemdex Sync):
  corner    the shelf: key, name, suffix (its name), type (the armor type's number), low and high (levels), at (when it
            was given: its prices are that time's), purse (the experiment's own gold), hours (how long it buys), asks (times
            the usual price at each try), and items, every green known on it: item, suffix (its bonus ID), name (without
            the suffix), level, usual (what it usually sells for)
and for addon 3.1 on, in every file:
  worth     what a thing is usually listed at (worth), for everything whose price in `prices` is what the
            middle one of the week's sales went for: bargains sell first, so that one sits lower
  pace      how many sell a day, from 1
and for addon 3.2 on, in every file:
  sales     true: `worth` has everything whose price in `prices` is a sales average (before, only where the two
            were 3% apart). The rest of `prices` is what things are usually listed at, so the addon's average,
            under which it holds a thing back, is a share of that (ASK)
It is Blizzard API data, so the addon stops using it 29 days after it was made (retention.py).
Version 2 added targets and cut; the addon still reads version 1 files. Addon 2.1 added similar and
listed, still version 2: older addons skip them. Addon 2.2 groups similar gear by suffix stats
instead of suffix name: 2.1 finds no group in a newer file, so it skips those comparisons. Addon
2.6 keys `similar` by item level, then required level (similar_v 2): 2.1 to 2.5 find nothing usable
in it and skip those comparisons, and 2.6 skips an older file's and says to download a fresh one.
"""
from __future__ import annotations

import io
import re
import time
import zipfile
from pathlib import Path

from . import analyze, corner, sales, stats, suffixes

ADDON_DIR = Path(__file__).with_name("addon") / "Itemdex"
SYNC_DIR = Path(__file__).with_name("sync")  # Itemdex Sync: the program for the player's PC
DATA_VERSION = 2
MAX_ITEMS = 2000  # most entries one shopping list (or sell plan) may have
MAX_NOTE = 200    # longest note a sell plan entry may carry
SIMILAR_CLASSES = (2, 4)  # weapons and armor, where random suffixes are
SIMILAR_VERSION = 2  # Data.lua's `similar` keyed by item level, then required level (addon 2.6); 1 had required levels only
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


def price_table(conn, source_id: int, by_sales: set | None = None) -> dict[str, int]:
    """Average price per item key on one house: what it sold for over the week when enough sold,
    else the regular price, else the long-term average. `by_sales`, if given, gets the keys of the first kind."""
    out: dict[str, int] = {}
    for item_id, bonus_key, normal, longterm, sale_price, sold in conn.execute("""
            SELECT v.item_id, v.bonus_key, COALESCE(c.normal, s.normal), l.price, s.sale_price, s.sold7
            FROM variants v
            LEFT JOIN current c ON c.source_id = :source AND c.variant_id = v.id
            LEFT JOIN sold_week s ON s.source_id = :source AND s.variant_id = v.id
            LEFT JOIN longterm l ON l.source_id = :source AND l.variant_id = v.id
            WHERE v.pet_species = 0 AND (c.normal IS NOT NULL OR l.price IS NOT NULL OR s.variant_id IS NOT NULL)
            ORDER BY COALESCE(c.normal, s.normal) IS NULL""", {"source": source_id}):
        from_sales = sale_price and (sold or 0) >= sales.MIN_SALES
        average = sale_price if from_sales else (normal or longterm)
        key = price_key(item_id, bonus_key)
        if average and key not in out:  # several variants can share a key (non-suffix bonus IDs): the first wins
            out[key] = int(average)
            if from_sales and by_sales is not None:
                by_sales.add(key)
    return out


def worth(normal: int | None, sale_price: int | None, sold: int | None) -> int | None:
    """What a seller can ask for a thing: its regular price (the middle of what the cheapest are listed at,
    hour by hour), or what the middle one sold for when it has none. Bargains go first, so the middle sale
    sits low: for greens with 10 sales or more a week, 17% under the regular price in the middle, and 40%
    or more under it for a quarter of them. Buyers pay the regular price all the same: on the live Alliance
    house (632 greens, 17 to 22 December 2026), while the cheapest was listed at it they came at 1.1 to 1.3
    times the usual pace, as often for the greens whose middle sale sat 30% or more under it as for the rest."""
    return normal or (sale_price if sale_price and (sold or 0) >= sales.MIN_SALES else None) or None


# From which share of its usual price on a vendor is the better buyer: for gear, for gear that sells less than
# once a day, for things that stack (FAST.vendor, slow and stack in Itemdex.lua, FAST in app.js). Replayed on real
# prices (17 to 22 December 2026) with 24-hour auctions: gear left 45% to 55% of its usual price after fees, lost
# deposits and the wait, slow gear 20% to 30%, things that stack 70% to 85%.
VENDOR_SHARE = {"gear": 0.6, "slow": 0.3, "stack": 0.8}


def to_vendor(vendor: int | None, usual: int | None, sold_day: float | None, stacks: bool) -> bool:
    """Would the addon rather sell it to a vendor?"""
    share = VENDOR_SHARE["stack" if stacks else "gear" if (sold_day or 0) >= 1 else "slow"]
    return bool(vendor and usual and vendor >= usual * share)


# What the addon asks (FAST in Itemdex.lua, ASK in app.js): 1c under the cheapest other seller, and that's an X, held
# back, when it's under the average: what the middle one of the week's sales went for. With too few sold to say, that's
# about this share of what the thing is usually listed at: `gear` with a random suffix, `plain` for the rest. (Measured on
# the live Alliance house, 22 December 2026: the middle one of 779 such greens sold at 73%, of 646 without a suffix at
# 91%.) What stacks only waits when it would bring under `stacks` of its average. Nobody else sells one: `scarce`
# times what it's usually listed at.
ASK = {"gear": 0.75, "plain": 0.9, "stacks": 0.9, "scarce": 1.5}


def would_wait(price: float, average: float, from_sales: bool, suffix: bool, stacks: bool) -> bool:
    """Would the addon hold a thing back that it could post at `price`? `average`: what it sold for over the week when
    `from_sales`, else what it's usually listed at."""
    share = 1.0 if from_sales else ASK["gear"] if suffix else ASK["plain"]
    return price < average * share * (ASK["stacks"] if stacks else 1.0)


def market_table(conn, source_id: int) -> dict[str, tuple[int | None, float]]:
    """{item key: (worth, sold a day)} for everything listed now or sold this week on one house."""
    out: dict[str, tuple[int | None, float]] = {}
    for item_id, bonus_key, normal, sale_price, sold, day in conn.execute("""
            SELECT v.item_id, v.bonus_key, COALESCE(c.normal, s.normal), s.sale_price, s.sold7, COALESCE(s.sold_day, 0)
            FROM variants v
            LEFT JOIN current c ON c.source_id = :source AND c.variant_id = v.id
            LEFT JOIN sold_week s ON s.source_id = :source AND s.variant_id = v.id
            WHERE v.pet_species = 0 AND (c.variant_id IS NOT NULL OR s.variant_id IS NOT NULL)
            ORDER BY COALESCE(s.sold_day, 0) DESC""", {"source": source_id}):
        key = price_key(item_id, bonus_key)  # variants that share one: the best seller's worth, all their sales
        had = out.get(key)
        out[key] = ((had[0] if had else None) or worth(normal, sale_price, sold), (had[1] if had else 0.0) + day)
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


def similar_table(conn, source_id: int, prices: dict[str, int]) -> dict[str, dict[int, dict[int, dict]]]:
    """Random-suffix gear for the addon's comparisons, per group (similar_group), item level and
    required level: {"avg": the median of the items' usual prices (worth), "n": how many
    have one, "low": the cheapest listed at the house's last snapshot, with its "key" and "name",
    and "low2", "key2", "name2": the next cheapest, another item, for when the cheapest is the very
    item the addon is pricing (its scan sees that item's own listings, fresh and without yours)}.
    In a group the suffix adds the same stats with the same shares of the item's stat budget, and
    the slot, armor or weapon type and quality are the same. A suffix's numbers come from the item's
    level, quality and slot, so the same item level means exactly the same added stats: a Gypsy
    Tunic and a Scouting Robe of the Eagle of one item level, but not a cloth one, a smaller "of the
    Eagle", or one a few item levels up with a point more of each stat. The addon takes the required
    levels from its own down to SIMILAR_LEVELS below it: whoever can wear the item can wear those,
    and not everyone can wear one that asks for a higher level."""
    members: dict = {}  # (group, item level, required level) -> {key: [average, cheapest listed, name]}
    for item_id, bonus_key, item_name, class_id, subclass_id, inv, quality, item_level, level, low in conn.execute(f"""
            SELECT v.item_id, v.bonus_key, i.name, i.class_id, i.subclass_id, i.inventory_type, i.quality,
                   i.item_level, i.required_level, c.min_price
            FROM variants v JOIN items i ON i.id = v.item_id
            LEFT JOIN current c ON c.source_id = ? AND c.variant_id = v.id
            WHERE v.pet_species = 0 AND v.bonus_key != '' AND i.required_level IS NOT NULL
              AND i.item_level IS NOT NULL AND i.class_id IN ({', '.join(map(str, SIMILAR_CLASSES))})""", (source_id,)):
        key = price_key(item_id, bonus_key)
        average = prices.get(key)
        if average is None and low is None:
            continue  # nothing known on this house
        group = similar_group(class_id, subclass_id, inv, quality, suffixes.suffix_id(bonus_key))
        if group is None:
            continue
        cell = members.setdefault((group, int(item_level), int(level)), {})
        known = cell.get(key)
        if known is None:
            cell[key] = [average, low, analyze.display_name(item_name, item_id, bonus_key=bonus_key)]
        elif low is not None and (known[1] is None or low < known[1]):  # variants sharing a key
            known[1] = low
    out: dict[str, dict[int, dict[int, dict]]] = {}
    for (group, item_level, level), cell in members.items():
        averages = sorted(a for a, _, _ in cell.values() if a)
        entry: dict = {"n": len(averages)}
        if averages:
            entry["avg"] = round(stats.median(averages))
        listed = sorted((low, key, name) for key, (_, low, name) in cell.items() if low)
        if listed:
            entry["low"], entry["key"], entry["name"] = listed[0]
        if len(listed) > 1:  # the next cheapest, another item: the addon's scan sees the item's own listings
            entry["low2"], entry["key2"], entry["name2"] = listed[1]
        out.setdefault(group, {}).setdefault(item_level, {})[level] = entry
    return out


MAX_BAG_ITEMS = 500  # most different items one My bags lookup may ask about


def bag_prices(conn, entries: list) -> dict:
    """What the items in your bags go for on each tracked house, for the My bags page (it reads the
    addon's saved file in your browser and sends only item IDs and the bonus IDs of their links).
    entries: [{"id": item ID, "bonus": [bonus IDs]}]. Returns {"houses": [{id, name, cut}], "keys": each
    entry's key in order, "items": {key: item details, "houses": {source id: {avg, basis, worth, cheapest,
    listed, sold_day}}}}, keyed as the addon keys items (price_key). `avg` is the addon's average
    (price_table); `cheapest` is the lowest listing at the last snapshot, yours included."""
    wanted: dict[str, tuple[int, str]] = {}
    order: list = []  # each entry's key, in the order asked (None for an item id that can't be)
    for entry in entries[:MAX_BAG_ITEMS]:
        try:
            item_id = int(entry["id"])
            bonus = ":".join(str(int(b)) for b in entry.get("bonus") or [])
        except (KeyError, TypeError, ValueError, AttributeError):
            raise ValueError("each item needs an id, and its bonus ids as numbers") from None
        key = price_key(item_id, bonus) if item_id > 0 else None
        order.append(key)
        if key:
            wanted.setdefault(key, (item_id, bonus))
    houses = [dict(r) for r in conn.execute(
        "SELECT id, name, faction FROM sources WHERE active = 1 ORDER BY kind != 'commodities', ruleset, house_id, name")]
    items: dict[str, dict] = {}
    if wanted:
        ids = sorted({item_id for item_id, _ in wanted.values()})
        marks = ", ".join("?" * len(ids))
        info = {r["id"]: r for r in conn.execute(
            f"SELECT id, name, icon, quality, class_name, subclass_name, sell_price, required_level, item_level, stackable "
            f"FROM items WHERE id IN ({marks})", ids)}
        variants: dict[str, list] = {}
        for vid, item_id, bonus_key in conn.execute(
                f"SELECT id, item_id, bonus_key FROM variants WHERE pet_species = 0 AND item_id IN ({marks}) ORDER BY id", ids):
            key = price_key(item_id, bonus_key)
            if key in wanted:
                variants.setdefault(key, []).append(vid)
        rows: dict = {}  # (source, variant) -> what the house knows of it
        found = [vid for vids in variants.values() for vid in vids]
        if found:
            vmarks = ", ".join("?" * len(found))
            for r in conn.execute(f"""
                    SELECT s.id AS source_id, v.id AS variant_id, c.min_price, c.quantity, COALESCE(c.normal, w.normal) AS normal,
                           w.sale_price, w.sold7, w.sold_day, l.price AS longterm
                    FROM variants v CROSS JOIN sources s
                    LEFT JOIN current c ON c.source_id = s.id AND c.variant_id = v.id
                    LEFT JOIN sold_week w ON w.source_id = s.id AND w.variant_id = v.id
                    LEFT JOIN longterm l ON l.source_id = s.id AND l.variant_id = v.id
                    WHERE s.active = 1 AND v.id IN ({vmarks})""", found):
                rows[(r["source_id"], r["variant_id"])] = r
        for key, (item_id, bonus) in wanted.items():
            it = info.get(item_id)
            vids = variants.get(key, [])
            entry = {"key": key, "item_id": item_id, "variant_id": vids[0] if vids else None,
                     "name": analyze.display_name(it["name"] if it else None, item_id, bonus_key=bonus),
                     "known": bool(it and it["name"]), "houses": {}}
            for field in ("icon", "quality", "class_name", "subclass_name", "required_level", "item_level"):
                entry[field] = it[field] if it else None
            entry["vendor"] = it["sell_price"] if it else None
            entry["stacks"] = bool(it and it["stackable"])
            for house in houses:
                here = [rows[(house["id"], vid)] for vid in vids if (house["id"], vid) in rows]
                avg = basis = None
                for r in sorted(here, key=lambda r: r["normal"] is None):  # as price_table: the first with one
                    if r["sale_price"] and (r["sold7"] or 0) >= sales.MIN_SALES:
                        avg, basis = r["sale_price"], "sales"
                    elif r["normal"] or r["longterm"]:
                        avg, basis = r["normal"] or r["longterm"], "regular" if r["normal"] else "long-term"
                    if avg:
                        break
                listed = [r for r in here if r["min_price"] is not None]
                sold = [r["sold_day"] for r in here if r["sold_day"] is not None]
                best = max(here, key=lambda r: r["sold_day"] or 0, default=None)
                entry["houses"][str(house["id"])] = {
                    "avg": int(avg) if avg else None, "basis": basis,
                    "worth": (worth(best["normal"], best["sale_price"], best["sold7"]) if best else None) or (int(avg) if avg else None),
                    "cheapest": min((r["min_price"] for r in listed), default=None),
                    "listed": sum(r["quantity"] or 0 for r in listed),
                    "sold_day": round(sum(sold), 2) if sold else None}
            items[key] = entry
    return {"houses": [{"id": h["id"], "name": h["name"], "cut": analyze.ah_cut(h["faction"])} for h in houses],
            "keys": order, "items": items}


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
        try:
            hold = int(entry.get("hold") or 0)
        except (TypeError, ValueError):
            raise ValueError("the most to hold must be a whole number") from None
        near = entry.get("near")
        if not (isinstance(near, list) and len(near) == 4 and all(isinstance(n, int) and n >= 0 for n in near)):
            near = None  # the levels around a green (levels.py): only the ready-made lists have them
        out.append({"gain": int(entry.get("profit") or 0), "sells": int(entry.get("sells") or 0),
                    "usual": int(entry.get("usual") or 0), "near": near,
                    "key": price_key(row["item_id"], row["bonus_key"]), "item": row["item_id"],
                    "suffix": suffixes.suffix_id(row["bonus_key"]),
                    "name": analyze.display_name(row["name"], row["item_id"], bonus_key=row["bonus_key"]),
                    "base": row["name"] or "",  # what to type in the auction house search
                    "max": max_price, "units": units, "hold": max(0, hold)})
    return out


def _entry(e: dict) -> str:
    """One shopping list entry, as Lua."""
    suffix = f", suffix = {e['suffix']}" if e["suffix"] else ""
    return (f"{{ key = {lua_string(e['key'])}, item = {e['item']}{suffix}, name = {lua_string(e['name'])}, "
            f"base = {lua_string(e['base'])}, max = {e['max']}, units = {e['units']}"
            + "".join(f", {k} = {e[k]}" for k in ("hold", "gain", "sells", "usual") if e[k] > 0)
            + (f", near = {{ {', '.join(map(str, e['near']))} }}" if e["near"] else "") + " }")


def _corner_lines(shelf: dict) -> list[str]:
    """The shelf to corner (corner.shelf), as Lua."""
    head = ", ".join([f"{k} = {lua_string(shelf[k])}" for k in ("key", "name", "suffix")]
                     + [f"type = {corner.parse_key(shelf['key'])[1]}", f"low = {shelf['low']}", f"high = {shelf['high']}",
                        f"at = {int(shelf['at'])}", f"purse = {corner.PURSE}", f"hours = {corner.BUY_HOURS}",
                        f"asks = {{ {', '.join(f'{a:g}' for a in corner.ASKS)} }}"])
    return [f" corner = {{ {head}, items = {{",
            *(f"  {{ item = {i['item']}, suffix = {i['bonus']}, name = {lua_string(i['name'])}, level = {i['level']}, "
              f"usual = {i['usual']} }}," for i in shelf["items"] if i["bonus"]), " } },"]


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
              targets: list | None = None, sync: dict | None = None) -> str:
    """Data.lua for one auction house: its prices, plus a shopping list and a sell plan (either
    may be empty). `sync`, for the files Itemdex Sync fetches: {"due": when the next snapshot should
    be out, "daily": is the budget a day's, "basket": the ready-made list's name or None, "list":
    your own list's id or None, "corner": corner.shelf's with "at", or None}."""
    src = conn.execute("SELECT name, faction, last_taken_at FROM sources WHERE id = ?", (source_id,)).fetchone()
    if src is None:
        raise LookupError("unknown auction house")
    now = int(now or time.time())
    shopping = shopping_list(conn, items)
    plan = target_table(conn, targets)
    by_sales: set[str] = set()
    prices, market = price_table(conn, source_id, by_sales), market_table(conn, source_id)
    prices.update({key: w for key, (w, _) in market.items() if w and key not in by_sales})  # (the best seller's, of variants that share a key)
    similar = similar_table(conn, source_id, {**prices, **{key: w for key, (w, _) in market.items() if w}})
    made = time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(now))
    lines = [
        f"-- Itemdex addon data for {src['name']}, made {made}.",
        ("-- Itemdex Sync put this file here and replaces it every hour; type /reload in game to load it." if sync else
         "-- Put this file in Interface\\AddOns\\Itemdex\\ as Data.lua (replacing the one there), then type /reload in game."),
        "-- Prices come from the Blizzard Developer API: the addon stops using them 29 days after this date.",
        "ItemdexData = {",
        f" version = {DATA_VERSION},",
        f" generated = {now},",
        f" house = {lua_string(src['name'])},",
        f" cut = {analyze.ah_cut(src['faction'])},",
        f" budget = {max(0, int(budget))},",
    ]
    if sync:
        lines.append(" sync = true,")
        lines += [f" {k} = {int(sync[k])}," for k in ("due", "list") if sync.get(k)]
        if sync.get("daily"):
            lines.append(" daily = true,")
        if sync.get("basket"):
            lines.append(f" basket = {lua_string(sync['basket'])},")
        if sync.get("pick"):
            lines.append(f" pick = {lua_string(sync['pick'])},")
        if sync.get("baskets"):  # every list, for the game to switch between
            lines.append(" baskets = {")
            for b in sync["baskets"]:
                head = [f"key = {lua_string(b['key'])}", f"name = {lua_string(b['name'])}",
                        f"text = {lua_string(b.get('text') or '')}", f"budget = {max(0, int(b['budget']))}"]
                head += [f"{k} = true" for k in ("auto", "daily") if b.get(k)]
                head += [f"list = {int(b['list'])}"] if b.get("list") else []
                lines.append("  { " + ", ".join(head) + ", shopping = {")
                lines += [f"   {_entry(e)}," for e in shopping_list(conn, b["items"])]
                lines.append("  } },")
            lines.append(" },")
        if sync.get("corner"):
            lines += _corner_lines(sync["corner"])
    lines.append(" suffixes = {")
    lines += [f"  [{bonus}] = {lua_string(name)}," for bonus, name in sorted(suffixes.names().items(), key=lambda kv: int(kv[0]))]
    lines += [" },", " shopping = {"]
    lines += [f"  {_entry(e)}," for e in shopping]
    lines += [" },", " targets = {"]
    lines += [f"  [{lua_string(key)}] = {{ price = {t['price']}"
              + (f", floor = {t['floor']}" if t["floor"] else "") + f", note = {lua_string(t['note'])} }},"
              for key, t in plan.items()]
    lines += [" },", " prices = {"]
    lines += [f"  [{lua_string(key)}] = {price}," for key, price in prices.items()]
    lines += [" },", " worth = {"]
    lines += [f"  [{lua_string(key)}] = {w}," for key, (w, _) in market.items() if w and key in by_sales]
    lines += [" },", " sales = true,", " pace = {"]
    lines += [f"  [{lua_string(key)}] = {day:.4g}," for key, (_, day) in market.items() if day >= 1]
    lines += [" },", f" listed = {int(src['last_taken_at'] or 0)},", " same_stats = {"]
    lines += [f"  [{bonus}] = {group}," for bonus, group in sorted(suffixes.twins().items())]
    lines += [" },", f" similar_v = {SIMILAR_VERSION},", " similar = {"]
    for group, item_levels in sorted(similar.items()):
        by_item_level = []
        for item_level, levels in sorted(item_levels.items()):
            cells = []
            for level, e in sorted(levels.items()):
                fields = [f"n = {e['n']}"] + ([f"avg = {e['avg']}"] if "avg" in e else [])
                for n in ("", "2"):
                    if "low" + n in e:
                        fields += [f"low{n} = {e['low' + n]}", f"key{n} = {lua_string(e['key' + n])}",
                                   f"name{n} = {lua_string(e['name' + n])}"]
                cells.append(f"[{level}] = {{ {', '.join(fields)} }}")
            by_item_level.append(f"[{item_level}] = {{ {', '.join(cells)} }}")
        lines.append(f"  [{lua_string(group)}] = {{ {', '.join(by_item_level)} }},")
    lines += [" },", "}", ""]
    return "\n".join(lines)


def zip_bytes() -> bytes:
    """The addon folder as a zip, ready to extract into Interface\\AddOns."""
    return _zipped(ADDON_DIR, "Itemdex")


def sync_zip_bytes(site: str) -> bytes:
    """Itemdex Sync as a zip, with the address of the website it's for in site.txt."""
    return _zipped(SYNC_DIR, "Itemdex Sync", {"site.txt": site.rstrip("/") + "\n"}, windows=True)


def _zipped(folder: Path, name: str, extra: dict | None = None, *, windows: bool = False) -> bytes:
    """A folder's files as a zip with one folder in it. `windows`: with Windows line ends, which a .cmd
    needs, whatever git made of them on the server."""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        files = {path.name: path.read_bytes() for path in sorted(folder.iterdir()) if path.is_file()}
        files.update({file: text.encode("utf-8") for file, text in (extra or {}).items()})
        for file, data in files.items():
            z.writestr(f"{name}/{file}", data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n") if windows else data)
    return buf.getvalue()


def addon_version() -> str:
    """The addon's version, from its toc: Itemdex Sync installs it when it's newer than yours."""
    found = re.search(r"(?m)^## Version:\s*(\S+)", (ADDON_DIR / "Itemdex.toc").read_text(encoding="utf-8"))
    return found.group(1) if found else "0"


def sync_version() -> str:
    """Itemdex Sync's version, from its script: an older one says there's a newer download."""
    found = re.search(r"(?m)^\$Version\s*=\s*'([^']+)'", (SYNC_DIR / "ItemdexSync.ps1").read_text(encoding="utf-8-sig"))
    return found.group(1) if found else "0"
