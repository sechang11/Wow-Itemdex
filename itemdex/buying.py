"""Buying to resell: does it sell, what do the auction house's fees take, and is the margin worth
the clicks? Then, when the list is longer than the budget or the bags allow, what to buy first.

  sell chance   of an item's auctions that ended while priced fairly (0.9 to 1.1 times its regular
                price, sales.PRICE_EDGES) over the last two weeks, the share that were bought. An
                item with few ended auctions leans on similar ones (demand_key): gear with a random
                suffix (only greens have them) on the same suffix stats, slot, armor or weapon type
                and level bracket; other gear, which is just the item, on the same slot, type,
                quality and level bracket; then everything on its category, and that on the house.
                Each house is its own market: Alliance and Horde don't share buyers.
  deposit       every listing pays a deposit, a share of the item's vendor price by how long the
                auction runs, handed back only if it sells (DEPOSIT: Classic's rates; the addon
                shows the real one before each post).
  expected net  what one unit brings back: its usual price after the cut if it sells within TRIES
                listings, each unsold listing losing its deposit, else what a vendor pays for it.
  the margin    buy at most where the expected net beats the price by MIN_RETURN (a share: prices
                move and estimates miss), and only lots that make MIN_GAIN or more in all (an
                amount: each auction is a click to buy and another to post).
  priority      expected profit for the share of the budget and of the bag space a lot takes.
"""
from __future__ import annotations

import math

from . import addon, analyze, categories, sales, suffixes

FAIR = (2, 3)        # price buckets 0.9-1.0x and 1.0-1.1x the regular price: what a fair listing does
TRIES = 3            # listings before giving up and selling to a vendor
MIN_SELL = 0.20      # a fairly priced listing must sell at least this often: else it doesn't sell
MIN_RETURN = 0.15    # expected profit at least 15% of what a unit costs...
MIN_GAIN = 1000      # ...and at least 10 silver for the whole lot
HOURS = (2, 8, 24)   # WoW: Forever's auction lengths
# The deposit, as a share of the vendor price, by auction length: faction houses and the neutral
# (Blackwater) ones, as Classic charged them. Lost when the auction doesn't sell.
DEPOSIT = {False: {2: 0.05, 8: 0.20, 24: 0.60}, True: {2: 0.75, 8: 1.50, 24: 3.00}}
ITEM_WEIGHT = 4       # how many ended auctions of its group an item's own are weighed against...
GROUP_WEIGHT = 10     # ...and a group's against its category's, and a category's against the house's
LEVEL_BRACKET = 10    # gear's required levels pooled together: 10-19, 20-29...
LIMIT = 300           # most lots one plan lists


def deposit_rate(hours: int, neutral: bool) -> float:
    if hours not in HOURS:
        raise ValueError(f"auctions last {', '.join(map(str, HOURS))} hours")
    return DEPOSIT[bool(neutral)][hours]


def expected_net(resale: float, cut: float, chance: float, deposit: float, vendor: float,
                 tries: int = TRIES) -> float:
    """What one unit brings back, on average: resold at `resale` after the cut if one of `tries`
    listings sells (each sells with `chance`), each unsold listing losing its `deposit`, and if none
    sells, `vendor` from a vendor."""
    miss = 1.0 - chance
    sold = 1.0 - miss ** tries
    lost = sum(miss ** k for k in range(1, tries + 1))  # listing k happens and doesn't sell
    return resale * (1.0 - cut) * sold - deposit * lost + vendor * miss ** tries


def demand_key(item_id: int, class_id, subclass_id, inventory_type, required_level, bonus_key,
               quality=None) -> tuple:
    """Whose demand an item's leans on. Gear with a random suffix pools with the same suffix stats
    on the same slot and armor or weapon type within a level bracket: a Gypsy Tunic of the Eagle
    with other leather chests of the Eagle at levels 10 to 19 ("suffix"). Other gear is just the
    item, and pools with its kind: the same slot, type and quality within a level bracket, like
    blue leather chests at levels 40 to 49 ("kind"). Anything else stands alone ("item")."""
    slot = addon.equip_slot(inventory_type)
    if class_id in (categories.WEAPON, categories.ARMOR) and slot is not None:
        bracket = (required_level or 0) // LEVEL_BRACKET
        stats = suffixes.stat_group(suffixes.suffix_id(bonus_key))
        if stats is not None:
            return ("suffix", class_id, subclass_id, slot, stats, bracket)
        return ("kind", class_id, subclass_id, slot, quality, bracket)
    return ("item", item_id)


