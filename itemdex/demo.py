"""Synthetic WoW: Forever demo database: real Classic item data, made-up prices.

Three houses of the Normal ruleset (Alliance, Horde, Blackwater). Item names, levels,
slots and vendor prices come from demo_items.json (Classic Era item data). Every snapshot
is generated in the JSON shape Blizzard's Forever endpoints return (item auctions with a
buyout and bid per auction, commodities with a unit price) and goes through the same
ingest() path as real data. The latest snapshot has some planted deals, price spikes,
below-vendor listings, bid-only auctions and brand-new Forever items that Blizzard's item
data doesn't know yet, so every filter has something to show.
"""
from __future__ import annotations

import json
import math
import random
import time
from pathlib import Path

from . import categories, collect, db, items, longterm, sales

ICON = "https://render.worldofwarcraft.com/us/icons/56/{}.jpg"
DAY = 86400
LAUNCH_DAYS = 50  # made-up days before the hourly history, so the long-term average has something to show
TIME_LEFT = ["SHORT", "MEDIUM", "LONG", "LONG", "VERY_LONG", "VERY_LONG", "VERY_LONG"]
ITEM_DATA = Path(__file__).with_name("demo_items.json")

# source key, name, house id, faction, price multiplier, supply multiplier
HOUSES = [
    ("forever:111", "Normal · Alliance", 111, "alliance", 1.00, 1.00),
    ("forever:114", "Normal · Horde", 114, "horde", 1.06, 0.85),
    ("forever:117", "Normal · Blackwater", 117, "blackwater", 1.15, 0.35),
]
# Brand-new Forever items: on the AH but not in Blizzard's item data yet (id, kind, base price, supply)
UNKNOWN = [(250101, "item", 1_200_000, 1), (250117, "item", 450_000, 1), (250342, "commodity", 21_000, 8)]
VARIANTS = {12640: [((), 1.0), ((6646,), 1.45)]}  # Lionheart Helm: plain and socketed

# Planted in the latest snapshot: (faction, item id or (item, bonus ids), price factor, quantity)
FINAL_DEALS = [
    ("alliance", 13468, 0.22, 1), ("alliance", 12360, 0.45, 4), ("alliance", 14047, 0.35, 200),
    ("alliance", 7078, 0.5, 3), ("alliance", 10620, 0.68, 60), ("alliance", 2243, 0.3, 1),
    ("alliance", (12640, (6646,)), 0.4, 1), ("alliance", 13510, 0.42, 2),
    ("horde", 13444, 0.45, 20), ("horde", 14551, 0.35, 1), ("blackwater", 12363, 0.5, 2),
]
PAST_DEALS = {("alliance", 13468, 50): 0.3, ("alliance", 12360, 100): 0.4, ("alliance", 14047, 30): 0.3,
              ("alliance", 2243, 70): 0.35, ("horde", 13444, 120): 0.4}
SPIKES = {("alliance", 14342): (8, 2.3), ("horde", 13452): (4, 1.8)}  # (faction, item): (last N hours, multiplier)
BELOW_VENDOR = [("alliance", 4368, 200), ("horde", 13135, 9_000), ("alliance", 7371, 300)]  # unit price, copper
NEW_LISTING = ("alliance", 1728, 5)  # only listed for the last 5 hours, plus one cheap listing now


def _stacks(row) -> list[int]:
    sub = row.get("subclass_name")
    if row.get("class_id") == 6:
        return [200, 200, 1000]
    if sub in ("Flask", "Item Enhancement", "Elixir", "Potion"):
        return [1, 1, 2, 5, 5, 10]
    if row.get("class_id") == 0:
        return [1, 5, 10, 20]
    if row.get("base", 0) >= 100_000:
        return [1, 1, 2, 4]
    return [1, 5, 10, 20, 20]


def _floor(rng, base, hour, phase, vol):
    drift = 0.10 * math.sin(2 * math.pi * hour / (24 * 7) + phase)  # slow weekly swing
    daily = 0.04 * math.sin(2 * math.pi * hour / 24 + phase * 3)     # evening peak
    return base * math.exp(drift + daily + rng.gauss(0, vol))


class _Ids:
    def __init__(self):
        self.n = 3_000_000

    def __call__(self):
        self.n += 1
        return self.n


def _commodity(ids, rng, item_id, qty, unit):
    return {"id": ids(), "item": {"id": item_id}, "quantity": qty, "unit_price": max(1, int(unit)),
            "time_left": rng.choice(TIME_LEFT)}


def _item_auction(ids, rng, item_id, price, bonus=(), qty=1, allow_bid_only=True):
    item = {"id": item_id, "context": 0, "bonus_lists": list(bonus), "modifiers": []}
    auction = {"id": ids(), "item": item, "quantity": qty, "time_left": rng.choice(TIME_LEFT)}
    total = max(1, int(price)) * qty
    roll = rng.random()
    if allow_bid_only and roll < 0.05:
        auction["bid"] = int(total * rng.uniform(0.4, 0.7))  # bid only, no buyout
    else:
        auction["buyout"] = total
        if roll < 0.7:
            auction["bid"] = int(total * rng.uniform(0.55, 0.9))
    return auction


