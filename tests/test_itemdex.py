"""Run with:  python -m unittest discover -s tests   (from the itemdex folder)"""
import math
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import analyze, collect, db, money, stats  # noqa: E402
from itemdex.config import Settings, load_dotenv  # noqa: E402


class MoneyTests(unittest.TestCase):
    def test_format(self):
        self.assertEqual(money.fmt(0), "0c")
        self.assertEqual(money.fmt(12_345), "1g 23s 45c")
        self.assertEqual(money.fmt(12_345, short=True), "1g 23s")
        self.assertEqual(money.fmt(1_234_567), "123g 45s")
        self.assertEqual(money.fmt(1_234_567, short=True), "123g")
        self.assertEqual(money.fmt(250_000_000), "25,000g")
        self.assertEqual(money.fmt(None), "-")

    def test_parse(self):
        self.assertEqual(money.parse("1g"), 10_000)
        self.assertEqual(money.parse("50s"), 5_000)
        self.assertEqual(money.parse("1g50s"), 15_000)
        self.assertEqual(money.parse("2.5g"), 25_000)
        self.assertEqual(money.parse("1g 2s 3c"), 10_203)
        self.assertEqual(money.parse("12345"), 12_345)
        with self.assertRaises(ValueError):
            money.parse("lots")


class StatsTests(unittest.TestCase):
    def test_summarize_weights_by_quantity(self):
        s = stats.summarize([(100, 10), (100, 5), (200, 85)])
        self.assertEqual(s.min_price, 100)
        self.assertEqual(s.quantity, 100)
        self.assertEqual(s.auctions, 3)
        self.assertEqual(s.levels[0], (100, 15, 2))
        self.assertEqual(s.market, 100)  # cheapest 15 units are all at 100
        self.assertEqual(s.median, 200)

    def test_gap_reference_ignores_lone_cheap_listing(self):
        s = stats.summarize([(5_000, 1), (48_000, 1), (50_000, 1)])
        self.assertEqual(s.gap_ref, 48_000)
        self.assertIsNone(stats.summarize([(5_000, 1)]).gap_ref)

    def test_no_gap_when_the_supply_sits_at_the_cheapest_price(self):
        # Light Shot on Horde: 67,015 units at 1c over 40 auctions, and one stack of 20 at 28g
        s = stats.summarize([(1, 1_675)] * 40 + [(280_000, 20)])
        self.assertEqual(s.gap_ref, 1)
        # two at the same low price against one higher: that low price is the market
        self.assertEqual(stats.summarize([(5_000, 1), (5_000, 1), (50_000, 1)]).gap_ref, 5_000)

    def test_spread_sees_a_price_that_swings(self):
        # Plans: Copper Chain Vest: one 6g 87s listing for 13 of 20 hours, 1s listings in the others.
        # Over half the hours at one price makes the MAD zero; the quartiles still see the swing.
        center, spread, _ = stats.robust_baseline([68_700] * 13 + [100] * 7)
        self.assertEqual(round(math.exp(center)), 68_700)
        self.assertGreater(stats.deviations(100, center, spread), -3)  # 1s is no outlier for this item

    def test_robust_baseline_shrugs_off_outliers(self):
        prices = [10_000] * 30 + [10_500] * 30 + [1] + [5_000_000]
        center, spread, n = stats.robust_baseline(prices)
        self.assertAlmostEqual(math.exp(center), 10_247, delta=300)
        self.assertLess(spread, 0.1)
        self.assertEqual(n, 62)

    def test_spread_floor(self):
        _, spread, _ = stats.robust_baseline([10_000] * 20)
        self.assertEqual(spread, stats.MIN_SPREAD)

    def test_cutoff_uses_the_stricter_rule(self):
        self.assertAlmostEqual(stats.cutoff_price(100, 0.05, 3, 0.25), 75)            # 25% rule wins
        self.assertAlmostEqual(stats.cutoff_price(100, 0.2, 3, 0.25), 100 * math.exp(-0.6))


class GroupingTests(unittest.TestCase):
    def test_variants_and_prices(self):
        auctions = [
            {"item": {"id": 1}, "quantity": 20, "unit_price": 500},                     # commodity
            {"item": {"id": 2, "bonus_lists": [9, 3]}, "quantity": 1, "buyout": 7_000},  # gear variant
            {"item": {"id": 2, "bonus_lists": [3, 9]}, "quantity": 1, "buyout": 7_100},  # same bonuses, other order
            {"item": {"id": 2}, "quantity": 1, "buyout": 5_000},                        # base item
            {"item": {"id": 82800, "pet_species_id": 39}, "quantity": 1, "buyout": 9},  # battle pet
            {"item": {"id": 3}, "quantity": 5, "buyout": 1_000},                        # Classic stack
            {"item": {"id": 4}, "quantity": 1, "bid": 50},                              # bid only: skipped
        ]
        groups = collect.group_auctions(auctions)
        self.assertEqual(groups[(1, "", 0)], [(500, 20)])
        self.assertEqual(sorted(groups[(2, "3:9", 0)]), [(7_000, 1), (7_100, 1)])
        self.assertEqual(groups[(2, "", 0)], [(5_000, 1)])
        self.assertEqual(groups[(82800, "", 39)], [(9, 1)])
        self.assertEqual(groups[(3, "", 0)], [(200, 5)])
        self.assertNotIn((4, "", 0), groups)


