"""Regular prices, the `current` table, deal queries and history compaction.

Three signals:
  history  the cheapest listing is `sigma` deviations below the item's regular price
           (median of its hourly market price over the last `baseline_days`), and at
           least `discount` cheaper. Needs `min_samples` snapshots of history first, and a
           proven regular price: a market behind it (several listings at a time), or sales
           near it. A lone seller's asking price that nobody pays proves nothing.
  levels   a green without such a price, at least `discount` under what the same suffix a level
           down and a level up says it's worth, and under its own average (levels.careful).
  gap      the cheapest listing is far below the rest of the current listings. Only for items
           too new to have a regular price, so new items and fresh installs get results too, and
           not for greens with levels around them: one in five of those was a real bargain when
           the levels didn't agree.
Each deal also says which of three ways it's cheap (levels.ways): the more, the surer.
Both directions: "low" finds underpriced listings (buy), "high" finds items whose
cheapest listing is far above normal (supply dried up: a good time to sell).
"""
from __future__ import annotations

import itertools
import math
import time
from operator import itemgetter

from . import categories, db, levels, sales, stats, suffixes

AH_CUT = 0.05  # the auction house keeps 5% of a sale...
NEUTRAL_CUT = 0.15  # ...or 15% at a neutral (Blackwater) house
DEEP_MARKET = 3  # listings at a time (median over the window) that make a regular price a market's...
PROVEN_SALE = 0.75  # ...or else sales typically at this share of it or more, over the week
# Bump when the deal rules change: the collector then redoes `current` from the stored snapshot
# at startup (rebuild_current), instead of waiting up to an hour for Blizzard's next one.
CURRENT_RULES = "6"  # 3: the typical sale price is the median, not the average; 4: sold_week, sold out or not; 5: its
                     # normal; 6: the levels around a green, and the others for sale


def ah_cut(faction: str | None) -> float:
    return NEUTRAL_CUT if faction == "blackwater" else AH_CUT


def compute_baselines(conn, source_id: int, start: int, end: int, min_samples: int, wanted: set,
                      seen: dict | None = None) -> dict:
    """Stream one source's hourly market prices (ordered by variant) into robust baselines:
    {variant_id: (center, spread, samples, depth)}, depth being the median number of auctions
    listed at a time. `seen`, if given, gets how many hourly snapshots each wanted variant had."""
    out = {}
    current, prices, depths = None, [], []
    rows = conn.execute(
        "SELECT variant_id, market, auctions FROM stats "
        "WHERE source_id = ? AND taken_at >= ? AND taken_at < ? ORDER BY variant_id",
        (source_id, start, end))

    def close():
        if current in wanted:
            if seen is not None:
                seen[current] = len(prices)
            base = stats.robust_baseline(prices) if len(prices) >= min_samples else None
            if base:
                out[current] = (*base, stats.median(sorted(depths)))

    for vid, market, auctions in rows:
        if vid != current:
            close()
            current, prices, depths = vid, [], []
        prices.append(market)
        depths.append(auctions)
    close()
    return out


def sales_by_variant(conn, source_id: int, taken_at: int) -> tuple[dict, float]:
    """({variant_id: (units, copper, typical price)} estimated sold over the last week, days of that
    watched). Watched time is what the estimates cover: each snapshot records the gap its sales were
    estimated over, so hours before sales tracking began, or a collector that was down for days,
    don't water the rate down, and a quiet hour with nothing sold still counts.
    The typical price is the median: what the middle unit sold for, each hour's sales at that hour's
    own median. Not the average: a listing at a crazy price that's taken down can look like a sale,
    and one of those drags an average of a few sales anywhere. A dagger listed at 5s to 11s once
    showed an average sale of 6g from five sales, one of them a 30g listing that disappeared."""
    start = taken_at - sales.WINDOW_DAYS * 86400
    watched = conn.execute(
        "SELECT COALESCE(SUM(sales_gap), 0) FROM snapshots WHERE source_id = ? AND taken_at > ? AND taken_at <= ?",
        (source_id, start, taken_at)).fetchone()[0]
    if not watched:
        return {}, 0.0
    joins, organic = sales.organic("s")  # buy-outs (a reset's sweep) aren't ordinary demand
    sold: dict = {}
    rows = conn.execute(  # the table is stored in this order: no sorting
        f"SELECT s.variant_id, s.quantity, s.value, s.price FROM sales s{joins} "
        f"WHERE s.source_id = ? AND s.taken_at > ? AND s.taken_at <= ? AND {organic} ORDER BY s.variant_id",
        (source_id, start, taken_at))
    for vid, found in itertools.groupby(rows, key=itemgetter(0)):
        hours, units, value = [], 0, 0
        for _, n, cost, price in found:
            if n > 0:
                hours.append((cost / n if price is None else price, n, 1))
                units, value = units + n, value + cost
        if units:
            sold[vid] = (units, value, stats.weighted_percentile(sorted(hours), units, 0.5))
    return sold, watched / 86400