def _house_auctions(rng, ids, catalog, phases, house, hour, hours):
    _key, _name, _hid, faction, price_mult, supply_mult = house
    final = hour == hours
    out = []
    for row in catalog:
        item_id, kind = row["id"], row["kind"]
        if (faction, item_id) == NEW_LISTING[:2] and hour < hours - NEW_LISTING[2]:
            continue
        for bonus, variant_mult in VARIANTS.get(item_id, [((), 1.0)]):
            floor = _floor(rng, row["base"] * price_mult * variant_mult, hour, phases[(faction, item_id)],
                           0.03 if kind == "commodity" else 0.05)
            spike = SPIKES.get((faction, item_id))
            if spike and hour > hours - spike[0]:
                floor *= spike[1]
            expected = row["supply"] * supply_mult
            if kind == "commodity":
                for k in range(max(2, int(expected * rng.uniform(0.7, 1.3)))):
                    markup = rng.uniform(0, 0.01) if k < 3 else abs(rng.gauss(0, 0.10))
                    out.append(_commodity(ids, rng, item_id, rng.choice(_stacks(row)), floor * (1 + markup)))
                if rng.random() < 0.15:  # someone always lists a few at a silly price
                    out.append(_commodity(ids, rng, item_id, 1, floor * rng.uniform(3, 10)))
            else:
                count = int(expected) + (1 if rng.random() < expected - int(expected) else 0)
                if rng.random() < 0.12:
                    count = 0
                if (faction, item_id) == NEW_LISTING[:2]:
                    count = max(count, 2)
                for _ in range(count):
                    out.append(_item_auction(ids, rng, item_id, floor * (1 + abs(rng.gauss(0, 0.08))), bonus))
            factor = PAST_DEALS.get((faction, item_id, hours - hour))
            if factor and not bonus:
                if kind == "commodity":
                    out.append(_commodity(ids, rng, item_id, rng.choice([1, 3, 20]), floor * factor))
                else:
                    out.append(_item_auction(ids, rng, item_id, floor * factor, allow_bid_only=False))
            if not final:
                continue
            for deal_faction, target, factor, qty in FINAL_DEALS:
                if deal_faction == faction and (target == item_id and not bonus or target == (item_id, tuple(bonus))):
                    if kind == "commodity":
                        out.append(_commodity(ids, rng, item_id, qty, floor * factor))
                    else:
                        out.append(_item_auction(ids, rng, item_id, floor * factor, bonus, allow_bid_only=False))
            if (faction, item_id) == NEW_LISTING[:2]:
                out.append(_item_auction(ids, rng, item_id, floor * 0.3, allow_bid_only=False))
    if final:
        for below_faction, item_id, unit in BELOW_VENDOR:
            if below_faction == faction:
                out.append(_item_auction(ids, rng, item_id, unit, allow_bid_only=False))
    return out


def _sell_some(conn, rng, source_id: int, taken_at: int) -> None:
    """Made-up sales for the hour before a snapshot: busy items sell more, near their market price."""
    rows = []
    for vid, market, quantity in conn.execute("SELECT variant_id, market, quantity FROM current WHERE source_id = ?",
                                              (source_id,)):
        if rng.random() < min(0.6, 0.03 + quantity / 400):
            units = max(1, int(rng.expovariate(1 / max(1.0, quantity / 25))))
            rows.append((source_id, vid, taken_at, units, int(units * market * rng.uniform(0.95, 1.1))))
    with conn:
        conn.executemany("INSERT OR REPLACE INTO sales (source_id, variant_id, taken_at, quantity, value) "
                         "VALUES (?, ?, ?, ?, ?)", rows)


SOLD_ODDS = (0.95, 0.9, 0.85, 0.72, 0.55, 0.35, 0.2, 0.08)  # by sales.PRICE_EDGES bucket: cheaper sells likelier


