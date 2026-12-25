"""Local web UI: a JSON API plus a static single-page app (standard library only)."""
from __future__ import annotations

import json
import math
import os
import re
import sqlite3
import threading
import time
import traceback
import webbrowser
from collections import deque
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from . import addon, analyze, buying, categories, collect, corner, db, journeys, lab, levels, retention, suffixes

QUALITIES = ["POOR", "COMMON", "UNCOMMON", "RARE", "EPIC", "LEGENDARY", "ARTIFACT", "HEIRLOOM"]
# Equipment slots in body order. Some API inventory types share one in-game slot.
SLOTS = {
    "HEAD": "Head", "NECK": "Neck", "SHOULDER": "Shoulder", "CLOAK": "Cloak", "CHEST": "Chest", "BODY": "Shirt",
    "TABARD": "Tabard", "WRIST": "Wrist", "HAND": "Hands", "WAIST": "Waist", "LEGS": "Legs", "FEET": "Feet",
    "FINGER": "Ring", "TRINKET": "Trinket", "WEAPONMAINHAND": "Main Hand", "WEAPON": "One-Hand",
    "WEAPONOFFHAND": "Off Hand", "SHIELD": "Shield", "HOLDABLE": "Held In Off-hand", "TWOHWEAPON": "Two-Hand",
    "RANGED": "Ranged", "THROWN": "Thrown", "RELIC": "Relic", "AMMO": "Ammo", "BAG": "Bag",
}
SLOT_ALIASES = {"ROBE": "CHEST", "RANGEDRIGHT": "RANGED"}  # same slot in game
ARMOR = categories.ARMOR
TIME_LEFT = {"SHORT": "Short", "MEDIUM": "Medium", "LONG": "Long", "VERY_LONG": "Very long"}

STATIC_DIR = Path(__file__).resolve().parent / "static"
MAX_POST = 1_000_000  # bytes: a shopping list of a couple of thousand items
OWN_LIST = "What you ticked on the website and sent to the game. Itemdex Sync keeps its prices fresh."
CONTENT_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".svg": "image/svg+xml",
    ".png": "image/png",
    ".md": "text/markdown; charset=utf-8",  # the Lab's documents
}


class BadRequest(ValueError):
    pass


class Missing(LookupError):
    pass


class TooMany(Exception):
    pass


class Pace:
    """At most `most` in `seconds` for each of whoever asks: journeys come from other people's PCs."""

    def __init__(self, most: int, seconds: float):
        self.most, self.seconds, self.seen, self.lock = most, seconds, {}, threading.Lock()

    def take(self, who: str) -> bool:
        now = time.monotonic()
        with self.lock:
            if len(self.seen) > 5000:  # who hasn't been here lately is forgotten
                self.seen = {k: t for k, t in self.seen.items() if t and t[-1] > now - self.seconds}
            times = self.seen.setdefault(who, deque())
            while times and times[0] <= now - self.seconds:
                times.popleft()
            if len(times) >= self.most:
                return False
            times.append(now)
            return True


def _int(q: dict, key: str, default=None, lo=None, hi=None):
    raw = q.get(key)
    if raw in (None, ""):
        return default
    try:
        value = int(raw)
    except ValueError:
        raise BadRequest(f"{key} must be a whole number") from None
    if lo is not None:
        value = max(lo, value)
    if hi is not None:
        value = min(hi, value)
    return value


def _float(q: dict, key: str, default=None):
    raw = q.get(key)
    if raw in (None, ""):
        return default
    try:
        value = float(raw)
    except ValueError:
        raise BadRequest(f"{key} must be a number") from None
    if not math.isfinite(value):
        raise BadRequest(f"{key} must be a finite number")
    return value


def _choice(q: dict, key: str, options: tuple, default: str) -> str:
    value = q.get(key) or default
    if value not in options:
        raise BadRequest(f"{key} must be one of {', '.join(options)}")
    return value


