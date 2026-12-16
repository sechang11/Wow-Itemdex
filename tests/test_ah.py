"""The auction house browser API: filters, sorting, listings and facets."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import collect, db, items  # noqa: E402
from itemdex.config import Settings  # noqa: E402
from itemdex.web import Api, BadRequest  # noqa: E402

ITEMS = [
    {"id": 1, "name": "Big Axe", "quality": "EPIC", "class_id": 2, "class_name": "Weapon", "subclass_id": 1,
     "subclass_name": "Two-Handed Axes", "inventory_type": "TWOHWEAPON", "item_level": 63, "required_level": 58,
     "sell_price": 70_000},
    {"id": 2, "name": "Shiny Helm", "quality": "RARE", "class_id": 4, "class_name": "Armor", "subclass_id": 4,
     "subclass_name": "Plate", "inventory_type": "HEAD", "item_level": 61, "required_level": 56, "sell_price": 20_000},
    {"id": 3, "name": "Peacebloom", "quality": "COMMON", "class_id": 7, "class_name": "Trade Goods", "subclass_id": 9,
     "subclass_name": "Herb", "inventory_type": "NON_EQUIP", "item_level": 5, "required_level": 0, "sell_price": 10},
    {"id": 4, "name": "Boomstick", "quality": "UNCOMMON", "class_id": 2, "class_name": "Weapon", "subclass_id": 3,
     "subclass_name": "Guns", "inventory_type": "RANGEDRIGHT", "item_level": 40, "required_level": 35, "sell_price": 3_000},
]


class AuctionHouseApiTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.settings = Settings(db_path=Path(cls.tmp.name) / "ah.db", min_samples=3)
        conn = db.connect(cls.settings.db_path)
        items.save_items(conn, ITEMS)
        cls.sid = db.upsert_source(conn, "forever:111", "Normal · Alliance", "house", house_id=111,
                                   ruleset="normal", faction="alliance")["id"]

        def snapshot(hour, extra=()):
            n = hour * 100
            auctions = [
                {"id": n + 1, "item": {"id": 1}, "buyout": 1_000_000, "bid": 800_000, "quantity": 1, "time_left": "LONG"},
                {"id": n + 2, "item": {"id": 1}, "bid": 500_000, "quantity": 1, "time_left": "SHORT"},  # bid only
                {"id": n + 3, "item": {"id": 2}, "buyout": 600_000, "quantity": 1, "time_left": "VERY_LONG"},
                {"id": n + 4, "item": {"id": 3}, "unit_price": 700, "quantity": 20, "time_left": "LONG"},
                {"id": n + 5, "item": {"id": 3}, "unit_price": 750, "quantity": 5, "time_left": "MEDIUM"},
                {"id": n + 6, "item": {"id": 4}, "buyout": 40_000, "quantity": 1, "time_left": "LONG"},
                {"id": n + 7, "item": {"id": 999}, "buyout": 5_000_000, "quantity": 1, "time_left": "LONG"},  # unknown
            ]
            collect.ingest(conn, cls.sid, auctions + list(extra), 1_700_000_000 + hour * 3600, cls.settings)

        for hour in range(5):
            snapshot(hour)
        # now: someone lists the helm for 1g, which is under its 2g vendor price and far under its 60g regular price
        snapshot(5, [{"id": 9001, "item": {"id": 2}, "buyout": 10_000, "quantity": 1, "time_left": "SHORT"}])
        conn.close()
        cls.api = Api(cls.settings)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def browse(self, **q):
        return self.api.handle("ah", {k: str(v) for k, v in q.items()})

    def names(self, **q):
        return [r["name"] for r in self.browse(**q)["results"]]

    def test_default_sort_is_by_name_with_unknown_items_last(self):
        self.assertEqual(self.names(), ["Big Axe", "Boomstick", "Peacebloom", "Shiny Helm", "Item #999"])

    def test_categories_and_slots(self):
        self.assertEqual(self.names(**{"class": 2}), ["Big Axe", "Boomstick"])
        self.assertEqual(self.names(**{"class": 2, "subclass": 3}), ["Boomstick"])
        self.assertEqual(self.names(**{"class": -1}), ["Item #999"])
        self.assertEqual(self.names(slot="RANGED"), ["Boomstick"])  # guns are RANGEDRIGHT in the API

    def test_rarity_levels_and_price(self):
        self.assertEqual(self.names(quality="RARE"), ["Big Axe", "Shiny Helm"])
        self.assertEqual(self.names(lmin=50), ["Big Axe", "Shiny Helm"])
        self.assertEqual(self.names(lmax=10), ["Peacebloom"])  # unknown items can't match a level filter
        self.assertEqual(self.names(imin=40, imax=61), ["Boomstick", "Shiny Helm"])
        self.assertEqual(self.names(pmin=10_000, pmax=50_000), ["Boomstick", "Shiny Helm"])
        self.assertEqual(self.names(q="axe"), ["Big Axe"])
        self.assertEqual(self.names(q="999"), ["Item #999"])

    def test_deals_and_below_vendor(self):
        deals = self.browse(deals=1)["results"]
        self.assertEqual([(d["name"], d["deal"], d["below_vendor"]) for d in deals], [("Shiny Helm", "history", True)])
        self.assertEqual(self.names(vendor=1), ["Shiny Helm"])

    def test_sorting(self):
        self.assertEqual(self.names(sort="price", dir="desc"), ["Item #999", "Big Axe", "Boomstick", "Shiny Helm", "Peacebloom"])
        self.assertEqual(self.names(sort="qty", dir="desc")[0], "Peacebloom")
        self.assertEqual(self.names(sort="level", dir="desc")[:2], ["Big Axe", "Shiny Helm"])
        self.assertEqual(self.names(sort="vendor")[0], "Shiny Helm")
        self.assertEqual(self.names(sort="deal")[0], "Shiny Helm")

    def test_row_details(self):
        axe = self.browse(q="Big Axe")["results"][0]
        self.assertEqual((axe["price"], axe["min_bid"], axe["auctions"], axe["slot"]), (1_000_000, 500_000, 2, "Two-Hand"))
        herb = self.browse(q="Peacebloom")["results"][0]
        self.assertEqual((herb["price"], herb["quantity"]), (700, 25))

    def test_listings_cheapest_first_bid_only_last(self):
        axe = self.browse(q="Big Axe")["results"][0]
        listings = self.api.handle("ah/listings", {"variant": str(axe["variant_id"])})["listings"]
        self.assertEqual([(x["unit_price"], x["bid"], x["time_left_label"]) for x in listings],
                         [(1_000_000, 800_000, "Long"), (None, 500_000, "Short")])

    def test_facets(self):
        f = self.api.handle("ah/facets", {})
        tree = {c["name"]: (c["n"], [s["name"] for s in c["subclasses"]]) for c in f["classes"]}
        self.assertEqual(tree["Weapon"], (2, ["Guns", "Two-Handed Axes"]))
        self.assertEqual(f["classes"][-1]["name"], "Not in item data yet")
        self.assertEqual([s["name"] for s in f["slots"]], ["Head", "Two-Hand", "Ranged"])
        self.assertEqual((f["counts"]["deals"], f["counts"]["below_vendor"], f["counts"]["items"]), (1, 1, 5))
        self.assertEqual(f["ah_cut"], 0.05)

    def test_bad_input(self):
        for q in ({"slot": "NOPE"}, {"quality": "SHINY"}, {"sort": "random"}, {"lmin": "ten"}):
            with self.assertRaises(BadRequest):
                self.api.handle("ah", q)


if __name__ == "__main__":
    unittest.main()
