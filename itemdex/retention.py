"""Blizzard's API terms, section 2(r): nothing from the API may be kept longer than 30 days.

prune() enforces that on the database:
  * hourly and daily price stats, estimated sales, snapshot records and the deal log are deleted;
  * long-term averages that haven't been recalculated in that time are deleted (longterm.py);
  * a house that hasn't been collected for that long loses its listings too;
  * item and pet details that weren't re-fetched in time are cleared. items.refresh_stale()
    re-fetches them from day 25 on, so normally there is nothing to clear;
  * ids that nothing refers to any more (variants, item stubs, pets) are deleted.

Everything goes a day before the limit, so a run that comes an hour or two late still keeps
the data under 30 days. The collector, the deals command and the website all call enforce(),
which does the work at most once an hour. The demo database is exempt: its prices are made up
and its item details don't come from the API.
"""
from __future__ import annotations

import time

from . import analyze, db, longterm
from .config import DATA_MAX_AGE_DAYS
from .items import META_COLUMNS

DAY = 86400
KEEP_DAYS = DATA_MAX_AGE_DAYS - 1
EVERY = 3600  # seconds between runs

# A variant is still in use if any of these tables has a row for it. `source_id IN (...)`
# lets SQLite use each table's (source_id, variant_id, ...) index instead of scanning it.
_IN_USE = " OR ".join(
    f"EXISTS (SELECT 1 FROM {table} x WHERE x.source_id IN (SELECT id FROM sources) AND x.variant_id = variants.id)"
    for table in ("current", "stats", "daily", "auctions", "ladder", "deal_log", "longterm", "sales", "outcomes",
                  "sold_week"))


def prune(conn, *, now: int | None = None) -> dict[str, int]:
    """Delete or clear everything that has reached the age limit. Returns {what: rows}."""
    if db.meta_get(conn, "demo") == "1":
        return {}
    now = int(now or time.time())
    cutoff = now - KEEP_DAYS * DAY
    # Only variants that already existed at the previous run can go: a collector in another
    # process creates variants a moment before it stores the rows that use them.
    old_variants = int(db.meta_get(conn, "retention.variant_max", "0") or 0)
    removed: dict[str, int] = {}

    def run(label: str, sql: str, *params) -> None:
        count = conn.execute(sql, params).rowcount
        if count > 0:
            removed[label] = removed.get(label, 0) + count

    stale_houses = "SELECT id FROM sources WHERE last_taken_at < ?"
    expired = "COALESCE(updated_at, 0) < ? AND (name IS NOT NULL OR icon IS NOT NULL OR missing = 1)"
    cleared = ", ".join(f"{column} = NULL" for column in META_COLUMNS)
    with conn:
        run("hourly stats", "DELETE FROM stats WHERE taken_at < ?", cutoff)
        run("daily stats", "DELETE FROM daily WHERE day < ?", cutoff)
        run("snapshots", "DELETE FROM snapshots WHERE taken_at < ?", cutoff)
        run("deal log rows", "DELETE FROM deal_log WHERE taken_at < ?", cutoff)
        run("long-term averages", "DELETE FROM longterm WHERE last_day < ?", cutoff)
        run("estimated sales", "DELETE FROM sales WHERE taken_at < ?", cutoff)
        run("a week's sales", "DELETE FROM sold_week WHERE taken_at < ?", cutoff)
        run("auction outcomes", "DELETE FROM outcomes WHERE day < ?", cutoff)
        run("listing-hour outcomes", "DELETE FROM listing_hours WHERE day < ?", cutoff)
        for table in ("current", "ladder", "auctions", "sold_week"):
            run("old listings", f"DELETE FROM {table} WHERE source_id IN ({stale_houses})", cutoff)
        # forget when those houses were last fetched, so the next collect downloads them again
        conn.execute(f"UPDATE sources SET last_modified = NULL, last_taken_at = NULL WHERE id IN ({stale_houses})",
                     (cutoff,))
        run("item details", f"UPDATE items SET {cleared}, icon = NULL, missing = 0, updated_at = NULL WHERE {expired}",
            cutoff)
        run("pet details", f"UPDATE pets SET name = NULL, icon = NULL, missing = 0, updated_at = NULL WHERE {expired}",
            cutoff)
        run("variants", f"DELETE FROM variants WHERE id <= ? AND NOT ({_IN_USE})", old_variants)
        run("item ids", "DELETE FROM items WHERE name IS NULL AND COALESCE(icon, '') = '' "
                        "AND NOT EXISTS (SELECT 1 FROM variants v WHERE v.item_id = items.id)")
        run("pet ids", "DELETE FROM pets WHERE species_id NOT IN (SELECT pet_species FROM variants)")
        conn.executemany("INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", [
            ("retention.pruned_at", str(now)),
            ("retention.variant_max", str(conn.execute("SELECT COALESCE(MAX(id), 0) FROM variants").fetchone()[0])),
        ])
    return removed


def enforce(conn, settings, *, force: bool = False, now: int | None = None) -> dict[str, int] | None:
    """Roll old hourly stats up into daily rows, count finished days in the long-term averages,
    then prune. Returns None when it ran less than an hour ago (in this process or another one)
    or the database is the demo."""
    if db.meta_get(conn, "demo") == "1":
        return None
    now = int(now or time.time())
    last = int(db.meta_get(conn, "retention.pruned_at", "0") or 0)
    if not force and 0 <= now - last < EVERY:
        return None
    analyze.compact(conn, settings, now=now)
    longterm.update(conn, settings, now=now)
    return prune(conn, now=now)


def describe(removed: dict[str, int] | None) -> str:
    return ", ".join(f"{count:,} {label}" for label, count in (removed or {}).items())
