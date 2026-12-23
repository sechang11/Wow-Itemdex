"""SQLite storage. One file holds the itemdex, price history and current deals."""
from __future__ import annotations

import sqlite3
from pathlib import Path

from . import suffixes

SCHEMA = """
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;

CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT);

-- The itemdex. A row with name NULL is a stub: seen on the auction house, details not fetched yet.
-- icon NULL = not fetched yet, '' = Blizzard has no icon for it.
CREATE TABLE IF NOT EXISTS items (
  id INTEGER PRIMARY KEY,
  name TEXT,
  quality TEXT,
  item_level INTEGER,
  required_level INTEGER,
  class_id INTEGER,
  class_name TEXT,
  subclass_id INTEGER,
  subclass_name TEXT,
  inventory_type TEXT,
  sell_price INTEGER,
  purchase_price INTEGER,
  stackable INTEGER,
  max_count INTEGER,
  tooltip TEXT,      -- the in-game tooltip as JSON lines (items.tooltip_lines); '[]' when Blizzard has none
  icon TEXT,
  missing INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER
);
CREATE INDEX IF NOT EXISTS items_name ON items(name COLLATE NOCASE);
CREATE INDEX IF NOT EXISTS items_class ON items(class_id, subclass_id);

-- Battle pets are all sold as item 82800 (Pet Cage); the species tells them apart.
CREATE TABLE IF NOT EXISTS pets (
  species_id INTEGER PRIMARY KEY,
  name TEXT,
  icon TEXT,
  missing INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER
);

-- An auction house we track: a WoW: Forever house, retail region commodities, a connected
-- realm, or a Classic faction house.
CREATE TABLE IF NOT EXISTS sources (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  key TEXT NOT NULL UNIQUE,
  name TEXT,
  kind TEXT,
  realm_id INTEGER,
  house_id INTEGER,
  last_modified TEXT,
  last_taken_at INTEGER,
  last_auctions INTEGER,
  ruleset TEXT,
  faction TEXT,
  active INTEGER NOT NULL DEFAULT 1  -- tracked now; houses taken out of WOW_RULESET/WOW_HOUSES leave the website
);

-- What we price separately: an item, an item with a specific set of bonus IDs, or a pet species.
CREATE TABLE IF NOT EXISTS variants (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  item_id INTEGER NOT NULL,
  bonus_key TEXT NOT NULL DEFAULT '',
  pet_species INTEGER NOT NULL DEFAULT 0,
  suffix TEXT,  -- "of the Tiger" when a bonus ID is a random suffix (suffixes.py), for search and sorting
  UNIQUE (item_id, bonus_key, pet_species)
);
CREATE INDEX IF NOT EXISTS variants_item ON variants(item_id);

CREATE TABLE IF NOT EXISTS snapshots (
  source_id INTEGER NOT NULL,
  taken_at INTEGER NOT NULL,
  fetched_at INTEGER NOT NULL,
  auctions INTEGER,
  variants INTEGER,
  sales_gap INTEGER,  -- seconds since the snapshot before, when sales were estimated over them (sales.py)
  PRIMARY KEY (source_id, taken_at)
);

-- Hourly price stats per variant (all prices are per unit, in copper).
CREATE TABLE IF NOT EXISTS stats (
  source_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  taken_at INTEGER NOT NULL,
  min_price INTEGER NOT NULL,
  market INTEGER NOT NULL,
  median INTEGER NOT NULL,
  quantity INTEGER NOT NULL,
  auctions INTEGER NOT NULL,
  PRIMARY KEY (source_id, variant_id, taken_at)
) WITHOUT ROWID;

-- Hourly rows older than the retention window, rolled up per UTC day. Like everything from
-- the API, deleted before it is 30 days old (retention.py).
CREATE TABLE IF NOT EXISTS daily (
  source_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  day INTEGER NOT NULL,
  min_price INTEGER,
  market INTEGER,
  median INTEGER,
  quantity INTEGER,
  samples INTEGER,
  PRIMARY KEY (source_id, variant_id, day)
) WITHOUT ROWID;

-- One long-term average price per variant and house, like camelcamelcamel's "average price".
-- Only the average is kept, no dated prices. It is recalculated every day the item is listed
-- and deleted once that hasn't happened for 29 days (longterm.py, retention.py).
CREATE TABLE IF NOT EXISTS longterm (
  source_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  price INTEGER NOT NULL,     -- copper per unit
  log_price REAL NOT NULL,    -- ln(price) before rounding, so daily updates don't pile up rounding
  weight REAL NOT NULL,       -- total weight of the days behind it (older days count less)
  days INTEGER NOT NULL,      -- how many days went into it
  last_day INTEGER NOT NULL,  -- the latest day counted (UTC midnight)
  PRIMARY KEY (source_id, variant_id)
) WITHOUT ROWID;

-- Every auction in the latest snapshot of each source (what the auction house page browses).
CREATE TABLE IF NOT EXISTS auctions (
  source_id INTEGER NOT NULL,
  auction_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  item_id INTEGER NOT NULL,
  quantity INTEGER NOT NULL,
  unit_price INTEGER,   -- buyout per unit; NULL for bid-only auctions
  buyout INTEGER,       -- buyout for the whole auction
  bid INTEGER,          -- current bid for the whole auction
  time_left TEXT,
  first_seen INTEGER,   -- the snapshot it first showed up in; NULL if it was there when tracking began
  bought INTEGER NOT NULL DEFAULT 0,  -- units bought from it so far (estimated, sales.py): stacks go a few at a time
  PRIMARY KEY (source_id, auction_id)
) WITHOUT ROWID;
-- Covers what the auction house pages group and count by, so they never read the table itself.
CREATE INDEX IF NOT EXISTS auctions_by_variant ON auctions(source_id, variant_id, unit_price, quantity, bid);
DROP INDEX IF EXISTS auctions_variant;
CREATE INDEX IF NOT EXISTS auctions_item ON auctions(item_id);

-- The cheapest price levels of the latest snapshot, per variant.
CREATE TABLE IF NOT EXISTS ladder (
  source_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  price INTEGER NOT NULL,
  quantity INTEGER NOT NULL,
  auctions INTEGER NOT NULL,
  PRIMARY KEY (source_id, variant_id, price)
) WITHOUT ROWID;

-- Latest snapshot joined with each variant's regular price. Deal queries read this table.
CREATE TABLE IF NOT EXISTS current (
  source_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  item_id INTEGER NOT NULL,
  taken_at INTEGER NOT NULL,
  min_price INTEGER NOT NULL,
  market INTEGER NOT NULL,
  quantity INTEGER NOT NULL,
  auctions INTEGER NOT NULL,
  normal INTEGER,
  spread REAL,
  samples INTEGER NOT NULL DEFAULT 0,
  z REAL,
  discount REAL,
  gap_ref INTEGER,
  gap REAL,
  seen INTEGER NOT NULL DEFAULT 0,  -- hourly snapshots it was listed in over the regular-price window
  sold7 INTEGER,                    -- units sold over the last 7 days (estimated, see sales)
  sold_day REAL,                    -- the same per day, over the hours actually watched
  sale_price INTEGER,               -- typical (median) price those sold at, per unit: analyze.sales_by_variant
  proven INTEGER NOT NULL DEFAULT 0, -- the regular price has a market behind it (analyze.DEEP_MARKET) or sales near it
  cut REAL,                         -- a listing at or under this price is a deal (default thresholds), else NULL
  signal TEXT,                      -- which test set `cut`: history, levels or gap
  -- the other two ways to see that it's cheap (levels.py):
  below_id INTEGER, below INTEGER,  -- greens with a suffix: the same suffix a level down (a variant), and what that sells for
  above_id INTEGER, above INTEGER,  -- the same a level up
  others INTEGER,                   -- what the others for sale ask: the next cheapest one
  level_ref INTEGER,                -- for a green without a price of its own to trust: what to count on, by those levels
  PRIMARY KEY (source_id, variant_id)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS current_item ON current(item_id);

-- Every time something was flagged with the default thresholds.
CREATE TABLE IF NOT EXISTS deal_log (
  source_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  taken_at INTEGER NOT NULL,
  price INTEGER NOT NULL,
  normal INTEGER,
  gap_ref INTEGER,
  z REAL,
  discount REAL,
  gap REAL,
  deal_qty INTEGER,
  PRIMARY KEY (source_id, variant_id, taken_at)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS deal_log_time ON deal_log(taken_at);

-- Estimated sales: auctions that were gone, or held fewer units, at the next snapshot (sales.py).
-- The API doesn't say what sold, so this is an estimate. Deleted before 30 days (retention.py).
-- How auctions ended (sales.py), per item, UTC day and price level: what share of the auctions
-- listed at a price sold, and how long those took. Kept sales.OUTCOME_DAYS.
CREATE TABLE IF NOT EXISTS outcomes (
  source_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  day INTEGER NOT NULL,     -- the UTC day they ended, as the unix time of its midnight
  bucket INTEGER NOT NULL,  -- price ÷ regular price, by sales.PRICE_EDGES
  ended INTEGER NOT NULL,   -- auctions gone
  -- of those, bought; the rest ran out or were cancelled. Since 2026-12-21 an auction counts for the
  -- share of its units bought, so a stack that sold 15 of 20 and ran out counts 0.75 (before, only a
  -- stack bought whole counted, and none of a stack that went a few at a time)
  sold REAL NOT NULL,
  hours INTEGER NOT NULL,   -- hours on the market of the bought ones whose listing was seen
  timed INTEGER NOT NULL,   -- how many bought ones that is
  PRIMARY KEY (source_id, variant_id, day, bucket)
) WITHOUT ROWID;

-- The same per category and the UTC hour each auction was listed: does listing time matter?
CREATE TABLE IF NOT EXISTS listing_hours (
  source_id INTEGER NOT NULL,
  class_id INTEGER NOT NULL,  -- the category in game (categories.ah_class); -1 without item data
  day INTEGER NOT NULL,
  hour INTEGER NOT NULL,      -- 0-23, the UTC hour of the snapshot that first showed it
  bucket INTEGER NOT NULL,
  ended INTEGER NOT NULL,
  sold REAL NOT NULL,         -- as in outcomes: a stack counts for the share of it bought
  hours INTEGER NOT NULL,
  timed INTEGER NOT NULL,
  PRIMARY KEY (source_id, class_id, day, hour, bucket)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS sales (
  source_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  taken_at INTEGER NOT NULL,  -- the snapshot that showed them gone
  quantity INTEGER NOT NULL,
  value INTEGER NOT NULL,     -- what they cost in all, in copper
  price INTEGER,              -- what the middle one cost (median); NULL in rows from before it was kept
  PRIMARY KEY (source_id, variant_id, taken_at)
) WITHOUT ROWID;

-- What sold over the last week, per variant, listed now or not: the best sellers (lab.top). `current`
-- has the same numbers but only for what is listed now, so an item that sold out would drop off the
-- list, and a green with a suffix, often one of a kind, nearly always does. Remade with `current`.
CREATE TABLE IF NOT EXISTS sold_week (
  source_id INTEGER NOT NULL,
  variant_id INTEGER NOT NULL,
  item_id INTEGER NOT NULL,
  taken_at INTEGER NOT NULL,  -- the snapshot it was worked out at
  sold7 INTEGER NOT NULL,     -- units sold over the last 7 days (estimated)
  sold_day REAL NOT NULL,     -- the same per day, over the hours actually watched
  sale_price INTEGER,         -- typical (median) price those sold at, per unit
  normal INTEGER,             -- its regular price, listed now or not (current's, for what's listed)
  PRIMARY KEY (source_id, variant_id)
) WITHOUT ROWID;
"""


