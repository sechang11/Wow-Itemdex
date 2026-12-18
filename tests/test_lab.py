"""The Lab's market statistics (lab.py): best sellers, hours of the day, sell-through by price."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import collect, db, items, lab  # noqa: E402
from itemdex.config import Settings  # noqa: E402

HOUR = 3600
T0 = 1_800_000_000 // HOUR * HOUR  # 08:00 UTC
SILK, ORB = 1, 2
MONKEY, BEAR = 12721, 12722  # random suffix bonus IDs: "of the Monkey", "of the Bear"


def auction(aid, item, price, bonus=None):
    found = {"id": item, "bonus_lists": [bonus]} if bonus else {"id": item}
    return {"id": aid, "item": found, "quantity": 1, "buyout": price, "time_left": "VERY_LONG"}


class LabTests(unittest.TestCase):
    """Five hourly snapshots: two silk listed each hour and bought the next (1s each), one Vital Orb
    of the Monkey likewise (10s), and one of the Bear at 50s that never sells."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        settings = Settings(db_path=Path(cls.tmp.name) / "lab.db")
        cls.conn = db.connect(settings.db_path)
        items.save_items(cls.conn, [
            {"id": SILK, "name": "Bolt of Silk", "class_id": 7, "class_name": "Trade Goods"},
            {"id": ORB, "name": "Vital Orb", "class_id": 4, "class_name": "Armor", "subclass_id": 0,
             "inventory_type": "HOLDABLE"},
        ])
        cls.source = db.upsert_source(cls.conn, "forever:110", "PvP · Alliance", "house", house_id=110,
                                      ruleset="pvp", faction="alliance")["id"]
        for hour in range(5):
            listings = [auction(100 + 10 * hour + n, SILK, 100) for n in range(2)]
            listings += [auction(500 + hour, ORB, 1_000, MONKEY), auction(900, ORB, 5_000, BEAR)]
            collect.ingest(cls.conn, cls.source, listings, T0 + hour * HOUR, settings)
        cls.silk = cls.conn.execute("SELECT id FROM variants WHERE item_id = ?", (SILK,)).fetchone()[0]

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        cls.tmp.cleanup()

    def names(self, **kwargs):
        return [(r["name"], r["units_day"], r["gold_day"]) for r in lab.top(self.conn, self.source, **kwargs)]

    def test_best_sellers(self):
        # 8 silk and 4 Monkey orbs over the 4 hours watched
        self.assertEqual(self.names(), [("Bolt of Silk", 48, 4_800), ("Vital Orb of the Monkey", 24, 24_000)])
        self.assertEqual(self.names(by="gold")[0][0], "Vital Orb of the Monkey")
        self.assertEqual(self.names(group="base", by="gold"), [("Vital Orb", 24, 24_000), ("Bolt of Silk", 48, 4_800)])
        self.assertEqual(self.names(group="suffix"), [("of the Monkey", 24, 24_000)])  # the Bear never sold
        self.assertEqual(self.names(group="class"), [("Trade Goods", 48, 4_800), ("Armor", 24, 24_000)])
        silk = lab.top(self.conn, self.source)[0]
        self.assertEqual((silk["ended"], silk["sold_share"], silk["hours_to_sell"], silk["avg_price"]), (8, 1.0, 1.0, 100))

    def test_hours(self):
        rows = {r["hour"]: r for r in lab.hours(self.conn, self.source)["hours"]}
        # the sales seen at 09:00 to 12:00 are about the half hour before each: hours 8 to 11
        self.assertEqual([h for h, r in rows.items() if r["units"]], [8, 9, 10, 11])
        self.assertEqual((rows[8]["units"], rows[8]["gold"]), (3, 1_200))
        # auctions first seen at 09:00 to 11:00 ended an hour later, all bought, all fairly priced
        listed = {h: (r["all_ended"], r["all_share"], r["fair_share"], r["all_hours"]) for h, r in rows.items()
                  if r["all_ended"]}
        self.assertEqual(listed, {9: (3, 1.0, 1.0, 1.0), 10: (3, 1.0, 1.0, 1.0), 11: (3, 1.0, 1.0, 1.0)})
        self.assertEqual(lab.hours(self.conn, self.source, class_id=7)["hours"][8]["units"], 2)

    def test_sellthrough_by_price(self):
        house = lab.sellthrough(self.conn, self.source)
        fair = house["buckets"][3]
        self.assertEqual((fair["label"], fair["ended"], fair["sold"], fair["share"], fair["hours"]), ("1–1.1×", 12, 12, 1.0, 1.0))
        self.assertEqual(house["ended"], 12)
        self.assertEqual(lab.sellthrough(self.conn, self.source, variant_id=self.silk)["ended"], 8)
        self.assertEqual(lab.sellthrough(self.conn, self.source, class_id=4)["ended"], 4)
        self.assertEqual(lab.bucket_labels()[0], "under 0.8×")
        self.assertEqual(lab.bucket_labels()[-1], "2× and over")

    def test_endpoints(self):
        from itemdex.web import Api, BadRequest
        site = Api(Settings(db_path=Path(self.tmp.name) / "lab.db"))
        source = str(self.source)
        self.assertEqual(site.handle("lab/top", {"source": source, "group": "suffix"})["rows"][0]["name"], "of the Monkey")
        self.assertEqual(site.handle("lab/hours", {"source": source})["watched_hours"], 4)
        self.assertEqual(site.handle("lab/sellthrough", {"source": source, "class": "7"})["ended"], 8)
        with self.assertRaises(BadRequest):
            site.handle("lab/top", {"source": source, "group": "seller"})


