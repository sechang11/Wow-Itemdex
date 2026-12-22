"""The Lab: market statistics for trying out trading strategies (the website's Best sellers and Lab pages).

  top          best sellers by units or gold a day, by price or by sell chance, per item, base item,
               random suffix or category; of everything, one category, one kind of gear, or only the
               gear with a random suffix (any, or one)
  sellers      how many items sell how well (or how much), and the best and worst of them
  hours        when things sell (by hour of day), and whether the hour an auction is listed matters
  sellthrough  what share of the auctions at each price level (against the regular price) sold,
               and how many hours those took
  gap_flips    experiment E1's shopping list: cheap units under a commodity's price wall

Sales are the estimates of sales.py over the last week; outcomes are the auctions that ended over
sales.OUTCOME_DAYS. Hours are UTC; the website shows them in the viewer's time.
"""
from __future__ import annotations

import math

from . import analyze, buying, categories, sales, stats, suffixes

GROUPS = ("item", "base", "suffix", "class")
ORDERS = ("units", "gold", "price", "chance")  # what top ranks by
FAIR = (2, 3)  # price buckets from 0.9x to 1.1x the regular price: the auctions priced to sell normally


def bucket_labels() -> list[str]:
    """'under 0.8×', '0.8–0.9×', ..., '2× and over', one per sales.PRICE_EDGES bucket."""
    edges = sales.PRICE_EDGES
    fmt = lambda x: f"{x:g}"  # noqa: E731
    return ([f"under {fmt(edges[0])}×"] + [f"{fmt(a)}–{fmt(b)}×" for a, b in zip(edges, edges[1:])]
            + [f"{fmt(edges[-1])}× and over"])


def _ended(source_id: int) -> tuple[str, list]:
    """Per variant, how its auctions ended over the outcome window, and the fairly priced ones (a
    subquery and its params)."""
    fair = f"CASE WHEN bucket IN ({', '.join(map(str, FAIR))}) THEN"
    return ("(SELECT variant_id, SUM(ended) AS ended, SUM(sold) AS sold_auctions, SUM(hours) AS hours, "
            f"SUM(timed) AS timed, SUM({fair} ended ELSE 0 END) AS fair_ended, SUM({fair} sold ELSE 0 END) AS fair_sold "
            "FROM outcomes WHERE source_id = ? GROUP BY variant_id)", [source_id])


