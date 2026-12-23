"""Cornering a suffix (corner.py, the Lab's experiment E6): what its greens usually sell for, how a corner would have gone,
which shelf a player gets, and how it reaches the game and the page."""
import json
import re
import sys
import tempfile
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import collect, corner, db, items  # noqa: E402
from itemdex.config import Settings  # noqa: E402
from itemdex.web import Api, BadRequest  # noqa: E402

HOUR = 3600
T0 = 1_800_000_000 // HOUR * HOUR
OWL, TIGER = 12720, 12727
HOURS = 80
SLOTS = ["HEAD", "ROBE", "LEGS", "FEET", "HAND", "WAIST", "WRIST", "SHOULDER"]
CLOTH = {"class_id": 4, "class_name": "Armor", "subclass_id": 1, "subclass_name": "Cloth", "quality": "UNCOMMON",
         "stackable": 0, "max_count": 1}
GREENS = [{"id": 101 + n, "name": f"Sage's {slot.title()}", "required_level": 11 + n, "inventory_type": slot, "sell_price": 200,
           **CLOTH} for n, slot in enumerate(SLOTS)]


def usual(green: dict) -> int:
    return 8_000 + 500 * green["required_level"]


def market(conn, settings, source: int, *, suffixes=(OWL,), hours: int = HOURS, first: int = 0, asks=1.0, last=0.4) -> int:
    """An hourly snapshot of cloth greens, levels 11 to 18: a new one of each goes up every eight hours at its usual price (times
    `asks`) and is bought after four; at the end one of each is up for `last` of it. The last snapshot's time."""
    now = T0
    for hour in range(first, first + hours):
        now, listed = T0 + hour * HOUR, []
        for k, suffix in enumerate(suffixes):
            for n, green in enumerate(GREENS):
                turn, age = divmod(hour + n, 8)
                price = round(usual(green) * asks)
                if hour == first + hours - 1 and last:
                    price, turn, age = round(usual(green) * last), 9_999, 0
                if age < 4:
                    listed.append({"id": 100_000 * (k + 1) + 20_000 * n + turn, "item": {"id": green["id"], "bonus_lists": [suffix]},
                                   "quantity": 1, "buyout": price, "time_left": "VERY_LONG"})
        collect.ingest(conn, source, listed, now, settings)
    return now