class Api:
    def __init__(self, settings, check=None):
        self.settings = settings
        self.db_path = Path(settings.db_path)
        self.check = check  # collect.CheckNow when this process collects, else None (no Check-now button)
        db.connect(self.db_path).close()  # create the schema once
        # who's getting rich: players' own data, in its own file; JOURNEY_HIDE takes a player's page off the site
        self.journeys_path = journeys.beside(self.db_path)
        journeys.connect(self.journeys_path, init=True).close()
        self.hidden = frozenset(filter(None, re.split(r"[\s,]+", os.environ.get("JOURNEY_HIDE", ""))))
        self.sends, self.joins = Pace(40, 600), Pace(10, 86400)
        self.rich, self.rich_new, self.rich_lock = (None, 0.0, 0.0), False, threading.Lock()  # see get_journeys
        self.ranking, self.corner_lock = {}, threading.Lock()  # house -> the thread that looks for a shelf: see _corners
        self.looks: dict = {}  # house -> what a live look in the game goes by: see _live

    def handle(self, route: str, q: dict):
        name = route.replace("/", "_")
        fn = getattr(self, f"get_{name}", None) if name.isidentifier() else None
        if fn is None:
            raise Missing(f"unknown endpoint /api/{route}")
        with closing(db.connect(self.db_path, init=False)) as conn:
            return fn(conn, q)

    def get_status(self, conn, q):
        s = self.settings
        sources = [dict(r) for r in conn.execute("""
            SELECT s.id, s.key, s.name, s.kind, s.ruleset, s.faction, s.last_taken_at, s.last_auctions,
                   (SELECT COUNT(*) FROM current c WHERE c.source_id = s.id) AS listed,
                   (SELECT MAX(samples) FROM current c WHERE c.source_id = s.id) AS max_samples
            FROM sources s WHERE s.active = 1 ORDER BY s.kind != 'commodities', s.ruleset, s.house_id, s.name""")]
        total, named, icons = conn.execute(
            "SELECT COUNT(*), COUNT(name), COALESCE(SUM(icon IS NOT NULL AND icon != ''), 0) FROM items").fetchone()
        return {
            "now": int(time.time()),
            "demo": db.meta_get(conn, "demo") == "1",
            "region": s.region, "flavor": s.flavor,
            "sources": sources,
            "next_due": collect.next_due(conn),  # when Blizzard's next snapshot should be out
            "auction_fields": self._auction_fields(conn, {src["key"] for src in sources}),
            "check": self.check.state() if self.check else None,
            "items": {"total": total, "named": named, "icons": icons},
            "defaults": {"sigma": s.deal_sigma, "discount": s.deal_discount, "gap": s.gap_discount,
                         "min_value": s.min_value, "min_samples": s.min_samples, "baseline_days": s.baseline_days},
        }

    @staticmethod
    def _auction_fields(conn, tracked: set) -> dict:
        """{"house key:endpoint": its fields} for the houses tracked now, as Blizzard's auction data
        last had them (collect.note_fields)."""
        out = {}
        for key, value in conn.execute("SELECT key, value FROM meta WHERE key LIKE 'fields:%' ORDER BY key"):
            house, _, kind = key[len("fields:"):].rpartition(":")
            if house in tracked:
                out[f"{house}:{kind}"] = value
        return out

    def get_check(self, conn, q):
        """The Check-now button: is a check running, what did the last one find, what's next."""
        if self.check is None:
            raise Missing("this site isn't collecting auction data, so there's nothing to check")
        newest = conn.execute("SELECT MAX(last_taken_at) FROM sources").fetchone()[0]
        return {**self.check.state(), "now": int(time.time()), "newest": newest, "next_due": collect.next_due(conn)}

    def check_now(self) -> dict:
        """Start a check for new snapshots (POST /api/check). A click within a minute of the last
        check gets that check's answer instead: started is False."""
        if self.check is None:
            raise Missing("this site isn't collecting auction data, so there's nothing to check")
        started = self.check.start()
        with closing(db.connect(self.db_path, init=False)) as conn:
            return {**self.get_check(conn, {}), "started": started}

    def get_classes(self, conn, q):
        """Item categories for the filters, in the in-game auction house's order and with its names."""
        rows = conn.execute(
            f"SELECT {categories.CLASS_SQL} AS id, MIN(i.class_name) AS name, COUNT(*) AS n FROM items i "
            "WHERE i.class_id IS NOT NULL AND i.missing = 0 GROUP BY 1").fetchall()
        return sorted(({**dict(r), "name": categories.NAMES.get(r["id"]) or r["name"]} for r in rows),
                      key=lambda c: categories.class_order(c["id"]))

    def get_deals(self, conn, q):
        discount, gap = _float(q, "discount"), _float(q, "gap")
        deals, total = analyze.find_deals(
            conn, self.settings,
            source_id=_int(q, "source"),
            direction=_choice(q, "direction", ("low", "high"), "low"),
            signal=_choice(q, "signal", ("any", "history", "levels", "gap"), "any"),
            sigma=_float(q, "sigma"),
            discount=None if discount is None else discount / 100,
            gap=None if gap is None else gap / 100,
            min_value=_int(q, "min_value", None, 0),
            class_id=_int(q, "class"),
            text=(q.get("q") or "").strip() or None,
            sort=_choice(q, "sort", ("sigma", "discount", "profit", "value", "sure"), "sigma"),
            limit=_int(q, "limit", 200, 1, 1000),
            agree=_int(q, "agree", 1, 1, 3),  # cheap at least this many of the three ways (levels.ways)
        )
        return {"total": total, "deals": deals}

    def get_items(self, conn, q):
        text = (q.get("q") or "").strip()
        page, per = _int(q, "page", 1, 1), _int(q, "per", 48, 1, 200)
        sort = _choice(q, "sort", ("relevance", "price", "ilvl", "id"), "relevance")
        where, params, order_params = ["i.missing = 0"], [], []
        if text:
            like = f"%{analyze.escape_like(text)}%"
            if text.isdigit():
                where.append("(i.id = ? OR i.name LIKE ? ESCAPE '\\')")
                params += [int(text), like]
            else:
                where.append("i.name LIKE ? ESCAPE '\\'")
                params.append(like)
        class_id = _int(q, "class")
        if class_id is not None:
            where.append(categories.condition(class_id))
        if q.get("listed") == "1":
            where.append("c.item_id IS NOT NULL")
        base = ("FROM items i LEFT JOIN (SELECT item_id, MIN(min_price) AS min_price, SUM(quantity) AS quantity "
                "FROM current GROUP BY item_id) c ON c.item_id = i.id WHERE " + " AND ".join(where))
        total = conn.execute(f"SELECT COUNT(*) {base}", params).fetchone()[0]
        if sort == "price":
            order = "c.min_price IS NULL, c.min_price DESC"
        elif sort == "ilvl":
            order = "i.item_level IS NULL, i.item_level DESC, i.name COLLATE NOCASE"
        elif sort == "id":
            order = "i.id"
        else:
            order = "c.item_id IS NULL, "
            if text:
                order += "(LOWER(i.name) = LOWER(?)) DESC, (i.name LIKE ? ESCAPE '\\') DESC, "
                order_params = [text, analyze.escape_like(text) + "%"]
            order += "i.name IS NULL, i.name COLLATE NOCASE, i.id"
        rows = conn.execute(
            f"SELECT i.id, i.name, i.quality, i.icon, i.item_level, i.class_name, i.subclass_name, "
            f"c.min_price, c.quantity {base} ORDER BY {order} LIMIT ? OFFSET ?",
            params + order_params + [per, (page - 1) * per]).fetchall()
        return {"total": total, "page": page, "per": per, "items": [dict(r) for r in rows]}

    def get_item(self, conn, q):
        item_id = _int(q, "id")
        if item_id is None:
            raise BadRequest("id is required")
        row = conn.execute("SELECT * FROM items WHERE id = ?", (item_id,)).fetchone()
        variants = conn.execute(
            "SELECT v.id, v.bonus_key, v.pet_species, p.name AS pet_name, p.icon AS pet_icon FROM variants v "
            "LEFT JOIN pets p ON v.pet_species != 0 AND p.species_id = v.pet_species WHERE v.item_id = ?",
            (item_id,)).fetchall()
        if row is None and not variants:
            raise Missing(f"item {item_id} is not in the itemdex")
        item = dict(row) if row else {"id": item_id}
        sources = {r["id"]: r["name"] for r in conn.execute("SELECT id, name FROM sources WHERE active = 1")}
        current = {(r["source_id"], r["variant_id"]): r
                   for r in conn.execute("SELECT * FROM current WHERE item_id = ?", (item_id,))}
        markets = []
        for v in variants:
            for sid, source_name in sources.items():
                cur = current.get((sid, v["id"]))
                last = cur or conn.execute(
                    "SELECT taken_at, min_price, market, quantity FROM stats WHERE source_id = ? AND variant_id = ? "
                    "ORDER BY taken_at DESC LIMIT 1", (sid, v["id"])).fetchone() or conn.execute(
                    "SELECT day AS taken_at, min_price, market, quantity FROM daily WHERE source_id = ? "
                    "AND variant_id = ? ORDER BY day DESC LIMIT 1", (sid, v["id"])).fetchone()
                if last is None:
                    continue
                pet = v["pet_species"]
                markets.append({
                    "source_id": sid, "source": source_name, "variant_id": v["id"],
                    "variant": analyze.variant_label(v["bonus_key"], pet),
                    "suffix": None if pet else suffixes.of_key(v["bonus_key"]),
                    "name": analyze.display_name(item.get("name"), item_id, v["pet_name"], pet, v["bonus_key"]),
                    "icon": (v["pet_icon"] or item.get("icon")) if pet else item.get("icon"),
                    "listed": cur is not None,
                    "taken_at": last["taken_at"], "min_price": last["min_price"],
                    "market": last["market"], "quantity": last["quantity"],
                })
        markets.sort(key=lambda m: (not m["listed"], -(m["quantity"] or 0)))
        return {"item": item, "markets": markets[:500], "total_markets": len(markets)}

    def get_tooltip(self, conn, q):
        """An item's tooltip as the game shows it: Blizzard's lines when the itemdex has them, else
        what it knows (slot, levels). A random suffix adds its name and the stats it gives."""
        item_id = _int(q, "item")
        if item_id is None:
            raise BadRequest("item is required")
        row = conn.execute("SELECT * FROM items WHERE id = ?", (item_id,)).fetchone()
        if row is None:
            raise Missing(f"item {item_id} is not in the itemdex")
        bonus_key = ""
        vid = _int(q, "variant")
        if vid is not None:
            v = conn.execute("SELECT bonus_key FROM variants WHERE id = ? AND item_id = ?", (vid, item_id)).fetchone()
            bonus_key = v["bonus_key"] if v else ""
        lines = json.loads(row["tooltip"]) if row["tooltip"] else []
        if not lines:
            slot = SLOTS.get(SLOT_ALIASES.get(row["inventory_type"] or "", row["inventory_type"] or ""))
            kind = row["subclass_name"] or row["class_name"]
            if slot or kind:
                lines.append([slot or kind, kind if slot else "", ""])
            if row["item_level"]:
                lines.append([f"Item Level {row['item_level']}", "", ""])
            if (row["required_level"] or 0) > 1:
                lines.append([f"Requires Level {row['required_level']}", "", ""])
        return {"id": item_id, "name": analyze.display_name(row["name"], item_id, bonus_key=bonus_key),
                "quality": row["quality"], "icon": row["icon"], "lines": lines,
                "suffix_stats": suffixes.stats_of(bonus_key), "sell_price": row["sell_price"]}

    def get_history(self, conn, q):
        sid, vid = _int(q, "source"), _int(q, "variant")
        if sid is None or vid is None:
            raise BadRequest("source and variant are required")
        days = _int(q, "days", 7, 0, 3650)
        src = conn.execute("SELECT last_taken_at FROM sources WHERE id = ?", (sid,)).fetchone()
        if src is None:
            raise Missing("unknown source")
        end = src["last_taken_at"] or int(time.time())
        start = end - days * 86400 if days else 0
        hourly = [dict(r) for r in conn.execute(
            "SELECT taken_at AS t, min_price AS min, market, median, quantity AS qty FROM stats "
            "WHERE source_id = ? AND variant_id = ? AND taken_at >= ? ORDER BY taken_at", (sid, vid, start))]
        first_hourly = hourly[0]["t"] if hourly else end + 1
        daily = [dict(r, daily=1) for r in conn.execute(
            "SELECT day + 43200 AS t, min_price AS min, market, median, quantity AS qty FROM daily "
            "WHERE source_id = ? AND variant_id = ? AND day + 86400 > ? AND day + 43200 < ? ORDER BY day",
            (sid, vid, start, first_hourly))]
        deals = [dict(r) for r in conn.execute(
            "SELECT taken_at AS t, price, normal, gap_ref, z, discount, gap, deal_qty FROM deal_log "
            "WHERE source_id = ? AND variant_id = ? AND taken_at >= ? ORDER BY taken_at", (sid, vid, start))]
        cur = conn.execute("SELECT * FROM current WHERE source_id = ? AND variant_id = ?", (sid, vid)).fetchone()
        ladder = [dict(r) for r in conn.execute(
            "SELECT price, quantity, auctions FROM ladder WHERE source_id = ? AND variant_id = ? ORDER BY price",
            (sid, vid))] if cur else []
        longterm = conn.execute("SELECT price, days, last_day FROM longterm WHERE source_id = ? AND variant_id = ?",
                                (sid, vid)).fetchone()
        s = self.settings
        cutoff = cur["cut"] if cur is not None else None  # set when refreshing `current` (analyze.deal_cutoff)
        if cur:  # which of the three ways the cheapest one is cheap, with the levels around it by name
            cur = {**dict(cur), "ways": levels.ways(cur, s.deal_discount)}
            levels.name_levels(conn, [cur])
        return {"points": daily + hourly, "deals": deals, "current": cur or None,
                "ladder": ladder, "cutoff": cutoff, "start": start, "end": end,
                "min_samples": s.min_samples, "longterm": dict(longterm) if longterm else None,
                "longterm_half_life": s.longterm_half_life}

    # --- auction house browser ------------------------------------------------------------

    def _source_id(self, conn, q) -> int:
        sid = _int(q, "source")
        if sid is not None:
            if conn.execute("SELECT 1 FROM sources WHERE id = ?", (sid,)).fetchone() is None:
                raise Missing("unknown auction house")
            return sid
        row = conn.execute("SELECT id FROM sources WHERE active = 1 "
                           "ORDER BY kind != 'commodities', ruleset, house_id, name LIMIT 1").fetchone()
        if row is None:
            raise Missing("No auction data yet. It appears after the collector's first run "
                          "(`python dex.py collect`, or a few minutes after a hosted site starts).")
        return row[0]

    def _deal_params(self, source: int) -> dict:
        s = self.settings
        return {"source": source, "sigma": s.deal_sigma, "discount": s.deal_discount, "gap": s.gap_discount,
                "min_value": s.min_value}

    # The deal tests with the default thresholds were made when `current` was refreshed: an item is
    # a deal when its cheapest listing is at or under its cutoff (analyze.deal_cutoff).
    DEAL_CONDITION = "(c.cut IS NOT NULL AND c.min_price <= c.cut)"

    # "Abjurer's Cloak of the Tiger": the name with its random suffix, so searches find either part
    FULL_NAME = "(i.name || ' ' || v.suffix)"

    def _ah_where(self, q, p: dict, *, item: str, price: str | None = None) -> list[str]:
        """Filters both auction house views share: name, category, slot, rarity, levels, and price
        when `price` names the column with the buyout per unit. `item` names the item id column."""
        where = []
        text = (q.get("q") or "").strip()
        if text:
            if q.get("exact") == "1":
                p["name"] = text
                cond = (f"i.name = :name COLLATE NOCASE OR pt.name = :name COLLATE NOCASE "
                        f"OR {self.FULL_NAME} = :name COLLATE NOCASE")
            else:
                p["like"] = f"%{analyze.escape_like(text)}%"
                cond = (f"i.name LIKE :like ESCAPE '\\' OR pt.name LIKE :like ESCAPE '\\' "
                        f"OR {self.FULL_NAME} LIKE :like ESCAPE '\\'")
            if text.isdigit():
                p["exact_id"] = int(text)
                cond += f" OR {item} = :exact_id"
            where.append(f"({cond})")
        class_id = _int(q, "class")
        if class_id == -1:
            where.append("i.name IS NULL")  # not in Blizzard's item data yet
        elif class_id is not None:
            where.append(categories.condition(class_id, _int(q, "subclass")))
        slot = (q.get("slot") or "").upper()
        if slot:
            if slot not in SLOTS:
                raise BadRequest("unknown slot")
            types = [slot] + [alias for alias, target in SLOT_ALIASES.items() if target == slot]
            where.append("i.inventory_type IN (" + ", ".join(f":slot{n}" for n in range(len(types))) + ")")
            p.update({f"slot{n}": value for n, value in enumerate(types)})
        quality = (q.get("quality") or "").upper()
        if quality:
            if quality not in QUALITIES:
                raise BadRequest("unknown quality")
            allowed = QUALITIES[QUALITIES.index(quality):]
            where.append("i.quality IN (" + ", ".join(f":q{n}" for n in range(len(allowed))) + ")")
            p.update({f"q{n}": value for n, value in enumerate(allowed)})
        # items Blizzard has no data for yet can't satisfy level filters, so they drop out
        for key, cond in (("lmin", "i.name IS NOT NULL AND COALESCE(i.required_level, 0) >= :lmin"),
                          ("lmax", "i.name IS NOT NULL AND COALESCE(i.required_level, 0) <= :lmax"),
                          ("imin", "i.item_level >= :imin"), ("imax", "i.item_level <= :imax"),
                          ("pmin", f"{price} >= :pmin"), ("pmax", f"{price} <= :pmax")):
            if price is None and key in ("pmin", "pmax"):
                continue
            value = _int(q, key, None, 0)
            if value is not None:
                where.append(cond)
                p[key] = value
        return where

    def get_ah(self, conn, q):
        """Current auctions grouped per item (variant), filtered and sorted like the in-game browser."""
        source = self._source_id(conn, q)
        page, per = _int(q, "page", 1, 1), _int(q, "per", 50, 1, 200)
        sort = _choice(q, "sort", ("name", "price", "qty", "level", "ilvl", "quality", "deal", "vendor", "sold"), "name")
        desc = _choice(q, "dir", ("asc", "desc"), "asc") == "desc"
        p = self._deal_params(source)
        where = self._ah_where(q, p, item="v.item_id", price="g.min_price")
        if q.get("deals") == "1":
            where.append(self.DEAL_CONDITION)
        if q.get("vendor") == "1":
            where.append("i.sell_price > 0 AND g.min_price < i.sell_price")

        # The grouping reads only the auctions_by_variant index, never the table: fast on big houses.
        body = f"""
            FROM (SELECT variant_id, MIN(unit_price) AS min_price,
                         MIN(CASE WHEN bid IS NOT NULL THEN (bid + quantity - 1) / quantity END) AS min_bid,
                         SUM(quantity) AS quantity, COUNT(*) AS auctions
                  FROM auctions WHERE source_id = :source GROUP BY variant_id) g
            JOIN variants v ON v.id = g.variant_id
            LEFT JOIN items i ON i.id = v.item_id
            LEFT JOIN pets pt ON v.pet_species != 0 AND pt.species_id = v.pet_species
            LEFT JOIN current c ON c.source_id = :source AND c.variant_id = g.variant_id
            {"WHERE " + " AND ".join(where) if where else ""}"""
        total = conn.execute(f"SELECT COUNT(*) {body}", p).fetchone()[0]
        way = "DESC" if desc else "ASC"
        rank = "CASE i.quality " + " ".join(f"WHEN '{name}' THEN {n}" for n, name in enumerate(QUALITIES)) + " END"
        order = {
            "name": f"COALESCE(pt.name, i.name) IS NULL, COALESCE(pt.name, i.name) COLLATE NOCASE {way}, v.item_id, "
                    "v.suffix COLLATE NOCASE",
            "price": f"g.min_price IS NULL, g.min_price {way}",
            "qty": f"g.quantity {way}, g.min_price",
            "level": f"COALESCE(i.required_level, 0) {way}, i.name COLLATE NOCASE",
            "ilvl": f"i.item_level IS NULL, i.item_level {way}, i.name COLLATE NOCASE",
            "quality": f"{rank} IS NULL, {rank} {way}, i.name COLLATE NOCASE",
            # biggest discount first (asc) or biggest markup first (desc)
            "deal": f"COALESCE(c.normal, c.gap_ref) IS NULL OR g.min_price IS NULL, "
                    f"g.min_price * 1.0 / COALESCE(c.normal, c.gap_ref) {way}",
            # best sellers first (desc)
            "sold": f"c.sold_day IS NULL, c.sold_day {way}, g.quantity DESC",
            # most vendor profit first (asc)
            "vendor": "i.sell_price IS NULL OR g.min_price IS NULL, "
                      f"(i.sell_price - g.min_price) {'ASC' if desc else 'DESC'}",
        }[sort]
        p.update(limit=per, offset=(page - 1) * per)
        rows = conn.execute(f"""
            SELECT g.*, v.item_id, v.bonus_key, v.pet_species, i.name, i.quality, i.icon, i.class_name, i.subclass_name,
                   i.inventory_type, i.item_level, i.required_level, i.sell_price, pt.name AS pet_name,
                   pt.icon AS pet_icon, c.normal, c.spread, c.z, c.discount, c.gap, c.gap_ref, c.seen, c.sold7,
                   c.sold_day, c.sale_price, c.proven, c.cut, c.signal
            {body} ORDER BY {order} LIMIT :limit OFFSET :offset""", p).fetchall()
        results = []
        for r in rows:
            pet = r["pet_species"]
            ref = r["normal"] or r["gap_ref"]
            deal = r["cut"] is not None and r["min_price"] is not None and r["min_price"] <= r["cut"]
            results.append({
                "item_id": r["item_id"], "variant_id": r["variant_id"],
                "name": analyze.display_name(r["name"], r["item_id"], r["pet_name"], pet, r["bonus_key"]),
                "known": r["name"] is not None, "variant": analyze.variant_label(r["bonus_key"], pet),
                "icon": (r["pet_icon"] or r["icon"]) if pet else r["icon"], "quality": r["quality"],
                "class_name": r["class_name"], "subclass_name": r["subclass_name"],
                "slot": SLOTS.get(SLOT_ALIASES.get(r["inventory_type"] or "", r["inventory_type"] or "")),
                "item_level": r["item_level"],
                "required_level": r["required_level"], "sell_price": r["sell_price"],
                "price": r["min_price"], "min_bid": r["min_bid"], "quantity": r["quantity"],
                "auctions": r["auctions"], "normal": ref, "ref_kind": "history" if r["normal"] else "listings",
                "z": r["z"], "change": (r["min_price"] / ref - 1) if ref and r["min_price"] else None,
                "deal": r["signal"] if deal else None, "proven": bool(r["proven"]),
                "below_vendor": bool(r["sell_price"] and r["min_price"] and r["min_price"] < r["sell_price"]),
                "seen": r["seen"], "sold7": r["sold7"], "sold_day": r["sold_day"], "sale_price": r["sale_price"],
            })
        return {"source": source, "total": total, "page": page, "per": per, "results": results}

    TIME_RANK = "CASE a.time_left WHEN 'SHORT' THEN 0 WHEN 'MEDIUM' THEN 1 WHEN 'LONG' THEN 2 WHEN 'VERY_LONG' THEN 3 END"
    # An auction is a deal when its own price is at or under the item's deal cutoff (analyze.deal_cutoff).
    AUCTION_DEAL = "(c.cut IS NOT NULL AND a.unit_price <= c.cut)"

    AUCTION_COLUMNS = """a.auction_id, a.variant_id, v.item_id, a.quantity, a.unit_price, a.buyout, a.bid, a.time_left,
                   v.bonus_key, v.pet_species, i.name, i.quality, i.icon, i.class_name, i.subclass_name,
                   i.inventory_type, i.item_level, i.required_level, i.sell_price, pt.name AS pet_name,
                   pt.icon AS pet_icon, c.normal, c.spread, c.gap_ref, c.cut, c.signal"""
    AUCTION_JOINS = """JOIN variants v ON v.id = a.variant_id
            LEFT JOIN items i ON i.id = v.item_id
            LEFT JOIN pets pt ON v.pet_species != 0 AND pt.species_id = v.pet_species
            LEFT JOIN current c ON c.source_id = a.source_id AND c.variant_id = a.variant_id"""

    def get_ah_auctions(self, conn, q):
        """Every auction on one house, one row each, like the in-game browser. Within an item the
        cheapest comes first and bid-only auctions last."""
        source = self._source_id(conn, q)
        page, per = _int(q, "page", 1, 1), _int(q, "per", 50, 1, 200)
        sort = _choice(q, "sort", ("name", "quality", "level", "ilvl", "time", "price", "deal"), "name")
        way = "DESC" if _choice(q, "dir", ("asc", "desc"), "asc") == "desc" else "ASC"
        p = self._deal_params(source)
        item_where = self._ah_where(q, p, item="v.item_id")  # about the item: name, category, levels...
        auction_where = ["a.source_id = :source"]             # about each auction: its price
        for key, cond in (("pmin", "a.unit_price >= :pmin"), ("pmax", "a.unit_price <= :pmax")):
            value = _int(q, key, None, 0)
            if value is not None:
                auction_where.append(cond)
                p[key] = value
        deals, vendor = q.get("deals") == "1", q.get("vendor") == "1"
        if deals:
            auction_where.append(self.AUCTION_DEAL)
        name = "COALESCE(pt.name, i.name)"
        by_name = f"{name} IS NULL, {name} COLLATE NOCASE, v.item_id, v.suffix COLLATE NOCASE, v.id"
        rank = "CASE i.quality " + " ".join(f"WHEN '{label}' THEN {n}" for n, label in enumerate(QUALITIES)) + " END"
        item_order = {
            "name": f"{name} IS NULL, {name} COLLATE NOCASE {way}, v.item_id, v.suffix COLLATE NOCASE, v.id",
            "quality": f"{rank} IS NULL, {rank} {way}, {by_name}",
            "level": f"i.required_level IS NULL, COALESCE(i.required_level, 0) {way}, {by_name}",
            "ilvl": f"i.item_level IS NULL, i.item_level {way}, {by_name}",
        }
        if sort in item_order:
            rows, total, items = self._auctions_by_item(conn, p, item_where, auction_where, item_order[sort],
                                                 page, per, deals=deals, vendor=vendor)
        else:  # orders that depend on each auction: order the auctions by their own columns, name only the page
            joins, where = [], list(auction_where)
            if deals or sort == "deal":
                joins.append("LEFT JOIN current c ON c.source_id = a.source_id AND c.variant_id = a.variant_id")
            if vendor:
                joins.append("JOIN variants va ON va.id = a.variant_id LEFT JOIN items iv ON iv.id = va.item_id")
                where.append("iv.sell_price > 0 AND a.unit_price < iv.sell_price")
            if item_where:  # match the items once, not once per auction
                where.append("a.variant_id IN (SELECT v.id FROM variants v LEFT JOIN items i ON i.id = v.item_id "
                             "LEFT JOIN pets pt ON v.pet_species != 0 AND pt.species_id = v.pet_species "
                             f"WHERE {' AND '.join(item_where)})")
            body = f"FROM auctions a {' '.join(joins)} WHERE {' AND '.join(where)}"
            total, items = conn.execute(f"SELECT COUNT(*), COUNT(DISTINCT a.variant_id) {body}", p).fetchone()
            order = {
                "time": f"{self.TIME_RANK} {way}, a.unit_price IS NULL, a.unit_price, a.auction_id",
                "price": f"a.unit_price IS NULL, a.unit_price {way}, a.variant_id, a.auction_id",
                "deal": f"COALESCE(c.normal, c.gap_ref) IS NULL OR a.unit_price IS NULL, "
                        f"a.unit_price * 1.0 / COALESCE(c.normal, c.gap_ref) {way}, a.auction_id",
            }[sort]
            p.update(limit=per, offset=(page - 1) * per)
            ids = [r[0] for r in conn.execute(f"SELECT a.auction_id {body} ORDER BY {order} LIMIT :limit OFFSET :offset", p)]
            rows = self._auctions_by_id(conn, source, ids)
        return {"source": source, "total": total, "items": items, "page": page, "per": per,
                "results": [self._auction_row(r) for r in rows]}

    def _auctions_by_id(self, conn, source: int, ids: list) -> list:
        """Full rows for these auctions of one house, in the order given."""
        if not ids:
            return []
        found = {r["auction_id"]: r for r in conn.execute(
            f"SELECT {self.AUCTION_COLUMNS} FROM auctions a {self.AUCTION_JOINS} "
            f"WHERE a.source_id = ? AND a.auction_id IN ({', '.join('?' * len(ids))})", [source, *ids])}
        return [found[i] for i in ids if i in found]

    def _auctions_by_item(self, conn, p, item_where, auction_where, order, page, per, *, deals, vendor):
        """For orders that go by item (name, rarity, levels): count each item's matching auctions,
        put the items in order, and fetch only the items on this page. Sorting a big house's
        200,000 auctions one by one would take the better part of a second. Returns (this page's
        rows, how many auctions match, how many items they're of)."""
        joins, inner = [], list(auction_where)
        if deals:
            joins.append("LEFT JOIN current c ON c.source_id = a.source_id AND c.variant_id = a.variant_id")
        if vendor:
            joins.append("JOIN variants va ON va.id = a.variant_id LEFT JOIN items iv ON iv.id = va.item_id")
            inner.append("iv.sell_price > 0 AND a.unit_price < iv.sell_price")
        groups = conn.execute(f"""
            SELECT g.variant_id, g.n FROM (
                SELECT a.variant_id, COUNT(*) AS n FROM auctions a {' '.join(joins)}
                WHERE {' AND '.join(inner)} GROUP BY a.variant_id) g
            JOIN variants v ON v.id = g.variant_id
            LEFT JOIN items i ON i.id = v.item_id
            LEFT JOIN pets pt ON v.pet_species != 0 AND pt.species_id = v.pet_species
            {'WHERE ' + ' AND '.join(item_where) if item_where else ''}
            ORDER BY {order}""", p).fetchall()
        total = sum(n for _, n in groups)
        start, end = (page - 1) * per, page * per
        wanted, seen, skip = [], 0, 0
        for vid, n in groups:
            if seen >= end:
                break
            if seen + n > start:
                if not wanted:
                    skip = start - seen  # where this page starts inside the first item
                wanted.append(vid)
            seen += n
        if not wanted:
            return [], total, len(groups)
        p.update({f"v{n}": vid for n, vid in enumerate(wanted)})
        where = auction_where + ["a.variant_id IN (" + ", ".join(f":v{n}" for n in range(len(wanted))) + ")"]
        if vendor:
            where.append("i.sell_price > 0 AND a.unit_price < i.sell_price")
        found: dict[int, list] = {}
        for r in conn.execute(f"""SELECT {self.AUCTION_COLUMNS} FROM auctions a {self.AUCTION_JOINS}
                WHERE {' AND '.join(where)} ORDER BY a.unit_price IS NULL, a.unit_price, a.quantity DESC""", p):
            found.setdefault(r["variant_id"], []).append(r)
        ordered = [r for vid in wanted for r in found.get(vid, [])]
        return ordered[skip:skip + per], total, len(groups)

    def _auction_row(self, r) -> dict:
        pet, price = r["pet_species"], r["unit_price"]
        ref = r["normal"] or r["gap_ref"]
        return {
            "auction_id": r["auction_id"], "item_id": r["item_id"], "variant_id": r["variant_id"],
            "name": analyze.display_name(r["name"], r["item_id"], r["pet_name"], pet, r["bonus_key"]),
            "known": r["name"] is not None, "variant": analyze.variant_label(r["bonus_key"], pet),
            "icon": (r["pet_icon"] or r["icon"]) if pet else r["icon"], "quality": r["quality"],
            "class_name": r["class_name"], "subclass_name": r["subclass_name"],
            "slot": SLOTS.get(SLOT_ALIASES.get(r["inventory_type"] or "", r["inventory_type"] or "")),
            "item_level": r["item_level"], "required_level": r["required_level"], "sell_price": r["sell_price"],
            "quantity": r["quantity"], "unit_price": price, "buyout": r["buyout"],
            "bid_each": -(-r["bid"] // r["quantity"]) if r["bid"] else None,
            "time_left": r["time_left"], "time_left_label": TIME_LEFT.get(r["time_left"] or "", r["time_left"]),
            "normal": ref, "ref_kind": "history" if r["normal"] else "listings",
            "change": (price / ref - 1) if ref and price else None,
            "deal": self._auction_deal(r, price),
            "below_vendor": bool(r["sell_price"] and price and price < r["sell_price"]),
        }

    @staticmethod
    def _auction_deal(r, price) -> str | None:
        """The same test as AUCTION_DEAL, for one row: the signal that puts this auction under its cutoff."""
        return r["signal"] if price is not None and r["cut"] is not None and price <= r["cut"] else None

    def get_ah_facets(self, conn, q):
        """Category tree, slots and quick counts for one house's current auctions. The tree goes
        class › subclass, and on to slot under Armor (Miscellaneous › Ring, Cloth › Hands...), in the
        in-game auction house's order and with its names. Counts are items, not auctions."""
        source = self._source_id(conn, q)
        tree: dict = {}
        slots: dict = {}
        for r in conn.execute(f"""
                SELECT {categories.CLASS_SQL} AS class_id, i.class_name, {categories.SUBCLASS_SQL} AS subclass_id,
                       i.subclass_name, i.inventory_type, COUNT(*) AS n
                FROM (SELECT DISTINCT variant_id FROM auctions WHERE source_id = ?) g
                JOIN variants v ON v.id = g.variant_id
                LEFT JOIN items i ON i.id = v.item_id AND i.name IS NOT NULL
                GROUP BY i.class_id, subclass_id, i.inventory_type""", (source,)):
            key = r["class_id"] if r["class_id"] is not None else -1
            name = "Not in item data yet" if key == -1 else categories.NAMES.get(key) or r["class_name"]
            node = tree.setdefault(key, {"id": key, "name": name, "n": 0, "subclasses": {}})
            node["n"] += r["n"]
            inv = SLOT_ALIASES.get(r["inventory_type"] or "", r["inventory_type"])
            if inv in SLOTS:
                slots[inv] = slots.get(inv, 0) + r["n"]
            if key == -1 or r["subclass_id"] is None:
                continue
            name = categories.SUBCLASS_NAMES.get((key, r["subclass_id"])) or r["subclass_name"]
            sub = node["subclasses"].setdefault(r["subclass_id"], {"id": r["subclass_id"], "n": 0, "slots": {},
                                                                   "name": name or f"Type {r['subclass_id']}"})
            sub["n"] += r["n"]
            if key == ARMOR and inv in SLOTS:
                sub["slots"][inv] = sub["slots"].get(inv, 0) + r["n"]
        classes = sorted(tree.values(), key=lambda c: categories.class_order(c["id"]))
        body = list(SLOTS)
        for c in classes:
            c["subclasses"] = sorted(c["subclasses"].values(),
                                     key=lambda x: categories.subclass_order(c["id"], x["id"]))
            for s in c["subclasses"]:  # a slot level only where it splits something (not Libram, Totem...)
                found = sorted(s["slots"], key=lambda slot: categories.slot_order(s["id"], slot, body))
                s["slots"] = [{"id": k, "name": SLOTS[k], "n": s["slots"][k]} for k in found] if len(found) > 1 else []
        summary = conn.execute(
            "SELECT COUNT(*) AS auctions, COUNT(DISTINCT variant_id) AS items, COALESCE(SUM(quantity), 0) AS units "
            "FROM auctions WHERE source_id = ?", (source,)).fetchone()
        deals = conn.execute(f"SELECT COUNT(*) FROM current c WHERE c.source_id = :source AND {self.DEAL_CONDITION}",
                             self._deal_params(source)).fetchone()[0]
        below = conn.execute("""
            SELECT COUNT(*) FROM (SELECT variant_id, MIN(unit_price) AS price FROM auctions
                                  WHERE source_id = ? GROUP BY variant_id) g
            JOIN variants v ON v.id = g.variant_id JOIN items i ON i.id = v.item_id
            WHERE i.sell_price > 0 AND g.price < i.sell_price""", (source,)).fetchone()[0]
        src = conn.execute("SELECT id, name, faction, ruleset, last_taken_at FROM sources WHERE id = ?",
                           (source,)).fetchone()
        return {"source": dict(src), "classes": classes,
                "slots": [{"id": k, "name": name, "n": slots[k]} for k, name in SLOTS.items() if k in slots],
                "qualities": QUALITIES[:6], "counts": {**dict(summary), "deals": deals, "below_vendor": below},
                "ah_cut": analyze.ah_cut(src["faction"])}

    def addon_data(self, body) -> tuple[str, dict | None]:
        """Data.lua for the in-game addon: one house's prices plus the shopping list picked on the site.
        body: {"source": id, "budget": copper, "items": [{"variant_id", "max": copper each, "units"}]}.
        Itemdex Sync also sends "list", the list's id, as it asks for the same list with every
        snapshot's prices: then what's in the file comes too (_synced), for the program to say. And "corner" and
        "corner_at", for who corners a suffix (_corner)."""
        if not isinstance(body, dict):
            raise ValueError("send a JSON object")
        items = body.get("items") or []
        if not isinstance(items, list):
            raise ValueError("items must be a list")
        budget = int(body.get("budget") or 0)
        mine = int(body.get("list") or 0)
        opts = body.get("baskets")
        with closing(db.connect(self.db_path, init=False)) as conn:
            source = self._source_id(conn, {"source": str(body.get("source") or "")})
            if mine > 0 and isinstance(opts, dict):  # Itemdex Sync: your list, and the ready-made ones with it
                args = self._basket_args({k: str(v) for k, v in opts.items() if v is not None and k != "pick"})
                pick = opts.get("pick")
                pick = "own" if pick is None else (str(pick) or "none")
                try:
                    lists = self._lists(conn, source, args, pick)
                except BadRequest:
                    lists = []  # your own list still comes
                own = {"key": "own", "name": "Your own list", "text": OWN_LIST, "budget": budget, "list": mine,
                       "items": items}
                return self._sync_file(conn, source, lists[:1] + [own] + lists[1:], pick, targets=body.get("targets"),
                                       shelf=self._corner(conn, source, {k: str(body.get(k) or "") for k in ("corner", "corner_at")}))
            sync = {"due": collect.next_due(conn), "list": mine} if mine > 0 else None
            text = addon.data_file(conn, source, items, budget, targets=body.get("targets"), sync=sync)
            return text, self._synced(conn, source, "Your own list", items, budget) if sync else None

    def addon_sync(self, q) -> tuple[str, dict]:
        """Data.lua as Itemdex Sync fetches it after every snapshot: one house's prices, and the
        ready-made shopping list asked for (`basket`; without one, prices only), made from that
        snapshot: "auto", the automatic list (buying.quick), which needs nothing else; or one of
        buying.BASKETS, for `budget` gold a day and `slots` bag slots, at the cut-offs `back` and `gain`,
        and then the others come too, for the game to switch to. `corner`: a shelf for who corners a suffix
        (_corner). With it, what's in the file (_synced), for the program to say."""
        key = q.get("basket") or ""
        if key and not any(b["key"] == key for b in (buying.QUICK, *buying.BASKETS)):
            raise BadRequest(f"basket must be one of {', '.join(b['key'] for b in (buying.QUICK, *buying.BASKETS))}")
        args = self._basket_args(q)
        if key == "best" and "v" not in q and args == {"budget": 100_000, "slots": 20, "hours": 24, "back": None, "gain": None}:
            key = "auto"  # Itemdex Sync 1.0, as it came: the automatic list has taken that one's place
        with closing(db.connect(self.db_path, init=False)) as conn:
            source = self._source_id(conn, q)
            try:
                lists = self._lists(conn, source, args, key or "none")
            except BadRequest:
                if key:
                    raise
                lists = []  # prices only, as asked: the lists to switch to are extra
            return self._sync_file(conn, source, lists, key or "none", shelf=self._corner(conn, source, q))

    def _lists(self, conn, source: int, args: dict, pick: str) -> list[dict]:
        """The lists a file for Itemdex Sync carries: the automatic one, and the others only for who
        picks lists by hand, so the game asks nobody else to choose."""
        got = buying.quick(conn, source)
        levels.name_levels(conn, got["rows"])
        auto = {**buying.QUICK, "auto": True, "budget": 0, "items": [self._order(r) for r in got["rows"]]}
        return [auto] + (self._baskets(conn, source, args) if pick not in ("auto", "own") else [])

    @staticmethod
    def _order(r: dict) -> dict:
        """A lot of a plan as an entry for the addon's shopping list, with what it's cheap against (levels.ways): its
        usual price, and the same suffix a level down and a level up."""
        ways = r["ways"] or {}
        usual, around = ways.get("usual"), ways.get("levels")
        return {"variant_id": r["variant_id"], "max": r["max"], "units": r["units"], "hold": r["cap"],
                "cost": r["cost"], "profit": r["profit"], "sells": r["resale"], "chance": r["chance"], "usual": usual["price"] if usual else 0,
                "near": [around[side][k] for side in ("below", "above") for k in ("level", "price")] if around else None}

    @staticmethod
    def _basket_args(q: dict) -> dict:
        """What the ready-made lists are made for: `budget` gold a day, `slots` bag slots, auctions of
        `hours`, the cut-offs `back` (%) and `gain` (silver)."""
        budget = _float(q, "budget", 0.0)
        if budget < 0:
            raise BadRequest("budget must be 0 or more gold")
        return {"budget": round(budget * 10_000), "slots": _int(q, "slots", 0, 0, 10_000), "hours": _int(q, "hours", 24),
                "back": _float(q, "back"), "gain": _float(q, "gain")}

    @staticmethod
    def _baskets(conn, source: int, args: dict) -> list[dict]:
        """Every ready-made list (buying.BASKETS) out of one plan of this snapshot: [{"key", "name",
        "text", "budget": a day's, "daily", "items"}]."""
        back, gain, budget, slots = args["back"], args["gain"], args["budget"], args["slots"]
        try:
            rows = buying.plan(conn, source, hours=args["hours"], budget=budget, slots=slots, limit=None,
                               min_return=None if back is None else back / 100,
                               min_gain=None if gain is None else round(gain * 100))["rows"]
        except ValueError as e:
            raise BadRequest(str(e)) from None
        out = []
        for kind in buying.BASKETS:
            got = buying.basket(rows, kind["key"], budget, slots)
            levels.name_levels(conn, got["rows"])
            out.append({"key": kind["key"], "name": kind["name"], "text": kind["text"], "daily": True,
                        "budget": min(budget or buying.BASKET_BUDGET, kind.get("gold", math.inf)),  # First try stays small
                        "items": [Api._order(r) for r in got["rows"]]})
        return out

    def _sync_file(self, conn, source: int, lists: list, pick: str, *, targets=None, shelf=None) -> tuple[str, dict]:
        """A file for Itemdex Sync with every list in it, and `pick` (a key, or "none") as the one to buy
        from: what older addons read, and where the game starts. `shelf`: what _corner gave."""
        picked = next((b for b in lists if b["key"] == pick), None)
        sync = {"due": collect.next_due(conn), "pick": pick, "baskets": lists}
        if any(b.get("auto") for b in lists):  # it finds more for that one, so only with it
            sync["live"] = self._live(conn, source)
        if picked:
            sync.update(basket=picked["name"], daily=picked.get("daily"), list=picked.get("list"))
        items, budget = (picked["items"], picked["budget"]) if picked else ([], 0)
        if shelf and shelf.get("items"):
            sync["corner"] = shelf
        text = addon.data_file(conn, source, items, budget, targets=targets, sync=sync)
        synced = self._synced(conn, source, picked["name"] if picked else None, items, budget)
        if shelf:
            synced["corner"] = {"purse": corner.PURSE, "hours": corner.BUY_HOURS, **{k: shelf[k] for k in (
                "key", "name", "at", "up", "cost", "new", "new_cost", "wait", "none") if k in shelf}}
        return text, synced

    @staticmethod
    def _synced(conn, source: int, basket: str | None, items: list, budget: int) -> dict:
        """What a file made for Itemdex Sync holds, for the program to say (the X-Itemdex-Sync header)."""
        house = conn.execute("SELECT name, last_taken_at FROM sources WHERE id = ?", (source,)).fetchone()
        known = basket and all("cost" in e for e in items)  # your own list's costs are the page's to say
        return {"house": house["name"], "taken": house["last_taken_at"], "due": collect.next_due(conn), "basket": basket,
                "lots": len(items), "budget": budget, "cost": sum(e["cost"] for e in items) if known else None,
                "profit": sum(e["profit"] for e in items) if known else None}

    def _live(self, conn, source: int) -> dict:
        """What a live look in the game goes by (buying.live), worked out once a snapshot: it takes a second."""
        row = conn.execute("SELECT taken_at FROM current WHERE source_id = ? LIMIT 1", (source,)).fetchone()
        known = self.looks.get(source)
        if known is None or known[0] != (row and row[0]):
            known = self.looks[source] = (row and row[0], buying.live(conn, source))
        return known[1]

    # --- cornering a suffix (experiment E6), see corner.py ------------------------------------

    def _corners(self, conn, source: int, *, wait: float = 0, fresh: int = 0) -> dict | None:
        """The shelves worth cornering on a house: {"taken": the snapshot they were found in, "rows": corner.rank's best},
        or None while the first search is on. A search takes ten seconds or more, so it has a thread of its own, once a
        snapshot at most, and only when somebody asks and what's there is over `fresh` seconds old. `wait`: how many
        seconds to give it."""
        known = json.loads(db.meta_get(conn, f"corner:ranked:{source}") or "null")
        newest = conn.execute("SELECT last_taken_at FROM sources WHERE id = ?", (source,)).fetchone()[0]
        if not newest or known and known["taken"] >= newest - fresh:
            return known
        with self.corner_lock:
            search = self.ranking.get(source)
            if not (search and search.is_alive()):
                search = self.ranking[source] = threading.Thread(target=self._rank, args=(source, newest), daemon=True)
                search.start()
        search.join(wait)
        return json.loads(db.meta_get(conn, f"corner:ranked:{source}") or "null")

    def _rank(self, source: int, newest: int) -> None:
        try:
            with closing(db.connect(self.db_path, init=False)) as conn:
                rows = corner.rank(conn, source)[:20]
                db.meta_set(conn, f"corner:ranked:{source}", json.dumps({"taken": newest, "rows": rows}, separators=(",", ":")))
        except Exception:  # noqa: BLE001 - whoever asks next starts it again
            traceback.print_exc()

    def _corner(self, conn, source: int, q: dict) -> dict | None:
        """The shelf for a file, for who has cornering switched on in Itemdex Sync: `corner`, its key, with `corner_at`, when
        it was given; or "auto": the best one that nobody was given lately. corner.shelf's, with "at"; {"wait"} while the
        search is on (ask again in a minute); {"none"} when there's none worth it now."""
        key = q.get("corner") or ""
        if not key:
            return None
        at = _int(q, "corner_at", None, 0)
        if key == "auto":
            ranked = self._corners(conn, source, wait=60)
            newest = conn.execute("SELECT last_taken_at FROM sources WHERE id = ?", (source,)).fetchone()[0]
            if newest and (not ranked or ranked["taken"] < newest):
                return {"wait": True}
            with self.corner_lock:
                given = json.loads(db.meta_get(conn, f"corner:given:{source}") or "{}")
                key = corner.choose(ranked["rows"] if ranked else [], given, newest or 0)
                if not key:
                    return {"none": True}
                # no two are given at the same second, of any house: that's how the addon tells its corners apart
                at = max(newest or 0, int(db.meta_get(conn, "corner:last") or 0) + 1)
                db.meta_set(conn, "corner:last", str(at))
                db.meta_set(conn, f"corner:given:{source}", json.dumps({**given, key: at}))
        try:
            got = corner.shelf(conn, source, key, at)
        except ValueError as e:
            raise BadRequest(str(e)) from None
        return {**got, "at": at or 0} if got["items"] else {"none": True}

    def get_lab_corner(self, conn, q):
        """Cornering a suffix: one shelf (`key`, with `at`, when it was given), its greens with what they usually sell for
        and what's up now; or, without one, the shelves that look best (`rows`; `working` while the search is on)."""
        source = self._source_id(conn, q)
        out = {"source": source, "purse": corner.PURSE, "asks": corner.ASKS, "hours": corner.BUY_HOURS, "life": corner.LIFE_HOURS}
        if q.get("key"):
            try:
                return {**out, "at": _int(q, "at"), **corner.shelf(conn, source, q["key"], _int(q, "at"))}
            except ValueError as e:
                raise BadRequest(str(e)) from None
        ranked = self._corners(conn, source, fresh=6 * 3600)
        return {**out, "taken": ranked and ranked["taken"], "rows": ranked["rows"] if ranked else [],
                "working": bool((search := self.ranking.get(source)) and search.is_alive())}

    def get_addon_info(self, conn, q):
        """For Itemdex Sync, which asks every minute: each house's newest snapshot, when the next one is
        due, the ready-made lists to pick from, and the newest versions of the addon and of itself."""
        houses = [dict(r) for r in conn.execute(
            "SELECT id, name, ruleset, faction, last_taken_at AS taken FROM sources WHERE active = 1 "
            "ORDER BY kind != 'commodities', ruleset, house_id, name")]
        return {"now": int(time.time()), "houses": houses, "due": collect.next_due(conn),
                "baskets": [{k: b[k] for k in ("key", "name", "text")} for b in (buying.QUICK, *buying.BASKETS)],
                "budget": buying.BASKET_BUDGET, "slots": buying.BASKET_SLOTS,
                "addon": addon.addon_version(), "sync": addon.sync_version()}

    def bag_prices(self, body) -> dict:
        """Prices on every house for the items in your bags (the Your bags page reads the addon's saved
        file in the browser and sends only item IDs and bonus IDs). body: {"items": [{"id", "bonus"}]}; with "listings":
        true also every auction of those items, for the Your auctions page."""
        if not isinstance(body, dict) or not isinstance(body.get("items"), list):
            raise ValueError('send {"items": [{"id": item id, "bonus": [bonus ids]}]}')
        with closing(db.connect(self.db_path, init=False)) as conn:
            return addon.bag_prices(conn, body["items"], listings=body.get("listings") is True)

    # --- who's getting rich: the players who joined in with Itemdex Sync, see journeys.py ------

    def get_journeys(self, conn, q):
        """Everybody who joined in, the richest first. Worked out once for all who ask: again after a minute, and when
        somebody sent something. (Should that ever take long, not at every send.)"""
        with self.rich_lock:
            got, at, took = self.rich
            start = time.monotonic()
            if got is None or start - at > 60 or self.rich_new and (took < 0.5 or start - at > 10 * took):
                self.rich_new = False
                with closing(journeys.connect(self.journeys_path)) as own:
                    got = journeys.everyone(own, hide=self.hidden)
                end = time.monotonic()
                self.rich = got, end, end - start
            return got

    def get_journey(self, conn, q):
        """One player's journey (`id`), with each character's own."""
        with closing(journeys.connect(self.journeys_path)) as own:
            got = journeys.one(own, q.get("id") or "", hide=self.hidden)
        if got is None:
            raise Missing("nobody by that id has joined in (or they left)")
        return got

    def journey(self, body, sender: str) -> dict:
        """What an Itemdex Sync sends for a player who joined in (POST /api/journey)."""
        if not self.sends.take(sender):
            raise TooMany("too many journeys from here at once: try again in ten minutes")
        with closing(journeys.connect(self.journeys_path)) as own:
            known = own.execute("SELECT 1 FROM players WHERE id = ?", (journeys.player_id(body),)).fetchone()
            if not known and not self.joins.take(sender):
                raise TooMany("too many new players from here today: try again tomorrow")
            saved = journeys.save(own, body)
        self.rich_new = True
        return saved

    def leave(self, body, sender: str) -> dict:
        """Deletes a player's journey, at their own request (POST /api/journey/leave)."""
        if not self.sends.take(sender):
            raise TooMany("too many requests from here at once: try again in ten minutes")
        with closing(journeys.connect(self.journeys_path)) as own:
            left = journeys.leave(own, body)
        self.rich_new = True
        return left

    # --- the Lab: market statistics for trading experiments, see lab.py ---------------------

    def get_lab_top(self, conn, q):
        """Best sellers: `group` item, base, suffix or class, ranked `by` units, gold, price or chance, of
        everything or one category (`class`), kind of gear (`kind`) or random suffix (`suffix`: "*" any)."""
        source = self._source_id(conn, q)
        kind = q.get("kind") or None
        if kind and kind not in dict(buying.GEAR_KINDS):
            raise BadRequest(f"kind must be one of {', '.join(k for k, _ in buying.GEAR_KINDS)}")
        rows = lab.top(conn, source, group=_choice(q, "group", lab.GROUPS, "item"), by=_choice(q, "by", lab.ORDERS, "units"),
                       limit=_int(q, "limit", 50, 1, 200), class_id=_int(q, "class"), suffix=q.get("suffix") or None, kind=kind)
        for r in rows:  # where it's worn, in the game's words
            worn = r.pop("inventory_type")
            r["slot"] = SLOTS.get(SLOT_ALIASES.get(worn, worn))
        return {"source": source, "rows": rows, "kinds": [{"key": k, "name": n} for k, n in buying.GEAR_KINDS]}

    def get_lab_sellers(self, conn, q):
        """How many items sell how well (by=chance) or how much (by=units), and the best and worst."""
        source = self._source_id(conn, q)
        return {"source": source, **lab.sellers(conn, source, class_id=_int(q, "class"),
                                                by=_choice(q, "by", ("chance", "units"), "chance"),
                                                limit=_int(q, "limit", 20, 1, 50))}

    def get_lab_hours(self, conn, q):
        """When things sell on one house, of everything or one category (`class`): by hour, what sold, how
        auctions listed then did, and whether prices change over the day (`prices`: lab.price_hours;
        `categories`: the same for the main ones, without `class`)."""
        source, class_id = self._source_id(conn, q), _int(q, "class")
        out = {"source": source, **lab.hours(conn, source, class_id=class_id), "prices": lab.price_hours(conn, source, class_id)}
        if class_id is None:
            swings = [(c, lab.price_hours(conn, source, c)) for c in lab.PRICE_CLASSES]
            out["categories"] = [{"id": c, "name": categories.NAMES[c], **{k: p[k] for k in ("high", "low", "swing", "items")}}
                                 for c, p in swings if p]
        return out

    def get_lab_flips(self, conn, q):
        source = self._source_id(conn, q)
        faction = conn.execute("SELECT faction FROM sources WHERE id = ?", (source,)).fetchone()[0]
        cut = analyze.ah_cut(faction)
        return {"source": source, "cut": cut, "rows": lab.gap_flips(conn, source, cut=cut, limit=_int(q, "limit", 100, 1, 300))}

    def get_lab_sellthrough(self, conn, q):
        source = self._source_id(conn, q)
        return {"source": source, **lab.sellthrough(conn, source, variant_id=_int(q, "variant"),
                                                    class_id=_int(q, "class"))}

    def get_lab_demand(self, conn, q):
        """Random-suffix gear by suffix and kind of gear: how often it sells, how much (buying.py)."""
        return buying.suffix_demand(conn, self._source_id(conn, q))

    def get_buy(self, conn, q):
        """What to buy on one house to resell (buying.plan): there, or on Blackwater (`sell`, the house
        to resell on: an arbitrage after its 15% cut). The lots under their resale price, each with
        its verdict, in buying order for a budget (gold) and bag space (slots). The cut-offs: `back`
        (the least a unit must return, in %) and `gain` (the least a lot must make, in silver), else
        buying.py's. `compare=1` adds what several pairs of them would leave (`cutoffs`)."""
        source = self._source_id(conn, q)
        hours = _int(q, "hours", 24)
        if hours not in buying.HOURS:
            raise BadRequest(f"hours must be one of {', '.join(map(str, buying.HOURS))}")
        budget = _float(q, "budget", 0.0)
        if budget < 0:
            raise BadRequest("budget must be 0 or more gold")
        back, gain = _float(q, "back"), _float(q, "gain")
        sell = _int(q, "sell")
        if sell is not None and conn.execute("SELECT 1 FROM sources WHERE id = ?", (sell,)).fetchone() is None:
            raise BadRequest("unknown auction house to sell on")
        try:
            out = buying.plan(conn, source, sell_source=sell, hours=hours, budget=round(budget * 10_000),
                              slots=_int(q, "slots", 0, 0, 10_000),
                              min_return=None if back is None else back / 100,
                              min_gain=None if gain is None else round(gain * 100), compare=q.get("compare") == "1")
        except ValueError as e:
            raise BadRequest(str(e)) from None
        levels.name_levels(conn, out["rows"])
        return self._name_slots(out)

    def get_quick(self, conn, q):
        """The automatic list (buying.quick) for one house, as the game gets it: what Itemdex would buy now."""
        out = buying.quick(conn, self._source_id(conn, q))
        levels.name_levels(conn, out["rows"])
        return self._name_slots(out)

    @staticmethod
    def _name_slots(out: dict) -> dict:
        for r in out["rows"]:
            if r["inventory_type"]:
                r["slot"] = SLOTS.get(SLOT_ALIASES.get(r["inventory_type"], r["inventory_type"]), r["inventory_type"])
        return out

    def get_ah_listings(self, conn, q):
        """Every auction for one item in one house, cheapest buyout first (bid-only last)."""
        source, vid = self._source_id(conn, q), _int(q, "variant")
        if vid is None:
            raise BadRequest("variant is required")
        rows = [dict(r, time_left_label=TIME_LEFT.get(r["time_left"] or "", r["time_left"])) for r in conn.execute(
            "SELECT auction_id, quantity, unit_price, buyout, bid, time_left FROM auctions "
            "WHERE source_id = ? AND variant_id = ? ORDER BY unit_price IS NULL, unit_price, quantity DESC LIMIT 300",
            (source, vid))]
        cur = conn.execute("SELECT normal, cut FROM current WHERE source_id = ? AND variant_id = ?",
                           (source, vid)).fetchone()
        return {"listings": rows, "cutoff": cur["cut"] if cur is not None else None,
                "normal": cur["normal"] if cur is not None else None}


def make_handler(api: Api):
    class Handler(BaseHTTPRequestHandler):
        server_version = "Itemdex"

        def log_message(self, fmt, *args):  # keep the console quiet
            pass

        def _send(self, code: int, body: bytes, content_type: str, filename: str | None = None,
                  synced: dict | None = None) -> None:
            self.send_response(code)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-cache")
            self.send_header("X-Content-Type-Options", "nosniff")
            if filename:
                self.send_header("Content-Disposition", f'attachment; filename="{filename}"')
            if synced:  # what's in a file made for Itemdex Sync
                self.send_header("X-Itemdex-Sync", json.dumps(synced, separators=(",", ":")))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def do_POST(self):
            """What the site does on request: check Blizzard for a new snapshot now, make the addon's data file
            for a shopping list, price what's in your bags, and keep the journeys of those who joined in."""
            path = urlsplit(self.path).path
            if path == "/api/check":
                try:
                    return self._json(200, api.check_now())
                except Missing as e:
                    return self._json(404, {"error": str(e)})
                except Exception:  # noqa: BLE001 - report, don't kill the server
                    traceback.print_exc()
                    return self._json(500, {"error": "internal error (details in the server console)"})
            if path not in ("/api/addon/data", "/api/bags", "/api/journey", "/api/journey/leave"):
                return self._json(404, {"error": "not found"})
            length = int(self.headers.get("Content-Length") or 0)
            if not 0 < length <= MAX_POST:
                return self._json(413 if length else 400, {"error": "send JSON, at most 1 MB"})
            try:
                body = json.loads(self.rfile.read(length))
                if path == "/api/bags":
                    return self._json(200, api.bag_prices(body))
                if path.startswith("/api/journey"):
                    return self._json(200, (api.leave if path.endswith("/leave") else api.journey)(body, self._sender()))
                text, synced = api.addon_data(body)
            except (ValueError, TypeError, AttributeError) as e:
                return self._json(400, {"error": str(e) or "bad request"})
            except LookupError as e:
                return self._json(404, {"error": str(e)})
            except TooMany as e:
                return self._json(429, {"error": str(e)})
            except Exception:  # noqa: BLE001 - report, don't kill the server
                traceback.print_exc()
                return self._json(500, {"error": "internal error (details in the server console)"})
            self._send(200, text.encode("utf-8"), "text/plain; charset=utf-8", filename="Data.lua", synced=synced)

        def _sender(self) -> str:
            """Where a request comes from, to keep one from flooding the site. Only counted, never stored."""
            if os.environ.get("RAILWAY_PUBLIC_DOMAIN") and self.headers.get("X-Real-IP"):  # Railway's proxy says
                return self.headers["X-Real-IP"]
            return self.client_address[0]

        def _site(self) -> str:
            """This website's address, for Itemdex Sync to call: the public one, or where it was asked."""
            if os.environ.get("RAILWAY_PUBLIC_DOMAIN"):
                return f"https://{os.environ['RAILWAY_PUBLIC_DOMAIN']}"
            host = self.headers.get("Host") or ""
            if not re.fullmatch(r"[A-Za-z0-9.-]+(:\d+)?", host):
                return f"http://localhost:{self.server.server_port}"
            return f"{'https' if self.headers.get('X-Forwarded-Proto') == 'https' else 'http'}://{host}"  # behind a proxy

        def _json(self, code: int, data) -> None:
            self._send(code, json.dumps(data, separators=(",", ":")).encode(), "application/json; charset=utf-8")

        def do_HEAD(self):
            self.do_GET()

        def do_GET(self):
            url = urlsplit(self.path)
            if url.path.startswith("/api/"):
                q = {k: v[-1] for k, v in parse_qs(url.query).items()}
                try:
                    if url.path == "/api/addon/sync":
                        text, synced = api.addon_sync(q)
                        return self._send(200, text.encode("utf-8"), "text/plain; charset=utf-8", filename="Data.lua",
                                          synced=synced)
                    self._json(200, api.handle(url.path[5:].strip("/"), q))
                except BadRequest as e:
                    self._json(400, {"error": str(e)})
                except Missing as e:
                    self._json(404, {"error": str(e)})
                except Exception:  # noqa: BLE001 - report, don't kill the server
                    traceback.print_exc()
                    self._json(500, {"error": "internal error (details in the server console)"})
                return
            if url.path in ("/", "/index.html"):
                target = STATIC_DIR / "index.html"
            elif url.path in ("/privacy", "/privacy.html"):
                target = STATIC_DIR / "privacy.html"
            elif url.path == "/downloads/Itemdex.zip":
                return self._send(200, addon.zip_bytes(), "application/zip", filename="Itemdex.zip")
            elif url.path == "/downloads/ItemdexSync.zip":
                return self._send(200, addon.sync_zip_bytes(self._site()), "application/zip", filename="ItemdexSync.zip")
            elif url.path.startswith("/static/"):
                target = (STATIC_DIR / url.path[len("/static/"):]).resolve()
                if STATIC_DIR not in target.parents or not target.is_file():
                    return self._send(404, b"not found", "text/plain; charset=utf-8")
            else:
                return self._send(404, b"not found", "text/plain; charset=utf-8")
            self._send(200, target.read_bytes(), CONTENT_TYPES.get(target.suffix, "application/octet-stream"))

    return Handler


def _enforce_retention(db_path: Path, settings) -> None:
    """The collector deletes data past the 30-day limit after every run. This covers a site
    left running while nothing collects (retention.enforce skips it if it ran within the hour)."""
    while True:
        try:
            with closing(db.connect(db_path, init=False)) as conn:
                removed = retention.enforce(conn, settings)
            if removed:
                print(f"  30-day limit: removed {retention.describe(removed)}")
            with closing(journeys.connect(journeys.beside(db_path), init=True)) as conn:
                gone = journeys.prune(conn)
            if gone:
                print(f"  journeys: {gone} deleted, silent for {journeys.SILENT // journeys.DAY} days")
        except sqlite3.Error as e:
            print(f"  30-day limit check failed, will retry: {e}")
        time.sleep(600)


def serve(settings, *, host: str = "127.0.0.1", port: int = 8787, open_browser: bool = False,
          check=None) -> None:
    api = Api(settings, check=check)
    threading.Thread(target=_enforce_retention, args=(api.db_path, settings), daemon=True).start()
    httpd = ThreadingHTTPServer((host, port), make_handler(api))
    httpd.daemon_threads = True
    shown = "localhost" if host in ("127.0.0.1", "0.0.0.0") else host
    url = f"http://{shown}:{port}/"
    print(f"Itemdex is running at {url}  (database: {settings.db_path})", flush=True)
    if os.environ.get("RAILWAY_PUBLIC_DOMAIN"):
        print(f"Public address: https://{os.environ['RAILWAY_PUBLIC_DOMAIN']}/", flush=True)
    else:
        print("Press Ctrl+C to stop.")
    if open_browser:
        threading.Timer(0.6, lambda: webbrowser.open(url)).start()
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()
