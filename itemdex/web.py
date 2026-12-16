"""Local web UI: a JSON API plus a static single-page app (standard library only)."""
from __future__ import annotations

import json
import math
import os
import sqlite3
import threading
import time
import traceback
import webbrowser
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from . import analyze, db, retention, stats

QUALITIES = ["POOR", "COMMON", "UNCOMMON", "RARE", "EPIC", "LEGENDARY", "ARTIFACT", "HEIRLOOM"]
# Equipment slots in body order. Some API inventory types share one in-game slot.
SLOTS = {
    "HEAD": "Head", "NECK": "Neck", "SHOULDER": "Shoulder", "CLOAK": "Back", "CHEST": "Chest", "BODY": "Shirt",
    "TABARD": "Tabard", "WRIST": "Wrist", "HAND": "Hands", "WAIST": "Waist", "LEGS": "Legs", "FEET": "Feet",
    "FINGER": "Finger", "TRINKET": "Trinket", "WEAPONMAINHAND": "Main Hand", "WEAPON": "One-Hand",
    "WEAPONOFFHAND": "Off Hand", "SHIELD": "Shield", "HOLDABLE": "Held In Off-hand", "TWOHWEAPON": "Two-Hand",
    "RANGED": "Ranged", "THROWN": "Thrown", "RELIC": "Relic", "AMMO": "Ammo", "BAG": "Bag",
}
SLOT_ALIASES = {"ROBE": "CHEST", "RANGEDRIGHT": "RANGED"}  # same slot in game
TIME_LEFT = {"SHORT": "Short", "MEDIUM": "Medium", "LONG": "Long", "VERY_LONG": "Very long"}

STATIC_DIR = Path(__file__).resolve().parent / "static"
CONTENT_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".svg": "image/svg+xml",
    ".png": "image/png",
}


class BadRequest(ValueError):
    pass