def refresh_current(conn, source_id: int, taken_at: int, summaries: dict, settings) -> int:
    """summaries: {variant_id: (item_id, stats.Summary)} for the snapshot just stored."""
    start = taken_at - settings.baseline_days * 86400
    seen: dict = {}  # earlier hourly snapshots listing each variant; +1 for this one
    sold, days = sales_by_variant(conn, source_id, taken_at)
    known = set(summaries) | set(sold)
    baselines = compute_baselines(conn, source_id, start, taken_at, settings.min_samples, known, seen)
    usual: dict = {}  # {variant: (regular price or None, is it proven)}, for what's listed or sold this week
    for vid in known:
        units, _, typical = sold.get(vid, (0, 0, None))
        base = baselines.get(vid)
        normal = max(1, round(math.exp(base[0]))) if base else None
        usual[vid] = normal, bool(base) and (base[3] >= DEEP_MARKET or bool(units and typical >= PROVEN_SALE * normal))
    worth = {vid: value for vid, (normal, proven) in usual.items()
             if (value := levels.trusted(normal, proven, sold[vid][2] if vid in sold else None, sold[vid][0] if vid in sold else 0))}
    around = levels.around(conn, worth, summaries.keys())
    rows, flagged = [], []
    for vid, (item_id, s) in summaries.items():
        units, _, typical = sold.get(vid, (0, 0, None))
        watched = days >= 1 / 24  # sales need two snapshots an hour or more apart
        sales_cols = (units if watched else None, round(units / days, 2) if watched else None,
                      round(typical) if units else None)
        spread = z = discount = None
        samples = 0
        normal, proven = usual[vid]
        if normal:
            center, spread, samples, _ = baselines[vid]
            z = stats.deviations(s.min_price, center, spread)
            discount = 1.0 - s.min_price / normal
        gap = 1.0 - s.min_price / s.gap_ref if s.gap_ref else None
        below_id, below, above_id, above = around.get(vid, (None, None, None, None))
        level_ref = None if proven else levels.careful(normal, typical if units else None, below, above)
        cut, signal = deal_cutoff(normal, spread, proven, s.gap_ref, settings, level_ref)
        rows.append((source_id, vid, item_id, taken_at, s.min_price, s.market, s.quantity, s.auctions,
                     normal, spread, samples, z, discount, s.gap_ref, gap, seen.get(vid, 0) + 1)
                    + sales_cols + (int(proven), cut, signal, below_id, below, above_id, above, levels.others(s), level_ref))
        if cut is not None and s.min_price <= cut:
            deal_qty = sum(q for p, q, _ in s.levels if p <= cut)
            flagged.append((source_id, vid, taken_at, s.min_price, level_ref if signal == "levels" else normal, s.gap_ref, z,
                            discount, gap, deal_qty))
    columns = ("source_id, variant_id, item_id, taken_at, min_price, market, quantity, auctions, normal, spread, samples, z, "
               "discount, gap_ref, gap, seen, sold7, sold_day, sale_price, proven, cut, signal, below_id, below, above_id, "
               "above, others, level_ref")
    with conn:
        conn.execute("DELETE FROM current WHERE source_id = ?", (source_id,))
        conn.executemany(f"INSERT INTO current ({columns}) VALUES ({', '.join('?' * len(columns.split(',')))})", rows)
        conn.executemany("INSERT OR REPLACE INTO deal_log VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", flagged)
        # everything that sold this week, listed now or not, for the best sellers
        conn.execute("DELETE FROM sold_week WHERE source_id = ?", (source_id,))
        if days >= 1 / 24:
            conn.executemany(
                "INSERT INTO sold_week (source_id, variant_id, item_id, taken_at, sold7, sold_day, sale_price, normal) "
                "SELECT ?, id, item_id, ?, ?, ?, ?, ? FROM variants WHERE id = ?",
                [(source_id, taken_at, units, round(units / days, 2), round(typical) if typical else None,
                  usual[vid][0], vid) for vid, (units, _, typical) in sold.items()])
    return len(flagged)


