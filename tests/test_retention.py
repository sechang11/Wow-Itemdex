"""The 30-day limit from Blizzard's API terms (retention.py), and the item refresh that keeps
item details from reaching it."""
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import config, db, items, retention  # noqa: E402
from itemdex.api import NotFound  # noqa: E402
from itemdex.config import Settings  # noqa: E402

DAY = 86400
NOW = 1_800_000_000


def ago(days: float) -> int:
    return NOW - int(days * DAY)


class PruneTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.conn = db.connect(Path(self.tmp.name) / "t.db")

    def tearDown(self):
        self.conn.close()
        self.tmp.cleanup()

    def count(self, sql, *params):
        return self.conn.execute(sql, params).fetchone()[0]

    def test_deletes_everything_past_the_limit(self):
        c = self.conn
        live = db.upsert_source(c, "forever:111", "Normal · Alliance", "house")["id"]
        dropped = db.upsert_source(c, "forever:114", "Normal · Horde", "house")["id"]  # not collected for 31 days
        vids = db.variant_ids(c, [(10, "", 0), (20, "", 0), (30, "", 0), (40, "", 0), (82800, "", 5)])
        v10, v20, v30, v40, pet = (vids[k] for k in [(10, "", 0), (20, "", 0), (30, "", 0), (40, "", 0), (82800, "", 5)])
        with c:
            c.execute("UPDATE sources SET last_taken_at = ?, last_modified = 'a' WHERE id = ?", (ago(0.1), live))
            c.execute("UPDATE sources SET last_taken_at = ?, last_modified = 'b' WHERE id = ?", (ago(31), dropped))
            c.executemany("INSERT INTO stats VALUES (?, ?, ?, 100, 100, 100, 1, 1)",
                          [(live, v10, ago(1)), (live, v10, ago(35)), (live, v30, ago(40))])
            c.executemany("INSERT INTO daily VALUES (?, ?, ?, 100, 100, 100, 1, 24)",
                          [(live, v10, ago(35)), (live, v20, ago(25))])
            c.executemany("INSERT INTO deal_log (source_id, variant_id, taken_at, price) VALUES (?, ?, ?, 50)",
                          [(live, v10, ago(1)), (live, v10, ago(35))])
            c.executemany("INSERT INTO snapshots (source_id, taken_at, fetched_at, auctions, variants) "
                          "VALUES (?, ?, ?, 1, 1)",
                          [(live, ago(1), ago(1)), (live, ago(35), ago(35))])
            for source, vid, item_id, taken_at in [(live, v10, 10, ago(0.1)), (live, pet, 82800, ago(0.1)),
                                                   (dropped, v40, 40, ago(31))]:
                c.execute("INSERT INTO current (source_id, variant_id, item_id, taken_at, min_price, market, "
                          "quantity, auctions) VALUES (?, ?, ?, ?, 100, 100, 1, 1)", (source, vid, item_id, taken_at))
                c.execute("INSERT INTO ladder VALUES (?, ?, 100, 1, 1)", (source, vid))
                c.execute("INSERT INTO auctions (source_id, auction_id, variant_id, item_id, quantity, unit_price, "
                          "buyout, bid, time_left) VALUES (?, ?, ?, ?, 1, 100, 100, NULL, 'LONG')",
                          (source, vid, vid, item_id))
            c.executemany("INSERT INTO items (id, name, icon, missing, updated_at) VALUES (?, ?, ?, ?, ?)", [
                (10, "Fresh", "i10", 0, ago(2)),
                (20, "Stale", "i20", 0, ago(31)),        # not refreshed in time: cleared, kept as a stub
                (30, None, None, 0, None),               # stub whose only variant is gone: deleted
                (40, "Fresh, unlisted", "i40", 0, ago(2)),
                (50, None, "i50", 0, None),              # icon from before updated_at was set: deleted
                (60, None, None, 1, ago(40)),            # old "not found" result: deleted
            ])
            c.executemany("INSERT INTO pets (species_id, name, updated_at) VALUES (?, ?, ?)",
                          [(5, "Listed pet", ago(1)), (99, "Unlisted pet", ago(1))])
        db.meta_set(c, "retention.variant_max", str(max(vids.values())))  # as if it had run before

        removed = retention.prune(c, now=NOW)

        self.assertEqual(self.count("SELECT COUNT(*) FROM stats"), 1)
        self.assertEqual(self.count("SELECT COUNT(*) FROM daily WHERE variant_id = ?", v20), 1)
        self.assertEqual(self.count("SELECT COUNT(*) FROM daily"), 1)
        self.assertEqual(self.count("SELECT MIN(taken_at) FROM deal_log"), ago(1))
        self.assertEqual(self.count("SELECT MIN(taken_at) FROM snapshots"), ago(1))
        for table in ("current", "ladder", "auctions"):
            self.assertEqual(self.count(f"SELECT COUNT(*) FROM {table} WHERE source_id = ?", dropped), 0)
            self.assertEqual(self.count(f"SELECT COUNT(*) FROM {table} WHERE source_id = ?", live), 2)
        gone = c.execute("SELECT last_taken_at, last_modified FROM sources WHERE id = ?", (dropped,)).fetchone()
        self.assertEqual(tuple(gone), (None, None))
        self.assertEqual(self.count("SELECT last_modified FROM sources WHERE id = ?", live), "a")
        self.assertEqual({r[0] for r in c.execute("SELECT id FROM variants")}, {v10, v20, pet})
        rows = {r["id"]: r for r in c.execute("SELECT * FROM items")}
        self.assertEqual(sorted(rows), [10, 20, 40])
        self.assertEqual(rows[10]["name"], "Fresh")
        self.assertIsNone(rows[20]["name"])
        self.assertIsNone(rows[20]["icon"])
        self.assertEqual([r[0] for r in c.execute("SELECT species_id FROM pets")], [5])
        self.assertEqual(removed["hourly stats"], 2)
        self.assertEqual(db.meta_get(c, "retention.pruned_at"), str(NOW))

    def test_new_variants_wait_for_the_next_run(self):
        # Another process may have created a variant a moment before storing the rows that use it.
        vid = db.variant_ids(self.conn, [(10, "", 0)])[(10, "", 0)]
        retention.prune(self.conn, now=NOW)
        self.assertEqual(self.count("SELECT COUNT(*) FROM variants WHERE id = ?", vid), 1)
        retention.prune(self.conn, now=NOW + 3600)
        self.assertEqual(self.count("SELECT COUNT(*) FROM variants WHERE id = ?", vid), 0)

    def test_enforce_runs_hourly_and_skips_the_demo(self):
        settings = Settings()
        self.assertIsNotNone(retention.enforce(self.conn, settings, now=NOW))
        self.assertIsNone(retention.enforce(self.conn, settings, now=NOW + 600))
        self.assertIsNotNone(retention.enforce(self.conn, settings, now=NOW + 3700))
        db.meta_set(self.conn, "demo", "1")
        self.assertIsNone(retention.enforce(self.conn, settings, force=True, now=NOW + 9000))
        self.assertEqual(retention.prune(self.conn, now=NOW + 9000), {})

    def test_settings_stay_inside_the_limit(self):
        with tempfile.TemporaryDirectory() as tmp, \
                mock.patch.object(config, "PROJECT_ROOT", Path(tmp)), \
                mock.patch.dict(os.environ, {"DEX_BASELINE_DAYS": "45", "DEX_HOURLY_RETENTION_DAYS": "60"}):
            s = config.load_settings()
        self.assertEqual(s.baseline_days, 28)
        self.assertEqual(s.hourly_retention_days, 29)


