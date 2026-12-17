"""The itemdex: names, qualities, classes and icons from Blizzard's Game Data API.

Two ways to fill it:
  * sync_listed(): fetch details for items seen on the auction house (stubs), most
    interesting first. Runs after every collect, within a time budget.
  * crawl_all_items() / crawl_icons(): page through the item and media search
    endpoints to load every item in the game (about a few hundred requests).
refresh_stale() re-fetches details older than 25 days: Blizzard's API terms allow 30.
"""
from __future__ import annotations

import concurrent.futures as cf
import json
import time

from . import db
from .api import ApiError, NotFound
from .config import REFRESH_AFTER_DAYS

META_COLUMNS = [
    "name", "quality", "item_level", "required_level", "class_id", "class_name",
    "subclass_id", "subclass_name", "inventory_type", "sell_price", "purchase_price",
    "stackable", "max_count", "tooltip",
]


def localized(value, locale: str):
    """Search results carry every locale ({"en_US": ...}); plain endpoints a string."""
    if isinstance(value, dict):
        return value.get(locale) or value.get("en_US") or next((v for v in value.values() if v), None)
    return value


def tooltip_lines(preview, locale: str) -> list[list]:
    """The tooltip the game shows, from an item's preview_item: [left, right, color] rows, where
    color is "" (white), "green" (equip and use effects), "yellow" (flavor text, sets) or "grey"."""
    if not isinstance(preview, dict):
        return []
    rows: list[list] = []

    def text(node, *path):
        for key in path:
            node = node.get(key) if isinstance(node, dict) else None
        return localized(node, locale) if isinstance(node, (str, dict)) else None

    def add(left, right=None, color=""):
        left, right = localized(left, locale), localized(right, locale)
        if isinstance(left, str) and left or isinstance(right, str) and right:
            rows.append([left or "", right or "", color])

    add(text(preview, "binding", "name"))
    add(text(preview, "unique_equipped"))
    inventory = preview.get("inventory_type") or {}
    if inventory.get("type") and inventory.get("type") != "NON_EQUIP":
        add(text(inventory, "name"), None if preview.get("is_subclass_hidden") else text(preview, "item_subclass", "name"))
    weapon = preview.get("weapon") or {}
    if weapon:
        add(text(weapon, "damage", "display_string"), text(weapon, "attack_speed", "display_string"))
        add(text(weapon, "dps", "display_string"))
    add(text(preview, "armor", "display", "display_string"))
    for stat in preview.get("stats") or []:
        add(text(stat, "display", "display_string"), None, "green" if stat.get("is_equip_bonus") else "")
    add(text(preview, "container_slots", "display_string"))
    for spell in preview.get("spells") or []:
        add(text(spell, "description"), None, "green")
    add(text(preview, "durability", "display_string"))
    for key in ("level", "skill", "playable_classes", "reputation"):
        add(text(preview, "requirements", key, "display_string"))
    add(text(preview, "level", "display_string"))
    item_set = preview.get("set") or {}
    if item_set:
        add(text(item_set, "display_string"), None, "yellow")
        for effect in item_set.get("effects") or []:
            add(text(effect, "display_string"), None, "grey")
    if text(preview, "description"):
        add(f'"{text(preview, "description")}"', None, "yellow")
    return rows


def parse_item(d: dict, locale: str, full: bool = False) -> dict:
    """full: d is a whole item (/data/wow/item/{id}), which carries the tooltip; search results don't."""
    quality = d.get("quality") or {}
    item_class = d.get("item_class") or {}
    subclass = d.get("item_subclass") or {}
    inventory = d.get("inventory_type") or {}
    return {
        "id": int(d["id"]),
        "name": localized(d.get("name"), locale),
        "quality": quality.get("type"),
        "item_level": d.get("level"),
        "required_level": d.get("required_level"),
        "class_id": item_class.get("id"),
        "class_name": localized(item_class.get("name"), locale),
        "subclass_id": subclass.get("id"),
        "subclass_name": localized(subclass.get("name"), locale),
        "inventory_type": inventory.get("type"),
        "sell_price": d.get("sell_price"),
        "purchase_price": d.get("purchase_price"),
        "stackable": int(bool(d["is_stackable"])) if "is_stackable" in d else None,
        "max_count": d.get("max_count"),
        "tooltip": json.dumps(tooltip_lines(d.get("preview_item"), locale), separators=(",", ":")) if full else None,
    }


