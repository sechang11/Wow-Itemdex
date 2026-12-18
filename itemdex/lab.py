"""The Lab: market statistics for trying out trading strategies (the website's unlisted Lab pages).

  top          best sellers by units or gold a day, per item, base item, random suffix or category,
               with how many of their ended auctions sold
  hours        when things sell (by hour of day), and whether the hour an auction is listed matters
  sellthrough  what share of the auctions at each price level (against the regular price) sold,
               and how many hours those took
  gap_flips    experiment E1's shopping list: cheap units under a commodity's price wall

Sales are the estimates of sales.py over the last week; outcomes are the auctions that ended over
sales.OUTCOME_DAYS. Hours are UTC; the website shows them in the viewer's time.
"""
from __future__ import annotations

import math

from . import analyze, categories, sales, stats

GROUPS = ("item", "base", "suffix", "class")
FAIR = (2, 3)  # price buckets from 0.9x to 1.1x the regular price: the auctions priced to sell normally


def bucket_labels() -> list[str]:
    """'under 0.8×', '0.8–0.9×', ..., '2× and over', one per sales.PRICE_EDGES bucket."""
    edges = sales.PRICE_EDGES
    fmt = lambda x: f"{x:g}"  # noqa: E731
    return ([f"under {fmt(edges[0])}×"] + [f"{fmt(a)}–{fmt(b)}×" for a, b in zip(edges, edges[1:])]
            + [f"{fmt(edges[-1])}× and over"])


def _ended(source_id: int) -> tuple[str, list]:
    """Per variant, how its auctions ended over the outcome window (a subquery and its params)."""
    return ("(SELECT variant_id, SUM(ended) AS ended, SUM(sold) AS sold_auctions, SUM(hours) AS hours, "
            "SUM(timed) AS timed FROM outcomes WHERE source_id = ? GROUP BY variant_id)", [source_id])


def top(conn, source_id: int, *, group: str = "item", by: str = "units", limit: int = 50) -> list[dict]:
    """Best sellers on one house. Units and gold are per day over the week's estimated sales;
    `sold_share` is the share of ended auctions that were bought."""
    if group not in GROUPS:
        raise ValueError(f"group must be one of {', '.join(GROUPS)}")
    ended, params = _ended(source_id)
    key, label = {
        "item": ("c.variant_id", "c.variant_id"),
        "base": ("c.item_id", "c.item_id"),
        "suffix": ("v.suffix", "v.suffix"),
        "class": (categories.CLASS_SQL, categories.CLASS_SQL),
    }[group]
    where = ["c.source_id = ?", "COALESCE(c.sold_day, 0) > 0"]
    if group == "suffix":
        where.append("v.suffix IS NOT NULL")
    if group == "class":
        where.append("i.class_id IS NOT NULL")
    order = "gold_day" if by == "gold" else "units_day"
    rows = conn.execute(f"""
        SELECT {label} AS id, MIN(c.item_id) AS item_id, MIN(v.bonus_key) AS bonus_key, MIN(v.pet_species) AS pet,
               MIN(i.name) AS name, MIN(i.quality) AS quality, MIN(i.icon) AS icon, MIN(v.suffix) AS suffix,
               COUNT(DISTINCT c.item_id) AS items, COUNT(*) AS variants,
               SUM(c.sold_day) AS units_day, SUM(c.sold_day * COALESCE(c.sale_price, 0)) AS gold_day,
               SUM(c.sold7) AS sold7, SUM(COALESCE(c.sale_price, 0) * c.sold7) AS value7,
               SUM(c.quantity) AS listed, MIN(c.min_price) AS min_price, MIN(c.normal) AS normal,
               MAX(c.proven) AS proven,
               SUM(COALESCE(o.ended, 0)) AS ended, SUM(COALESCE(o.sold_auctions, 0)) AS sold_auctions,
               SUM(COALESCE(o.hours, 0)) AS hours, SUM(COALESCE(o.timed, 0)) AS timed
        FROM current c
        JOIN variants v ON v.id = c.variant_id
        LEFT JOIN items i ON i.id = c.item_id AND i.name IS NOT NULL
        LEFT JOIN {ended} o ON o.variant_id = c.variant_id
        WHERE {' AND '.join(where)}
        GROUP BY {key} ORDER BY {order} DESC LIMIT ?""", [*params, source_id, max(1, min(int(limit), 200))])
    out = []
    for r in rows:
        if group == "item":
            name = analyze.display_name(r["name"], r["item_id"], None, r["pet"], r["bonus_key"])
        elif group == "base":
            name = r["name"] or f"Item #{r['item_id']}"
        elif group == "suffix":
            name = r["suffix"]
        else:
            name = categories.NAMES.get(r["id"]) or f"Category {r['id']}"
        out.append({
            "id": r["id"], "name": name, "item_id": r["item_id"] if group in ("item", "base") else None,
            "variant_id": r["id"] if group == "item" else None,
            "icon": r["icon"] if group in ("item", "base") else None,
            "quality": r["quality"] if group in ("item", "base") else None,
            "items": r["items"], "variants": r["variants"],
            "units_day": round(r["units_day"] or 0, 2), "gold_day": round(r["gold_day"] or 0),
            "sold7": r["sold7"] or 0, "avg_price": round(r["value7"] / r["sold7"]) if r["sold7"] else None,
            "listed": r["listed"], "min_price": r["min_price"] if group in ("item", "base") else None,
            "normal": r["normal"] if group == "item" else None, "proven": bool(r["proven"]),
            "ended": r["ended"], "sold_share": round(r["sold_auctions"] / r["ended"], 3) if r["ended"] else None,
            "hours_to_sell": round(r["hours"] / r["timed"], 1) if r["timed"] else None,
        })
    return out


