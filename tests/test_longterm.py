"""The long-term average price (longterm.py) and how it stays inside the 30-day limit."""
import math
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import db, longterm, retention, web  # noqa: E402
from itemdex.config import Settings  # noqa: E402

DAY = 86400
TODAY = 1_800_000_000 // DAY * DAY  # a UTC midnight
NOW = TODAY + 10 * 3600             # 10:00 UTC


class FoldTests(unittest.TestCase):
    def test_older_days_count_less(self):
        averages = {}
        longterm.fold(averages, 0, {(1, 1): 100}, half_life=1)
        changed = longterm.fold(averages, DAY, {(1, 1): 400}, half_life=1)
        log_price, weight, days, last_day = averages[(1, 1)]
        # A day later the first day's weight has halved: (0.5 ln 100 + 1 ln 400) / 1.5
        self.assertAlmostEqual(math.exp(log_price), 100 ** (1 / 3) * 400 ** (2 / 3))
        self.assertEqual((weight, days, last_day), (1.5, 2, DAY))
        self.assertEqual(changed, {(1, 1)})
        # a day that was already counted changes nothing
        self.assertEqual(longterm.fold(averages, DAY, {(1, 1): 1}, half_life=1), set())
        self.assertEqual(averages[(1, 1)][2], 2)

    def test_days_without_listings_still_age_the_average(self):
        averages = {}
        longterm.fold(averages, 0, {(1, 1): 100}, half_life=1)
        longterm.fold(averages, 3 * DAY, {(1, 1): 400}, half_life=1)  # not listed for two days
        self.assertAlmostEqual(averages[(1, 1)][1], 1 + 0.125)


class UpdateTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name) / "t.db"
        self.conn = db.connect(self.path)
        self.source = db.upsert_source(self.conn, "forever:111", "Normal · Alliance", "house")["id"]
        self.vid = db.variant_ids(self.conn, [(2589, "", 0)])[(2589, "", 0)]
        self.settings = Settings(db_path=self.path)

    def tearDown(self):
        self.conn.close()
        self.tmp.cleanup()

    def add_day(self, day: int, price: int, hours=range(24)) -> None:
        with self.conn:
            self.conn.executemany(
                "INSERT INTO stats VALUES (?, ?, ?, ?, ?, ?, 10, 2)",
                [(self.source, self.vid, day + h * 3600, price, price, price) for h in hours])

    def row(self):
        return self.conn.execute("SELECT * FROM longterm WHERE source_id = ? AND variant_id = ?",
                                 (self.source, self.vid)).fetchone()

    def test_counts_each_finished_day_once(self):
        self.add_day(TODAY - 2 * DAY, 100)
        self.add_day(TODAY - DAY, 100)
        self.add_day(TODAY, 900, hours=range(10))  # today isn't over: not counted yet
        self.assertEqual(longterm.update(self.conn, self.settings, now=NOW), 2)
        self.assertEqual((self.row()["price"], self.row()["days"]), (100, 2))
        self.assertEqual(db.meta_get(self.conn, longterm.META_KEY), str(TODAY - DAY))

        self.assertEqual(longterm.update(self.conn, self.settings, now=NOW + 3600), 0)
        self.assertEqual(self.row()["days"], 2)

        self.add_day(TODAY, 900, hours=range(10, 24))
        self.assertEqual(longterm.update(self.conn, self.settings, now=NOW + DAY), 1)
        row = self.row()
        self.assertEqual((row["days"], row["last_day"]), (3, TODAY))
        self.assertTrue(100 < row["price"] < 900)

    def test_a_day_is_its_median_hourly_price(self):
        self.add_day(TODAY - DAY, 100, hours=range(20))
        self.add_day(TODAY - DAY, 5000, hours=range(20, 24))  # a few hours of silly listings
        longterm.update(self.conn, self.settings, now=NOW)
        self.assertEqual(self.row()["price"], 100)

    def test_turning_it_off_deletes_them(self):
        self.add_day(TODAY - DAY, 100)
        longterm.update(self.conn, self.settings, now=NOW)
        self.assertIsNotNone(self.row())
        longterm.update(self.conn, Settings(longterm_half_life=0), now=NOW + DAY)
        self.assertIsNone(self.row())
        self.assertIsNone(db.meta_get(self.conn, longterm.META_KEY))

    def test_prune_deletes_averages_not_recalculated_for_29_days(self):
        other = db.variant_ids(self.conn, [(4306, "", 0)])[(4306, "", 0)]
        with self.conn:
            self.conn.executemany(longterm.UPSERT, [
                (self.source, self.vid, 100, math.log(100), 1.0, 40, TODAY - 2 * DAY),
                (self.source, other, 100, math.log(100), 1.0, 40, TODAY - 30 * DAY),
            ])
        db.meta_set(self.conn, "retention.variant_max", str(max(self.vid, other)))
        removed = retention.prune(self.conn, now=NOW)
        self.assertEqual(removed["long-term averages"], 1)
        self.assertEqual([r[0] for r in self.conn.execute("SELECT variant_id FROM longterm")], [self.vid])
        # a variant only the long-term average still uses is kept
        self.assertIsNotNone(self.conn.execute("SELECT 1 FROM variants WHERE id = ?", (self.vid,)).fetchone())

    def test_enforce_counts_days_before_pruning(self):
        self.add_day(TODAY - DAY, 100)
        retention.enforce(self.conn, self.settings, now=NOW)
        self.assertEqual(self.row()["days"], 1)

    def test_item_page_gets_it(self):
        self.add_day(TODAY - DAY, 250)
        longterm.update(self.conn, self.settings, now=NOW)
        api = web.Api(self.settings)
        h = api.handle("history", {"source": str(self.source), "variant": str(self.vid), "days": "7"})
        self.assertEqual(h["longterm"]["price"], 250)
        self.assertEqual(h["longterm"]["days"], 1)
        self.assertEqual(h["longterm_half_life"], 60)


class SettingTests(unittest.TestCase):
    def test_half_life_setting(self):
        import os
        from unittest import mock
        from itemdex import config
        for raw, expected in (("", 60), ("90", 90), ("0", 0), ("-5", 0)):
            with tempfile.TemporaryDirectory() as tmp, \
                    mock.patch.object(config, "PROJECT_ROOT", Path(tmp)), \
                    mock.patch.dict(os.environ, {"DEX_LONGTERM_HALF_LIFE_DAYS": raw}):
                self.assertEqual(config.load_settings().longterm_half_life, expected)


if __name__ == "__main__":
    unittest.main()