def icon_from_media(d: dict | None) -> str | None:
    for asset in (d or {}).get("assets") or []:
        if asset.get("key") == "icon" and asset.get("value"):
            return asset["value"]
    return None


def save_items(conn, items: list[dict]) -> None:
    """Upsert item details. Never touches the icon column."""
    if not items:
        return
    cols = ["id"] + META_COLUMNS
    placeholders = ", ".join("?" for _ in range(len(cols) + 2))
    # A search result has no tooltip, so saving one clears it and fill_tooltips() fetches it again:
    # keeping the old one would let it outlive updated_at, and Blizzard's 30-day limit with it.
    updates = ", ".join(f"{c} = excluded.{c}" for c in META_COLUMNS)
    sql = (f"INSERT INTO items ({', '.join(cols)}, missing, updated_at) VALUES ({placeholders}) "
           f"ON CONFLICT(id) DO UPDATE SET {updates}, missing = 0, updated_at = excluded.updated_at")
    now = int(time.time())
    with conn:
        conn.executemany(sql, [tuple(it.get(c) for c in cols) + (0, now) for it in items])


def _fetch_item(api, locale: str, item_id: int, need_meta: bool, need_icon: bool) -> dict:
    """Item details and icon, trying each static namespace in turn (WoW: Forever's own item
    data still lacks many Classic items, which the Classic Era namespace has)."""
    out: dict = {"id": item_id}
    try:
        for namespace in [api.ns_static] + list(getattr(api, "static_fallbacks", [])):
            try:
                data = api.get(f"/data/wow/item/{item_id}", namespace).data if need_meta else None
            except NotFound:
                continue
            if data is not None:
                out["meta"] = parse_item(data, locale, full=True)
            if need_icon:
                try:
                    out["icon"] = icon_from_media(api.get(f"/data/wow/media/item/{item_id}", namespace).data) or ""
                except NotFound:
                    if need_meta:
                        out["icon"] = ""
                    else:
                        continue  # only the icon was missing here: try the next namespace
            return out
        out["missing"] = need_meta
        if need_icon and not need_meta:
            out["icon"] = ""
    except (ApiError, KeyError, TypeError, ValueError) as e:
        out["error"] = str(e)
    return out


def _save_fetched(conn, results: list[dict]) -> int:
    save_items(conn, [r["meta"] for r in results if "meta" in r])
    now = int(time.time())
    cleared = ", ".join(f"{c} = NULL" for c in META_COLUMNS)
    with conn:
        conn.executemany("UPDATE items SET icon = ? WHERE id = ?",
                         [(r["icon"], r["id"]) for r in results if "icon" in r])
        # No namespace has it (any more): drop what we had, since it can't be refreshed.
        conn.executemany(f"UPDATE items SET {cleared}, icon = NULL, missing = 1, updated_at = ? WHERE id = ?",
                         [(now, r["id"]) for r in results if r.get("missing")])
    return sum(1 for r in results if "error" in r)


def _fetch_all(conn, api, settings, todo: list[tuple[int, bool, bool]], *, budget: float | None,
               workers: int, log) -> int:
    """todo: (item_id, need_meta, need_icon). Fetches in chunks until done or out of time."""
    deadline = time.monotonic() + budget if budget else None
    done = errors = 0
    with cf.ThreadPoolExecutor(max_workers=workers) as pool:
        for start in range(0, len(todo), 200):
            if deadline and time.monotonic() > deadline:
                log(f"  itemdex: time budget used, {len(todo) - done:,} items left for next run")
                break
            chunk = todo[start:start + 200]
            results = list(pool.map(lambda t: _fetch_item(api, settings.locale, *t), chunk))
            errors += _save_fetched(conn, results)
            done += len(chunk)
            if len(todo) > 200:
                log(f"  itemdex: {done:,}/{len(todo):,}")
    if errors:
        log(f"  itemdex: {errors} items failed (will retry next run)")
    return done