def top(conn, source_id: int, *, group: str = "item", by: str = "units", limit: int = 50,
        class_id: int | None = None, suffix: str | None = None, kind: str | None = None) -> list[dict]:
    """Best sellers on one house: of everything, one category (`class_id`), one kind of gear (`kind`, of
    buying.GEAR_KINDS), and of gear with a random suffix, any ("*") or one by name ("of the Eagle").
    By what sold, not what is listed: everything sold this week counts, sold out now or not (sold_week),
    and `listed` is what is up now, 0 for what sold out.
    Units and gold are per day over the week's estimated sales; `sold_share` is the share of ended
    auctions that were bought, `chance` the same of those priced fairly (0.9 to 1.1 times the regular
    price; None under MIN_ENDED). `by`: units or gold a day; "price", what one sells for (with
    sales.MIN_SALES sold or more this week); "chance"."""
    if group not in GROUPS:
        raise ValueError(f"group must be one of {', '.join(GROUPS)}")
    if by not in ORDERS:
        raise ValueError(f"by must be one of {', '.join(ORDERS)}")
    if kind is not None and kind not in dict(buying.GEAR_KINDS):
        raise ValueError(f"kind must be one of {', '.join(k for k, _ in buying.GEAR_KINDS)}")
    ended, params = _ended(source_id)
    key, label = {
        "item": ("s.variant_id", "s.variant_id"),
        "base": ("s.item_id", "s.item_id"),
        "suffix": ("v.suffix", "v.suffix"),
        "class": (categories.CLASS_SQL, categories.CLASS_SQL),
    }[group]
    where = ["s.source_id = ?", "s.sold_day > 0"]
    if group == "suffix":
        where.append("v.suffix IS NOT NULL")
    if group == "class":
        where.append("i.class_id IS NOT NULL")
    if class_id is not None:
        where.append(categories.condition(class_id))
    more: list = []
    if suffix == "*":
        where.append("v.suffix IS NOT NULL")
    elif suffix:
        where.append("v.suffix = ?")
        more.append(suffix)
    if kind is not None:
        conn.create_function("gear_kind", 3, buying.gear_kind)
        where.append("gear_kind(i.class_id, i.subclass_id, i.inventory_type) = ?")
        more.append(kind)
    order, having = {
        "units": ("units_day", ""), "gold": ("gold_day", ""),
        "price": ("SUM(COALESCE(s.sale_price, 0) * s.sold7) * 1.0 / SUM(s.sold7)", f"HAVING SUM(s.sold7) >= {sales.MIN_SALES}"),
        "chance": ("SUM(o.fair_sold) * 1.0 / SUM(o.fair_ended)", f"HAVING SUM(o.fair_ended) >= {MIN_ENDED}")}[by]
    rows = conn.execute(f"""
        SELECT {label} AS id, MIN(s.item_id) AS item_id, MIN(v.bonus_key) AS bonus_key, MIN(v.pet_species) AS pet,
               MIN(i.name) AS name, MIN(i.quality) AS quality, MIN(i.icon) AS icon, MIN(v.suffix) AS suffix,
               MIN(i.subclass_name) AS subclass_name, MIN(i.inventory_type) AS inventory_type,
               MIN(i.required_level) AS required_level, SUM(COALESCE(o.fair_ended, 0)) AS fair_ended,
               SUM(COALESCE(o.fair_sold, 0)) AS fair_sold,
               COUNT(DISTINCT s.item_id) AS items, COUNT(*) AS variants,
               SUM(s.sold_day) AS units_day, SUM(s.sold_day * COALESCE(s.sale_price, 0)) AS gold_day,
               SUM(s.sold7) AS sold7, SUM(COALESCE(s.sale_price, 0) * s.sold7) AS value7,
               COALESCE(SUM(c.quantity), 0) AS listed, MIN(c.min_price) AS min_price, MIN(c.normal) AS normal,
               COALESCE(MAX(c.proven), 0) AS proven,
               SUM(COALESCE(o.ended, 0)) AS ended, SUM(COALESCE(o.sold_auctions, 0)) AS sold_auctions,
               SUM(COALESCE(o.hours, 0)) AS hours, SUM(COALESCE(o.timed, 0)) AS timed
        FROM sold_week s
        JOIN variants v ON v.id = s.variant_id
        LEFT JOIN current c ON c.source_id = s.source_id AND c.variant_id = s.variant_id
        LEFT JOIN items i ON i.id = s.item_id AND i.name IS NOT NULL
        LEFT JOIN {ended} o ON o.variant_id = s.variant_id
        WHERE {' AND '.join(where)}
        GROUP BY {key} {having} ORDER BY {order} DESC, units_day DESC LIMIT ?""",
        [*params, source_id, *more, max(1, min(int(limit), 200))])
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
            "subclass_name": r["subclass_name"] if group in ("item", "base") else None,
            "inventory_type": r["inventory_type"] if group in ("item", "base") else None,
            "required_level": r["required_level"] if group in ("item", "base") else None,
            # what a random suffix adds, by its name: every size of one adds the same stats
            "stats": suffixes.stats_of(r["bonus_key"]) if group == "suffix" else None,
            "items": r["items"], "variants": r["variants"],
            "units_day": round(r["units_day"] or 0, 2), "gold_day": round(r["gold_day"] or 0),
            "sold7": r["sold7"] or 0, "avg_price": round(r["value7"] / r["sold7"]) if r["sold7"] else None,
            "listed": r["listed"], "min_price": r["min_price"] if group in ("item", "base") else None,
            "normal": r["normal"] if group == "item" else None, "proven": bool(r["proven"]),
            "ended": r["ended"], "sold_share": round(r["sold_auctions"] / r["ended"], 3) if r["ended"] else None,
            "fair_ended": r["fair_ended"],
            "chance": round(r["fair_sold"] / r["fair_ended"], 3) if r["fair_ended"] >= MIN_ENDED else None,
            "hours_to_sell": round(r["hours"] / r["timed"], 1) if r["timed"] else None,
        })
    return out


MIN_ENDED = 10      # fairly priced auctions an item needs to have ended before its sell chance says much
SLOW_AUCTIONS = 10  # auctions an item needs up now to count among the slowest sellers (one or two say little)
# How many sold a day, for the units chart: (under, label). Wide steps, as it runs from none to tens of thousands.
UNIT_BINS = [(1e-9, "none"), (1, "under 1"), (10, "1–10"), (100, "10–100"), (1_000, "100–1k"), (10_000, "1k–10k"),
             (math.inf, "10k+")]


def _likely(sold: int, ended: int, z: float = 1.28) -> tuple[float, float]:
    """The range the real share probably lies in (80%: a Wilson interval), from `sold` of `ended`: 40 of
    40 says more than 3 of 3, so ranking by its low end (or the high end, for the worst) puts it first."""
    p = sold / ended
    spread = z * math.sqrt(p * (1 - p) / ended + z * z / (4 * ended * ended))
    middle = p + z * z / (2 * ended)
    scale = 1 + z * z / ended
    return (middle - spread) / scale, (middle + spread) / scale