def deal_cutoff(normal, spread, proven: bool, gap_ref, settings, level_ref=None) -> tuple[float | None, str | None]:
    """(the price at or under which a listing is a deal, the signal) with the default thresholds,
    or (None, None). An item with a regular price needs it proven, or `level_ref`, what the levels around
    a green say to count on; the gap signal is for items too new to have either."""
    if proven:
        if normal >= settings.min_value:
            return stats.cutoff_price(normal, spread, settings.deal_sigma, settings.deal_discount), "history"
        return None, None
    if level_ref is not None:
        return (level_ref * (1 - settings.deal_discount), "levels") if level_ref >= settings.min_value else (None, None)
    if normal is None and gap_ref and gap_ref >= settings.min_value:
        return gap_ref * (1 - settings.gap_discount), "gap"
    return None, None


def rebuild_current(conn, settings, log=print) -> None:
    """Redo `current` (and that snapshot's deal log) from each house's stored latest snapshot
    when the deal rules have changed since it was made (CURRENT_RULES)."""
    if db.meta_get(conn, "current_rules") == CURRENT_RULES:
        return
    for source_id, taken_at in conn.execute(
            "SELECT id, last_taken_at FROM sources WHERE last_taken_at IS NOT NULL").fetchall():
        listings, item_of = {}, {}
        for vid, item_id, qty, price in conn.execute(
                "SELECT variant_id, item_id, quantity, unit_price FROM auctions "
                "WHERE source_id = ? AND unit_price > 0 AND quantity > 0", (source_id,)):
            listings.setdefault(vid, []).append((price, qty))
            item_of[vid] = item_id
        summaries = {vid: (item_of[vid], stats.summarize(found)) for vid, found in listings.items()}
        with conn:
            conn.execute("DELETE FROM deal_log WHERE source_id = ? AND taken_at = ?", (source_id, taken_at))
        flagged = refresh_current(conn, source_id, taken_at, summaries, settings)
        log(f"  deal rules changed: re-checked {len(summaries):,} items on house {source_id}, {flagged} flagged")
    db.meta_set(conn, "current_rules", CURRENT_RULES)