def sync_listed(conn, api, settings, *, limit: int = 20_000, budget: float | None = 120,
                only_listed: bool = True, workers: int = 8, log=print) -> int:
    """Fetch details + icons for items missing them, deals and busiest items first."""
    listed_filter = ("AND (c.item_id IS NOT NULL OR EXISTS (SELECT 1 FROM auctions a WHERE a.item_id = i.id))"
                     if only_listed else "")
    todo = conn.execute(f"""
        SELECT i.id, i.name IS NULL AS need_meta, i.icon IS NULL AS need_icon
        FROM items i
        LEFT JOIN (SELECT item_id, MIN(z) AS z, MAX(gap) AS gap, SUM(auctions) AS n
                   FROM current GROUP BY item_id) c ON c.item_id = i.id
        WHERE i.missing = 0 AND (i.name IS NULL OR i.icon IS NULL) {listed_filter}
        ORDER BY (COALESCE(c.z, 0) <= -2 OR COALESCE(c.gap, 0) >= 0.4) DESC, COALESCE(c.n, 0) DESC, i.id
        LIMIT ?""", (limit,)).fetchall()
    if not todo:
        return 0
    log(f"  itemdex: fetching details for {len(todo):,} items")
    return _fetch_all(conn, api, settings, [(r["id"], bool(r["need_meta"]), bool(r["need_icon"])) for r in todo],
                      budget=budget, workers=workers, log=log)


def fill_tooltips(conn, api, settings, *, limit: int = 20_000, budget: float | None = 120,
                  workers: int = 8, log=print) -> int:
    """Fetch the tooltip of items whose details came without one (stored before tooltips, or from
    the item search), deals and busiest first. Only the item itself: icons are there already."""
    todo = [r[0] for r in conn.execute("""
        SELECT i.id FROM items i
        LEFT JOIN (SELECT item_id, SUM(auctions) AS n FROM current GROUP BY item_id) c ON c.item_id = i.id
        WHERE i.missing = 0 AND i.name IS NOT NULL AND i.tooltip IS NULL
        ORDER BY c.item_id IS NULL, COALESCE(c.n, 0) DESC, i.id LIMIT ?""", (limit,))]
    if not todo:
        return 0
    log(f"  itemdex: fetching tooltips for {len(todo):,} items")
    return _fetch_all(conn, api, settings, [(item_id, True, False) for item_id in todo],
                      budget=budget, workers=workers, log=log)


def refresh_stale(conn, api, settings, *, limit: int = 50_000, budget: float | None = 120,
                  workers: int = 8, log=print) -> int:
    """Re-fetch item details older than REFRESH_AFTER_DAYS, oldest first. Blizzard's API terms
    allow keeping them 30 days; retention.prune() clears whatever this doesn't reach in time.
    Items that weren't in any namespace get checked again too: Forever's item data is growing."""
    due = int(time.time()) - REFRESH_AFTER_DAYS * 86400
    todo = [r[0] for r in conn.execute(
        "SELECT id FROM items WHERE COALESCE(updated_at, 0) < ? "
        "AND (name IS NOT NULL OR COALESCE(icon, '') != '' OR missing = 1) ORDER BY updated_at LIMIT ?",
        (due, limit))]
    if not todo:
        return 0
    log(f"  itemdex: refreshing {len(todo):,} items last fetched over {REFRESH_AFTER_DAYS} days ago")
    return _fetch_all(conn, api, settings, [(item_id, True, True) for item_id in todo],
                      budget=budget, workers=workers, log=log)