def connect(path: Path | str, *, init: bool = True) -> sqlite3.Connection:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(path), timeout=60, check_same_thread=False)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA busy_timeout = 60000")
    conn.create_function("suffix", 1, suffixes.of_key, deterministic=True)  # "of the Tiger" for a bonus key
    if init:
        conn.executescript(SCHEMA)
        _migrate(conn)
    return conn


def _migrate(conn: sqlite3.Connection) -> None:
    """Add columns that newer versions expect to databases made by older ones."""
    columns = {table: {row[1] for row in conn.execute(f"PRAGMA table_info({table})")}
               for table in ("sources", "variants", "items", "current", "snapshots", "auctions", "sales", "sold_week")}
    added = [("sources", "ruleset TEXT"), ("sources", "faction TEXT"), ("sources", "active INTEGER NOT NULL DEFAULT 1"),
             ("variants", "suffix TEXT"),
             ("items", "tooltip TEXT"), ("current", "seen INTEGER NOT NULL DEFAULT 0"), ("current", "sold7 INTEGER"),
             ("current", "sold_day REAL"), ("current", "sale_price INTEGER"),
             ("current", "proven INTEGER NOT NULL DEFAULT 0"), ("current", "cut REAL"), ("current", "signal TEXT"),
             ("snapshots", "sales_gap INTEGER"), ("auctions", "first_seen INTEGER"), ("sales", "price INTEGER"),
             ("auctions", "bought INTEGER NOT NULL DEFAULT 0"), ("sold_week", "normal INTEGER"),
             *(("current", f"{column} INTEGER") for column in ("below_id", "below", "above_id", "above", "others", "level_ref"))]
    with conn:
        for table, column in added:
            if column.split()[0] in columns[table]:
                continue
            try:
                conn.execute(f"ALTER TABLE {table} ADD COLUMN {column}")
            except sqlite3.OperationalError as e:  # the collector and the website start together
                if "duplicate column" not in str(e):
                    raise
        if "sales_gap" not in columns["snapshots"]:
            # sales estimated before snapshots recorded it: each snapshot with sales covered the gap before it
            conn.execute("""
                UPDATE snapshots SET sales_gap = taken_at - (
                    SELECT MAX(p.taken_at) FROM snapshots p
                    WHERE p.source_id = snapshots.source_id AND p.taken_at < snapshots.taken_at)
                WHERE sales_gap IS NULL AND (source_id, taken_at) IN (SELECT DISTINCT source_id, taken_at FROM sales)""")
        # names for variants stored before this column existed, or before suffixes.json knew their bonus ID
        conn.execute("UPDATE variants SET suffix = suffix(bonus_key) WHERE suffix IS NULL AND bonus_key != '' "
                     "AND pet_species = 0 AND suffix(bonus_key) IS NOT NULL")


