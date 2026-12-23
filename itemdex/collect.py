"""Fetch auction-house snapshots and turn them into per-item price stats.

Forever: per house           GET /data/wow/ruleset/{id}/auctions/{house} (+ /commodities)  see forever.py
Retail:  region commodities  GET /data/wow/auctions/commodities          (mats, consumables...)
         per connected realm GET /data/wow/connected-realm/{id}/auctions  (gear, pets, mounts...)
Classic: per faction house   GET /data/wow/connected-realm/{id}/auctions/{house}
Blizzard refreshes these about once an hour.
"""
from __future__ import annotations

import concurrent.futures as cf
import email.utils
import json
import re
import statistics
import threading
import time
import traceback
from collections import defaultdict
from contextlib import closing
from dataclasses import dataclass

from . import analyze, categories, db, forever, items, retention, sales, stats
from .api import ApiError, NotFound

LADDER_LEVELS = 25  # cheapest price levels kept per item for the "current listings" view


@dataclass
class SourceSpec:
    key: str
    name: str
    kind: str  # commodities | realm | house
    path: str
    realm_id: int | None = None
    house_id: int | None = None
    commodities_path: str | None = None  # Forever: each house also has a commodities endpoint
    ruleset: str | None = None
    faction: str | None = None


def variant_key(item: dict) -> tuple[int, str, int]:
    """(item id, bonus key, pet species). Bonus IDs change item level, sockets etc., so
    an item with different bonuses is priced separately. Pets are told apart by species."""
    item_id = int(item["id"])
    species = int(item.get("pet_species_id") or 0)
    if species:
        return item_id, "", species
    bonus = ":".join(str(b) for b in sorted(item.get("bonus_lists") or []))
    rand = item.get("rand")  # Classic random enchants ("of the Bear")
    if rand:
        bonus = f"{bonus}|r{rand}" if bonus else f"r{rand}"
    return item_id, bonus, 0