def sync_pets(conn, api, settings, *, limit: int = 3000, workers: int = 8, log=print) -> int:
    """Fetch pet species that are new, or due a refresh (see refresh_stale)."""
    due = int(time.time()) - REFRESH_AFTER_DAYS * 86400
    todo = [r[0] for r in conn.execute(
        "SELECT species_id FROM pets WHERE (missing = 0 AND (name IS NULL OR icon IS NULL)) "
        "OR COALESCE(updated_at, 0) < ? ORDER BY updated_at LIMIT ?", (due, limit))]
    if not todo:
        return 0

    def work(species_id):
        try:
            d = api.static(f"/data/wow/pet/{species_id}").data
            return species_id, localized(d.get("name"), settings.locale), d.get("icon") or "", 0
        except NotFound:
            return species_id, None, "", 1
        except ApiError:
            return None

    with cf.ThreadPoolExecutor(max_workers=workers) as pool:
        results = [r for r in pool.map(work, todo) if r]
    now = int(time.time())
    with conn:
        conn.executemany("UPDATE pets SET name = ?, icon = ?, missing = ?, updated_at = ? WHERE species_id = ?",
                         [(name, icon, missing, now, sid) for sid, name, icon, missing in results])
    log(f"  pets: fetched {len(results):,} species")
    return len(results)


def crawl_all_items(conn, api, settings, *, log=print) -> bool:
    """Page through /search/item by id. Resumable: progress is kept in the meta table."""
    start = int(db.meta_get(conn, "crawl.items.next", "1") or 1)
    pages = 0
    while True:
        try:
            resp = api.static("/data/wow/search/item",
                              params={"orderby": "id", "_pageSize": 1000, "id": f"[{start},]"})
        except ApiError as e:
            log(f"  item search failed at id {start}: {e}")
            return False
        items = []
        for result in (resp.data or {}).get("results") or []:
            try:
                items.append(parse_item(result.get("data") or {}, settings.locale))
            except (KeyError, TypeError, ValueError):
                continue
        if not items:
            break
        save_items(conn, items)
        start = max(it["id"] for it in items) + 1
        db.meta_set(conn, "crawl.items.next", str(start))
        pages += 1
        log(f"  items: page {pages}, up to id {start - 1:,} ({len(items)} items)")
    db.meta_set(conn, "crawl.items.next", "1")
    return True


def crawl_icons(conn, api, settings, *, log=print) -> bool:
    """Page through /search/media (tag item) to get icons in bulk instead of 1 request per item."""
    start = int(db.meta_get(conn, "crawl.media.next", "1") or 1)
    pages = 0
    while True:
        try:
            resp = api.static("/data/wow/search/media", localized=False,
                              params={"tags": "item", "orderby": "id", "_pageSize": 1000, "id": f"[{start},]"})
        except ApiError as e:
            log(f"  media search unavailable ({e}); icons will be fetched one item at a time instead")
            return False
        pairs, top = [], None
        for result in (resp.data or {}).get("results") or []:
            d = result.get("data") or {}
            if d.get("id") is None:
                continue
            media_id = int(d["id"])
            top = media_id if top is None else max(top, media_id)
            icon = icon_from_media(d)
            if icon:
                pairs.append((media_id, icon))
        if top is None:
            break
        now = int(time.time())
        with conn:  # updated_at dates the rows this creates; existing rows keep their own
            conn.executemany(
                "INSERT INTO items (id, icon, updated_at) VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE "
                "SET icon = excluded.icon WHERE items.icon IS NULL OR items.icon = ''",
                [(media_id, icon, now) for media_id, icon in pairs])
        start = top + 1
        db.meta_set(conn, "crawl.media.next", str(start))
        pages += 1
        log(f"  icons: page {pages}, up to id {top:,} ({len(pairs)} icons)")
    db.meta_set(conn, "crawl.media.next", "1")
    return True