def meta_get(conn: sqlite3.Connection, key: str, default: str | None = None) -> str | None:
    row = conn.execute("SELECT value FROM meta WHERE key = ?", (key,)).fetchone()
    return row[0] if row else default


def meta_set(conn: sqlite3.Connection, key: str, value: str) -> None:
    with conn:
        conn.execute("INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", (key, value))


def upsert_source(conn: sqlite3.Connection, key: str, name: str, kind: str,
                  realm_id: int | None = None, house_id: int | None = None,
                  ruleset: str | None = None, faction: str | None = None) -> sqlite3.Row:
    with conn:
        conn.execute(
            "INSERT INTO sources (key, name, kind, realm_id, house_id, ruleset, faction, active) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, 1) "
            "ON CONFLICT(key) DO UPDATE SET name = excluded.name, kind = excluded.kind, "
            "realm_id = excluded.realm_id, house_id = excluded.house_id, "
            "ruleset = excluded.ruleset, faction = excluded.faction, active = 1",
            (key, name, kind, realm_id, house_id, ruleset, faction),
        )
    return conn.execute("SELECT * FROM sources WHERE key = ?", (key,)).fetchone()


def variant_ids(conn: sqlite3.Connection, keys) -> dict[tuple, int]:
    """Map (item_id, bonus_key, pet_species) -> variant id, creating the missing ones."""
    wanted = set(keys)
    found: dict[tuple, int] = {}
    for vid, item_id, bonus_key, species in conn.execute(
            "SELECT id, item_id, bonus_key, pet_species FROM variants"):
        key = (item_id, bonus_key, species)
        if key in wanted:
            found[key] = vid
    missing = [key for key in wanted if key not in found]
    if missing:
        with conn:
            conn.executemany(
                "INSERT OR IGNORE INTO variants (item_id, bonus_key, pet_species, suffix) VALUES (?, ?, ?, ?)",
                [(item_id, bonus, species, None if species else suffixes.of_key(bonus))
                 for item_id, bonus, species in missing])
        for key in missing:
            found[key] = conn.execute(
                "SELECT id FROM variants WHERE item_id = ? AND bonus_key = ? AND pet_species = ?", key
            ).fetchone()[0]
    return found
