"""The Lab's market statistics (lab.py): best sellers, hours of the day, sell-through by price."""
import sys
import tempfile
import unittest
import unittest.mock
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

    def test_best_sellers_among_gear_with_a_suffix(self):
        self.assertEqual(self.names(suffix="*"), [("Vital Orb of the Monkey", 24, 24_000)])
        self.assertEqual(self.names(suffix="of the Monkey", kind="shield"), [("Vital Orb of the Monkey", 24, 24_000)])
        self.assertEqual(self.names(suffix="of the Bear"), [])  # listed, never sold
        self.assertEqual(self.names(suffix="*", kind="cloth"), [])
        self.assertEqual(self.names(kind="shield"), [("Vital Orb of the Monkey", 24, 24_000)])  # an off-hand
        monkey = lab.top(self.conn, self.source, group="suffix")[0]
        self.assertEqual((monkey["name"], monkey["stats"], monkey["items"]), ("of the Monkey", ["Agility", "Stamina"], 1))
        orb = lab.top(self.conn, self.source, suffix="*")[0]
        self.assertEqual((orb["inventory_type"], orb["stats"]), ("HOLDABLE", None))
        # by price: only what sold sales.MIN_SALES or more (the orb sold 4); by chance: with MIN_ENDED auctions
        self.assertEqual(self.names(by="price"), [("Bolt of Silk", 48, 4_800)])
        self.assertEqual(self.names(by="chance"), [])
        self.assertEqual((orb["chance"], orb["fair_ended"]), (None, 4))
        with unittest.mock.patch.object(lab, "MIN_ENDED", 4):
            self.assertEqual([n for n, _, _ in self.names(by="chance", limit=1)], ["Bolt of Silk"])
            self.assertEqual(lab.top(self.conn, self.source, suffix="*")[0]["chance"], 1.0)
        for bad in ({"by": "stock"}, {"kind": "hats"}, {"group": "seller"}):
            with self.assertRaises(ValueError):
                lab.top(self.conn, self.source, **bad)

    def test_best_sellers_count_what_sold_out(self):
        # by what sold, not what's listed: a Monkey orb bought in the first hour, with none listed since,
        # still counts. Most greens with a suffix are one of a kind, so nearly all of them go like this
        conn = self.conn
        house = db.upsert_source(conn, "forever:114", "PvP · Alliance 2", "house", faction="alliance")["id"]
        settings = Settings(db_path=Path(self.tmp.name) / "lab.db")
        for hour in range(3):
            listings = [auction(700 + hour, SILK, 100)] + ([auction(800, ORB, 1_000, MONKEY)] if hour == 0 else [])
            collect.ingest(conn, house, listings, T0 + hour * HOUR, settings)
        orb = next(r for r in lab.top(conn, house) if r["name"] == "Vital Orb of the Monkey")
        self.assertEqual((orb["units_day"], orb["gold_day"], orb["listed"], orb["min_price"]), (12, 12_000, 0, None))
        self.assertIsNone(conn.execute("SELECT 1 FROM current WHERE source_id = ? AND variant_id = ?",
                                       (house, orb["variant_id"])).fetchone())  # sold out
        self.assertEqual([(r["name"], r["listed"]) for r in lab.top(conn, house, group="suffix")], [("of the Monkey", 0)])
        self.assertEqual([r["name"] for r in lab.top(conn, house, suffix="*")], ["Vital Orb of the Monkey"])
        self.assertEqual([r["name"] for r in lab.top(conn, house, by="gold")], ["Vital Orb of the Monkey", "Bolt of Silk"])

    def test_best_and_worst_sellers(self):
        # on its own house: ten items whose ten fairly priced auctions sold 10, 9, 8... 1 of them, one with
        # 40 of 40, and one with 3 of 3, too few to say
        conn = self.conn
        house = db.upsert_source(conn, "forever:112", "PvP · Horde", "house", faction="horde")["id"]
        items.save_items(conn, [{"id": 900 + n, "name": f"Trinket {n}", "class_id": 4 if n % 2 else 7} for n in range(12)])
        vids = db.variant_ids(conn, {(900 + n, "", 0) for n in range(12)})
        vids = [vids[(900 + n, "", 0)] for n in range(12)]
        outcomes = [(vids[n], 10, 10 - n) for n in range(10)] + [(vids[10], 40, 40), (vids[11], 3, 3)]
        with conn:
            conn.executemany("INSERT INTO outcomes VALUES (?, ?, ?, 3, ?, ?, 0, 0)",
                             [(house, vid, T0, ended, sold) for vid, ended, sold in outcomes])
            # what's up now and what sells: nothing of Trinket 1 (500 units in 12 auctions), 2 a day of Trinket 2
            conn.executemany("INSERT INTO current (source_id, variant_id, item_id, taken_at, min_price, market, quantity, "
                             "auctions, sold7, sold_day) VALUES (?, ?, ?, ?, 10, 10, ?, ?, ?, ?)",
                             [(house, vids[1], 901, T0, 500, 12, 0, 0.0), (house, vids[2], 902, T0, 100, 20, 14, 2.0),
                              (house, vids[3], 903, T0, 5_000, 30, 35_000, 5_000.0), (house, vids[4], 904, T0, 9, 2, 0, 0.0)])
            conn.executemany("INSERT INTO sold_week (source_id, variant_id, item_id, taken_at, sold7, sold_day) "
                             "VALUES (?, ?, ?, ?, ?, ?)", [(house, vids[2], 902, T0, 14, 2.0), (house, vids[3], 903, T0, 35_000, 5_000.0)])
        out = lab.sellers(conn, house)
        self.assertEqual((out["items"], out["min_ended"]), (11, 10))  # 3 of 3 says too little
        self.assertEqual(sum(b["items"] for b in out["bins"]), 11)
        self.assertEqual([b["items"] for b in out["bins"]], [0, 1, 1, 1, 1, 1, 1, 1, 1, 3])  # 10%..., and 90%, 100%, 100%
        self.assertEqual([r["name"] for r in out["best"][:2]], ["Trinket 10", "Trinket 0"])  # 40 of 40 beats 10 of 10
        self.assertEqual([r["name"] for r in out["worst"][:2]], ["Trinket 9", "Trinket 8"])
        self.assertEqual((out["worst"][0]["share"], out["worst"][0]["ended"]), (0.1, 10))
        self.assertEqual([r["at_least"] for r in out["best"][:2]], [0.961, 0.859])  # as sure as the record makes it
        self.assertEqual(out["worst"][0]["at_most"], 0.282)  # 1 of 10 may well be 3 of 10
        goods = lab.sellers(conn, house, class_id=7)
        self.assertEqual({r["name"] for r in goods["best"]}, {f"Trinket {n}" for n in (0, 2, 4, 6, 8, 10)})
        units = lab.sellers(conn, house, by="units")
        self.assertEqual([(b["label"], b["items"]) for b in units["bins"] if b["items"]],
                         [("none", 2), ("1–10", 1), ("1k–10k", 1)])
        self.assertEqual([r["name"] for r in units["best"][:2]], ["Trinket 3", "Trinket 2"])
        # the slowest: none of 500 sold, then 100 at 2 a day. Two auctions of Trinket 4 say too little
        self.assertEqual([(r["name"], r["days"]) for r in units["worst"]], [("Trinket 1", None), ("Trinket 2", 50.0), ("Trinket 3", 1.0)])
        with self.assertRaises(ValueError):
            lab.sellers(conn, house, by="gold")
        empty = lab.sellers(conn, db.upsert_source(conn, "forever:113", "Empty", "house")["id"])
        self.assertEqual((empty["items"], empty["median"], empty["best"], empty["worst"]), (0, None, [], []))

    def test_hours(self):
        rows = {r["hour"]: r for r in lab.hours(self.conn, self.source)["hours"]}
        # the sales seen at 09:00 to 12:00 are about the half hour before each: hours 8 to 11
        self.assertEqual([h for h, r in rows.items() if r["units"]], [8, 9, 10, 11])
        self.assertEqual((rows[8]["units"], rows[8]["gold"]), (3, 1_200))
        # auctions first seen at 09:00 to 11:00, so listed from 8 on, ended an hour later, all bought, all fairly priced
        listed = {h: (r["all_ended"], r["all_share"], r["fair_share"], r["all_hours"]) for h, r in rows.items()
                  if r["all_ended"]}
        self.assertEqual(listed, {8: (3, 1.0, 1.0, 1.0), 9: (3, 1.0, 1.0, 1.0), 10: (3, 1.0, 1.0, 1.0)})
        self.assertEqual(lab.hours(self.conn, self.source, class_id=7)["hours"][8]["units"], 2)

    def test_listing_hours_count_whole_days(self):
        # Seen at 14:00 on the sixth day. Every hour sells 4 of 10, but of this morning's auctions only the
        # sold ones have ended: they'd make the morning look better. Whole days don't.
        conn, day = self.conn, T0 // 86400 * 86400
        house = db.upsert_source(conn, "forever:115", "PvP · Horde 2", "house", faction="horde")["id"]
        rows = []
        for d in range(6):
            for hour in range(24):
                sold = 40 if d < 5 or hour < 14 else 0
                failed = 0 if d == 0 else 60  # they run out the day after
                rows.append((house, 4, day + d * 86400, hour, 3, sold + failed, sold, sold * 3, sold))
        with conn:
            conn.executemany("INSERT INTO listing_hours VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", rows)
        out = lab.hours(conn, house)
        self.assertEqual(out["listed_days"], 3)
        self.assertEqual({(r["fair_ended"], r["fair_share"]) for r in out["hours"]}, {(300, 0.4)})
        self.assertEqual(lab.hours(self.conn, self.source)["listed_days"], 0)  # no whole day yet: all there is

    def test_prices_over_the_day(self):
        for minute in (32, 16):  # Blizzard's snapshots came at :32 past the hour, and since 2026-12-22 at :16
            with self.subTest(minute=minute):
                self.prices_over_the_day(minute)
        self.assertIsNone(lab.price_hours(self.conn, self.source))  # hours of prices, not a day

    def prices_over_the_day(self, minute):
        conn = self.conn
        house = db.upsert_source(conn, f"forever:116{minute}", f"PvP · Alliance {minute}", "house", faction="alliance")["id"]
        items.save_items(conn, [{"id": 950 + n, "name": f"Potion {n}", "class_id": 0 if n < 12 else 7} for n in range(24)])
        vids = db.variant_ids(conn, [(950 + n, "", 0) for n in range(24)])
        last = T0 // 86400 * 86400 + 4 * 86400 + minute * 60
        with conn:
            conn.execute("UPDATE sources SET last_taken_at = ? WHERE id = ?", (last, house))
            for n in range(24):
                vid = vids[(950 + n, "", 0)]
                conn.execute("INSERT INTO sold_week VALUES (?, ?, ?, ?, 70, 10.0, ?, NULL)", (house, vid, 950 + n, last, 1000 + n))
                for h in range(4 * 24 + 1):  # potions 12% dearer at 1 to 3 am UTC; both climb by a third over the days
                    t = last - h * 3600
                    evening = t // 3600 % 24 in (1, 2, 3)
                    price = (1000 + 50 * n) * (1.12 if n < 12 and evening else 1) * (1 + (96 - h) / 288)
                    conn.execute("INSERT INTO stats (source_id, variant_id, taken_at, min_price, market, median, quantity, auctions) "
                                 "VALUES (?, ?, ?, ?, ?, ?, 10, 2)", (house, vid, t, round(price), round(price), round(price)))
        potions, goods = lab.price_hours(conn, house, 0), lab.price_hours(conn, house, 7)
        self.assertEqual((potions["high"], potions["items"]), (2, 12))
        self.assertAlmostEqual(potions["swing"], 0.12, delta=0.01)
        self.assertLess(goods["swing"], 0.005)  # a price that climbs all week isn't an hour's doing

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
        armor = site.handle("lab/top", {"source": source, "class": "4"})["rows"]
        self.assertEqual([r["name"] for r in armor], ["Vital Orb of the Monkey"])
        self.assertEqual(armor[0]["slot"], "Held In Off-hand")
        gear = site.handle("lab/top", {"source": source, "suffix": "*", "kind": "shield", "by": "gold"})
        self.assertEqual([r["name"] for r in gear["rows"]], ["Vital Orb of the Monkey"])
        self.assertEqual(gear["kinds"][0], {"key": "cloth", "name": "Cloth"})
        for bad in ({"kind": "hats"}, {"by": "stock"}):
            with self.assertRaises(BadRequest):
                site.handle("lab/top", {"source": source, **bad})
        chart = site.handle("lab/sellers", {"source": source, "by": "units", "class": "4"})
        self.assertEqual((chart["by"], chart["items"], chart["best"][0]["name"]), ("units", 2, "Vital Orb of the Monkey"))
        with self.assertRaises(BadRequest):
            site.handle("lab/sellers", {"source": source, "by": "gold"})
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