def unit_price(auction: dict) -> int | None:
    if auction.get("unit_price"):
        return int(auction["unit_price"])
    if auction.get("buyout"):
        # Retail realm auctions are almost always quantity 1; Classic buyouts cover the whole stack.
        qty = int(auction.get("quantity") or 1)
        return max(1, int(auction["buyout"]) // max(qty, 1))
    return None  # bid-only: can't be bought outright


def group_auctions(auctions) -> dict[tuple, list[tuple[int, int]]]:
    groups: dict[tuple, list[tuple[int, int]]] = defaultdict(list)
    for auction in auctions:
        item = auction.get("item") or {}
        if not item.get("id"):
            continue
        qty = int(auction.get("quantity") or 1)
        price = unit_price(auction)
        if qty <= 0 or not price or price <= 0:
            continue
        groups[variant_key(item)].append((price, qty))
    return groups


def ingest(conn, source_id: int, auctions: list, taken_at: int, settings, *,
           last_modified: str | None = None, fetched_at: int | None = None,
           detect_sales: bool = True, sales_gap: int | None = None) -> tuple[int, int]:
    """Store one snapshot. Returns (variants priced, deals flagged). Comparing it with the one
    stored before estimates what sold in between (sales.py). Without that comparison, sales_gap
    says how many seconds sales stored some other way cover (the demo writes made-up ones)."""
    groups = group_auctions(auctions)
    valid = [a for a in auctions if (a.get("item") or {}).get("id") and int(a.get("quantity") or 1) > 0]
    vids = db.variant_ids(conn, {variant_key(a["item"]) for a in valid} | set(groups))
    raw_rows = []
    for n, a in enumerate(valid):
        qty = int(a.get("quantity") or 1)
        unit = unit_price(a)
        buyout = int(a["buyout"]) if a.get("buyout") else (unit * qty if unit else None)
        raw_rows.append((source_id, int(a.get("id") or -(n + 1)), vids[variant_key(a["item"])], int(a["item"]["id"]),
                         qty, unit, buyout, int(a["bid"]) if a.get("bid") else None, a.get("time_left")))
    summaries, stat_rows, ladder_rows = {}, [], []
    for key, listings in groups.items():
        vid = vids[key]
        s = stats.summarize(listings)
        summaries[vid] = (key[0], s)
        stat_rows.append((source_id, vid, taken_at, s.min_price, s.market, s.median, s.quantity, s.auctions))
        ladder_rows.extend((source_id, vid, price, qty, n) for price, qty, n in s.levels[:LADDER_LEVELS])
    sold: dict = {}
    ended: dict = {}  # auctions gone since the snapshot before: {variant: [(price, share bought, first seen, bought)]}
    progress: dict = {}  # auctions still up that sold some since: {auction: units bought from it so far}
    previous = conn.execute("SELECT last_taken_at FROM sources WHERE id = ?", (source_id,)).fetchone()
    if detect_sales and previous and previous[0] and 0 < taken_at - previous[0] <= sales.MAX_GAP:
        sales_gap = taken_at - previous[0]  # what the estimate covers
        sold = sales.detect(conn, source_id, {r[1]: r[4] for r in raw_rows if r[1] > 0}, sales_gap, ended, progress)
    # When each auction first showed up: as the snapshot before had it, or this snapshot for auctions
    # new since then; unknown (NULL) when there's no snapshot just before to tell. And the units
    # bought from it so far, carried on.
    seen_before = {aid: (first_seen, bought) for aid, first_seen, bought in conn.execute(
        "SELECT auction_id, first_seen, bought FROM auctions WHERE source_id = ? AND auction_id > 0", (source_id,))}
    new_since = taken_at if sales_gap is not None else None
    raw_rows = [r + ((seen_before[r[1]][0] if r[1] in seen_before else (new_since if r[1] > 0 else None)),
                     progress.get(r[1], seen_before[r[1]][1] if r[1] in seen_before else 0)) for r in raw_rows]
    outcome_rows, hour_rows = _outcomes(conn, source_id, taken_at, ended)
    with conn:
        conn.executemany("INSERT OR REPLACE INTO sales (source_id, variant_id, taken_at, quantity, value, price) "
                         "VALUES (?, ?, ?, ?, ?, ?)",
                         [(source_id, vid, taken_at, units, value, price) for vid, (units, value, price) in sold.items()])
        conn.executemany("INSERT INTO outcomes VALUES (?, ?, ?, ?, ?, ?, ?, ?) "
                         "ON CONFLICT(source_id, variant_id, day, bucket) DO UPDATE SET ended = ended + excluded.ended, "
                         "sold = sold + excluded.sold, hours = hours + excluded.hours, timed = timed + excluded.timed",
                         outcome_rows)
        conn.executemany("INSERT INTO listing_hours VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) "
                         "ON CONFLICT(source_id, class_id, day, hour, bucket) DO UPDATE SET "
                         "ended = ended + excluded.ended, sold = sold + excluded.sold, "
                         "hours = hours + excluded.hours, timed = timed + excluded.timed", hour_rows)
        conn.executemany("INSERT OR IGNORE INTO items (id) VALUES (?)", [(i,) for i in {r[3] for r in raw_rows}])
        conn.executemany("INSERT OR IGNORE INTO pets (species_id) VALUES (?)",
                         [(sp,) for sp in {k[2] for k in groups if k[2]}])
        conn.execute("INSERT OR REPLACE INTO snapshots (source_id, taken_at, fetched_at, auctions, variants, sales_gap) "
                     "VALUES (?, ?, ?, ?, ?, ?)",
                     (source_id, taken_at, fetched_at or int(time.time()), len(auctions), len(groups), sales_gap))
        conn.executemany("INSERT OR REPLACE INTO stats VALUES (?, ?, ?, ?, ?, ?, ?, ?)", stat_rows)
        conn.execute("DELETE FROM ladder WHERE source_id = ?", (source_id,))
        conn.executemany("INSERT INTO ladder VALUES (?, ?, ?, ?, ?)", ladder_rows)
        conn.execute("DELETE FROM auctions WHERE source_id = ?", (source_id,))
        conn.executemany("INSERT OR REPLACE INTO auctions (source_id, auction_id, variant_id, item_id, quantity, "
                         "unit_price, buyout, bid, time_left, first_seen, bought) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                         raw_rows)
        conn.execute("UPDATE sources SET last_modified = ?, last_taken_at = ?, last_auctions = ? WHERE id = ?",
                     (last_modified, taken_at, len(auctions), source_id))
    flagged = analyze.refresh_current(conn, source_id, taken_at, summaries, settings)
    return len(groups), flagged


def _outcomes(conn, source_id: int, taken_at: int, ended: dict) -> tuple[list, list]:
    """Rows to add to `outcomes` (per item) and `listing_hours` (per category and listing hour) for
    the auctions that ended at this snapshot. Each price is put against the item's regular price,
    or its market price while it has none, as the snapshot before had them."""
    if not ended:
        return [], []
    reference, category = {}, {}
    for vid, normal, market, class_id in conn.execute(
            f"SELECT c.variant_id, c.normal, c.market, {categories.CLASS_SQL} FROM current c "
            "LEFT JOIN items i ON i.id = c.item_id AND i.name IS NOT NULL WHERE c.source_id = ?", (source_id,)):
        reference[vid] = normal or market
        category[vid] = -1 if class_id is None else class_id
    day = taken_at // 86400 * 86400
    per_item: dict = {}
    per_hour: dict = {}
    for vid, gone in ended.items():
        for price, share, first_seen, bought in gone:  # share: of its units, bought; bought: the last of them
            bucket = sales.price_bucket(price, reference.get(vid))
            if bucket is None:
                continue
            age = round((taken_at - first_seen) / 3600) if bought and first_seen else None
            counts = per_item.setdefault((vid, bucket), [0, 0, 0, 0])
            counts[0] += 1
            counts[1] += share
            if age is not None:
                counts[2] += age
                counts[3] += 1
            if first_seen:  # listed in the hour before the first snapshot that has it: the middle of that hour
                hour = (first_seen - 1800) // 3600 % 24
                counts = per_hour.setdefault((category.get(vid, -1), hour, bucket), [0, 0, 0, 0])
                counts[0] += 1
                counts[1] += share
                if age is not None:
                    counts[2] += age
                    counts[3] += 1
    return ([(source_id, vid, day, bucket, *c) for (vid, bucket), c in per_item.items()],
            [(source_id, cls, day, hour, bucket, *c) for (cls, hour, bucket), c in per_hour.items()])


# --- realms and sources ------------------------------------------------------------------

def slugify(name: str) -> str:
    return re.sub(r"[^a-z0-9-]", "", name.strip().lower().replace(" ", "-"))


def _realm_names(d: dict, locale: str) -> list[str]:
    return sorted(n for n in (items.localized(r.get("name"), locale) for r in d.get("realms") or []) if n)


def realm_info(conn, api, settings, realm: str) -> dict:
    """Resolve a connected-realm id or a realm name/slug to {"id", "name"} (cached)."""
    cache_key = f"realm:{settings.namespace('dynamic')}:{realm.strip().lower()}"
    cached = db.meta_get(conn, cache_key)
    if cached:
        return json.loads(cached)
    if realm.strip().isdigit():
        crid = int(realm)
    else:
        d = api.dynamic(f"/data/wow/realm/{slugify(realm)}").data
        m = re.search(r"connected-realm/(\d+)", (d.get("connected_realm") or {}).get("href", ""))
        if not m:
            raise ApiError(f"couldn't find the connected realm for {realm!r}")
        crid = int(m.group(1))
    names = _realm_names(api.dynamic(f"/data/wow/connected-realm/{crid}").data, settings.locale)
    info = {"id": crid, "name": " / ".join(names) or f"Connected realm {crid}"}
    db.meta_set(conn, cache_key, json.dumps(info))
    return info


def classic_houses(conn, api, settings, crid: int) -> list[tuple[int, str]]:
    cache_key = f"houses:{settings.namespace('dynamic')}:{crid}"
    cached = db.meta_get(conn, cache_key)
    if cached:
        return [tuple(h) for h in json.loads(cached)]
    d = api.dynamic(f"/data/wow/connected-realm/{crid}/auctions/index").data
    houses = [(int(h["id"]), items.localized(h.get("name"), settings.locale) or f"House {h['id']}")
              for h in d.get("auctions") or [] if "id" in h]
    db.meta_set(conn, cache_key, json.dumps(houses))
    return houses


def _house_wanted(wanted: list[str], house_id: int, name: str) -> bool:
    name = name.lower()
    return any(w == str(house_id) or w.lower() in name for w in wanted)


def resolve_sources(conn, api, settings) -> list[SourceSpec]:
    if settings.is_forever:
        return forever.resolve_sources(conn, api, settings, SourceSpec)
    specs = []
    if settings.is_retail and settings.commodities:
        specs.append(SourceSpec("commodities", f"{settings.region.upper()} commodities (region-wide)",
                                "commodities", "/data/wow/auctions/commodities"))
    for realm in settings.realms:
        info = realm_info(conn, api, settings, realm)
        crid = info["id"]
        if settings.is_retail:
            specs.append(SourceSpec(f"realm:{crid}", info["name"], "realm",
                                    f"/data/wow/connected-realm/{crid}/auctions", realm_id=crid))
            continue
        for house_id, house_name in classic_houses(conn, api, settings, crid):
            if settings.houses and not _house_wanted(settings.houses, house_id, house_name):
                continue
            specs.append(SourceSpec(f"realm:{crid}:house:{house_id}", f"{info['name']} - {house_name}", "house",
                                    f"/data/wow/connected-realm/{crid}/auctions/{house_id}",
                                    realm_id=crid, house_id=house_id))
    return specs


def list_connected_realms(api, settings) -> list[tuple[int, list[str], str]]:
    """[(connected realm id, realm names, population)] for the `realms` command."""
    out = []
    try:
        resp = api.dynamic("/data/wow/search/connected-realm", localized=False,
                           params={"orderby": "id", "_pageSize": 1000})
        for result in (resp.data or {}).get("results") or []:
            d = result.get("data") or {}
            pop = items.localized((d.get("population") or {}).get("name"), settings.locale) or ""
            out.append((int(d["id"]), _realm_names(d, settings.locale), pop))
    except (ApiError, KeyError, ValueError):
        out = []
    if not out:  # fall back to the index plus one request per connected realm
        index = api.dynamic("/data/wow/connected-realm/index", localized=False).data or {}
        ids = []
        for link in index.get("connected_realms") or []:
            m = re.search(r"connected-realm/(\d+)", link.get("href", ""))
            if m:
                ids.append(int(m.group(1)))

        def one(crid):
            d = api.dynamic(f"/data/wow/connected-realm/{crid}").data
            pop = items.localized((d.get("population") or {}).get("name"), settings.locale) or ""
            return crid, _realm_names(d, settings.locale), pop

        with cf.ThreadPoolExecutor(max_workers=8) as pool:
            out = list(pool.map(one, ids))
    return sorted(out, key=lambda r: (r[1][0].lower() if r[1] else "", r[0]))


# --- collecting --------------------------------------------------------------------------

def _http_time(value: str | None) -> int | None:
    if not value:
        return None
    try:
        return int(email.utils.parsedate_to_datetime(value).timestamp())
    except (TypeError, ValueError, IndexError):
        return None


PLAYER_WORDS = ("owner", "seller", "bidder", "player", "character")  # field names that would mean player data


def note_fields(conn, spec: SourceSpec, kind: str, auctions: list, log=print) -> str:
    """Which fields Blizzard's auction data has (every auction's, the item's in brackets). Logged
    the first time and whenever they change, and kept for /api/status: a check that the data
    carries no player names (Blizzard dropped sellers in 2019), and a heads-up when the format
    changes. Itemdex only ever reads the fields it prices with."""
    top: set = set()
    inner: set = set()
    for auction in auctions:
        top.update(auction)
        inner.update(auction.get("item") or {})
    fields = ", ".join(sorted(top - {"item"}) + ([f"item({', '.join(sorted(inner))})"] if inner else []))
    key = f"fields:{spec.key}:{kind}"
    if not auctions or db.meta_get(conn, key) == fields:
        return fields
    db.meta_set(conn, key, fields)
    log(f"  {spec.name} {kind}: fields {fields}")
    players = sorted(f for f in top | inner if any(word in f.lower() for word in PLAYER_WORDS))
    if players:
        log(f"  {spec.name} {kind}: these look like player data (not stored): {', '.join(players)}")
    return fields


def collect_source(conn, api, settings, spec: SourceSpec, *, force: bool = False, log=print) -> str:
    src = db.upsert_source(conn, spec.key, spec.name, spec.kind, spec.realm_id, spec.house_id,
                           spec.ruleset, spec.faction)
    since = None if force else src["last_modified"]
    started = time.monotonic()
    resp = api.dynamic(spec.path, if_modified_since=since, timeout=300, localized=False)
    if resp.status == 304:
        return "no new snapshot yet"
    last_modified = resp.last_modified
    if not force and last_modified and last_modified == src["last_modified"]:
        return "no new snapshot yet"
    if not force and not last_modified and src["last_taken_at"] and time.time() - src["last_taken_at"] < 45 * 60:
        # No Last-Modified header to tell snapshots apart: don't store the same one every poll.
        return "no new snapshot yet (no Last-Modified header; waiting about an hour between snapshots)"
    taken_at = _http_time(last_modified) or int(time.time())
    if not force and src["last_taken_at"] and taken_at <= src["last_taken_at"]:
        return "no new snapshot yet"
    auctions = list((resp.data or {}).get("auctions") or [])  # empty houses have no "auctions" at all
    note_fields(conn, spec, "auctions", auctions, log)
    if spec.commodities_path:
        try:
            commodities = (api.dynamic(spec.commodities_path, timeout=300, localized=False).data or {}).get("auctions") or []
        except NotFound:
            commodities = []  # empty houses 404 here
        note_fields(conn, spec, "commodities", commodities, log)
        auctions += commodities
    priced, flagged = ingest(conn, src["id"], auctions, taken_at, settings, last_modified=last_modified)
    return (f"{len(auctions):,} auctions, {priced:,} items priced, {flagged} flagged "
            f"({time.monotonic() - started:.0f}s)")


# One auction check at a time: the background collector and the website's Check-now button
# both use it, so the two never store the same snapshot side by side.
CHECK_LOCK = threading.Lock()
PUBLISH_EVERY = 3600  # Blizzard publishes a snapshot about once an hour, on the same minute each hour


def is_new(result: str) -> bool:
    """Whether a house's line in a check's report means a new snapshot was stored."""
    return not result.startswith(("no new", "failed"))


def publish_interval(conn) -> int:
    """The usual seconds between Blizzard's snapshots, from the last day of them."""
    gaps = []
    for (source_id,) in conn.execute("SELECT id FROM sources").fetchall():
        times = [r[0] for r in conn.execute(
            "SELECT taken_at FROM snapshots WHERE source_id = ? ORDER BY taken_at DESC LIMIT 25", (source_id,))]
        gaps += [newer - older for newer, older in zip(times, times[1:])]
    if not gaps:
        return PUBLISH_EVERY
    return max(300, min(int(statistics.median(gaps)), 3 * PUBLISH_EVERY))  # gaps from downtime aside


def next_due(conn) -> int | None:
    """When Blizzard's next snapshot should be out: the newest one plus the usual gap."""
    newest = conn.execute("SELECT MAX(last_taken_at) FROM sources").fetchone()[0]
    return newest + publish_interval(conn) if newest else None


def retire_untracked(conn, keys: list, log=print) -> None:
    """Houses no longer tracked (WOW_RULESET or WOW_HOUSES changed) leave the website: their
    listings go now, their price history stays until the 30-day limit removes it. Tracking one
    again brings it back (db.upsert_source)."""
    marks = ", ".join("?" * len(keys))
    gone = conn.execute(f"SELECT id, name FROM sources WHERE active = 1 AND key NOT IN ({marks})", keys).fetchall()
    if not gone:
        return
    with conn:
        for source_id, _ in gone:
            for table in ("current", "ladder", "auctions", "sold_week"):
                conn.execute(f"DELETE FROM {table} WHERE source_id = ?", (source_id,))
            # forgetting when it was fetched means tracking it again downloads it afresh (as retention does)
            conn.execute("UPDATE sources SET active = 0, last_modified = NULL, last_taken_at = NULL WHERE id = ?",
                         (source_id,))
    log(f"  no longer tracked, so off the website: {', '.join(name for _, name in gone)}")


def check_auctions(conn, api, settings, *, force: bool = False, log=print) -> dict:
    """Ask Blizzard for every house's newest snapshot and store the ones not stored yet.
    Returns {source key: what happened}."""
    with CHECK_LOCK:
        specs = resolve_sources(conn, api, settings)
        if not specs:
            raise SystemExit("Nothing to collect: set WOW_REALMS in .env (and/or WOW_COMMODITIES=1 for retail).")
        retire_untracked(conn, [spec.key for spec in specs], log=log)
        analyze.rebuild_current(conn, settings, log=log)  # once, after the deal rules change
        report = {}
        for spec in specs:
            try:
                report[spec.key] = collect_source(conn, api, settings, spec, force=force, log=log)
            except ApiError as e:
                report[spec.key] = f"failed: {e}"
            log(f"  {spec.name}: {report[spec.key]}")
        return report


class CheckNow:
    """The website's Check-now button: one auction check right away, instead of at the background
    collector's next round. When nothing changed it costs one request per house (If-Modified-Since).
    One runs at a time, and however often people click, Blizzard is asked at most once a minute:
    a click within the minute gets the last answer."""

    COOLDOWN = 60  # seconds from the end of one check to the start of the next

    def __init__(self, settings, make_api, *, item_budget: float = 20, log=print):
        self.settings, self.make_api, self.item_budget, self.log = settings, make_api, item_budget, log
        self._lock = threading.Lock()
        self._state = {"running": False, "started_at": None, "finished_at": None,
                       "new": False, "failed": [], "error": None}

    def state(self) -> dict:
        with self._lock:
            return {**self._state, "failed": list(self._state["failed"])}

    def start(self) -> bool:
        """Start a check in the background, unless one is running or the last one ended under a
        minute ago. True if it started."""
        with self._lock:
            ended = self._state["finished_at"]
            if self._state["running"] or (ended and time.time() - ended < self.COOLDOWN):
                return False
            self._state = {"running": True, "started_at": int(time.time()), "finished_at": None,
                           "new": False, "failed": [], "error": None}
        threading.Thread(target=self._run, name="check-now", daemon=True).start()
        return True

    def _run(self) -> None:
        new, failed, error = False, [], None
        log = lambda message: self.log(f"check now: {message.strip()}")  # noqa: E731
        try:
            api = self.make_api(self.settings)
            with closing(db.connect(self.settings.db_path)) as conn:
                report = check_auctions(conn, api, self.settings, log=log)
                names = dict(conn.execute("SELECT key, name FROM sources").fetchall())
                new = any(is_new(result) for result in report.values())
                failed = [names.get(key, key) for key, result in report.items() if result.startswith("failed")]
                if new:  # names and icons for items listed for the first time
                    items.sync_listed(conn, api, self.settings, budget=self.item_budget, log=log)
        except (ApiError, SystemExit) as e:
            error = str(e)
        except Exception:  # noqa: BLE001 - say so on the page and in the log; the site stays up
            self.log(traceback.format_exc().rstrip())
            error = "unexpected error (details in the server log)"
        with self._lock:
            self._state.update(running=False, finished_at=int(time.time()), new=new, failed=failed, error=error)


def collect_all(conn, api, settings, *, force: bool = False, item_budget: float = 120, log=print) -> dict:
    report = check_auctions(conn, api, settings, force=force, log=log)
    items.sync_listed(conn, api, settings, budget=item_budget, log=log)
    items.fill_tooltips(conn, api, settings, budget=item_budget, log=log)
    items.refresh_stale(conn, api, settings, budget=item_budget, log=log)
    items.sync_pets(conn, api, settings, log=log)
    removed = retention.enforce(conn, settings)
    if removed:
        log(f"  30-day limit: removed {retention.describe(removed)}")
    return report