def compact(conn, settings, now: int | None = None) -> int:
    """Roll hourly stats older than the retention window into one row per UTC day, and drop
    estimated sales older than the week they're averaged over, and auction outcomes older than
    sales.OUTCOME_DAYS.
    (retention.prune deletes the daily rows and the deal log once they're 29 days old.)"""
    now = int(now or time.time())
    cutoff = ((now - settings.hourly_retention_days * 86400) // 86400) * 86400
    with conn:
        conn.execute("DELETE FROM sales WHERE taken_at < ?", (now - sales.KEEP_DAYS * 86400,))
        outcomes_from = (now - sales.OUTCOME_DAYS * 86400) // 86400 * 86400
        conn.execute("DELETE FROM outcomes WHERE day < ?", (outcomes_from,))
        conn.execute("DELETE FROM listing_hours WHERE day < ?", (outcomes_from,))
        conn.execute("""
            INSERT OR REPLACE INTO daily (source_id, variant_id, day, min_price, market, median, quantity, samples)
            SELECT source_id, variant_id, (taken_at / 86400) * 86400, MIN(min_price),
                   CAST(AVG(market) AS INTEGER), CAST(AVG(median) AS INTEGER), CAST(AVG(quantity) AS INTEGER), COUNT(*)
            FROM stats WHERE taken_at < ? GROUP BY source_id, variant_id, taken_at / 86400""", (cutoff,))
        removed = conn.execute("DELETE FROM stats WHERE taken_at < ?", (cutoff,)).rowcount
    return removed


# --- deal queries ------------------------------------------------------------------------

DEAL_SQL = """
SELECT c.*, v.bonus_key, v.pet_species, s.name AS source_name, s.faction AS source_faction,
       i.name AS item_name, i.quality, i.icon AS item_icon, i.class_id, i.class_name,
       i.subclass_name, i.item_level, i.required_level, p.name AS pet_name, p.icon AS pet_icon
FROM current c
JOIN variants v ON v.id = c.variant_id
JOIN sources s ON s.id = c.source_id
LEFT JOIN items i ON i.id = c.item_id
LEFT JOIN pets p ON v.pet_species != 0 AND p.species_id = v.pet_species
"""


def escape_like(text: str) -> str:
    return text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def variant_label(bonus_key: str, pet_species: int) -> str:
    """What else sets a variant apart. A random suffix is part of its name instead (display_name)."""
    if pet_species:
        return "battle pet"
    others = suffixes.other_ids(bonus_key)
    return "bonus " + " ".join(others) if others else ""


def display_name(item_name, item_id, pet_name=None, pet_species=0, bonus_key=None) -> str:
    """The name as the game shows it: "Abjurer's Cloak of the Tiger" for a random suffix."""
    if pet_species:
        return pet_name or f"Pet #{pet_species}"
    name = item_name or f"Item #{item_id}"
    suffix = suffixes.of_key(bonus_key)
    return f"{name} {suffix}" if suffix else name


def _deal(r, direction: str, sigma: float, discount: float, gap: float, min_value: int) -> dict:
    """One row of find_deals, which matched the history test (a proven regular price), the levels test (a green
    without one) or, for an item with neither, the gap test."""
    if direction == "high":
        signal, ref, cut = "spike", r["normal"], None
    elif r["proven"]:
        signal, ref, cut = "history", r["normal"], stats.cutoff_price(r["normal"], r["spread"], sigma, discount)
    elif r["level_ref"] is not None:
        signal, ref, cut = "levels", r["level_ref"], r["level_ref"] * (1 - discount)
    else:
        signal, ref, cut = "gap", r["gap_ref"], r["gap_ref"] * (1 - gap)
    pet = r["pet_species"]
    ways = None if direction == "high" else levels.ways(r, discount)
    return {
        "source_id": r["source_id"], "source": r["source_name"], "variant_id": r["variant_id"],
        "item_id": r["item_id"], "name": display_name(r["item_name"], r["item_id"], r["pet_name"], pet, r["bonus_key"]),
        "variant": variant_label(r["bonus_key"], pet), "quality": r["quality"],
        "icon": (r["pet_icon"] or r["item_icon"]) if pet else r["item_icon"],
        "class_id": categories.ah_class(r["class_id"]), "class_name": r["class_name"],
        "subclass_name": r["subclass_name"], "item_level": r["item_level"], "required_level": r["required_level"],
        "price": r["min_price"], "normal": ref, "ref_kind": {"gap": "listings", "levels": "levels"}.get(signal, "history"),
        "ways": ways, "agree": levels.count(ways) if ways else None,
        "change": (r["min_price"] / ref - 1) if ref else None,
        "z": r["z"], "gap": r["gap"], "samples": r["samples"], "quantity": r["quantity"],
        "auctions": r["auctions"], "signal": signal, "taken_at": r["taken_at"], "cut": cut,
        "ah_cut": ah_cut(r["source_faction"]), "deal_qty": None, "deal_cost": None, "profit": None,
        "resell_qty": None, "proven": bool(r["proven"]),
        "seen": r["seen"], "sold7": r["sold7"], "sold_day": r["sold_day"], "sale_price": r["sale_price"],
    }


def _fill_ladder(conn, d: dict) -> None:
    """How many units sit under the deal cutoff, what they cost, and what flipping them could earn:
    resold at the average sale price when enough sold over the week, else at the regular price
    or what the few sales fetched, whichever is lower (and a green never over the middle of the two
    levels around it), for no more units than sell in a week (resell_qty, the cheapest first).
    Unknown (None) until sales have been watched for an hour."""
    if d["cut"] is None:
        return
    qty, cost, profit = 0, 0, 0.0
    sold, average = d["sold7"] or 0, d["sale_price"]
    if average and sold >= sales.MIN_SALES:
        base = average  # what buyers pay
    elif average:
        base = min(d["normal"], average)  # a few sales: never count on more than they fetched
    else:
        base = d["normal"]
    around = (d["ways"] or {}).get("levels")
    if around and not (average and sold >= sales.MIN_SALES):
        base = levels.capped(base, around["below"]["price"], around["above"]["price"])
    resale = base * (1 - d["ah_cut"])
    demand = None if d["sold_day"] is None else round(d["sold_day"] * sales.WINDOW_DAYS)
    left = demand or 0
    for price, q in conn.execute(
            "SELECT price, quantity FROM ladder WHERE source_id = ? AND variant_id = ? AND price <= ? ORDER BY price",
            (d["source_id"], d["variant_id"], d["cut"])):
        qty += q
        cost += price * q
        take = min(q, left)
        left -= take
        profit += max(0.0, resale - price) * take
    d["deal_qty"], d["deal_cost"] = qty, cost
    d["resell_qty"] = None if demand is None else min(qty, demand)
    d["profit"] = None if demand is None else round(profit)


def _sort_key(sort: str, direction: str):
    flip = -1 if direction == "high" else 1
    if sort == "discount":
        return lambda d: flip * (d["change"] or 0)
    if sort == "profit":
        return lambda d: -(d["profit"] or 0)
    if sort == "value":
        return lambda d: -(d["normal"] or 0)
    if sort == "sure":  # cheap the most ways first, then what it could make
        return lambda d: (-(d["agree"] or 0), -(d["profit"] or 0))
    # "sigma": strongest history deviations first, gap-only rows after, by size of the gap
    return lambda d: (flip * d["z"] if d["signal"] != "gap" and d["z"] is not None else 0, flip * (d["change"] or 0))


def find_deals(conn, settings, *, source_id: int | None = None, direction: str = "low", signal: str = "any",
               sigma: float | None = None, discount: float | None = None, gap: float | None = None,
               min_value: int | None = None, class_id: int | None = None, text: str | None = None,
               sort: str = "sigma", limit: int = 100, agree: int = 1) -> tuple[list[dict], int]:
    """Returns (deals, total matching). Fractions: discount/gap 0.25 = 25%. Prices in copper. `agree`: cheap at least
    this many of the three ways (levels.ways)."""
    sigma = settings.deal_sigma if sigma is None else float(sigma)
    discount = settings.deal_discount if discount is None else float(discount)
    gap = settings.gap_discount if gap is None else float(gap)
    min_value = settings.min_value if min_value is None else int(min_value)
    params: dict = {"sigma": sigma, "discount": discount, "gap": gap, "min_value": min_value}
    history = "(c.proven AND c.normal >= :min_value AND c.z <= -:sigma AND c.discount >= :discount)"
    # a green without a regular price to trust, by the levels around it
    level_cond = "(c.level_ref >= :min_value AND c.min_price <= c.level_ref * (1 - :discount))"
    # no regular price yet
    gap_cond = "(c.normal IS NULL AND c.level_ref IS NULL AND c.gap_ref >= :min_value AND c.gap >= :gap)"
    if direction == "high":
        cond = "(c.proven AND c.normal >= :min_value AND c.z >= :sigma AND c.min_price >= c.normal * (1 + :discount))"
    elif signal == "history":
        cond = history
    elif signal == "gap":
        cond = gap_cond
    elif signal == "levels":
        cond = level_cond
    else:
        cond = f"({history} OR {level_cond} OR {gap_cond})"
    where = [cond]
    if agree > 1 and direction == "low":
        where.append(f"{levels.COUNT_SQL} >= :agree")
        params["agree"] = agree
    if source_id is not None:
        where.append("c.source_id = :source_id")
        params["source_id"] = source_id
    if class_id is not None:
        where.append(categories.condition(class_id))  # the game's category: quivers count as Containers
    if text:
        where.append("(i.name LIKE :text ESCAPE '\\' OR p.name LIKE :text ESCAPE '\\' "
                     "OR (i.name || ' ' || v.suffix) LIKE :text ESCAPE '\\')")
        params["text"] = f"%{escape_like(text.strip())}%"
    rows = conn.execute(DEAL_SQL + " WHERE " + " AND ".join(where), params).fetchall()
    deals = [_deal(r, direction, sigma, discount, gap, min_value) for r in rows]
    if sort in ("profit", "sure"):
        for d in deals:
            _fill_ladder(conn, d)
    deals.sort(key=_sort_key(sort, direction))
    page = deals[:limit]
    if sort not in ("profit", "sure"):
        for d in page:
            _fill_ladder(conn, d)
    levels.name_levels(conn, page)
    return page, len(deals)