# Experiment E1 (playbook): commodities with a few cheap units under the price wall where most supply sits
FLIP_CLASSES = (0, 5, 6, 7)  # consumables, reagents, projectiles, trade goods: bought and posted by the stack
FLIP_WALL = 0.20     # the wall: the price at which the units listed up to it reach 20% of all units
FLIP_EDGE = 0.95 / 1.12  # buy at most at wall × 0.95 ÷ 1.12: room for undercutting, the cut and 12% profit
FLIP_TAIL = 0.15     # ...and only when those cheap units are under 15% of all units
FLIP_MIN_UNITS, FLIP_MIN_AUCTIONS = 300, 20


def gap_flips(conn, source_id: int, *, cut: float, limit: int = 100) -> list[dict]:
    """Experiment E1's shopping list: per commodity with enough supply, the units under the buy line,
    what they cost, the post price (1c under the cheapest one left, never above the wall) and the
    profit after the auction house's cut, best first. For the addon's sell plan: `cap`, the most to
    post at (the wall − 1c; the addon goes 1c under the live cheapest when that's lower), and
    `floor`, the least: break-even on the average cost after the cut, as the playbook's "never post
    below cost ÷ (1 − cut)". Not the buy line: most units cost far less, and when the next seller sits
    just above the buy line, break-even at it would be over the post price and the addon wouldn't post."""
    listings: dict = {}
    for vid, price, qty in conn.execute(
            f"SELECT a.variant_id, a.unit_price, a.quantity FROM auctions a JOIN variants v ON v.id = a.variant_id "
            f"JOIN items i ON i.id = v.item_id WHERE a.source_id = ? AND a.unit_price > 0 AND v.pet_species = 0 "
            f"AND {categories.CLASS_SQL} IN ({', '.join(map(str, FLIP_CLASSES))})", (source_id,)):
        listings.setdefault(vid, []).append((price, qty))
    plans = []
    for vid, found in listings.items():
        if len(found) < FLIP_MIN_AUCTIONS:
            continue
        levels = stats.collapse(found)
        total = sum(q for _, q, _ in levels)
        if total < FLIP_MIN_UNITS:
            continue
        wall = stats.weighted_percentile(levels, total, FLIP_WALL)
        buy_at = wall * FLIP_EDGE
        under = [(p, q) for p, q, _ in levels if p <= buy_at]
        units = sum(q for _, q in under)
        rest = next((p for p, _, _ in levels if p > buy_at), None)
        if not units or units > FLIP_TAIL * total or rest is None:
            continue
        cost = sum(p * q for p, q in under)
        post = min(rest, wall) - 1
        profit = post * (1 - cut) * units - cost
        if profit <= 0:
            continue
        cap = wall - 1
        plans.append({"variant_id": vid, "wall": wall, "buy_at": int(buy_at), "units": units, "cost": cost,
                      "post": post, "cap": cap, "floor": min(cap, math.ceil(cost / units / (1 - cut) - 1e-6)),
                      "profit": round(profit), "margin": round(profit / cost, 3), "listed": total,
                      "auctions": len(found)})
    plans.sort(key=lambda p: -p["profit"])
    plans = plans[:limit]
    if plans:
        marks = ", ".join("?" * len(plans))
        info = {r["variant_id"]: r for r in conn.execute(
            f"SELECT c.variant_id, c.item_id, c.sold_day, c.sold7, c.sale_price, i.name, i.icon, i.quality, "
            f"v.bonus_key FROM current c JOIN variants v ON v.id = c.variant_id LEFT JOIN items i ON i.id = c.item_id "
            f"WHERE c.source_id = ? AND c.variant_id IN ({marks})", [source_id, *[p["variant_id"] for p in plans]])}
        for p in plans:
            r = info.get(p["variant_id"])
            p.update(item_id=r["item_id"] if r else None,
                     name=analyze.display_name(r["name"], r["item_id"], bonus_key=r["bonus_key"]) if r else "?",
                     icon=r["icon"] if r else None, quality=r["quality"] if r else None,
                     sold_day=r["sold_day"] if r else None, sale_price=r["sale_price"] if r else None)
    return plans