def _rate(sold: float, ended: float, prior: float, weight: float) -> float:
    return (sold + weight * prior) / (ended + weight)


def sell_chances(conn, source_id: int, variant_ids=None) -> dict[int, dict]:
    """{variant_id: {"p": the chance a fairly priced listing sells, "basis": what it mostly rests on
    ("item", "similar", "category"), "ended"/"sold": its own fairly priced auctions that ended and
    were bought, "group_ended"/"group_sold": the same for its group}} for the variants given (or every
    one with ended auctions on the house). Each level is pulled toward the one above it, so a
    handful of auctions can't make or break an item."""
    own: dict[int, tuple[int, int]] = {vid: (ended, sold) for vid, ended, sold in conn.execute(
        f"SELECT variant_id, SUM(ended), SUM(sold) FROM outcomes WHERE source_id = ? "
        f"AND bucket IN ({', '.join(map(str, FAIR))}) GROUP BY variant_id", (source_id,))}
    wanted = set(own) if variant_ids is None else set(variant_ids)
    info: dict[int, tuple] = {}
    groups: dict[tuple, list[int]] = {}
    cats: dict[tuple, list[int]] = {}
    ids = sorted(set(own) | wanted)
    for start in range(0, len(ids), 900):
        chunk = ids[start:start + 900]
        for vid, item_id, bonus_key, class_id, subclass_id, inv, level, quality in conn.execute(
                f"SELECT v.id, v.item_id, v.bonus_key, i.class_id, i.subclass_id, i.inventory_type, i.required_level, "
                f"i.quality FROM variants v LEFT JOIN items i ON i.id = v.item_id "
                f"WHERE v.id IN ({', '.join('?' * len(chunk))})", chunk):
            key = demand_key(item_id, class_id, subclass_id, inv, level, bonus_key, quality)
            cat = (class_id, subclass_id)
            info[vid] = (key, cat)
            ended, sold = own.get(vid, (0, 0))
            for table, k in ((groups, key), (cats, cat)):
                counts = table.setdefault(k, [0, 0])
                counts[0] += ended
                counts[1] += sold
    house_ended = sum(e for e, _ in own.values())
    house = sum(s for _, s in own.values()) / house_ended if house_ended else 0.0
    out = {}
    for vid in wanted:
        if vid not in info:
            continue
        key, cat = info[vid]
        ended, sold = own.get(vid, (0, 0))
        g_ended, g_sold = groups[key]
        c_ended, c_sold = cats[cat]
        p_cat = _rate(c_sold, c_ended, house, GROUP_WEIGHT)
        p_group = _rate(g_sold, g_ended, p_cat, GROUP_WEIGHT)
        p = _rate(sold, ended, p_group, ITEM_WEIGHT)
        basis = "item" if ended >= ITEM_WEIGHT else "similar" if g_ended >= GROUP_WEIGHT else "category"
        out[vid] = {"p": round(p, 4), "basis": basis, "ended": ended, "sold": sold,
                    "group_ended": g_ended, "group_sold": g_sold, "kind": key[0]}
    return out


def resale(normal, sale_price, sold7, proven) -> tuple[int | None, str | None]:
    """(what a unit resells for, why that number): the average sale price over the week when enough
    sold; else the regular price, when a market or sales back it, never above what the few sales
    fetched. None when nothing backs a price: a lone seller's asking price proves nothing."""
    if sale_price and (sold7 or 0) >= sales.MIN_SALES:
        return int(sale_price), "sales"
    if normal and proven:
        return int(min(normal, sale_price) if sale_price else normal), "regular"
    return None, None


def _house(conn, source_id: int):
    row = conn.execute("SELECT id, name, faction, ruleset FROM sources WHERE id = ?", (source_id,)).fetchone()
    if row is None:
        raise LookupError("unknown auction house")
    return row


