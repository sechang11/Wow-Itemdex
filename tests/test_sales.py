"""Estimated sales (sales.py) and what they feed: the current table, deals and the addon's prices."""
import re
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import addon, analyze, buying, collect, db, items  # noqa: E402
from itemdex.config import Settings  # noqa: E402

HOUR = 3600
T0 = 1_800_000_000 // HOUR * HOUR


def auction(aid, item, price, qty=1, left="LONG", commodity=False):
    a = {"id": aid, "item": {"id": item}, "quantity": qty, "time_left": left}
    if commodity:
        a["unit_price"] = price
    else:
        a["buyout"] = price * qty
    return a


class SalesTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.settings = Settings(db_path=Path(self.tmp.name) / "s.db", min_samples=3)
        self.conn = db.connect(self.settings.db_path)
        items.save_items(self.conn, [{"id": 1, "name": "Bolt of Silk"}, {"id": 2, "name": "Linen Cloth"}])
        self.source = db.upsert_source(self.conn, "forever:111", "Normal · Alliance", "house")["id"]

    def tearDown(self):
        self.conn.close()
        self.tmp.cleanup()

    def snap(self, hour, auctions, detect=True):
        collect.ingest(self.conn, self.source, auctions, T0 + hour * HOUR, self.settings, detect_sales=detect)

    def sold(self):
        return [tuple(r) for r in self.conn.execute("SELECT quantity, value FROM sales ORDER BY taken_at")]

    def test_bought_from_the_cheapest_up(self):
        self.snap(0, [auction(1, 1, 10), auction(2, 1, 20), auction(3, 1, 30)])
        self.snap(1, [auction(2, 1, 20)])  # the 10 was bought; the 30 went while the 20 stayed: cancelled
        self.assertEqual(self.sold(), [(1, 10)])

    def test_expiry_is_not_a_sale(self):
        self.snap(0, [auction(1, 1, 10, left="SHORT"), auction(2, 1, 20, left="MEDIUM"), auction(3, 1, 50, left="LONG")])
        self.snap(1, [])  # under 2 hours left an hour ago: they may simply have run out
        self.assertEqual(self.sold(), [(1, 50)])

    def test_a_longer_gap_lets_more_run_out(self):
        self.snap(0, [auction(1, 1, 10, left="LONG"), auction(2, 2, 5, qty=20, left="LONG", commodity=True)])
        self.snap(3, [auction(2, 2, 5, qty=15, left="LONG", commodity=True)])
        # 2 to 12 hours left three hours ago: the auction may have run out; the 5 units taken from
        # the commodity listing that's still there were bought
        self.assertEqual(self.sold(), [(5, 25)])

    def test_part_of_a_commodity_listing(self):
        self.snap(0, [auction(1, 2, 5, qty=200, commodity=True), auction(2, 2, 6, qty=100, commodity=True)])
        self.snap(1, [auction(1, 2, 5, qty=150, commodity=True), auction(2, 2, 6, qty=100, commodity=True)])
        self.assertEqual(self.sold(), [(50, 250)])

    def test_downtime_does_not_water_the_rate_down(self):
        self.snap(0, [auction(1, 1, 10), auction(2, 1, 20)])
        self.snap(1, [auction(2, 1, 20)])         # one sold in the first hour
        self.snap(61, [auction(2, 1, 20)])        # the collector was down for two and a half days
        self.snap(62, [auction(2, 1, 20), auction(3, 1, 30)])
        row = self.conn.execute("SELECT sold7, sold_day FROM current").fetchone()
        self.assertEqual(row["sold7"], 1)
        self.assertEqual(row["sold_day"], 12)     # 1 over the 2 hours watched, not over 62

    def test_how_auctions_ended(self):
        self.snap(0, [auction(1, 1, 100), auction(2, 1, 100, left="SHORT")])  # there when tracking began
        self.snap(1, [auction(1, 1, 100), auction(2, 1, 100, left="SHORT"), auction(3, 1, 80)])  # 3 is new
        self.snap(2, [auction(1, 1, 100), auction(3, 1, 80)])  # 2 may have run out: ended, not sold
        self.snap(4, [auction(1, 1, 100)])  # 3 bought, three hours after it showed up
        self.assertEqual(dict(self.conn.execute("SELECT auction_id, first_seen FROM auctions")), {1: None})
        # against the market price the snapshot before had (80): 100 is 1.25x (bucket 5), 80 is 1.0x (bucket 3)
        self.assertEqual([tuple(r) for r in self.conn.execute(
            "SELECT bucket, ended, sold, hours, timed FROM outcomes ORDER BY bucket")], [(3, 1, 1, 3, 1), (5, 1, 0, 0, 0)])
        # only auctions whose listing was seen have a listing hour: the one before the snapshot that had 3 first
        self.assertEqual([tuple(r) for r in self.conn.execute(
            "SELECT class_id, hour, bucket, ended, sold, hours FROM listing_hours")],
            [(-1, T0 // HOUR % 24, 3, 1, 1, 3)])

    def test_a_stack_bought_a_few_at_a_time_counts_in_part(self):
        # 20 Silk: 5 bought, then 10, then the last 5 may have run out. 15 of 20 sold: three quarters of a
        # sale, where counting only stacks bought whole said none. 10 Linen go at once: a whole sale
        def silk(left_units, left="LONG"):
            return auction(1, 1, 100, qty=left_units, left=left, commodity=True)

        linen = auction(3, 2, 60, qty=10, commodity=True)
        self.snap(0, [silk(20), auction(2, 2, 50, qty=10, commodity=True), linen])
        self.snap(1, [silk(15), linen])
        self.snap(2, [silk(5, "SHORT"), linen])
        self.assertEqual(self.conn.execute("SELECT bought FROM auctions WHERE auction_id = 1").fetchone()[0], 15)
        self.snap(3, [linen])
        ended = {item: (n, round(sold, 3)) for item, n, sold in self.conn.execute(
            "SELECT v.item_id, SUM(o.ended), SUM(o.sold) FROM outcomes o JOIN variants v ON v.id = o.variant_id "
            "GROUP BY v.item_id")}
        self.assertEqual(ended, {1: (1, 0.75), 2: (1, 1.0)})
        self.assertEqual(sorted(self.sold()), [(5, 500), (10, 500), (10, 1000)])  # every unit bought is a sale

    def test_gear_gone_far_over_its_regular_price_was_cancelled(self):
        items.save_items(self.conn, [{"id": 3, "name": "Gypsy Tunic", "class_id": 4, "stackable": 0},
                                     {"id": 4, "name": "Gypsy Boots", "class_id": 4, "stackable": 0},
                                     {"id": 5, "name": "Iron Ore", "class_id": 7, "stackable": 1}])
        steady = [auction(1, 3, 1_000), auction(2, 4, 1_000), auction(3, 5, 100, qty=10, commodity=True)]
        for hour in range(5):  # 10s, 10s and 1s each for five hours: their regular prices, steady
            self.snap(hour, steady)
        # all three sell, and each is listed again: the tunic at 5x (a typo?), the boots at 1.4x, the ore at 5x
        self.snap(5, [auction(4, 3, 5_000), auction(5, 4, 1_400), auction(6, 5, 500, qty=10, commodity=True)])
        self.snap(6, [])
        sold = {r[0]: (r[1], r[2]) for r in self.conn.execute(
            "SELECT v.item_id, s.quantity, s.value FROM sales s JOIN variants v ON v.id = s.variant_id "
            "WHERE s.taken_at = ?", (T0 + 6 * HOUR,))}
        # the tunic went at 1.5x or more over a steady price: cancelled. The boots sold, and the ore did
        # too: a commodity's cheapest listing going at a new price is how a reset sells
        self.assertEqual(sold, {4: (1, 1_400), 5: (10, 5_000)})
        tunic = self.conn.execute("SELECT id FROM variants WHERE item_id = 3").fetchone()[0]
        self.assertEqual([tuple(r) for r in self.conn.execute(
            "SELECT bucket, ended, sold FROM outcomes WHERE variant_id = ? AND bucket = 7", (tunic,))], [(7, 1, 0)])
        from itemdex import sales
        self.assertEqual(sales.cancel_price(1_000, 0.05), 1_500)          # steady: 1.5x
        self.assertAlmostEqual(sales.cancel_price(1_000, 0.3), 2_459.6, 1)  # wide: 3 spreads
        self.assertIsNone(sales.cancel_price(None, 0.3))

    def test_a_buy_out_is_not_ordinary_demand(self):
        self.snap(0, [auction(1, 1, 5, qty=80, commodity=True), auction(3, 1, 30, qty=20, commodity=True),
                      auction(2, 2, 5, qty=100, commodity=True)])
        # a reset: someone buys the 80 cheap silk and relists them at 20; 10 linen sell as usual
        self.snap(1, [auction(3, 1, 30, qty=20, commodity=True), auction(4, 1, 20, qty=80, commodity=True),
                      auction(2, 2, 5, qty=90, commodity=True)])
        sold = {r["item_id"]: (r["sold7"], r["sale_price"]) for r in self.conn.execute("SELECT * FROM current")}
        self.assertEqual(sold, {1: (0, None), 2: (10, 5)})
        self.assertEqual(sorted(self.sold()), [(10, 50), (80, 400)])  # still stored: the sweep happened

    def test_a_fast_market_keeps_its_sales(self):
        # most of the stock sells within the hour, but the price holds: that's demand, not a reset
        self.snap(0, [auction(1, 1, 5, qty=30, commodity=True)])
        self.snap(1, [auction(2, 1, 5, qty=30, commodity=True)])
        self.assertEqual(self.conn.execute("SELECT sold7 FROM current").fetchone()[0], 30)

    def test_price_buckets(self):
        from itemdex import sales
        self.assertEqual([sales.price_bucket(p, 100) for p in (79, 80, 95, 100, 109, 110, 130, 199, 200, 500)],
                         [0, 1, 2, 3, 3, 4, 5, 6, 7, 7])
        self.assertIsNone(sales.price_bucket(100, None))

    def test_the_rate_counts_only_hours_sales_were_tracked(self):
        for hour in range(10):  # a day of snapshots before sales tracking existed
            self.snap(hour, [auction(1, 1, 10), auction(2, 1, 20)], detect=False)
        self.snap(10, [auction(2, 1, 20)])  # one sold
        self.snap(11, [auction(2, 1, 20)])  # a quiet hour still counts as watched
        row = self.conn.execute("SELECT sold7, sold_day FROM current").fetchone()
        self.assertEqual((row["sold7"], row["sold_day"]), (1, 12))  # 1 over 2 hours, not over 11

    def test_an_older_database_gets_the_new_columns(self):
        path = Path(self.tmp.name) / "old.db"
        older = "\n".join(line for line in db.SCHEMA.splitlines()
                           if not re.match(r"\s*(tooltip|seen|sold7|sold_day|sale_price|proven|cut|signal|sales_gap|bought"
                                           r"|below_id|above_id|others|level_ref) ",
                                           line) and "what the middle one cost" not in line)
        raw = sqlite3.connect(path)
        raw.executescript(older)
        raw.execute("INSERT INTO current (source_id, variant_id, item_id, taken_at, min_price, market, quantity, auctions) "
                    "VALUES (1, 1, 1, 0, 5, 5, 1, 1)")
        # three snapshots an hour apart; sales were estimated for the last two (the second sold nothing at all,
        # so only the third shows in the sales table)
        raw.executemany("INSERT INTO snapshots VALUES (1, ?, ?, 1, 1)", [(t, t) for t in (T0, T0 + HOUR, T0 + 2 * HOUR)])
        raw.execute("INSERT INTO sales VALUES (1, 1, ?, 1, 5)", (T0 + 2 * HOUR,))
        raw.commit()
        raw.close()
        conn = db.connect(path)
        columns = {r[1] for r in conn.execute("PRAGMA table_info(current)")}
        row = conn.execute("SELECT seen, sold7, sold_day, sale_price, proven, cut, signal, below, level_ref FROM current").fetchone()
        has_tooltip = "tooltip" in {r[1] for r in conn.execute("PRAGMA table_info(items)")}
        gaps = [r[0] for r in conn.execute("SELECT sales_gap FROM snapshots ORDER BY taken_at")]
        sale = conn.execute("SELECT price FROM sales").fetchone()[0]
        self.assertIn("bought", {r[1] for r in conn.execute("PRAGMA table_info(auctions)")})
        typical = analyze.sales_by_variant(conn, 1, T0 + 2 * HOUR)[0]
        conn.close()
        self.assertIsNone(sale)  # the hour's average stands in for its median
        self.assertEqual(typical, {1: (1, 5, 5)})
        self.assertLessEqual({"seen", "sold7", "sold_day", "sale_price", "proven", "cut", "signal", "below_id", "below", "above_id",
                              "above", "others", "level_ref"}, columns)
        self.assertEqual(tuple(row), (0, None, None, None, 0, None, None, None, None))
        self.assertTrue(has_tooltip)
        self.assertEqual(gaps, [None, None, HOUR])  # filled in where sales were stored

    def test_only_the_last_week_is_kept(self):
        self.snap(0, [auction(1, 1, 10)])
        self.snap(1, [])
        analyze.compact(self.conn, self.settings, now=T0 + 8 * 86400)
        self.assertEqual(self.sold(), [(1, 10)])  # 8 days: still kept
        analyze.compact(self.conn, self.settings, now=T0 + 9 * 86400)
        self.assertEqual(self.sold(), [])

    def test_a_long_gap_tells_nothing(self):
        self.snap(0, [auction(1, 1, 10)])
        self.snap(49, [])  # over two days later: anything could have run out
        self.assertEqual(self.sold(), [])

    def test_current_and_the_addon_use_them(self):
        # every hour two Silk Bolts are listed at 100 and bought, while twenty at 150 sit there
        sitting = [auction(aid, 1, 150) for aid in range(1, 21)]
        for hour in range(6):
            fresh = [auction(100 + 2 * hour, 1, 100), auction(101 + 2 * hour, 1, 100)]
            self.snap(hour, sitting + fresh)
        row = self.conn.execute("SELECT seen, sold7, sold_day, sale_price, normal FROM current").fetchone()
        self.assertEqual(row["seen"], 6)        # listed in all six hourly snapshots
        self.assertEqual(row["sold7"], 10)      # 2 an hour for 5 hours
        self.assertEqual(row["sold_day"], 48)   # 10 over 5 hours
        self.assertEqual(row["sale_price"], 100)
        self.assertGreater(row["normal"], 110)  # the cheapest 15% listed includes some at 150
        prices = addon.price_table(self.conn, self.source)
        self.assertEqual(prices["1"], 100)      # the addon's average follows the sales

    def test_one_absurd_sale_doesnt_set_the_price(self):
        # a dagger sells at 7s four times; a 30g listing of it disappears too, before the dagger has a
        # regular price to call it cancelled by. The average says 6g; what the middle one sold for, 7s
        items.save_items(self.conn, [{"id": 8, "name": "Carving Knife", "class_id": 2, "stackable": 0}])
        self.snap(0, [auction(1, 8, 700), auction(2, 8, 700), auction(9, 8, 300_640)])
        self.snap(1, [auction(3, 8, 700), auction(4, 8, 700), auction(9, 8, 300_640)])
        self.snap(2, [auction(5, 8, 700)])
        units, value = map(sum, zip(*self.sold()))
        self.assertEqual((units, round(value / units)), (5, 60_688))
        row = self.conn.execute("SELECT c.sold7, c.sale_price FROM current c JOIN variants v ON v.id = c.variant_id "
                                "WHERE v.item_id = 8").fetchone()
        self.assertEqual(tuple(row), (5, 700))
        self.assertEqual(addon.price_table(self.conn, self.source)["8"], 700)  # nor does it set what you sell at


class BuyoutOnlyTests(unittest.TestCase):
    """Auctions with no buyout can only be bid on. They never move a price: not the hourly ones, the
    history, what's cheap, the sales estimates, the addon's prices or the buy list."""

    def house(self, tmp, name, bids):
        conn = db.connect(Path(tmp) / f"{name}.db")
        settings = Settings(db_path=Path(tmp) / f"{name}.db", min_samples=3)
        items.save_items(conn, [{"id": 1, "name": "Silk Cloth", "class_id": 7, "stackable": 1, "max_count": 20},
                                {"id": 2, "name": "Shiny Helm", "class_id": 4, "subclass_id": 2, "stackable": 0,
                                 "inventory_type": "HEAD", "quality": "UNCOMMON", "required_level": 20}])
        source = db.upsert_source(conn, "forever:110", "PvP · Alliance", "house", faction="alliance")["id"]
        for hour in range(14):  # a few sell each hour, one cheap at the end
            listed = [auction(1000 + n, 1, 100, qty=20, commodity=True) for n in range(10)]
            listed += [auction(2000 + hour, 1, 98, qty=20, commodity=True), auction(3000, 2, 50_000), auction(3001, 2, 52_000),
                       auction(3002, 2, 54_000), auction(4000 + hour, 2, 49_000)]
            if hour == 13:
                listed += [auction(5000, 1, 60, qty=20, commodity=True), auction(5001, 2, 30_000)]
            if bids:  # bid-only, far cheaper, coming and going
                listed += [{"id": 9000 + hour, "item": {"id": 2}, "bid": 100, "quantity": 1, "time_left": "VERY_LONG"},
                           {"id": 9100, "item": {"id": 1}, "bid": 40, "quantity": 20, "time_left": "LONG"}]
            collect.ingest(conn, source, listed, T0 + hour * HOUR, settings)
        return conn, source, settings

    def test_bids_never_move_a_price(self):
        with tempfile.TemporaryDirectory() as tmp:
            tables = ("stats", "current", "ladder", "sales", "outcomes", "listing_hours", "deal_log")
            seen = []
            for name, bids in (("without", False), ("with", True)):
                conn, source, settings = self.house(tmp, name, bids)
                names = dict(conn.execute("SELECT id, item_id FROM variants").fetchall())
                dump = {t: sorted((names[r["variant_id"]], *(r[k] for k in r.keys() if k not in ("variant_id", "source_id")))
                                  for r in conn.execute(f"SELECT * FROM {t}")) for t in tables if t != "listing_hours"}
                dump["listing_hours"] = sorted(tuple(r) for r in conn.execute("SELECT * FROM listing_hours"))
                dump["addon"] = addon.price_table(conn, source)
                dump["deals"] = [{k: v for k, v in d.items() if k != "variant_id"} for d in analyze.find_deals(conn, settings)[0]]
                dump["buy"] = [(r["item_id"], r["price"], r["max"], r["units"], r["profit"], r["verdict"])
                               for r in buying.plan(conn, source)["rows"]]
                stored = conn.execute("SELECT COUNT(*) FROM auctions WHERE unit_price IS NULL").fetchone()[0]
                conn.close()
                seen.append((dump, stored))
            (without, none), (with_bids, some) = seen
            self.assertEqual((none, some), (0, 2))  # the auction house browser still shows them
            self.assertTrue(without["sales"] and without["deals"] and without["buy"])  # there was something to move
            for table in without:
                self.assertEqual(without[table], with_bids[table], table)


if __name__ == "__main__":
    unittest.main()
