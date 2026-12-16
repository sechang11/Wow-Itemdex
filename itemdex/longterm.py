"""Long-term average price: one number per item and auction house, like camelcamelcamel's
"average price", kept inside Blizzard's 30-day limit on stored data (API terms 2(r)).

Once a day has finished, its typical price (the median of that day's hourly market prices) is
folded into a running average in which older days count less: a day counts half as much after
`longterm_half_life` days (60 by default). The average is taken over ln(price), so a day of
silly listings can't drag it far. Only the average itself is stored: no dated prices, no
listings, nothing about who posted them. It is recalculated every day the item is listed, and
retention.prune deletes it once that hasn't happened for 29 days, so no stored value is older
than that.

Whether Blizzard would count an average carried forward like this as data older than 30 days
isn't settled. DEX_LONGTERM_HALF_LIFE_DAYS=0 turns it off and deletes the stored averages.
"""
from __future__ import annotations

import math
import time

from . import db
from .stats import median

DAY = 86400
SETTLE = 2 * 3600    # a day is counted once snapshots taken late that day have had time to arrive
BACKFILL_DAYS = 28   # how far back the first run looks (the hourly stats don't go further)
META_KEY = "longterm.day"  # the last day counted

UPSERT = ("INSERT OR REPLACE INTO longterm (source_id, variant_id, price, log_price, weight, days, last_day) "
          "VALUES (?, ?, ?, ?, ?, ?, ?)")


def day_medians(conn, start: int, end: int) -> dict[int, dict[tuple[int, int], float]]:
    """{day: {(source_id, variant_id): median of the hourly market prices}} for the days in [start, end)."""
    out: dict[int, dict] = {}
    group, values = None, []
    rows = conn.execute(
        "SELECT source_id, variant_id, taken_at, market FROM stats WHERE taken_at >= ? AND taken_at < ? "
        "ORDER BY source_id, variant_id, taken_at", (start, end))
    for sid, vid, taken_at, market in rows:
        key = (sid, vid, taken_at // DAY * DAY)
        if key != group:
            if values:
                out.setdefault(group[2], {})[group[:2]] = median(sorted(values))
            group, values = key, []
        values.append(market)
    if values:
        out.setdefault(group[2], {})[group[:2]] = median(sorted(values))
    return out


def fold(averages: dict, day: int, prices: dict, half_life: float) -> set:
    """Count one more day. averages: {(source_id, variant_id): [log_price, weight, days, last_day]},
    updated in place. Returns the keys that changed."""
    keep = 0.5 ** (1 / half_life)  # what a day's weight is still worth one day later
    changed = set()
    for key, price in prices.items():
        if not price or price <= 0:
            continue
        x = math.log(price)
        row = averages.get(key)
        if row is None:
            averages[key] = [x, 1.0, 1, day]
        elif day > row[3]:
            weight = row[1] * keep ** ((day - row[3]) / DAY)
            averages[key] = [(row[0] * weight + x) / (weight + 1), weight + 1, row[2] + 1, day]
        else:
            continue  # that day is already counted
        changed.add(key)
    return changed


def rows(averages: dict, keys) -> list[tuple]:
    """Table rows for UPSERT."""
    out = []
    for sid, vid in keys:
        log_price, weight, days, last_day = averages[(sid, vid)]
        out.append((sid, vid, max(1, round(math.exp(log_price))), log_price, weight, days, last_day))
    return out


def update(conn, settings, *, now: int | None = None) -> int:
    """Count every day that has finished since the last run. Returns how many days were counted.
    With the feature off, deletes the stored averages instead."""
    now = int(now or time.time())
    if settings.longterm_half_life <= 0:
        with conn:
            conn.execute("DELETE FROM longterm")
            conn.execute("DELETE FROM meta WHERE key = ?", (META_KEY,))
        return 0
    done = int(db.meta_get(conn, META_KEY, "0") or 0)
    end = (now - SETTLE) // DAY * DAY  # the days before this one have finished
    start = max(done + DAY, end - BACKFILL_DAYS * DAY)
    if start >= end:
        return 0
    by_day = day_medians(conn, start, end)
    averages: dict = {}
    changed: set = set()
    if by_day:
        averages = {(sid, vid): [log_price, weight, days, last_day]
                    for sid, vid, log_price, weight, days, last_day in conn.execute(
                        "SELECT source_id, variant_id, log_price, weight, days, last_day FROM longterm")}
        for day in sorted(by_day):
            changed |= fold(averages, day, by_day[day], settings.longterm_half_life)
    # The collector, the deals command and the website can all get here at once. The first to
    # take the write lock counts the days; the others see that it moved on and back off.
    conn.execute("BEGIN IMMEDIATE")
    try:
        if int(db.meta_get(conn, META_KEY, "0") or 0) != done:
            conn.rollback()
            return 0
        conn.executemany(UPSERT, rows(averages, changed))
        conn.execute("INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", (META_KEY, str(end - DAY)))
        conn.commit()
    except BaseException:
        conn.rollback()
        raise
    return len(by_day)