def _end_some(conn, rng, source_id: int, taken_at: int) -> None:
    """Made-up auction endings for the Lab's statistics: the cheaper an auction against its regular
    price, the likelier it sold, and evening listings sold a little more often than night ones."""
    day, hour = taken_at // 86400 * 86400, taken_at // 3600 % 24
    evening = 0.1 * math.cos((hour - 20) / 24 * 2 * math.pi)  # best around 20:00 UTC
    per_item: dict = {}
    per_hour: dict = {}
    for vid, class_id in conn.execute(f"SELECT c.variant_id, {categories.CLASS_SQL} FROM current c "
                                      "LEFT JOIN items i ON i.id = c.item_id WHERE c.source_id = ?", (source_id,)):
        if rng.random() > 0.35:
            continue
        for _ in range(rng.randint(1, 3)):
            bucket = min(len(SOLD_ODDS) - 1, max(0, int(rng.gauss(3.4, 1.7))))
            sold = rng.random() < min(0.99, max(0.0, SOLD_ODDS[bucket] + evening))
            age = rng.randint(1, 30) if sold else 0
            for table, key in ((per_item, (vid, bucket)), (per_hour, (-1 if class_id is None else class_id, hour, bucket))):
                counts = table.setdefault(key, [0, 0, 0, 0])
                counts[0] += 1
                counts[1] += sold
                counts[2] += age
                counts[3] += sold
    with conn:
        conn.executemany("INSERT INTO outcomes VALUES (?, ?, ?, ?, ?, ?, ?, ?) "
                         "ON CONFLICT(source_id, variant_id, day, bucket) DO UPDATE SET ended = ended + excluded.ended, "
                         "sold = sold + excluded.sold, hours = hours + excluded.hours, timed = timed + excluded.timed",
                         [(source_id, vid, day, bucket, *c) for (vid, bucket), c in per_item.items()])
        conn.executemany("INSERT INTO listing_hours VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) "
                         "ON CONFLICT(source_id, class_id, day, hour, bucket) DO UPDATE SET ended = ended + excluded.ended, "
                         "sold = sold + excluded.sold, hours = hours + excluded.hours, timed = timed + excluded.timed",
                         [(source_id, cls, day, h, bucket, *c) for (cls, h, bucket), c in per_hour.items()])


def _seed_longterm(conn, rng, catalog, phases, sources, first_day, settings) -> None:
    """Long-term averages as if the houses had been tracked since launch, when prices were higher.
    Only the averages exist for those days, as in a real database after a couple of months."""
    vids = {(item_id, bonus, species): vid for vid, item_id, bonus, species in conn.execute(
        "SELECT id, item_id, bonus_key, pet_species FROM variants")}
    averages: dict = {}
    for k in range(LAUNCH_DAYS, 0, -1):
        premium = 1 + 0.45 * (k / LAUNCH_DAYS) ** 2
        prices = {}
        for key, _name, _hid, faction, price_mult, _supply in HOUSES:
            for row in catalog:
                if (faction, row["id"]) == NEW_LISTING[:2]:
                    continue  # a brand-new listing has no long history
                for bonus, variant_mult in VARIANTS.get(row["id"], [((), 1.0)]):
                    vid = vids.get((row["id"], ":".join(str(b) for b in sorted(bonus)), 0))
                    if vid is not None:
                        base = row["base"] * price_mult * variant_mult * premium
                        prices[(sources[key], vid)] = _floor(rng, base, -24 * k + 12, phases[(faction, row["id"])], 0.05)
        longterm.fold(averages, first_day - k * DAY, prices, settings.longterm_half_life)
    with conn:
        conn.executemany(longterm.UPSERT, longterm.rows(averages, averages))


def build(path: Path, settings, *, days: int = 10, seed: int = 7, log=print) -> Path:
    path = Path(path)
    for suffix in ("", "-wal", "-shm"):
        Path(str(path) + suffix).unlink(missing_ok=True)
    conn = db.connect(path)
    rng = random.Random(seed)
    ids = _Ids()

    known = json.loads(ITEM_DATA.read_text(encoding="utf-8"))
    items.save_items(conn, known)
    with conn:
        conn.executemany("UPDATE items SET icon = ? WHERE id = ?", [(ICON.format(r["icon"]), r["id"]) for r in known])
    catalog = known + [{"id": i, "kind": kind, "base": base, "supply": supply} for i, kind, base, supply in UNKNOWN]
    sources = {house[0]: db.upsert_source(conn, house[0], house[1], "house", house_id=house[2],
                                          ruleset="normal", faction=house[3])["id"] for house in HOUSES}
    phases = {(house[3], row["id"]): rng.uniform(0, 2 * math.pi) for house in HOUSES for row in catalog}

    hours = days * 24
    end = int(time.time()) // 3600 * 3600
    for hour in range(hours + 1):
        taken_at = end - (hours - hour) * 3600
        for house in HOUSES:
            _sell_some(conn, rng, sources[house[0]], taken_at)
            auctions = _house_auctions(rng, ids, catalog, phases, house, hour, hours)
            # every demo snapshot has new auction ids, so comparing them would call everything sold
            collect.ingest(conn, sources[house[0]], auctions, taken_at, settings, fetched_at=taken_at + 300,
                           detect_sales=False, sales_gap=3600 if hour else None)  # _sell_some covers the hour
            if hour >= hours - sales.OUTCOME_DAYS * 24:
                _end_some(conn, rng, sources[house[0]], taken_at)
        if hour % 48 == 0 and hour < hours:
            log(f"  demo: day {hour // 24 + 1}/{days}")
    with conn:  # the brand-new Forever items stay unknown, like they are in Blizzard's item data today
        conn.executemany("UPDATE items SET missing = 0, name = NULL WHERE id = ?", [(i,) for i, *_ in UNKNOWN])
    if settings.longterm_half_life > 0:
        _seed_longterm(conn, rng, catalog, phases, sources, (end - hours * 3600) // DAY * DAY, settings)
        longterm.update(conn, settings, now=end)  # then the days above, like a real run would
    db.meta_set(conn, "demo", "1")
    conn.close()
    return path
