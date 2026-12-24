"""The three ways to see that something is cheap (levels.py): its usual price, the same suffix a level down and a level
up, and the others for sale; and the greens without a price of their own to trust, which only the levels around them
can call a deal."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import addon, analyze, buying, collect, db, items, levels, stats  # noqa: E402
from itemdex.config import Settings  # noqa: E402
from itemdex.web import Api  # noqa: E402

HOUR = 3600
T0 = 1_800_000_000 // HOUR * HOUR
EAGLE, TIGER = 12718, 12727
LOW, MINE, HIGH, FAR, CLOTH, ORE = 10, 11, 12, 13, 14, 20
CHEST = {"class_id": 4, "class_name": "Armor", "subclass_id": 2, "subclass_name": "Leather", "inventory_type": "CHEST",
         "quality": "UNCOMMON", "sell_price": 100, "stackable": 0, "max_count": 1}
ITEMS = [
    {"id": LOW, "name": "Scout Tunic", "required_level": 30, **CHEST},
    {"id": MINE, "name": "Huntsman's Tunic", "required_level": 34, **CHEST},
    {"id": HIGH, "name": "Ranger Tunic", "required_level": 38, **dict(CHEST, inventory_type="ROBE")},  # a robe: worn as a chest
    {"id": FAR, "name": "Old Tunic", "required_level": 60, **CHEST},
    {"id": CLOTH, "name": "Silk Vest", "required_level": 35, **dict(CHEST, subclass_id=1, subclass_name="Cloth")},
    {"id": ORE, "name": "Iron Ore", "class_id": 7, "class_name": "Trade Goods", "subclass_id": 7, "stackable": 1, "max_count": 20},
]


def auction(aid, item, price, suffix=EAGLE, qty=1):
    it = {"id": item, "bonus_lists": [suffix]} if suffix else {"id": item}
    return {"id": aid, "item": it, "quantity": qty, "buyout": price * qty, "time_left": "VERY_LONG"}


class MathTests(unittest.TestCase):
    def test_what_the_others_for_sale_ask(self):
        def others(*prices):
            return levels.others(stats.summarize([(p, 1) for p in prices]))
        self.assertIsNone(others(100))                  # nobody else
        self.assertIsNone(others(100, 100))             # everybody asks the same
        self.assertEqual(others(100, 900), 900)         # one other
        self.assertEqual(others(100, 800, 900), 800)    # three for sale: the next one
        self.assertEqual(others(100, 100, 900), 100)    # two are that cheap: it isn't cheaper than the others
        self.assertEqual(others(*[100] + [500] * 9), 500)

    def test_what_a_green_is_worth(self):
        self.assertEqual(levels.trusted(10_000, True, None, 0), 9_500)    # its proven usual price, a little less
        self.assertEqual(levels.trusted(10_000, True, 4_000, 3), 4_000)   # three sold: what the middle one went for
        self.assertEqual(levels.trusted(10_000, True, 4_000, 2), 9_500)
        self.assertIsNone(levels.trusted(10_000, False, 4_000, 2))        # nobody can trust that
        self.assertIsNone(levels.careful(10_000, None, 5_000, None))      # both levels, or nothing
        self.assertEqual(levels.careful(None, None, 5_000, 4_000), 3_000)      # three quarters of the cheaper level
        self.assertEqual(levels.careful(4_500, None, 5_000, 4_000), 2_700)     # never over 60% of its own unproven price
        self.assertEqual(levels.careful(4_500, 1_000, 5_000, 4_000), 1_000)    # nor over what its few sales fetched
        self.assertEqual(levels.capped(20_000, 9_000, 16_000), 12_000)    # the middle of the two
        self.assertEqual(levels.capped(8_000, 9_000, 16_000), 8_000)
        self.assertEqual(levels.capped(20_000, None, 16_000), 20_000)

    def test_which_ways_say_cheap(self):
        row = {"min_price": 700, "normal": 1_000, "proven": 1, "below_id": 1, "below": 1_000, "above_id": 2, "above": 3_000,
               "others": 990, "auctions": 3}
        ways = levels.ways(row)
        self.assertEqual([w["cheap"] for w in ways.values()], [True, True, False])  # 30% under counts, 29% doesn't
        self.assertEqual(levels.count(ways), 2)
        self.assertEqual((ways["others"]["price"], ways["others"]["listed"]), (990, 2))
        self.assertFalse(levels.ways(row, discount=0.35)["usual"]["cheap"])
        nothing = levels.ways({**row, "normal": None, "below": None, "others": None})
        self.assertEqual((nothing, levels.count(nothing)), ({"usual": None, "levels": None, "others": None}, 0))


class LevelsTests(unittest.TestCase):
    """Leather chests of the Eagle: Scout Tunic (level 30) and Ranger Tunic (38, a robe) sell for 2g and 3g all day; a
    Huntsman's Tunic (34) in between is what each test is about."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.settings = Settings(db_path=Path(self.tmp.name) / "levels.db", min_samples=6)
        self.conn = db.connect(self.settings.db_path)
        items.save_items(self.conn, ITEMS)
        self.source = db.upsert_source(self.conn, "forever:110", "PvP · Alliance", "house", house_id=110, ruleset="pvp",
                                       faction="alliance")["id"]
        self.api = Api(self.settings)

    def tearDown(self):
        self.conn.close()
        self.tmp.cleanup()

    def day(self, mine, low=20_000, high=30_000, hours=13):
        """An hourly snapshot for half a day. `mine(hour)`: the prices the tunic is listed at then (ids stay with the price)."""
        for h in range(hours):
            listed = []
            if low:
                listed.append(auction(1_000 + h, LOW, low))    # a new one each hour: the last was bought
            if high:
                listed.append(auction(2_000 + h, HIGH, high))
            listed += [auction(5_000 + price, MINE, price) for price in mine(h)]
            collect.ingest(self.conn, self.source, listed, T0 + h * HOUR, self.settings)

    def row(self, item=MINE):
        return self.conn.execute("SELECT * FROM current WHERE item_id = ?", (item,)).fetchone()

    def deals(self, **kw):
        return {d["name"]: d for d in analyze.find_deals(self.conn, self.settings, source_id=self.source, **kw)[0]}

    def test_the_levels_around_it(self):
        ids = {}
        for item, suffix in ((LOW, EAGLE), (MINE, EAGLE), (HIGH, EAGLE), (FAR, EAGLE), (CLOTH, EAGLE), (LOW, TIGER)):
            ids[item, suffix] = db.variant_ids(self.conn, [(item, str(suffix), 0)])[item, str(suffix), 0]
        low, mine, high, far, cloth = (ids[i, EAGLE] for i in (LOW, MINE, HIGH, FAR, CLOTH))
        worth = {v: 100 * n for n, v in enumerate((low, high, far, cloth, ids[LOW, TIGER]), 1)}
        found = levels.around(self.conn, worth, {mine, high, far, cloth})
        self.assertEqual(found[mine], (low, 100, high, 200))       # not the cloth one, nor the one of the Tiger
        self.assertEqual(found[high], (low, 100, None, None))      # level 60 is too far from 38
        self.assertNotIn(far, found)
        self.assertNotIn(cloth, found)
        self.assertEqual(levels.around(self.conn, {**worth, mine: 50}, {high})[high], (mine, 50, None, None))  # the nearest
        self.assertEqual(levels.around(self.conn, {low: 0, high: 5}, {mine})[mine], (None, None, high, 5))     # worth nothing known

    def test_cheap_all_three_ways(self):
        # its own market: three sellers at about 2g 40s all day; at the end one at 1g
        self.day(lambda h: [24_000, 24_500, 25_000] + [10_000] * (h == 12))
        row = self.row()
        self.assertEqual((row["below"], row["above"], row["others"]), (20_000, 30_000, 24_000))
        self.assertEqual((row["proven"], row["signal"], row["level_ref"]), (1, "history", None))
        deal = self.deals()["Huntsman's Tunic of the Eagle"]
        self.assertEqual((deal["agree"], [w["cheap"] for w in deal["ways"].values()]), (3, [True] * 3))
        around = deal["ways"]["levels"]
        self.assertEqual((around["below"]["name"], around["below"]["level"], around["below"]["price"]),
                         ("Scout Tunic of the Eagle", 30, 20_000))
        self.assertEqual((around["above"]["name"], around["above"]["level"], around["above"]["item_id"]),
                         ("Ranger Tunic of the Eagle", 38, HIGH))
        self.assertAlmostEqual(around["off"], 0.5)  # half the cheaper of the two

    def test_only_its_own_price_says_cheap(self):
        # listed at 6g by three sellers all day, but the levels around it go for 2g and 3g: at 4g it's no bargain
        self.day(lambda h: [60_000, 61_000, 62_000] + [40_000, 41_000] * (h == 12))
        deal = self.deals(sort="profit")["Huntsman's Tunic of the Eagle"]
        self.assertEqual((deal["agree"], [w["cheap"] for w in deal["ways"].values()]), (1, [True, False, False]))
        self.assertEqual(deal["profit"], 0)  # at most the middle of the levels, about 2g 45s, not 6g
        self.assertEqual(list(self.deals(agree=1)), ["Huntsman's Tunic of the Eagle"])
        self.assertEqual(self.deals(agree=2), {})
        # the count in SQL (the filter) and the one on the row agree
        n = self.conn.execute(f"SELECT {levels.COUNT_SQL} FROM current c WHERE item_id = :item", {"discount": 0.25, "item": MINE})
        self.assertEqual(n.fetchone()[0], 1)

    def test_a_green_nobody_could_price_is_a_deal_by_the_levels_around_it(self):
        # one seller asks 10g all day and nobody pays; then one at 1g, half the cheaper level around it
        self.day(lambda h: [100_000] + [10_000] * (h == 12))
        row = self.row()
        self.assertEqual((row["normal"], row["proven"]), (100_000, 0))
        self.assertEqual((row["signal"], row["level_ref"], row["cut"]), ("levels", 15_000, 11_250))
        deal = self.deals()["Huntsman's Tunic of the Eagle"]
        self.assertEqual((deal["signal"], deal["ref_kind"], deal["normal"], deal["agree"]), ("levels", "levels", 15_000, 3))
        self.assertAlmostEqual(deal["change"], 10_000 / 15_000 - 1)
        self.assertEqual(self.deals(signal="history"), {})
        self.assertEqual(len(self.deals(signal="levels")), 1)
        logged = self.conn.execute("SELECT price, normal, deal_qty FROM deal_log WHERE taken_at = ?", (T0 + 12 * HOUR,)).fetchone()
        self.assertEqual(tuple(logged), (10_000, 15_000, 1))
        # the auction house page says the same, and the item's own page shows all three
        q = {"source": str(self.source), "deals": "1"}
        self.assertEqual([r["deal"] for r in self.api.handle("ah", {**q, "view": "items"})["results"]], ["levels"])
        self.assertEqual([(a["unit_price"], a["deal"]) for a in self.api.handle("ah/auctions", q)["results"]], [(10_000, "levels")])
        got = self.api.handle("history", {"source": str(self.source), "variant": str(row["variant_id"])})
        self.assertEqual(got["current"]["ways"]["levels"]["below"]["name"], "Scout Tunic of the Eagle")
        self.assertEqual(got["cutoff"], 11_250)

    def test_but_not_when_its_no_cheaper_than_they_are(self):
        self.day(lambda h: [100_000] + [16_000] * (h == 12))  # 1g 60s: a fifth under the level below
        self.assertEqual((self.row()["signal"], self.row()["cut"]), ("levels", 11_250))
        self.assertEqual(self.deals(), {})

    def test_nor_without_both_levels(self):
        self.day(lambda h: [100_000] + [10_000] * (h == 12), high=None)
        self.assertEqual((self.row()["below"], self.row()["above"], self.row()["level_ref"]), (20_000, None, None))
        self.assertEqual(self.deals(), {})

    def test_a_new_green_goes_by_the_levels_not_by_the_other_listings(self):
        # too new for a usual price. 2g against 9g and 9g 50s for sale: "way under the others", but so are the levels
        self.day(lambda h: [20_000, 90_000, 95_000] if h == 12 else [])
        self.assertEqual((self.row()["normal"], self.row()["gap_ref"]), (None, 90_000))
        self.assertEqual(self.deals(), {})
        # at 1g it is one, two ways
        collect.ingest(self.conn, self.source, [auction(1_013, LOW, 20_000), auction(2_013, HIGH, 30_000), auction(9_000, MINE, 10_000),
                                                auction(9_001, MINE, 90_000), auction(9_002, MINE, 95_000)], T0 + 13 * HOUR, self.settings)
        deal = self.deals()["Huntsman's Tunic of the Eagle"]
        self.assertEqual((deal["signal"], deal["normal"], deal["agree"], deal["ways"]["usual"]), ("levels", 15_000, 2, None))

    def test_without_levels_a_new_thing_still_goes_by_the_others(self):
        collect.ingest(self.conn, self.source, [auction(n, ORE, p, None) for n, p in ((1, 10_000), (2, 90_000), (3, 95_000))], T0, self.settings)
        deal = self.deals()["Iron Ore"]
        self.assertEqual((deal["signal"], deal["agree"], deal["ways"]["levels"]), ("gap", 1, None))

    def test_the_surest_come_first(self):
        # the ore could make more, but only its own price says it's cheap
        for h in range(13):
            listed = [auction(1_000 + h, LOW, 20_000), auction(2_000 + h, HIGH, 30_000)]
            listed += [auction(5_000 + n, MINE, 24_000 + n) for n in range(3)]
            listed += [auction(3_000 + h, ORE, 100_000 if h < 12 else 50_000, None), auction(4_000 + h, ORE, 100_000 if h < 12 else 50_000, None)]
            if h == 12:
                listed.append(auction(9_999, MINE, 10_000))
            collect.ingest(self.conn, self.source, listed, T0 + h * HOUR, self.settings)
        self.assertEqual(list(self.deals(sort="profit")), ["Iron Ore", "Huntsman's Tunic of the Eagle"])
        self.assertEqual(list(self.deals(sort="sure")), ["Huntsman's Tunic of the Eagle", "Iron Ore"])
        got = self.api.handle("deals", {"source": str(self.source), "sort": "sure", "agree": "2"})
        self.assertEqual((got["total"], got["deals"][0]["agree"]), (1, 3))

    def test_spikes_have_no_ways(self):
        self.day(lambda h: [24_000, 24_500, 25_000] if h < 12 else [90_000])
        spike = self.deals(direction="high", agree=3)["Huntsman's Tunic of the Eagle"]
        self.assertEqual((spike["signal"], spike["ways"], spike["agree"]), ("spike", None, None))

    # --- the buy list -----------------------------------------------------------------------

    def sells_well(self):
        """Nine in ten of this kind of tunic sell when priced fairly."""
        vid = self.row(LOW)["variant_id"]
        with self.conn:
            self.conn.execute("DELETE FROM outcomes")
            self.conn.execute("INSERT INTO outcomes VALUES (?, ?, ?, 2, 100, 90, 0, 0)", (self.source, vid, T0 // 86400 * 86400))

    def lot(self, rows):
        return next((r for r in rows if r["name"] == "Huntsman's Tunic of the Eagle"), None)

    def test_the_buy_list_finds_it_too(self):
        self.day(lambda h: [100_000] + [5_000] * (h == 12))  # 50s; nobody could price it before
        self.sells_well()
        lot = self.lot(buying.plan(self.conn, self.source)["rows"])
        self.assertEqual((lot["verdict"], lot["resale_basis"], lot["resale"], lot["capped"]), ("buy", "levels", 15_000, None))
        self.assertLess(lot["max"], 15_000 * 0.95 / 1.3 + 1)
        self.assertEqual(levels.count(lot["ways"]), 3)
        # the automatic list as well: the other one for sale asks 10g, so the addon would post it at once
        got = self.api.handle("quick", {"source": str(self.source)})
        self.assertEqual(self.lot(got["rows"])["ways"]["levels"]["above"]["level"], 38)
        text, _ = self.api.addon_sync({"source": str(self.source), "basket": "auto"})
        entry = next(line for line in text.splitlines() if "Huntsman's Tunic of the Eagle" in line and "max = " in line)
        self.assertRegex(entry, r"sells = 15000, usual = 100000, chance = 0\.\d\d, near = \{ 30, 20000, 38, 30000 \} \}")

    def test_not_on_the_automatic_list_when_the_addon_would_hold_it_back(self):
        # Usually listed at 10g, but the same suffix goes for 2g and 3g a level down and up: worth about 3g 20s. Of the two others
        # the cheapest asks 2g 40s: under three quarters of that, so once bought it would only wait
        self.day(lambda h: [100_000] + [5_000, 24_000] * (h == 12))
        self.sells_well()
        self.assertEqual(self.lot(buying.plan(self.conn, self.source)["rows"])["verdict"], "buy")
        self.assertIsNone(self.lot(buying.quick(self.conn, self.source)["rows"]))
        worth = addon.value(100_000, 20_000, 30_000)
        self.assertEqual(round(worth), 32_269)
        self.assertTrue(addon.would_wait(23_999, worth, False, True, False))
        self.day(lambda h: [100_000] + [5_000, 25_000] * (h == 12))  # 2g 50s is enough
        self.sells_well()
        self.assertIsNotNone(self.lot(buying.quick(self.conn, self.source)["rows"]))

    def test_a_new_green_is_on_it_too(self):
        # nobody ever listed one: the addon prices it by the levels around it once it's yours (3.6 on)
        self.day(lambda h: [5_000] if h == 12 else [])
        self.sells_well()
        self.assertEqual(self.lot(buying.plan(self.conn, self.source)["rows"])["verdict"], "buy")
        lot = self.lot(buying.quick(self.conn, self.source)["rows"])
        self.assertEqual((lot["resale_basis"], lot["ways"]["usual"]), ("levels", None))
        text, _ = self.api.addon_sync({"source": str(self.source), "basket": "auto"})
        self.assertIn("Huntsman's Tunic of the Eagle", text)

    def test_what_your_bags_say_a_green_is_worth(self):
        # listed at 10g all day long, and the same suffix goes for 2g and 3g a level down and up
        with self.conn:
            self.conn.execute("UPDATE items SET item_level = required_level + 5")
        self.day(lambda h: [100_000])

        def here():
            found = addon.bag_prices(self.conn, [{"id": MINE, "bonus": [EAGLE]}, {"id": ORE}])
            got = found["items"][f"{MINE}:{EAGLE}"]["houses"][str(self.source)]
            return got["worth"], got["value"], got["basis"]
        self.assertEqual(here(), (100_000, round(addon.value(100_000, 20_000, 30_000)), "regular"))
        # the addon works out the same from its file: the levels around it in `similar`
        text = addon.data_file(self.conn, self.source, [], 0)
        group = text[text.index('["4:2:INVTYPE_CHEST:2:12718"] = {'):].split("\n")[0]
        for level, price in ((30, 20_000), (38, 30_000)):
            self.assertIn(f"[{level}] = {{ n = 1, avg = {price},", group)
        with self.conn:  # enough sold last week to know: that's what it's worth
            self.conn.execute("INSERT OR REPLACE INTO sold_week (source_id, variant_id, item_id, taken_at, sale_price, sold7, sold_day, normal) "
                              "VALUES (?, ?, ?, ?, 45000, 7, 1, 100000)", (self.source, self.row()["variant_id"], MINE, T0))
        self.assertEqual(here(), (100_000, 45_000, "sales"))

    def test_a_proven_price_never_counts_for_more_than_the_levels(self):
        self.day(lambda h: [60_000, 61_000, 62_000] + [12_000] * (h == 12))
        self.sells_well()
        lot = self.lot(buying.plan(self.conn, self.source)["rows"])
        self.assertEqual((lot["resale_basis"], lot["capped"], lot["resale"]), ("regular", "levels", 24_494))  # the middle of 2g and 3g
        self.assertEqual(lot["verdict"], "buy")


if __name__ == "__main__":
    unittest.main()