def plan(conn, source_id: int, *, sell_source: int | None = None, hours: int = 24, budget: int = 0,
         slots: int = 0, limit: int = LIMIT) -> dict:
    """What to buy on one house (`source_id`) to resell: on the same house, or for an arbitrage on
    the neutral one (`sell_source`: Blackwater from Alliance or Horde, or back). Alliance and Horde
    are separate markets that can't trade with each other. The resale price, the sell chance, the
    cut and the deposits are the selling house's; the listings and their prices the buying house's.
    Every item listed under its resale price after the cut is worth a look, and gets a verdict. A
    lot that passes has `max` (the most to pay for a unit and still clear the margin), the units
    listed at or under it (no more than sell in a week where it's sold), what they cost and the
    expected profit. Then the buying order: the best expected profit for the budget and the bag
    space each lot takes (0 = no limit), and how many units of each fit."""
    buy_house = _house(conn, source_id)
    sell_house = _house(conn, sell_source) if sell_source not in (None, source_id) else buy_house
    if sell_house["id"] != buy_house["id"]:
        factions = {buy_house["faction"], sell_house["faction"]}
        if "blackwater" not in factions:
            raise ValueError("Alliance and Horde can't trade with each other: resell on the same house or on Blackwater")
        if buy_house["ruleset"] != sell_house["ruleset"]:
            raise ValueError("those auction houses are on different realms")
    cut = analyze.ah_cut(sell_house["faction"])
    rate = deposit_rate(hours, sell_house["faction"] == "blackwater")
    budget, slots = max(0, int(budget or 0)), max(0, int(slots or 0))
    rows = conn.execute("""
        SELECT c.variant_id, c.item_id, c.min_price, c.normal, c.sale_price, c.sold7, c.sold_day, c.proven,
               c.quantity, v.bonus_key, i.name, i.icon, i.quality, i.class_id, i.class_name, i.subclass_name,
               i.inventory_type, i.required_level, i.sell_price, i.stackable, i.max_count
        FROM current c JOIN variants v ON v.id = c.variant_id LEFT JOIN items i ON i.id = c.item_id
        WHERE c.source_id = ? AND v.pet_species = 0 AND i.name IS NOT NULL""", (source_id,)).fetchall()
    if sell_house["id"] == buy_house["id"]:
        market = {r["variant_id"]: r for r in rows}
    else:  # where it's resold: that house's prices and sales
        market = {r["variant_id"]: r for r in conn.execute(
            "SELECT variant_id, min_price, normal, sale_price, sold7, sold_day, proven, quantity FROM current "
            "WHERE source_id = ?", (sell_house["id"],))}
    looks: list = []  # listed under the resale price after the cut: worth a look
    for r in rows:
        there = market.get(r["variant_id"])
        price, basis = resale(there["normal"], there["sale_price"], there["sold7"], there["proven"]) if there \
            else (None, None)
        if price and r["min_price"] <= price * (1 - cut) / (1 + MIN_RETURN):
            looks.append((r, there, price, basis))
    chances = sell_chances(conn, sell_house["id"], [r["variant_id"] for r, *_ in looks])
    out = []
    for r, there, price, basis in looks:
        vid = r["variant_id"]
        demand = chances.get(vid) or {"p": 0.0, "basis": None, "ended": 0, "sold": 0, "group_ended": 0,
                                      "group_sold": 0, "kind": "item"}
        gear = demand["kind"] in ("suffix", "kind")
        vendor = r["sell_price"] or 0
        deposit = vendor * rate
        net = expected_net(price, cut, demand["p"], deposit, vendor)
        most = math.floor(net / (1 + MIN_RETURN))
        week = round((there["sold_day"] or 0) * sales.WINDOW_DAYS)
        stackable = bool(r["stackable"])
        cap = max(1, week) if stackable else 1  # gear: one at a time, sold before the next
        units = cost = 0
        levels = []
        if most >= r["min_price"]:
            for level_price, qty in conn.execute(
                    "SELECT price, quantity FROM ladder WHERE source_id = ? AND variant_id = ? AND price <= ? ORDER BY price",
                    (source_id, vid, most)):
                take = min(qty, cap - units)
                if take <= 0:
                    break
                levels.append((level_price, take))
                units += take
                cost += level_price * take
        profit = round(net * units - cost)
        if demand["p"] < MIN_SELL:
            verdict = "doesn't sell"
        elif units == 0:
            verdict = "margin too thin"
        elif profit < MIN_GAIN:
            verdict = "too small"
        else:
            verdict = "buy"
        stack = max(1, r["max_count"] or 1) if stackable else 1
        out.append({
            "_net": net, "stack": stack,
            "variant_id": vid, "item_id": r["item_id"],
            "name": analyze.display_name(r["name"], r["item_id"], bonus_key=r["bonus_key"]),
            "icon": r["icon"], "quality": r["quality"], "class_id": categories.ah_class(r["class_id"]),
            "class_name": r["class_name"], "subclass_name": r["subclass_name"],
            "required_level": r["required_level"], "price": r["min_price"], "listed": r["quantity"],
            "resale": price, "resale_basis": basis, "sold_day": there["sold_day"], "sold7": there["sold7"],
            "there_low": there["min_price"], "there_listed": there["quantity"],  # on the selling house now
            "chance": demand["p"], "chance_basis": demand["basis"], "ended": demand["ended"], "sold": demand["sold"],
            "group_ended": demand["group_ended"], "group_sold": demand["group_sold"],
            # what its demand is pooled with (demand_key): a random suffix's stats ("suffix") or, for
            # gear that's just the item, its kind ("kind"): either way the slot, type and level bracket
            "kind": demand["kind"], "gear": gear,
            "suffix": suffixes.of_key(r["bonus_key"]) if demand["kind"] == "suffix" else None,
            "inventory_type": r["inventory_type"] if gear else None,
            "bracket": [(r["required_level"] or 0) // LEVEL_BRACKET * LEVEL_BRACKET,
                        (r["required_level"] or 0) // LEVEL_BRACKET * LEVEL_BRACKET + LEVEL_BRACKET - 1]
                       if gear else None,
            "vendor": vendor, "deposit": round(deposit), "net": round(net), "max": most,
            "units": units, "cost": cost, "profit": profit,
            "return": round(profit / cost, 3) if cost else None,
            "slots": math.ceil(units / stack) if units else 0, "verdict": verdict,
            "levels": levels,
        })
    _order(out, budget, slots)
    return {"source": source_id, "sell_source": sell_house["id"], "sell_name": sell_house["name"],
            "cut": cut, "hours": hours, "deposit_rate": rate, "budget": budget, "slots": slots,
            "rules": {"min_sell": MIN_SELL, "min_return": MIN_RETURN, "min_gain": MIN_GAIN, "tries": TRIES},
            "rows": out[:limit], "total": len(out)}


# The demand chart's columns: what kind of gear, (key, name), in the game's order.
GEAR_KINDS = [("cloth", "Cloth"), ("leather", "Leather"), ("mail", "Mail"), ("plate", "Plate"), ("cloak", "Cloaks"),
              ("jewelry", "Rings, necks, trinkets"), ("shield", "Shields, off-hands"),
              ("one-hand", "One-hand weapons"), ("two-hand", "Two-hand weapons"), ("ranged", "Ranged, wands")]
_ARMOR_KINDS = {1: "cloth", 2: "leather", 3: "mail", 4: "plate", 6: "shield", 0: "jewelry"}
_TWO_HANDED = {1, 5, 6, 8, 10}       # weapon subclasses: two-handed axes, maces, polearms, swords, staves
_RANGED = {2, 3, 16, 18, 19}         # bows, guns, thrown, crossbows, wands


def gear_kind(class_id, subclass_id, inventory_type) -> str | None:
    """Which of the demand chart's columns gear goes in (GEAR_KINDS), or None."""
    if class_id == categories.ARMOR:
        if inventory_type == "CLOAK":
            return "cloak"
        if inventory_type == "HOLDABLE":
            return "shield"
        return _ARMOR_KINDS.get(subclass_id)
    if class_id == categories.WEAPON:
        if subclass_id in _TWO_HANDED or inventory_type == "TWOHWEAPON":
            return "two-hand"
        if subclass_id in _RANGED or inventory_type in ("RANGED", "RANGEDRIGHT", "THROWN"):
            return "ranged"
        return "one-hand"
    return None


# The demand chart's rows for gear without a random suffix, which is just the item: by quality.
QUALITY_ROWS = [("EPIC", "Epic (purple)"), ("RARE", "Rare (blue)"), ("UNCOMMON", "Uncommon, no suffix"),
                ("COMMON", "Common (white)"), ("POOR", "Poor (grey)")]


def suffix_demand(conn, source_id: int) -> dict:
    """Weapons and armor on one house, by kind of gear (gear_kind) and, as rows, random suffix (only
    greens have one) or, for gear that's just the item, quality: of the auctions that ended while
    priced fairly over the last two weeks, how many and the share bought; how many sold a day over
    the last week (estimated); how many are listed now. Suffixes with the most sales first, then the
    gear without a suffix by quality (`group` says which)."""
    fair = {vid: (ended, sold) for vid, ended, sold in conn.execute(
        f"SELECT variant_id, SUM(ended), SUM(sold) FROM outcomes WHERE source_id = ? "
        f"AND bucket IN ({', '.join(map(str, FAIR))}) GROUP BY variant_id", (source_id,))}
    now = {vid: (sold_day or 0, qty or 0) for vid, sold_day, qty in conn.execute(
        "SELECT variant_id, sold_day, quantity FROM current WHERE source_id = ?", (source_id,))}
    by_quality = dict(QUALITY_ROWS)
    cells: dict = {}
    for vid, item_id, suffix, class_id, subclass_id, inv, quality in conn.execute(
            "SELECT v.id, v.item_id, v.suffix, i.class_id, i.subclass_id, i.inventory_type, i.quality FROM variants v "
            f"JOIN items i ON i.id = v.item_id WHERE v.pet_species = 0 "
            f"AND i.class_id IN ({categories.WEAPON}, {categories.ARMOR})"):
        if vid not in fair and vid not in now:
            continue
        kind = gear_kind(class_id, subclass_id, inv)
        row = suffix or by_quality.get(quality)
        if kind is None or row is None:
            continue
        ended, sold = fair.get(vid, (0, 0))
        units, listed = now.get(vid, (0, 0))
        c = cells.setdefault((row, kind), {"ended": 0, "sold": 0, "units_day": 0.0, "listed": 0, "items": set()})
        c["ended"] += ended
        c["sold"] += sold
        c["units_day"] += units
        c["listed"] += listed
        c["items"].add(item_id)
    quality_order = {label: n for n, (_, label) in enumerate(QUALITY_ROWS)}
    rows: dict = {}
    for (label, kind), c in cells.items():
        row = rows.setdefault(label, {"suffix": label, "group": "quality" if label in quality_order else "suffix",
                                      "ended": 0, "sold": 0, "units_day": 0.0, "listed": 0, "cells": {}})
        row["cells"][kind] = {"ended": c["ended"], "sold": c["sold"],
                              "share": round(c["sold"] / c["ended"], 3) if c["ended"] else None,
                              "units_day": round(c["units_day"], 2), "listed": c["listed"], "items": len(c["items"])}
        for k in ("ended", "sold", "units_day", "listed"):
            row[k] += c[k]
    out = sorted(rows.values(), key=lambda r: (r["group"] == "quality", quality_order.get(r["suffix"], 0), -r["units_day"]))
    for r in out:
        r["share"] = round(r["sold"] / r["ended"], 3) if r["ended"] else None
        r["units_day"] = round(r["units_day"], 2)
    return {"source": source_id, "kinds": [{"key": k, "name": n} for k, n in GEAR_KINDS], "rows": out}


def _order(rows: list, budget: int, slots: int) -> None:
    """Sort the lots that pass by expected profit for what they use up (their share of the budget
    plus their share of the bag space; with neither limit, by profit alone), then hand out the
    budget and the bags in that order: `take` units of each lot, cheapest first, and `gain`, what
    those are expected to make. A lot that doesn't fit whole gets what's left. Lots that don't pass
    follow, the cheapest against their usual price first."""
    for r in rows:
        used = (r["cost"] / budget if budget else 0) + (r["slots"] / slots if slots else 0)
        r["score"] = round(r["profit"] / used) if r["verdict"] == "buy" and used else r["profit"]
    rows.sort(key=lambda r: (0, -r["score"]) if r["verdict"] == "buy" else (1, r["price"] / r["resale"]))
    money = budget or math.inf
    room = slots or math.inf
    for r in rows:
        take = spend = 0
        if r["verdict"] == "buy":
            fits = math.inf if math.isinf(room) else int(room) * r["stack"]  # units the bags left hold
            for price, qty in r["levels"]:
                n = min(qty, fits - take)
                if not math.isinf(money):
                    n = min(n, int((money - spend) // price))
                if n <= 0:
                    break
                take, spend = take + int(n), spend + int(n) * price
            money -= spend
            room -= math.ceil(take / r["stack"])
        r["take"], r["spend"] = take, spend
        r["gain"] = round(r["_net"] * take - spend)
    for r in rows:
        del r["levels"], r["_net"]