class GapFlipTests(unittest.TestCase):
    """Experiment E1's finder: a wall of 500 units at 10s, and a cheap tail of 20 at 7s."""

    def test_finds_the_cheap_tail_under_the_wall(self):
        with tempfile.TemporaryDirectory() as tmp:
            settings = Settings(db_path=Path(tmp) / "flip.db")
            conn = db.connect(settings.db_path)
            items.save_items(conn, [{"id": 7, "name": "Thorium Ore", "class_id": 7, "class_name": "Trade Goods"},
                                    {"id": 8, "name": "Iron Sword", "class_id": 2, "class_name": "Weapon"}])
            source = db.upsert_source(conn, "forever:110", "PvP · Alliance", "house", house_id=110,
                                      ruleset="pvp", faction="alliance")["id"]
            ore = [{"id": n, "item": {"id": 7}, "quantity": 20, "unit_price": 1_000, "time_left": "LONG"} for n in range(25)]
            ore += [{"id": 100 + n, "item": {"id": 7}, "quantity": 4, "unit_price": 700, "time_left": "LONG"} for n in range(5)]
            swords = [{"id": 200 + n, "item": {"id": 8}, "quantity": 1, "buyout": 100 if n < 3 else 1_000,
                       "time_left": "LONG"} for n in range(400)]  # gear isn't flipped by the stack
            collect.ingest(conn, source, ore + swords, T0, settings)
            plans = lab.gap_flips(conn, source, cut=0.05)
            self.assertEqual(len(plans), 1)
            p = plans[0]
            self.assertEqual((p["name"], p["wall"], p["units"], p["cost"], p["post"]), ("Thorium Ore", 1_000, 20, 14_000, 999))
            self.assertEqual((p["profit"], p["margin"]), (4_981, 0.356))  # 999 × 0.95 × 20 − 14,000
            # the addon's plan: at most the wall − 1c; at least what the 700c units need after the cut
            self.assertEqual((p["buy_at"], p["cap"], p["floor"]), (848, 999, 737))
            from itemdex.web import Api
            site = Api(settings)
            self.assertEqual(site.handle("lab/flips", {"source": str(source)})["rows"][0]["post"], 999)
            conn.close()

    def test_floor_never_blocks_its_own_post_price(self):
        """Live, 18 of the top 50 had the next seller just above the buy line. Break-even at the buy
        line (893c) was over the post price (849c), so the addon would have refused E1's own price."""
        with tempfile.TemporaryDirectory() as tmp:
            settings = Settings(db_path=Path(tmp) / "flip.db")
            conn = db.connect(settings.db_path)
            items.save_items(conn, [{"id": 9, "name": "Death Lotus", "class_id": 7, "class_name": "Trade Goods"}])
            source = db.upsert_source(conn, "forever:110", "PvP · Alliance", "house", house_id=110,
                                      ruleset="pvp", faction="alliance")["id"]
            lotus = [{"id": n, "item": {"id": 9}, "quantity": 20, "unit_price": 1_000, "time_left": "LONG"} for n in range(25)]
            lotus += [{"id": 100 + n, "item": {"id": 9}, "quantity": 4, "unit_price": 400 + 50 * n, "time_left": "LONG"}
                      for n in range(5)]  # 20 units at 400–600c: 10,000c, 500c each
            lotus += [{"id": 200 + n, "item": {"id": 9}, "quantity": 5, "unit_price": 850, "time_left": "LONG"} for n in range(2)]
            collect.ingest(conn, source, lotus, T0, settings)
            (p,) = lab.gap_flips(conn, source, cut=0.05)
            self.assertEqual((p["wall"], p["buy_at"], p["units"], p["cost"], p["post"]), (1_000, 848, 20, 10_000, 849))
            self.assertEqual(p["floor"], 527)  # 500c ÷ 0.95, rounded up
            self.assertLessEqual(p["floor"], p["post"])
            conn.close()


if __name__ == "__main__":
    unittest.main()