def sellers(conn, source_id: int, *, class_id: int | None = None, by: str = "chance", limit: int = 20) -> dict:
    """Which items sell and which don't on one house: how many sell how well (`bins`, for the chart),
    and the `best` and `worst` of them.

    by "chance"  of an item's auctions that ended while fairly priced (0.9 to 1.1 times its regular
                 price) over the last two weeks, the share that were bought; items with MIN_ENDED or
                 more. Ranked by how sure the share is: `at_least` and `at_most` are the ends of the
                 range it probably lies in (_likely), the best by the low end, the worst by the high.
    by "units"   how many sold a day over the last week (estimated), of the items listed now. The worst
                 are those with SLOW_AUCTIONS auctions or more whose stock would take the longest to
                 sell at that rate."""
    if by not in ("chance", "units"):
        raise ValueError("by must be chance or units")
    category = f" AND {categories.condition(class_id)}" if class_id is not None else ""
    columns = ("v.id AS variant_id, v.item_id, v.bonus_key, i.name, i.icon, i.quality, i.class_name, i.subclass_name, "
               "COALESCE(o.ended, 0) AS ended, COALESCE(o.sold, 0) AS sold, w.sold_day, c.quantity, c.auctions, "
               "w.sale_price, c.normal")
    # what sold this week, listed now or not (sold_week): a sure seller that sold out still has its numbers
    week = f"LEFT JOIN sold_week w ON w.source_id = {int(source_id)} AND w.variant_id = v.id"
    ended = (f"(SELECT variant_id, SUM(ended) AS ended, SUM(sold) AS sold FROM outcomes WHERE source_id = ? "
             f"AND bucket IN ({', '.join(map(str, FAIR))}) GROUP BY variant_id)")
    if by == "chance":
        source = (f"{ended} o JOIN variants v ON v.id = o.variant_id JOIN items i ON i.id = v.item_id {week} "
                  f"LEFT JOIN current c ON c.source_id = ? AND c.variant_id = v.id WHERE o.ended >= {MIN_ENDED} ")
    else:
        source = (f"current c JOIN variants v ON v.id = c.variant_id JOIN items i ON i.id = v.item_id {week} "
                  f"LEFT JOIN {ended} o ON o.variant_id = v.id WHERE c.source_id = ? ")
    found = []
    for r in conn.execute(f"SELECT {columns} FROM {source} AND v.pet_species = 0 AND i.name IS NOT NULL{category}",
                          (source_id, source_id)):
        units, listed = r["sold_day"] or 0.0, r["quantity"] or 0
        found.append({
            "variant_id": r["variant_id"], "item_id": r["item_id"],
            "name": analyze.display_name(r["name"], r["item_id"], bonus_key=r["bonus_key"]), "icon": r["icon"],
            "quality": r["quality"], "class_name": r["class_name"], "subclass_name": r["subclass_name"],
            "ended": r["ended"], "sold": round(r["sold"]), "share": round(r["sold"] / r["ended"], 3) if r["ended"] else None,
            "units_day": round(units, 2), "listed": listed, "auctions": r["auctions"] or 0,
            "days": round(listed / units, 1) if units else None,  # to sell what's listed now, at that rate
            "price": r["sale_price"] or r["normal"]})
    if by == "chance":
        values = sorted(r["share"] for r in found)
        bins = [{"label": f"{n * 10}–{n * 10 + 10}%", "items": 0} for n in range(10)]
        for r in found:
            bins[min(9, int(r["share"] * 10))]["items"] += 1
        for r in found:  # as sure as its record makes it: it sells at least this often, and at most that
            r["at_least"], r["at_most"] = _likely(r["share"] * r["ended"], r["ended"])  # sold may be a part of a stack
        best = sorted(found, key=lambda r: (-r["at_least"], -r["share"] * r["ended"]))
        worst = sorted(found, key=lambda r: (r["at_most"], -r["ended"]))
        for r in best[:limit] + worst[:limit]:
            r["at_least"], r["at_most"] = round(r["at_least"], 3), round(r["at_most"], 3)
    else:
        values = sorted(r["units_day"] for r in found)
        bins = [{"label": label, "items": 0} for _, label in UNIT_BINS]
        for r in found:
            bins[next(n for n, (top, _) in enumerate(UNIT_BINS) if r["units_day"] < top)]["items"] += 1
        best = sorted(found, key=lambda r: -r["units_day"])
        stuck = [r for r in found if r["auctions"] >= SLOW_AUCTIONS]
        worst = sorted(stuck, key=lambda r: (-(math.inf if r["days"] is None else r["days"]), -r["listed"]))
    watched = conn.execute("SELECT COALESCE(SUM(sales_gap), 0) FROM snapshots WHERE source_id = ? AND taken_at > "
                           "(SELECT MAX(taken_at) FROM snapshots WHERE source_id = ?) - ?",
                           (source_id, source_id, sales.WINDOW_DAYS * 86400)).fetchone()[0]
    return {"by": by, "items": len(found), "median": values[len(values) // 2] if values else None, "bins": bins,
            "best": best[:limit], "worst": worst[:limit], "min_ended": MIN_ENDED, "slow_auctions": SLOW_AUCTIONS,
            "watched_days": round(watched / 86400, 1)}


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
    those priced at 0.9–1.1x the regular price ("fair").

    Those shares count what ended on `listed_days` whole UTC days. What sells ends sooner than what
    doesn't, so of the auctions listed over the last hours mostly the sold ones have ended: counted up
    to now, the hours before you look always seem the best ones to list in (on 2026-12-22 at 14:22 UTC,
    47% against 41%). Over whole days every hour's failures come in too, the day before's for the
    day's. The first two days are out: auctions from before tracking began, whose hour nobody knows,
    were still running out. With no such day yet, everything counts (`listed_days` 0)."""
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
    first, last = conn.execute("SELECT MIN(day), MAX(day) FROM listing_hours WHERE source_id = ?", (source_id,)).fetchone()
    listed_days = max(0, (last - first) // 86400 - 2) if first is not None else 0
    if listed_days:
        where += " AND day >= ? AND day < ?"
        params += [first + 2 * 86400, last]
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
    return {"hours": out, "watched_hours": sum(watched.values()), "listed_days": listed_days}


PRICE_ITEMS = 40   # how many of a category's best sellers say whether its prices change over the day
PRICE_LEAST = 10   # ...and how many prices an hour needs
PRICE_CLASSES = (0, 7, 4, 2)  # the categories compared: consumables, trade goods, armor, weapons


def price_hours(conn, source_id: int, class_id: int | None = None) -> dict | None:
    """Do prices change over the day? Each hourly market price of the best sellers (by gold a day; of
    one category, or all) over the last week, against the middle of the same item's prices within 12
    hours either way, so neither a dear item nor a price that's climbing counts as an hour's doing.
    {"hours": per UTC hour the middle half's average of those ratios, over three hours, "high", "low":
    the dearest and the cheapest hour, "swing": how much dearer (0.11: 11%), "items"}, or None until
    every hour of the day has PRICE_LEAST prices."""
    category = f" AND {categories.condition(class_id)}" if class_id is not None else ""
    found: list = [[] for _ in range(24)]
    items = 0
    for (vid,) in conn.execute(
            f"SELECT s.variant_id FROM sold_week s JOIN items i ON i.id = s.item_id WHERE s.source_id = ?{category} "
            f"ORDER BY s.sold_day * COALESCE(s.sale_price, 0) DESC LIMIT {PRICE_ITEMS}", (source_id,)).fetchall():
        prices = conn.execute(
            "SELECT taken_at, market FROM stats WHERE source_id = ? AND variant_id = ? AND market > 0 AND taken_at > "
            "(SELECT last_taken_at FROM sources WHERE id = ?) - ? ORDER BY taken_at",
            (source_id, vid, source_id, 7 * 86400)).fetchall()
        a = b = used = 0
        for taken_at, market in prices:
            while prices[a][0] < taken_at - 12 * 3600:
                a += 1
            while b < len(prices) and prices[b][0] <= taken_at + 12 * 3600:
                b += 1
            if b - a >= 18:  # most of a day around it: not at either end of what's known
                around = sorted(p for _, p in prices[a:b])
                found[(taken_at - 1800) // 3600 % 24].append(market / around[len(around) // 2])
                used = 1
        items += used
    if any(len(x) < PRICE_LEAST for x in found):
        return None

    def middle(values: list) -> float:
        values = sorted(values)[len(values) // 4:len(values) - len(values) // 4]
        return sum(values) / len(values)

    each = [middle(x) for x in found]
    even = [(each[h - 1] + each[h] + each[(h + 1) % 24]) / 3 for h in range(24)]
    high, low = max(range(24), key=even.__getitem__), min(range(24), key=even.__getitem__)
    return {"hours": [round(x, 4) for x in even], "high": high, "low": low, "swing": round(even[high] / even[low] - 1, 4),
            "items": items}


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
        out.append({"bucket": bucket, "label": label, "ended": ended, "sold": round(bought),
                    "share": round(bought / ended, 3) if ended else None,
                    "hours": round(spent / timed, 1) if timed else None})
    return {"buckets": out, "ended": sum(r["ended"] for r in out), "days": days}