def _class_filter(class_id: int | None, table: str = "x") -> tuple[str, list]:
    """A filter on a table with variant_id (as `table`) to one category, or nothing."""
    if class_id is None:
        return "", []
    return (f" AND {table}.variant_id IN (SELECT v.id FROM variants v JOIN items i ON i.id = v.item_id "
            f"WHERE {categories.condition(class_id)})"), []


def hours(conn, source_id: int, *, class_id: int | None = None) -> dict:
    """By UTC hour of day: estimated units and gold sold an hour (averaged over the hours watched),
    and for auctions listed in that hour, the share of the ended ones that sold, all of them and
    those priced at 0.9–1.1x the regular price ("fair")."""
    snap_hour = "((taken_at - 1800) / 3600) % 24"  # snapshots come at :32: their sales are about the hour before
    watched = dict(conn.execute(
        f"SELECT {snap_hour} AS h, COUNT(*) FROM snapshots WHERE source_id = ? AND sales_gap IS NOT NULL GROUP BY h",
        (source_id,)).fetchall())
    extra, _ = _class_filter(class_id)
    joins, organic = sales.organic("x")  # buy-outs left out, as in sold per day
    sold = {h: (units, value) for h, units, value in conn.execute(
        f"SELECT {snap_hour.replace('taken_at', 'x.taken_at')} AS h, SUM(x.quantity), SUM(x.value) FROM sales x{joins} "
        f"WHERE x.source_id = ?{extra} AND {organic} GROUP BY h", (source_id,))}
    listing: dict = {}
    where, params = "source_id = ?", [source_id]
    if class_id is not None:
        where += " AND class_id = ?"
        params.append(categories.ah_class(class_id))
    for hour, bucket, ended, bought, spent, timed in conn.execute(
            f"SELECT hour, bucket, SUM(ended), SUM(sold), SUM(hours), SUM(timed) FROM listing_hours WHERE {where} "
            "GROUP BY hour, bucket", params):
        for scope in ("all", "fair") if bucket in FAIR else ("all",):
            counts = listing.setdefault((hour, scope), [0, 0, 0, 0])
            counts[0] += ended
            counts[1] += bought
            counts[2] += spent
            counts[3] += timed
    out = []
    for hour in range(24):
        units, value = sold.get(hour, (0, 0))
        n = watched.get(hour, 0)
        row = {"hour": hour, "watched": n, "units": round(units / n, 1) if n else None,
               "gold": round(value / n) if n else None}
        for scope in ("all", "fair"):
            ended, bought, spent, timed = listing.get((hour, scope), (0, 0, 0, 0))
            row[f"{scope}_ended"] = ended
            row[f"{scope}_share"] = round(bought / ended, 3) if ended else None
            row[f"{scope}_hours"] = round(spent / timed, 1) if timed else None
        out.append(row)
    return {"hours": out, "watched_hours": sum(watched.values())}


def sellthrough(conn, source_id: int, *, variant_id: int | None = None, class_id: int | None = None) -> dict:
    """Per price level (price ÷ regular price): ended auctions, the share bought, and the average
    hours those took. For one item (variant), one category, or the whole house."""
    where, params = "source_id = ?", [source_id]
    if variant_id is not None:
        where += " AND variant_id = ?"
        params.append(variant_id)
    elif class_id is not None:
        extra, _ = _class_filter(class_id, "outcomes")
        where += extra
    rows = {bucket: (ended, bought, spent, timed) for bucket, ended, bought, spent, timed in conn.execute(
        f"SELECT bucket, SUM(ended), SUM(sold), SUM(hours), SUM(timed) FROM outcomes WHERE {where} GROUP BY bucket",
        params)}
    days = conn.execute(f"SELECT COUNT(DISTINCT day) FROM outcomes WHERE {where}", params).fetchone()[0]
    out = []
    for bucket, label in enumerate(bucket_labels()):
        ended, bought, spent, timed = rows.get(bucket, (0, 0, 0, 0))
        out.append({"bucket": bucket, "label": label, "ended": ended, "sold": bought,
                    "share": round(bought / ended, 3) if ended else None,
                    "hours": round(spent / timed, 1) if timed else None})
    return {"buckets": out, "ended": sum(r["ended"] for r in out), "days": days}