class Response:
    def __init__(self, data):
        self.data = data


class FakeAPI:
    """Just enough of BlizzardAPI for items._fetch_item."""
    ns_static = "static-forever-us"
    static_fallbacks = ["static-classic1x-us"]

    def __init__(self, known: dict):
        self.known = known
        self.calls = []

    def get(self, path, namespace, **kwargs):
        self.calls.append(path)
        if (namespace, path) in self.known:
            return Response(self.known[(namespace, path)])
        raise NotFound(f"{path} not found")


class RefreshTests(unittest.TestCase):
    def test_refreshes_old_item_details(self):
        with tempfile.TemporaryDirectory() as tmp:
            conn = db.connect(Path(tmp) / "t.db")
            now = int(time.time())
            with conn:
                conn.executemany("INSERT INTO items (id, name, icon, updated_at) VALUES (?, ?, ?, ?)", [
                    (2589, "Old name", "old.jpg", now - 26 * DAY),   # due: refetched (from Classic Era)
                    (9999, "Removed", "gone.jpg", now - 26 * DAY),   # due, but Blizzard has no data any more
                    (4306, "Silk Cloth", "silk.jpg", now - 1 * DAY),  # fresh: left alone
                ])
            api = FakeAPI({
                ("static-classic1x-us", "/data/wow/item/2589"): {
                    "id": 2589, "name": "Linen Cloth", "quality": {"type": "COMMON"}, "level": 5,
                    "item_class": {"id": 7, "name": "Trade Goods"}, "sell_price": 13, "is_stackable": True},
                ("static-classic1x-us", "/data/wow/media/item/2589"): {
                    "assets": [{"key": "icon", "value": "https://render.example/linen.jpg"}]},
            })
            done = items.refresh_stale(conn, api, Settings(), log=lambda *_: None)
            rows = {r["id"]: r for r in conn.execute("SELECT * FROM items")}
            conn.close()
        self.assertEqual(done, 2)
        self.assertNotIn("/data/wow/item/4306", api.calls)
        self.assertEqual(rows[2589]["name"], "Linen Cloth")
        self.assertEqual(rows[2589]["icon"], "https://render.example/linen.jpg")
        self.assertGreaterEqual(rows[2589]["updated_at"], now)
        self.assertIsNone(rows[9999]["name"])
        self.assertIsNone(rows[9999]["icon"])
        self.assertEqual(rows[9999]["missing"], 1)
        self.assertEqual(rows[4306]["name"], "Silk Cloth")


if __name__ == "__main__":
    unittest.main()