class MathTests(unittest.TestCase):
    def test_a_shelf_and_its_key(self):
        key = corner.shelf_key("of the Owl", 1, 50)
        self.assertEqual((key, corner.parse_key(key)), ("of the Owl:1:50", ("of the Owl", 1, 50)))
        self.assertEqual(corner.shelf_name(key), "of the Owl, cloth, levels 50 to 60")
        self.assertEqual(corner.shelf_name("of the Tiger:4:10"), "of the Tiger, plate, levels 10 to 19")
        for bad in ("", "auto", "of the Owl", "of the Owl:1", "of the Owl:5:10", "of the Owl:1:15", "of the Nothing:1:10",
                    "of the Owl:1:10:2", "of the Owl:x:10", "'; DROP TABLE items;:1:10"):
            with self.assertRaises(ValueError):
                corner.parse_key(bad)

    def test_dearer_ones_have_fewer_buyers(self):
        for price in (1_000, 5_000, 20_000, 90_000):
            shares = [round(corner.left(times, price), 6) for times in (0.1, 0.4, 1, 1.5, 2, 3, 5, 10, 50)]
            self.assertEqual(shares, sorted(shares, reverse=True))
            self.assertAlmostEqual(corner.left(1, price), 1, delta=0.06)
            self.assertTrue(0.1 < corner.left(2, price) < 0.45)

    def test_what_counts_as_sold(self):
        def sold(*hours):  # what's up in each hour, from the one before the going on: (cheapest, middle, how many)
            return corner._sold({n: h for n, h in enumerate(hours) if h}, 0)
        one, two = (100, 100, 1), (100, 150, 2)
        self.assertEqual(sold(one, None), 1)
        self.assertEqual(sold(one, None, None, one), 0)          # back within three hours: only listed again
        self.assertEqual(sold(one, None, None, None, one), 1)
        self.assertEqual(sold(two, (200, 200, 1)), 1)            # the cheapest went
        self.assertEqual(sold(two, one), 1)
        self.assertEqual(sold(one, (80, 90, 2)), 0)              # a cheaper one came in
        self.assertEqual(sold(one, one), 0)

    def test_when_going_can_only_be_a_sale(self):
        up = {n: (100, 100, 1) for n in range(5, 40)}            # seen going up in hour 5: its age is known
        self.assertEqual(corner._clean(up), [n for n in up if n - 4 in corner.AGES])
        self.assertEqual(corner._clean({n: h for n, h in up.items()} | {0: (100, 100, 1)})[:2], [7, 8])
        self.assertEqual(corner._clean({n: (100, 100, 1) for n in range(20)}), [])  # up before the first snapshot
        self.assertEqual(corner._clean({n: (100, 100, 2) for n in range(5, 20)}), [])   # two: which one went?
        cheaper = {n: (100, 100, 1) for n in range(5, 9)} | {n: (90, 90, 1) for n in range(9, 14)}
        self.assertEqual(corner._clean(cheaper), [7, 8, 11, 12, 13])  # a cheaper one: that one's age counts
        self.assertEqual(corner._clean({n: (100, 100, 1) for n in range(5, 9)} | {n: (120, 120, 1) for n in range(9, 20)}), [7, 8])

    def test_listings_one_by_one(self):
        pieces = corner._pieces({0: (100, 100, 1), 1: (100, 100, 1), 5: (100, 100, 1), 6: (80, 90, 2), 7: (100, 100, 1)})
        self.assertEqual(sorted(p[:3] for p in pieces), [(0, 2, 100), (5, 8, 100), (6, 7, 80)])
        self.assertEqual(len({p[3] for p in pieces}), 2)         # the one that's back at its price is the same one
        self.assertEqual(corner._pieces({}), [])

    def test_a_corner_on_paper(self):
        def piece(price, n=0, came=0, gone=999):
            return (came, gone, price, n)
        # three under their usual price of 1g, one over; the furthest under first, and never more than the purse
        rows = [(10_000, 0.2, [piece(5_000), piece(9_000, 1), piece(12_000, 2)], 0), (10_000, 0.2, [piece(4_000)], 0)]
        got = corner.play(rows, 0)
        self.assertEqual((got["bought"], got["spent"]), (3, 18_000))
        self.assertGreater(got["back"], got["spent"])
        self.assertAlmostEqual(got["sold"], sum(sold for _, sold in got["tries"]))
        self.assertEqual(got["tries"][0][0], 3)
        self.assertGreater(got["tries"][1][0], got["tries"][2][0])  # what comes back goes up again, cheaper
        now = [(u, pace, [piece(p, n, gone=1) for _, _, p, n in pieces], v) for u, pace, pieces, v in rows]
        self.assertEqual(corner.play(now, 0, purse=9_500)["spent"], 9_000)
        self.assertEqual(corner.play(now, 0, purse=3_000)["bought"], 0)
        self.assertEqual(corner.play(rows, 0, purse=9_500)["spent"], 18_000)  # what comes back buys the third
        # what comes in within two days is bought, too, later not
        late = [(10_000, 0.2, [piece(5_000, 0, came=30), piece(5_000, 1, came=50)], 0)]
        self.assertEqual(corner.play(late, 0)["bought"], 1)
        # nobody wants it: the deposits are lost, and what's left counts for half
        dead = corner.play([(10_000, 0.0, [piece(5_000)], 1_000)], 0)
        self.assertEqual((round(dead["sold"], 6), dead["worth"]), (0, 5_000))
        self.assertAlmostEqual(dead["back"], -600 * corner.LIFE_HOURS / 24, delta=250)

    def test_two_players_get_two_shelves(self):
        ranked = [{"key": k, "was": was, "should": should} for k, was, should in
                  (("a", 9, 9), ("b", 20, -5), ("c", 5, 5), ("d", 1, 1))]
        now = 10 ** 9
        self.assertEqual(corner.choose(ranked, {}, now), "a")
        self.assertEqual(corner.choose(ranked, {"a": now - HOUR}, now), "c")  # b isn't worth it now
        self.assertEqual(corner.choose(ranked, {"a": now - 105 * HOUR}, now), "a")
        self.assertEqual(corner.choose(ranked, {"a": now - 1, "c": now - 3, "d": now - 2}, now), "c")  # the longest ago
        self.assertIsNone(corner.choose([ranked[1]], {}, now))
        self.assertIsNone(corner.choose([], {}, now))