class Missing(LookupError):
    pass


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
    def __init__(self, settings):
        self.settings = settings
        self.db_path = Path(settings.db_path)
        db.connect(self.db_path).close()  # create the schema once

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
            FROM sources s ORDER BY s.kind != 'commodities', s.ruleset, s.house_id, s.name""")]
        total, named, icons = conn.execute(
            "SELECT COUNT(*), COUNT(name), COALESCE(SUM(icon IS NOT NULL AND icon != ''), 0) FROM items").fetchone()
        return {
            "now": int(time.time()),
            "demo": db.meta_get(conn, "demo") == "1",
            "region": s.region, "flavor": s.flavor,
            "sources": sources,
            "items": {"total": total, "named": named, "icons": icons},
            "defaults": {"sigma": s.deal_sigma, "discount": s.deal_discount, "gap": s.gap_discount,
                         "min_value": s.min_value, "min_samples": s.min_samples, "baseline_days": s.baseline_days},
        }

    def get_classes(self, conn, q):
        return [dict(r) for r in conn.execute(
            "SELECT class_id AS id, class_name AS name, COUNT(*) AS n FROM items "
            "WHERE class_id IS NOT NULL AND missing = 0 GROUP BY class_id ORDER BY class_name")]

    def get_deals(self, conn, q):
        discount, gap = _float(q, "discount"), _float(q, "gap")
        deals, total = analyze.find_deals(
            conn, self.settings,
            source_id=_int(q, "source"),
            direction=_choice(q, "direction", ("low", "high"), "low"),
            signal=_choice(q, "signal", ("any", "history", "gap"), "any"),
            sigma=_float(q, "sigma"),
            discount=None if discount is None else discount / 100,
            gap=None if gap is None else gap / 100,
            min_value=_int(q, "min_value", None, 0),
            class_id=_int(q, "class"),
            text=(q.get("q") or "").strip() or None,
            sort=_choice(q, "sort", ("sigma", "discount", "profit", "value"), "sigma"),
            limit=_int(q, "limit", 200, 1, 1000),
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
            where.append("i.class_id = ?")
            params.append(class_id)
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
        sources = {r["id"]: r["name"] for r in conn.execute("SELECT id, name FROM sources")}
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
                    "name": analyze.display_name(item.get("name"), item_id, v["pet_name"], pet),
                    "icon": (v["pet_icon"] or item.get("icon")) if pet else item.get("icon"),
                    "listed": cur is not None,
                    "taken_at": last["taken_at"], "min_price": last["min_price"],
                    "market": last["market"], "quantity": last["quantity"],
                })
        markets.sort(key=lambda m: (not m["listed"], -(m["quantity"] or 0)))
        return {"item": item, "markets": markets[:500], "total_markets": len(markets)}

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
        cutoff = None
        if cur is not None and cur["normal"] is not None:
            cutoff = stats.cutoff_price(cur["normal"], cur["spread"], s.deal_sigma, s.deal_discount)
        elif cur is not None and cur["gap_ref"]:
            cutoff = cur["gap_ref"] * (1 - s.gap_discount)
        return {"points": daily + hourly, "deals": deals, "current": dict(cur) if cur else None,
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
        row = conn.execute(
            "SELECT id FROM sources ORDER BY kind != 'commodities', ruleset, house_id, name LIMIT 1").fetchone()
        if row is None:
            raise Missing("No auction data yet. It appears after the collector's first run "
                          "(`python dex.py collect`, or a few minutes after a hosted site starts).")
        return row[0]

    def _deal_params(self, source: int) -> dict:
        s = self.settings
        return {"source": source, "sigma": s.deal_sigma, "discount": s.deal_discount, "gap": s.gap_discount,
                "min_value": s.min_value}

    DEAL_CONDITION = ("((c.normal >= :min_value AND c.z <= -:sigma AND c.discount >= :discount) "
                      "OR (c.gap_ref >= :min_value AND c.gap >= :gap))")

    def get_ah(self, conn, q):
        """Current auctions grouped per item (variant), filtered and sorted like the in-game browser."""
        s = self.settings
        source = self._source_id(conn, q)
        page, per = _int(q, "page", 1, 1), _int(q, "per", 50, 1, 200)
        sort = _choice(q, "sort", ("name", "price", "qty", "level", "ilvl", "quality", "deal", "vendor"), "name")
        desc = _choice(q, "dir", ("asc", "desc"), "asc") == "desc"
        p = self._deal_params(source)
        where = []
        text = (q.get("q") or "").strip()
        if text:
            p["like"] = f"%{analyze.escape_like(text)}%"
            cond = "i.name LIKE :like ESCAPE '\\' OR pt.name LIKE :like ESCAPE '\\'"
            if text.isdigit():
                p["exact_id"] = int(text)
                cond += " OR g.item_id = :exact_id"
            where.append(f"({cond})")
        class_id = _int(q, "class")
        if class_id == -1:
            where.append("i.name IS NULL")  # not in Blizzard's item data yet
        elif class_id is not None:
            where.append("i.class_id = :class_id")
            p["class_id"] = class_id
            subclass = _int(q, "subclass")
            if subclass is not None:
                where.append("i.subclass_id = :subclass")
                p["subclass"] = subclass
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
                          ("pmin", "g.min_price >= :pmin"), ("pmax", "g.min_price <= :pmax")):
            value = _int(q, key, None, 0)
            if value is not None:
                where.append(cond)
                p[key] = value
        if q.get("deals") == "1":
            where.append(self.DEAL_CONDITION)
        if q.get("vendor") == "1":
            where.append("i.sell_price > 0 AND g.min_price < i.sell_price")

        body = f"""
            FROM (SELECT variant_id, MIN(item_id) AS item_id, MIN(unit_price) AS min_price,
                         MIN(CASE WHEN bid IS NOT NULL THEN (bid + quantity - 1) / quantity END) AS min_bid,
                         SUM(quantity) AS quantity, COUNT(*) AS auctions
                  FROM auctions WHERE source_id = :source GROUP BY variant_id) g
            JOIN variants v ON v.id = g.variant_id
            LEFT JOIN items i ON i.id = g.item_id
            LEFT JOIN pets pt ON v.pet_species != 0 AND pt.species_id = v.pet_species
            LEFT JOIN current c ON c.source_id = :source AND c.variant_id = g.variant_id
            {"WHERE " + " AND ".join(where) if where else ""}"""
        total = conn.execute(f"SELECT COUNT(*) {body}", p).fetchone()[0]
        way = "DESC" if desc else "ASC"
        rank = "CASE i.quality " + " ".join(f"WHEN '{name}' THEN {n}" for n, name in enumerate(QUALITIES)) + " END"
        order = {
            "name": f"COALESCE(pt.name, i.name) IS NULL, COALESCE(pt.name, i.name) COLLATE NOCASE {way}, g.item_id",
            "price": f"g.min_price IS NULL, g.min_price {way}",
            "qty": f"g.quantity {way}, g.min_price",
            "level": f"COALESCE(i.required_level, 0) {way}, i.name COLLATE NOCASE",
            "ilvl": f"i.item_level IS NULL, i.item_level {way}, i.name COLLATE NOCASE",
            "quality": f"{rank} IS NULL, {rank} {way}, i.name COLLATE NOCASE",
            # biggest discount first (asc) or biggest markup first (desc)
            "deal": f"COALESCE(c.normal, c.gap_ref) IS NULL OR g.min_price IS NULL, "
                    f"g.min_price * 1.0 / COALESCE(c.normal, c.gap_ref) {way}",
            # most vendor profit first (asc)
            "vendor": "i.sell_price IS NULL OR g.min_price IS NULL, "
                      f"(i.sell_price - g.min_price) {'ASC' if desc else 'DESC'}",
        }[sort]
        p.update(limit=per, offset=(page - 1) * per)
        rows = conn.execute(f"""
            SELECT g.*, v.bonus_key, v.pet_species, i.name, i.quality, i.icon, i.class_name, i.subclass_name,
                   i.inventory_type, i.item_level, i.required_level, i.sell_price, pt.name AS pet_name,
                   pt.icon AS pet_icon, c.normal, c.spread, c.z, c.discount, c.gap, c.gap_ref
            {body} ORDER BY {order} LIMIT :limit OFFSET :offset""", p).fetchall()
        results = []
        for r in rows:
            pet = r["pet_species"]
            ref = r["normal"] or r["gap_ref"]
            history_deal = (r["normal"] is not None and r["normal"] >= s.min_value and r["z"] is not None
                            and r["z"] <= -s.deal_sigma and r["discount"] >= s.deal_discount)
            gap_deal = r["gap"] is not None and r["gap_ref"] >= s.min_value and r["gap"] >= s.gap_discount
            results.append({
                "item_id": r["item_id"], "variant_id": r["variant_id"],
                "name": analyze.display_name(r["name"], r["item_id"], r["pet_name"], pet),
                "known": r["name"] is not None, "variant": analyze.variant_label(r["bonus_key"], pet),
                "icon": (r["pet_icon"] or r["icon"]) if pet else r["icon"], "quality": r["quality"],
                "class_name": r["class_name"], "subclass_name": r["subclass_name"],
                "slot": SLOTS.get(SLOT_ALIASES.get(r["inventory_type"] or "", r["inventory_type"] or "")),
                "item_level": r["item_level"],
                "required_level": r["required_level"], "sell_price": r["sell_price"],
                "price": r["min_price"], "min_bid": r["min_bid"], "quantity": r["quantity"],
                "auctions": r["auctions"], "normal": ref, "ref_kind": "history" if r["normal"] else "listings",
                "z": r["z"], "change": (r["min_price"] / ref - 1) if ref and r["min_price"] else None,
                "deal": "history" if history_deal else ("gap" if gap_deal else None),
                "below_vendor": bool(r["sell_price"] and r["min_price"] and r["min_price"] < r["sell_price"]),
            })
        return {"source": source, "total": total, "page": page, "per": per, "results": results}

    def get_ah_facets(self, conn, q):
        """Category tree, slots and quick counts for one house's current auctions."""
        source = self._source_id(conn, q)
        tree: dict = {}
        for r in conn.execute("""
                SELECT i.class_id, i.class_name, i.subclass_id, i.subclass_name, COUNT(DISTINCT a.variant_id) AS n
                FROM auctions a LEFT JOIN items i ON i.id = a.item_id AND i.name IS NOT NULL
                WHERE a.source_id = ? GROUP BY i.class_id, i.subclass_id""", (source,)):
            key = r["class_id"] if r["class_id"] is not None else -1
            node = tree.setdefault(key, {"id": key, "name": r["class_name"] if key != -1 else "Not in item data yet",
                                         "n": 0, "subclasses": []})
            node["n"] += r["n"]
            if key != -1 and r["subclass_id"] is not None:
                node["subclasses"].append({"id": r["subclass_id"], "n": r["n"],
                                           "name": r["subclass_name"] or f"Type {r['subclass_id']}"})
        classes = sorted(tree.values(), key=lambda c: (c["id"] == -1, c["name"] or ""))
        for c in classes:
            c["subclasses"].sort(key=lambda x: x["name"])
        slots: dict = {}
        for inv, n in conn.execute("""
                SELECT i.inventory_type, COUNT(DISTINCT a.variant_id) FROM auctions a JOIN items i ON i.id = a.item_id
                WHERE a.source_id = ? AND i.inventory_type IS NOT NULL AND i.inventory_type != 'NON_EQUIP'
                GROUP BY i.inventory_type""", (source,)):
            inv = SLOT_ALIASES.get(inv, inv)
            if inv in SLOTS:
                slots[inv] = slots.get(inv, 0) + n
        summary = conn.execute(
            "SELECT COUNT(*) AS auctions, COUNT(DISTINCT variant_id) AS items, COALESCE(SUM(quantity), 0) AS units "
            "FROM auctions WHERE source_id = ?", (source,)).fetchone()
        deals = conn.execute(f"SELECT COUNT(*) FROM current c WHERE c.source_id = :source AND {self.DEAL_CONDITION}",
                             self._deal_params(source)).fetchone()[0]
        below = conn.execute("""
            SELECT COUNT(*) FROM (SELECT a.variant_id FROM auctions a JOIN items i ON i.id = a.item_id
              WHERE a.source_id = ? AND i.sell_price > 0 GROUP BY a.variant_id
              HAVING MIN(a.unit_price) < MAX(i.sell_price))""", (source,)).fetchone()[0]
        src = conn.execute("SELECT id, name, faction, ruleset, last_taken_at FROM sources WHERE id = ?",
                           (source,)).fetchone()
        return {"source": dict(src), "classes": classes,
                "slots": [{"id": k, "name": name, "n": slots[k]} for k, name in SLOTS.items() if k in slots],
                "qualities": QUALITIES[:6], "counts": {**dict(summary), "deals": deals, "below_vendor": below},
                "ah_cut": analyze.ah_cut(src["faction"])}

    def get_ah_listings(self, conn, q):
        """Every auction for one item in one house, cheapest buyout first (bid-only last)."""
        s = self.settings
        source, vid = self._source_id(conn, q), _int(q, "variant")
        if vid is None:
            raise BadRequest("variant is required")
        rows = [dict(r, time_left_label=TIME_LEFT.get(r["time_left"] or "", r["time_left"])) for r in conn.execute(
            "SELECT auction_id, quantity, unit_price, buyout, bid, time_left FROM auctions "
            "WHERE source_id = ? AND variant_id = ? ORDER BY unit_price IS NULL, unit_price, quantity DESC LIMIT 300",
            (source, vid))]
        cur = conn.execute("SELECT normal, spread, gap_ref FROM current WHERE source_id = ? AND variant_id = ?",
                           (source, vid)).fetchone()
        cutoff = None
        if cur is not None and cur["normal"] is not None:
            cutoff = stats.cutoff_price(cur["normal"], cur["spread"], s.deal_sigma, s.deal_discount)
        elif cur is not None and cur["gap_ref"]:
            cutoff = cur["gap_ref"] * (1 - s.gap_discount)
        return {"listings": rows, "cutoff": cutoff, "normal": cur["normal"] if cur is not None else None}


def make_handler(api: Api):
    class Handler(BaseHTTPRequestHandler):
        server_version = "Itemdex"

        def log_message(self, fmt, *args):  # keep the console quiet
            pass

        def _send(self, code: int, body: bytes, content_type: str) -> None:
            self.send_response(code)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-cache")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def _json(self, code: int, data) -> None:
            self._send(code, json.dumps(data, separators=(",", ":")).encode(), "application/json; charset=utf-8")

        def do_HEAD(self):
            self.do_GET()

        def do_GET(self):
            url = urlsplit(self.path)
            if url.path.startswith("/api/"):
                q = {k: v[-1] for k, v in parse_qs(url.query).items()}
                try:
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
        except sqlite3.Error as e:
            print(f"  30-day limit check failed, will retry: {e}")
        time.sleep(600)


def serve(settings, *, host: str = "127.0.0.1", port: int = 8787, open_browser: bool = False) -> None:
    api = Api(settings)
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
