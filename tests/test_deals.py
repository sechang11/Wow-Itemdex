"""The deal math: when a regular price is proven, what counts as profit, and that the auction
house page agrees with the Deals page. The scenarios are the false deals the live site showed."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import analyze, collect, db, items  # noqa: E402
from itemdex.config import Settings  # noqa: E402
from itemdex.web import Api  # noqa: E402

HOUR = 3600
T0 = 1_800_000_000 // HOUR * HOUR
VEST, BAUBLE, ORE, SWORD = 1, 2, 3, 4
ITEMS = [
    {"id": VEST, "name": "Plans: Copper Chain Vest", "class_id": 9, "class_name": "Recipe"},
    {"id": BAUBLE, "name": "Intricate Bauble", "class_id": 15, "class_name": "Miscellaneous"},
    {"id": ORE, "name": "Thorium Ore", "class_id": 7, "class_name": "Trade Goods"},
    {"id": SWORD, "name": "Iron Sword", "class_id": 2, "class_name": "Weapon"},
]


def auction(aid, item, price, qty=1):
    # 12 to 48 hours left: an auction that's gone an hour later was bought or cancelled, not expired
    return {"id": aid, "item": {"id": item}, "quantity": qty, "buyout": price * qty, "time_left": "VERY_LONG"}


class DealMathTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.settings = Settings(db_path=Path(self.tmp.name) / "deals.db", min_samples=6)
        self.conn = db.connect(self.settings.db_path)
        items.save_items(self.conn, ITEMS)
        self.source = db.upsert_source(self.conn, "forever:111", "Normal · Alliance", "house", house_id=111,
                                       ruleset="normal", faction="alliance")["id"]
        self.api = Api(self.settings)

    def tearDown(self):
        self.conn.close()
        self.tmp.cleanup()

    def sword_deal(self, hour):
        """A 5g sword listed every hour and bought the next; in the last hour someone lists one at 1g."""
        return [auction(100 + hour, SWORD, 50_000)] + ([auction(900, SWORD, 10_000)] if hour == 12 else [])

    def run_hours(self, hours, listings_at):
        """Ingest one snapshot an hour; listings_at(hour) gives that hour's auctions."""
        for hour in range(hours):
            collect.ingest(self.conn, self.source, listings_at(hour), T0 + hour * HOUR, self.settings)

    def current(self, item):
        return self.conn.execute("SELECT c.* FROM current c WHERE c.item_id = ?", (item,)).fetchone()

    def deal_names(self):
        return [d["name"] for d in analyze.find_deals(self.conn, self.settings)[0]]

    def page(self, **q):
        return self.api.handle("ah", {"source": str(self.source), "view": "items", **q})["results"]

    def test_one_unsold_listing_is_not_a_regular_price(self):
        # the same 6g 87s listing sits all day; at the end someone lists one for 1s
        self.run_hours(13, lambda h: [auction(100, VEST, 68_700)] + [auction(200, VEST, 100)] * (h == 12))
        row = self.current(VEST)
        self.assertEqual(row["normal"], 68_700)
        self.assertEqual((row["proven"], row["cut"], row["signal"]), (0, None, None))
        self.assertEqual(self.deal_names(), [])
        self.assertEqual(self.page(deals="1"), [])
        self.assertTrue(self.page()[0]["proven"] is False)

    def test_sales_only_far_under_it_dont_prove_it(self):
        # a 10g asking price that never sells, while 1g ones come and get bought now and then
        def listings(h):
            cheap = [auction(300 + h, BAUBLE, 10_000)] if h in (3, 7, 12) else []
            return [auction(100, BAUBLE, 100_000)] + cheap
        self.run_hours(13, listings)
        row = self.current(BAUBLE)
        self.assertEqual((row["sold7"], row["sale_price"]), (2, 10_000))
        self.assertEqual(row["proven"], 0)
        self.assertEqual(self.deal_names(), [])

    def test_sales_near_it_prove_it(self):
        self.run_hours(13, self.sword_deal)  # sales at the regular price
        row = self.current(SWORD)
        self.assertEqual((row["proven"], row["signal"]), (1, "history"))
        self.assertEqual(self.deal_names(), ["Iron Sword"])
        self.assertEqual(self.page(deals="1")[0]["deal"], "history")

    def test_a_market_proves_it_without_sales(self):
        # four sellers at a time and nothing bought yet (sales tracking just began): a market all the same
        def listings(h):
            ore = [auction(100 + n, ORE, 20_000 + 500 * n, qty=20) for n in range(4)]
            return ore + ([auction(900, ORE, 5_000, qty=20)] if h == 12 else [])
        self.run_hours(13, listings)
        deal = analyze.find_deals(self.conn, self.settings)[0][0]
        self.assertEqual((deal["name"], deal["signal"], deal["proven"]), ("Thorium Ore", "history", True))
        self.assertEqual((deal["deal_qty"], deal["resell_qty"], deal["profit"]), (20, 0, 0))  # none seen selling

    def test_profit_counts_what_sells_in_a_week(self):
        # 24 swords sold a day at 5g; then a stack of 500 shows up at 1g each
        def listings(h):
            return [auction(100 + h, SWORD, 50_000)] + ([auction(900, SWORD, 10_000, qty=500)] if h == 12 else [])
        self.run_hours(13, listings)
        deal = analyze.find_deals(self.conn, self.settings, sort="profit")[0][0]
        self.assertEqual((deal["sold7"], deal["sold_day"]), (12, 24))  # 12 over the 12 hours watched
        self.assertEqual((deal["deal_qty"], deal["resell_qty"]), (500, 24 * 7))
        resale = 50_000 * (1 - 0.05)  # the average sale price, less the auction house's 5%
        self.assertEqual(deal["profit"], round((resale - 10_000) * 24 * 7))

    def test_a_few_sales_cap_the_resale_price(self):
        # four sellers at 10g (a market), two cheap ones bought at 6g during the day, then one at 7g
        def listings(h):
            market = [auction(100 + n, ORE, 100_000) for n in range(4)]
            bought = [auction(300 + h, ORE, 60_000)] if h in (3, 7) else []
            return market + bought + ([auction(900, ORE, 70_000)] if h == 12 else [])
        self.run_hours(13, listings)
        deal = analyze.find_deals(self.conn, self.settings, sort="profit")[0][0]
        self.assertEqual((deal["normal"], deal["sold7"], deal["sale_price"]), (100_000, 2, 60_000))
        self.assertEqual(deal["profit"], 0)  # resold at what it fetched (6g), not 10g: no profit at 7g

    def test_the_auction_house_page_agrees_with_the_deals_page(self):
        self.run_hours(13, self.sword_deal)
        cut = self.current(SWORD)["cut"]
        auctions = self.api.handle("ah/auctions", {"source": str(self.source), "deals": "1"})["results"]
        self.assertEqual([(a["unit_price"], a["deal"]) for a in auctions], [(10_000, "history")])
        variant = str(self.current(SWORD)["variant_id"])
        listings = self.api.handle("ah/listings", {"source": str(self.source), "variant": variant})
        self.assertEqual(listings["cutoff"], cut)
        facets = self.api.handle("ah/facets", {"source": str(self.source)})
        self.assertEqual(facets["counts"]["deals"], 1)

    def test_current_is_redone_when_the_rules_change(self):
        self.run_hours(13, self.sword_deal)
        with self.conn:  # as a version with older rules would have left it
            self.conn.execute("UPDATE current SET proven = 0, cut = NULL, signal = NULL")
            self.conn.execute("DELETE FROM deal_log")
        db.meta_set(self.conn, "current_rules", "1")
        analyze.rebuild_current(self.conn, self.settings, log=lambda *_: None)
        row = self.current(SWORD)
        self.assertEqual((row["proven"], row["signal"]), (1, "history"))
        self.assertIsNotNone(row["cut"])
        self.assertEqual(self.conn.execute("SELECT COUNT(*) FROM deal_log").fetchone()[0], 1)
        self.assertEqual(db.meta_get(self.conn, "current_rules"), analyze.CURRENT_RULES)
        with self.conn:
            self.conn.execute("UPDATE current SET cut = NULL")
        analyze.rebuild_current(self.conn, self.settings, log=lambda *_: None)  # already up to date: left alone
        self.assertIsNone(self.current(SWORD)["cut"])


if __name__ == "__main__":
    unittest.main()