class MarketTests(unittest.TestCase):
    """Cloth of the Owl for levels 11 to 18, sold all day at its usual price, and now all of it up for less than half."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.settings = Settings(db_path=Path(cls.tmp.name) / "corner.db", min_samples=6)
        cls.conn = db.connect(cls.settings.db_path)
        items.save_items(cls.conn, GREENS)
        cls.source, cls.other, cls.empty = (db.upsert_source(cls.conn, f"forever:{house}", name, "house", house_id=house, ruleset="pvp",
                                                             faction=faction)["id"]
                                            for house, name, faction in ((110, "PvP · Alliance", "alliance"), (113, "PvP · Horde", "horde"),
                                                                         (114, "PvP · Blackwater", "blackwater")))
        cls.now = market(cls.conn, cls.settings, cls.source)
        market(cls.conn, cls.settings, cls.other, suffixes=(OWL, TIGER))
        cls.api = Api(cls.settings)

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        cls.tmp.cleanup()

    def setUp(self):
        with self.conn:
            self.conn.execute("DELETE FROM meta WHERE key LIKE 'corner:%'")

    def ask(self, source=None, **q):
        text, synced = self.api.addon_sync({"source": str(source or self.source), "basket": "", **q})
        return text, synced

    def test_a_shelf(self):
        got = corner.shelf(self.conn, self.source, "of the Owl:1:10")
        self.assertEqual((got["name"], got["type"], got["low"], got["high"], len(got["items"])),
                         ("of the Owl, cloth, levels 10 to 19", "cloth", 10, 19, 8))
        self.assertEqual((got["up"], got["new"], got["cost"]), (8, 8, got["new_cost"]))
        self.assertEqual(got["cost"], sum(round(usual(g) * 0.4) for g in GREENS))
        for item in got["items"]:
            green = next(g for g in GREENS if g["id"] == item["item"])
            self.assertAlmostEqual(item["usual"], usual(green), delta=2)  # what they went for
            self.assertEqual((item["name"], item["level"], item["bonus"]), (green["name"], green["required_level"], OWL))
            self.assertEqual(item["up"], [round(usual(green) * 0.4)])
        self.assertEqual(corner.shelf(self.conn, self.source, "of the Owl:1:20")["items"], [])
        self.assertEqual(corner.shelf(self.conn, self.empty, "of the Owl:1:10")["items"], [])

    def test_the_best_ones(self):
        (row,) = corner.rank(self.conn, self.source)
        self.assertEqual((row["key"], row["greens"], row["up"]), ("of the Owl:1:10", 8, 8))
        self.assertGreater(row["should"], 0)
        self.assertEqual(len(row["tries"]), 3)
        self.assertEqual({r["key"] for r in corner.rank(self.conn, self.other)}, {"of the Owl:1:10", "of the Tiger:1:10"})
        self.assertEqual(corner.rank(self.conn, self.source, purse=corner.LEAST_COST), [])  # more than such a purse can buy
        self.assertEqual(corner.rank(self.conn, self.empty), [])

    def test_its_prices_stay_as_they_were(self):
        # what it sells itself, at double, mustn't make the next hour's "usual" price higher
        with tempfile.TemporaryDirectory() as tmp:
            settings = Settings(db_path=Path(tmp) / "later.db", min_samples=6)
            conn = db.connect(settings.db_path)
            try:
                items.save_items(conn, GREENS)
                source = db.upsert_source(conn, "forever:110", "PvP · Alliance", "house", house_id=110)["id"]
                then = market(conn, settings, source, last=None)
                market(conn, settings, source, first=HOURS, hours=60, asks=2.0, last=None)
                before = corner.shelf(conn, source, "of the Owl:1:10", then)
                after = corner.shelf(conn, source, "of the Owl:1:10")
            finally:
                conn.close()
        self.assertAlmostEqual(before["items"][0]["usual"], usual(GREENS[0]), delta=2)
        self.assertGreater(after["items"][0]["usual"], 1.5 * before["items"][0]["usual"])

    def test_the_file_for_the_game(self):
        text, synced = self.ask()
        self.assertNotIn("corner", synced)                    # not switched on: nothing of it anywhere
        self.assertNotIn(" corner = {", text)
        text, synced = self.ask(corner="auto")
        head = synced["corner"]
        self.assertEqual({k: head[k] for k in ("key", "name", "at", "up", "new", "purse", "hours")},
                         {"key": "of the Owl:1:10", "name": "of the Owl, cloth, levels 10 to 19", "at": self.now, "up": 8, "new": 8,
                          "purse": 100_000, "hours": 48})
        json.dumps(synced).encode("latin-1")                  # it goes in a header
        block = text[text.index(" corner = {"):text.index(" suffixes = {")]
        self.assertIn(f' corner = {{ key = "of the Owl:1:10", name = "of the Owl, cloth, levels 10 to 19", suffix = "of the Owl", type = 1, '
                      f'low = 10, high = 19, at = {self.now}, purse = 100000, hours = 48, asks = {{ 2, 1.5, 1 }}, items = {{\n', block)
        self.assertEqual(len(re.findall(r'\{ item = 10\d, suffix = 12720, name = "Sage\'s \w+", level = 1\d, usual = \d+ \},', block)), 8)
        self.assertEqual(block.count("{"), block.count("}"))
        # the same one every hour, by its key; and the next player gets another one, if there is one
        text, synced = self.ask(corner=head["key"], corner_at=str(head["at"]))
        self.assertEqual((synced["corner"]["key"], synced["corner"]["at"]), (head["key"], head["at"]))
        others = [self.ask(self.other, corner="auto")[1]["corner"] for _ in range(3)]
        keys = [c["key"] for c in others]
        self.assertEqual(sorted(keys[:2]), ["of the Owl:1:10", "of the Tiger:1:10"])
        self.assertEqual(keys[2], keys[0])                    # both are taken: the one given longest ago
        # all with the same prices, and still each with a time of its own: the addon tells them apart by it
        self.assertEqual([c["at"] for c in others], [self.now + n for n in (1, 2, 3)])
        for bad in ({"corner": "of the Nothing:1:10"}, {"corner": "x"}, {"corner": "of the Owl:1:10", "corner_at": "soon"}):
            with self.assertRaises(BadRequest):
                self.ask(**bad)

    def test_with_your_own_list(self):
        body = {"source": self.source, "items": [], "list": 5, "budget": 0, "baskets": {"pick": "auto"}, "corner": "of the Owl:1:10",
                "corner_at": self.now}
        text, synced = self.api.addon_data(body)
        self.assertEqual((synced["corner"]["key"], synced["corner"]["at"]), ("of the Owl:1:10", self.now))
        self.assertIn(' corner = { key = "of the Owl:1:10"', text)
        self.assertNotIn(" corner = {", self.api.addon_data({k: v for k, v in body.items() if not k.startswith("corner")})[0])

    def test_none_worth_it(self):
        with self.conn:  # looked through already, and nothing found
            self.conn.execute("INSERT INTO meta VALUES (?, ?)", (f"corner:ranked:{self.source}", json.dumps({"taken": self.now, "rows": []})))
        text, synced = self.ask(corner="auto")
        self.assertEqual({k: v for k, v in synced["corner"].items() if k not in ("purse", "hours")}, {"none": True})
        self.assertNotIn(" corner = {", text)

    def test_the_page(self):
        got = self.api.get_lab_corner(self.conn, {"source": str(self.source)})
        self.assertTrue(got["working"] or got["rows"])        # it looks for them on its own time
        for _ in range(100):
            if got["rows"]:
                break
            time.sleep(0.1)
            got = self.api.get_lab_corner(self.conn, {"source": str(self.source)})
        self.assertEqual((got["taken"], [r["key"] for r in got["rows"]]), (self.now, ["of the Owl:1:10"]))
        self.assertEqual((got["purse"], list(got["asks"]), got["hours"]), (100_000, [2, 1.5, 1], 48))
        best = got["rows"][0]                                 # what to really expect: less than the replays promise
        self.assertAlmostEqual(best["makes"], corner.HONEST * (best["was"] + best["should"]) / 2, delta=1)
        one = self.api.get_lab_corner(self.conn, {"source": str(self.source), "key": "of the Owl:1:10", "at": str(self.now)})
        self.assertEqual((one["at"], len(one["items"]), one["items"][0]["vendor"]), (self.now, 8, 200))
        with self.assertRaises(BadRequest):
            self.api.get_lab_corner(self.conn, {"source": str(self.source), "key": "nope"})


if __name__ == "__main__":
    unittest.main()