class PipelineTests(unittest.TestCase):
    """Feed hourly snapshots through ingest() and check what gets flagged."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.conn = db.connect(Path(self.tmp.name) / "test.db")
        self.settings = Settings(min_samples=6)
        self.source = db.upsert_source(self.conn, "commodities", "Test commodities", "commodities")["id"]

    def tearDown(self):
        self.conn.close()
        self.tmp.cleanup()

    def snapshot(self, hour, price, extra=()):
        # three listings at a time: a market, so its regular price counts without sales (analyze.DEEP_MARKET)
        auctions = [{"item": {"id": 10}, "quantity": 50, "unit_price": int(price * (1 + 0.01 * (hour % 3)))},
                    {"item": {"id": 10}, "quantity": 50, "unit_price": int(price * 1.05)},
                    {"item": {"id": 10}, "quantity": 50, "unit_price": int(price * 1.08)}]
        auctions += list(extra)
        return collect.ingest(self.conn, self.source, auctions, 1_700_000_000 + hour * 3600, self.settings)

    def test_history_deal_and_spike(self):
        for hour in range(10):
            self.snapshot(hour, 100_000)
        _, flagged = self.snapshot(10, 100_000, [{"item": {"id": 10}, "quantity": 3, "unit_price": 30_000}])
        self.assertEqual(flagged, 1)
        deals, total = analyze.find_deals(self.conn, self.settings)
        self.assertEqual(total, 1)
        d = deals[0]
        self.assertEqual((d["item_id"], d["price"], d["deal_qty"]), (10, 30_000, 3))
        self.assertEqual(d["signal"], "history")
        self.assertLess(d["z"], -3)
        self.assertTrue(d["proven"])
        # none seen selling (these auctions have no ids to follow): nothing counts as resellable
        self.assertEqual((d["resell_qty"], d["profit"]), (0, 0))

        self.snapshot(11, 250_000)  # supply dried up: price jumps
        spikes, _ = analyze.find_deals(self.conn, self.settings, direction="high")
        self.assertEqual([s["item_id"] for s in spikes], [10])
        self.assertEqual(analyze.find_deals(self.conn, self.settings)[1], 0)

    def test_gap_signal_without_history(self):
        _, flagged = self.snapshot(0, 100_000, [{"item": {"id": 10}, "quantity": 1, "unit_price": 20_000}])
        self.assertEqual(flagged, 1)
        deals, _ = analyze.find_deals(self.conn, self.settings)
        self.assertEqual(deals[0]["signal"], "gap")
        self.assertIsNone(deals[0]["z"])
        self.assertIsNone(deals[0]["profit"])  # no sales watched yet: unknown, not zero

    def test_min_value_filter(self):
        for hour in range(8):
            self.snapshot(hour, 500)  # 5 silver item
        self.snapshot(8, 500, [{"item": {"id": 10}, "quantity": 1, "unit_price": 100}])
        self.assertEqual(analyze.find_deals(self.conn, self.settings)[1], 0)
        self.assertEqual(analyze.find_deals(self.conn, self.settings, min_value=100)[1], 1)

    def test_compaction_rolls_up_old_hours(self):
        for hour in range(48):
            self.snapshot(hour, 100_000)
        now = 1_700_000_000 + 48 * 3600 + self.settings.hourly_retention_days * 86400
        removed = analyze.compact(self.conn, self.settings, now=now)
        self.assertGreater(removed, 0)
        days = self.conn.execute("SELECT COUNT(*), SUM(samples) FROM daily").fetchone()
        left = self.conn.execute("SELECT COUNT(*) FROM stats").fetchone()[0]
        self.assertEqual(days[1] + left, 48)


class DotenvTests(unittest.TestCase):
    def test_quotes_comments_and_bom(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / ".env"
            path.write_text('﻿# comment\nDEX_T_A="quoted value"\nDEX_T_B=plain  # note\nexport DEX_T_C=3\n',
                            encoding="utf-8")
            for key in ("DEX_T_A", "DEX_T_B", "DEX_T_C"):
                os.environ.pop(key, None)
            load_dotenv(path)
            self.assertEqual(os.environ["DEX_T_A"], "quoted value")
            self.assertEqual(os.environ["DEX_T_B"], "plain")
            self.assertEqual(os.environ["DEX_T_C"], "3")


if __name__ == "__main__":
    unittest.main()
