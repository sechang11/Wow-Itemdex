"""Buying to resell (buying.py): sell chance from similar items, fees, the margin, and the order."""
import json
import math
import random
import sys
import tempfile
import threading
import unittest
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import buying, db, items, web  # noqa: E402
from itemdex.config import Settings  # noqa: E402

TUNIC, ROBE, CAPE, SILK, LINEN, BLADE, SABRE = 60, 61, 62, 4306, 2589, 70, 71
JERKIN, HUNTER, EDGE, ORE = 63, 64, 72, 2772
EAGLE, TIGER = 12718, 12727  # random suffixes: "of the Eagle", "of the Tiger"
T = 1_800_000_000


class BuyingTests(unittest.TestCase):
    """PvP Alliance (5% cut). Leather chests of the Eagle at levels 10-19 sold 12 of 20 fairly priced
    auctions; of the Tiger, 1 of 20; Silk Cloth 40 of 50. Listed now: a Gypsy Tunic of the Eagle and
    one of the Tiger at 1g against a 2g regular price, a Silk ladder from 1c under its 1.9s average,
    a cloak of the Eagle a little under its price, a few cheap Linen Cloth, a blue sword at half
    its price, a Hunting Tunic of the Eagle whose 9g "regular price" is one sale, and more cheap
    Iron Ore than a quarter of a week's sales."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.settings = Settings(db_path=Path(cls.tmp.name) / "buy.db")
        conn = cls.conn = db.connect(cls.settings.db_path)
        chest = {"class_id": 4, "class_name": "Armor", "subclass_id": 2, "subclass_name": "Leather",
                 "inventory_type": "CHEST", "quality": "UNCOMMON", "sell_price": 500, "stackable": 0, "max_count": 1}
        items.save_items(conn, [
            {"id": TUNIC, "name": "Gypsy Tunic", "required_level": 15, **chest},
            {"id": ROBE, "name": "Scouting Robe", "required_level": 17, **chest},
            {"id": JERKIN, "name": "Bandit Jerkin", "required_level": 14, **chest},
            {"id": HUNTER, "name": "Hunting Tunic", "required_level": 16, **chest},
            {"id": ORE, "name": "Iron Ore", "class_id": 7, "class_name": "Trade Goods", "subclass_id": 7,
             "sell_price": 25, "stackable": 1, "max_count": 20},
            {"id": EDGE, "name": "Edge of Dawn", "class_id": 2, "class_name": "Weapon", "subclass_id": 7,
             "subclass_name": "Sword", "inventory_type": "WEAPON", "quality": "RARE", "required_level": 42,
             "sell_price": 2_000, "stackable": 0, "max_count": 1},
            {"id": CAPE, "name": "Sage's Cloak", "required_level": 30, **dict(chest, subclass_id=1, subclass_name="Cloth",
                                                                              inventory_type="CLOAK", sell_price=900)},
            {"id": SILK, "name": "Silk Cloth", "class_id": 7, "class_name": "Trade Goods", "subclass_id": 5,
             "sell_price": 150, "stackable": 1, "max_count": 20},
            {"id": LINEN, "name": "Linen Cloth", "class_id": 7, "class_name": "Trade Goods", "subclass_id": 5,
             "sell_price": 13, "stackable": 1, "max_count": 20},
            # blue swords: no random suffix, the item is just the item
            {"id": BLADE, "name": "Blade of Hanna", "class_id": 2, "class_name": "Weapon", "subclass_id": 7,
             "subclass_name": "Sword", "inventory_type": "WEAPON", "quality": "RARE", "required_level": 45,
             "sell_price": 2_000, "stackable": 0, "max_count": 1},
            {"id": SABRE, "name": "Sabre of Doom", "class_id": 2, "class_name": "Weapon", "subclass_id": 7,
             "subclass_name": "Sword", "inventory_type": "WEAPON", "quality": "RARE", "required_level": 48,
             "sell_price": 2_000, "stackable": 0, "max_count": 1},
        ])
        cls.source = db.upsert_source(conn, "forever:110", "PvP · Alliance", "house", house_id=110, ruleset="pvp",
                                      faction="alliance")["id"]
        cls.horde = db.upsert_source(conn, "forever:111", "PvP · Horde", "house", house_id=111, ruleset="pvp",
                                     faction="horde")["id"]
        cls.blackwater = db.upsert_source(conn, "forever:112", "PvP · Blackwater", "house", house_id=112, ruleset="pvp",
                                          faction="blackwater")["id"]
        v = db.variant_ids(conn, [(TUNIC, str(EAGLE), 0), (TUNIC, str(TIGER), 0), (ROBE, str(EAGLE), 0),
                                  (ROBE, str(TIGER), 0), (CAPE, str(EAGLE), 0), (SILK, "", 0), (LINEN, "", 0),
                                  (BLADE, "", 0), (SABRE, "", 0), (JERKIN, str(EAGLE), 0), (HUNTER, str(EAGLE), 0),
                                  (EDGE, "", 0), (ORE, "", 0)])
        cls.v = {"tunic eagle": v[(TUNIC, str(EAGLE), 0)], "tunic tiger": v[(TUNIC, str(TIGER), 0)],
                 "robe eagle": v[(ROBE, str(EAGLE), 0)], "robe tiger": v[(ROBE, str(TIGER), 0)],
                 "cape": v[(CAPE, str(EAGLE), 0)], "silk": v[(SILK, "", 0)], "linen": v[(LINEN, "", 0)],
                 "blade": v[(BLADE, "", 0)], "sabre": v[(SABRE, "", 0)], "jerkin": v[(JERKIN, str(EAGLE), 0)],
                 "hunter": v[(HUNTER, str(EAGLE), 0)], "edge": v[(EDGE, "", 0)], "ore": v[(ORE, "", 0)]}
        day = T // 86400 * 86400
        with conn:
            conn.executemany("INSERT INTO outcomes VALUES (?, ?, ?, ?, ?, ?, ?, ?)", [
                (cls.source, cls.v["robe eagle"], day, 2, 8, 6, 0, 0), (cls.source, cls.v["robe eagle"], day, 3, 12, 6, 0, 0),
                (cls.source, cls.v["robe tiger"], day, 3, 20, 1, 0, 0),
                (cls.source, cls.v["silk"], day, 3, 50, 40, 0, 0),
                (cls.source, cls.v["silk"], day, 6, 30, 0, 0, 0),  # overpriced ones don't count
                (cls.source, cls.v["sabre"], day, 3, 20, 15, 0, 0),  # rare one-handed swords at 40-49 sell well
                # Blackwater: Silk sells there too, and Horde's own numbers never mix with Alliance's
                (cls.blackwater, cls.v["silk"], day, 3, 10, 6, 0, 0),
                (cls.horde, cls.v["robe tiger"], day, 3, 40, 40, 0, 0),
            ])
            cur = ("INSERT INTO current (source_id, variant_id, item_id, taken_at, min_price, market, quantity, auctions, "
                   "normal, spread, sold7, sold_day, sale_price, proven) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
            conn.executemany(cur, [
                (cls.source, cls.v["tunic eagle"], TUNIC, T, 10_000, 10_000, 1, 1, 20_000, 0.1, 0, 0, None, 1),
                (cls.source, cls.v["tunic tiger"], TUNIC, T, 10_000, 10_000, 1, 1, 20_000, 0.1, 0, 0, None, 1),
                (cls.source, cls.v["robe eagle"], ROBE, T, 21_000, 21_000, 2, 2, 20_000, 0.1, 3, 0.43, 19_000, 1),
                (cls.source, cls.v["cape"], CAPE, T, 15_500, 15_500, 1, 1, 20_000, 0.1, 0, 0, None, 1),
                (cls.source, cls.v["silk"], SILK, T, 100, 150, 400, 40, 200, 0.1, 280, 40, 190, 1),
                (cls.source, cls.v["linen"], LINEN, T, 50, 90, 5, 1, 100, 0.1, 40, 6, 100, 1),
                (cls.source, cls.v["robe tiger"], ROBE, T, 5_000, 5_000, 1, 1, None, None, 0, 0, None, 0),  # no price
                (cls.source, cls.v["blade"], BLADE, T, 30_000, 30_000, 1, 1, 60_000, 0.1, 0, 0, None, 1),
                (cls.source, cls.v["sabre"], SABRE, T, 58_000, 58_000, 1, 1, 55_000, 0.1, 0, 0, None, 1),
                (cls.source, cls.v["edge"], EDGE, T, 65_000, 65_000, 1, 1, 65_000, 0.1, 0, 0, None, 1),
                # Eagle chests go for about 2g; the Hunting Tunic's 9g "regular price" rests on one sale
                (cls.source, cls.v["jerkin"], JERKIN, T, 21_000, 21_000, 1, 1, 21_000, 0.1, 0, 0, None, 1),
                (cls.source, cls.v["hunter"], HUNTER, T, 15_000, 15_000, 1, 1, 90_000, 0.1, 1, 0.14, 90_000, 1),
                # 80 Iron Ore under 1.5s against a 2s price, but only 28 sell a week: a quarter is 7
                (cls.source, cls.v["ore"], ORE, T, 100, 120, 80, 8, 200, 0.1, 28, 4, 200, 1),
                # on Blackwater, Silk goes for 3.8s; on Horde, 9s (Alliance can't sell there)
                (cls.blackwater, cls.v["silk"], SILK, T, 350, 360, 50, 5, 400, 0.1, 28, 4, 380, 1),
                (cls.horde, cls.v["silk"], SILK, T, 900, 900, 50, 5, 900, 0.1, 70, 10, 900, 1),
            ])
            conn.executemany("INSERT INTO ladder VALUES (?, ?, ?, ?, ?)", [
                (cls.source, cls.v["blade"], 30_000, 1, 1),
                (cls.source, cls.v["tunic eagle"], 10_000, 1, 1), (cls.source, cls.v["tunic tiger"], 10_000, 1, 1),
                (cls.source, cls.v["cape"], 15_500, 1, 1),
                (cls.source, cls.v["silk"], 100, 30, 3), (cls.source, cls.v["silk"], 120, 40, 2),
                (cls.source, cls.v["silk"], 170, 100, 5),
                (cls.source, cls.v["linen"], 50, 5, 1),
                (cls.source, cls.v["hunter"], 15_000, 1, 1),
                (cls.source, cls.v["ore"], 100, 30, 3), (cls.source, cls.v["ore"], 150, 50, 5),
            ])

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        cls.tmp.cleanup()

    def plan(self, source=None, **kw):
        """The plan at gentle cut-offs (15% back, 10s a lot), so each rule shows; the defaults have their own test."""
        return buying.plan(self.conn, source or self.source, **{"min_return": 0.15, "min_gain": 1000, **kw})

    def rows(self, **kw):
        return {r["name"]: r for r in self.plan(**kw)["rows"]}

    def test_the_cut_offs_decide_what_makes_the_list(self):
        rows = {r["name"]: r for r in buying.plan(self.conn, self.source)["rows"]}  # the defaults: 30% back, 25s a lot
        easy = self.rows()
        passing = {n for n, r in rows.items() if r["verdict"] == "buy"}
        self.assertEqual(passing, {"Blade of Hanna", "Hunting Tunic of the Eagle", "Gypsy Tunic of the Eagle"})
        silk = rows["Silk Cloth"]  # pays at 15%, but a 30% return lowers what a unit may cost to under its price
        self.assertEqual((easy["Silk Cloth"]["verdict"], silk["verdict"]), ("buy", "margin too thin"))
        self.assertLess(silk["max"], easy["Silk Cloth"]["max"])
        for r in rows.values():
            if r["verdict"] == "buy":
                self.assertGreaterEqual(r["net"], r["price"] * 1.3)
                self.assertGreaterEqual(r["profit"], 2500)
        self.assertEqual(rows["Gypsy Tunic of the Eagle"]["verdict"], "buy")
        # a lot that pays, but only a little
        self.assertEqual(self.rows(min_gain=200_000)["Gypsy Tunic of the Eagle"]["verdict"], "too small")
        rules = buying.plan(self.conn, self.source, min_return=0.5, min_gain=0)["rules"]
        self.assertEqual((rules["min_return"], rules["min_gain"]), (0.5, 0))
        for bad in ({"min_return": -0.1}, {"min_return": 11}, {"min_gain": -1}, {"min_gain": 10 ** 9}):
            with self.assertRaises(ValueError):
                buying.plan(self.conn, self.source, **bad)

    def test_baskets_are_ready_made_lists_fitted_to_a_budget(self):
        plan = self.plan(budget=60_000, slots=4)
        rows = {r["variant_id"]: r for r in plan["rows"]}
        self.assertEqual([b["key"] for b in plan["baskets"]], ["best", "sure", "clicks", "try"])
        self.assertEqual(plan["fitted"], {"budget": 60_000, "slots": 4})
        for b in plan["baskets"]:
            lots = [rows[vid] for vid in b["ids"]]
            self.assertTrue(all(r["verdict"] == "buy" for r in lots))  # nothing that fails the rule
            self.assertEqual((b["cost"], b["profit"], b["slots"]),
                             tuple(sum(r[k] for r in lots) for k in ("cost", "profit", "slots")))
            self.assertLessEqual(b["cost"], 60_000)
            self.assertLessEqual(b["slots"], 4)
        best = next(b for b in plan["baskets"] if b["key"] == "best")
        self.assertEqual(set(best["ids"]), {r["variant_id"] for r in plan["rows"] if r["take"]})  # what the plan itself takes
        sure = next(b for b in plan["baskets"] if b["key"] == "sure")
        self.assertEqual([rows[vid]["name"] for vid in sure["ids"]], ["Silk Cloth"])  # its own record, and real sales
        # with no limits given, a basket has its own
        self.assertEqual(self.plan()["fitted"], {"budget": buying.BASKET_BUDGET, "slots": buying.BASKET_SLOTS})
        # clicks: the biggest profit per lot first; try: small, whatever the budget
        clicks = buying.basket(plan["rows"], "clicks", 10 ** 9, 1)
        self.assertEqual([r["profit"] for r in clicks["rows"]], [max(r["profit"] for r in plan["rows"] if r["verdict"] == "buy")])
        first = buying.basket(plan["rows"], "try", 10 ** 9, 100)
        self.assertLessEqual(first["cost"], 10_000)
        self.assertLessEqual(len(first["rows"]), 5)
        with self.assertRaises(ValueError):
            buying.basket(plan["rows"], "nope")
        # what's worth having at once, for a list remade every hour: a quarter of a week's sales, one of a piece of gear
        self.assertEqual((self.rows()["Iron Ore"]["cap"], self.rows()["Gypsy Tunic of the Eagle"]["cap"]), (7, 1))

    def test_the_automatic_list_is_small_lots_that_sell_often(self):
        quick, rows = buying.quick(self.conn, self.source), self.rows()
        self.assertEqual((quick["key"], quick["name"]), ("auto", "Fast money"))
        names = {r["name"] for r in quick["rows"]}
        self.assertTrue({"Gypsy Tunic of the Eagle", "Blade of Hanna"} <= names, names)
        self.assertNotIn("Gypsy Tunic of the Tiger", names)  # 1 of 20 sold
        for r in quick["rows"]:
            self.assertEqual(r["verdict"], "buy")
            self.assertGreaterEqual(r["chance"], buying.QUICK_SELL)
        # goods: at most half a day's sales, and four stacks, so bags don't fill up with one thing
        market = buying._market(self.conn, self.source, None, buying.QUICK_HOURS, buying.MIN_RETURN)
        goods = [r for r in buying._lots(market, buying.MIN_RETURN, 0, small=True) if not r["gear"]]
        self.assertIn("Silk Cloth", [r["name"] for r in goods])
        for r in goods:
            self.assertLessEqual(r["units"], r["cap"])
            self.assertEqual(r["cap"], max(1, min(round(r["sold_day"] / 2), 4 * r["stack"])))
            self.assertLess(r["cap"], rows[r["name"]]["cap"])
        self.assertEqual((quick["cost"], quick["profit"], quick["slots"]),
                         tuple(sum(r[k] for r in quick["rows"]) for k in ("cost", "profit", "slots")))
        # it counts on 24-hour auctions, as the addon posts them since 3.1: 60% of the vendor price
        tunic = next(r for r in quick["rows"] if r["name"] == "Gypsy Tunic of the Eagle")
        self.assertEqual((tunic["deposit"], rows["Gypsy Tunic of the Eagle"]["deposit"]), (300, 300))

    def test_the_automatic_list_skips_what_the_addon_would_hold_back(self):
        # the tunic is up at 70s, usually listed at 2g: its average is about 1.5g. The next cheapest one decides: at that, or over it
        try:
            self.conn.execute("UPDATE ladder SET price = 7000 WHERE variant_id = ?", (self.v["tunic eagle"],))
            self.conn.execute("UPDATE current SET min_price = 7000 WHERE variant_id = ?", (self.v["tunic eagle"],))
            for next_up, listed in ((None, True), (15_001, True), (15_000, True), (14_999, False)):
                self.conn.execute("DELETE FROM ladder WHERE variant_id = ? AND price > 7000", (self.v["tunic eagle"],))
                if next_up:
                    self.conn.execute("INSERT INTO ladder VALUES (?, ?, ?, 1, 1)", (self.source, self.v["tunic eagle"], next_up))
                    self.conn.execute("UPDATE current SET quantity = 2, auctions = 2 WHERE variant_id = ?", (self.v["tunic eagle"],))
                names = [r["name"] for r in buying.quick(self.conn, self.source)["rows"]]
                self.assertEqual("Gypsy Tunic of the Eagle" in names, listed, next_up)
                # the page's own lists still show it: buying it at half its price is a bargain, it just takes longer to sell
                self.assertEqual(self.rows()["Gypsy Tunic of the Eagle"]["verdict"], "buy")
        finally:
            self.conn.rollback()

    def test_what_the_addon_sells_to_a_vendor_is_worth_what_one_pays(self):
        # from 50% of what it's worth on for gear that hardly sells, from 80% for what stacks
        try:
            for tunic, silk, vendor in ((9_900, 159, False), (10_000, 160, True)):
                self.conn.execute("UPDATE items SET sell_price = ? WHERE id = ?", (tunic, TUNIC))
                self.conn.execute("UPDATE items SET sell_price = ? WHERE id = ?", (silk, SILK))
                rows = self.rows()
                for name, pays in (("Gypsy Tunic of the Eagle", tunic), ("Silk Cloth", silk)):
                    r = rows[name]
                    self.assertEqual(r["capped"] == "vendor", vendor, r)
                    if vendor:
                        self.assertEqual((r["resale"], r["net"]), (pays, pays))
                        self.assertLess(r["max"], pays)  # bought only when that still pays
                    else:
                        self.assertNotEqual(r["net"], pays)  # what the auction house should bring, tries that fail and all
        finally:
            self.conn.rollback()

    @staticmethod
    def found(live, item, suffix, low, rival):
        """What the addon makes of the cheapest one of a thing, going by buying.live (live.Worth in Itemdex.lua): (resale, profit), or None."""
        t = live["items"].get(item, {}).get(suffix)
        if t is None or rival is not None and rival < t[3]:
            return None
        net, usual, chance, _ = t
        sells = usual if rival is None else min(usual, rival - 1)
        net -= 0.95 * (1 - (1 - chance) ** live["tries"]) * (usual - sells)
        return (sells, net - low) if low <= math.floor(min(net / (1 + live["back"]), net - live["gain"])) else None

    def test_what_a_live_look_goes_by(self):
        live = buying.live(self.conn, self.source)
        self.assertEqual((live["back"], live["gain"], live["tries"]), (buying.MIN_RETURN, buying.MIN_GAIN, buying.TRIES))
        net, usual, chance, wait = live["items"][TUNIC][EAGLE]
        quick = {r["name"]: r for r in buying.quick(self.conn, self.source)["rows"]}
        tunic = quick["Gypsy Tunic of the Eagle"]
        self.assertEqual((usual, wait), (tunic["resale"], 15_000))  # usually listed at 2g: what's under 1.5g is in the way
        self.assertAlmostEqual(chance, tunic["chance"], 3)
        self.assertAlmostEqual(net, tunic["net"], delta=1)
        self.assertNotIn(TIGER, live["items"][TUNIC])        # 1 of 20 sold
        self.assertEqual(list(live["items"][BLADE]), [0])    # no suffix
        self.assertNotIn(SILK, live["items"])                # only weapons and armor
        self.assertEqual(live["items"][HUNTER][EAGLE][1], quick["Hunting Tunic of the Eagle"]["resale"])  # not the 9g of its one sale
        # the levels to look through, the highest first, and how far: up to the most that anything there is worth paying for
        self.assertEqual([(p["low"], p["high"]) for p in live["parts"]], [(45, 49), (40, 44), (15, 19), (10, 14)])
        self.assertEqual([p["most"] for p in live["parts"] if p["low"] == 45], [quick["Blade of Hanna"]["max"]])
        self.assertEqual([p["up"] for p in live["parts"] if p["low"] == 15], [4])  # two tunics at 1g, a robe at 50s and the Hunting Tunic
        try:  # from level 60 on it's one part, without an end
            self.conn.execute("UPDATE items SET required_level = 61 WHERE id IN (?, ?, ?)", (BLADE, SABRE, EDGE))
            self.assertEqual({k: buying.live(self.conn, self.source)["parts"][0][k] for k in ("low", "high")}, {"low": 60, "high": None})
        finally:
            self.conn.rollback()
        self.assertEqual(buying.live(self.conn, self.horde)["items"], {})

    def test_a_live_look_finds_what_the_next_list_has(self):
        """Prices change after the snapshot: what the addon finds by the last one's numbers is what the list would be made of now."""
        live, rnd, hits = buying.live(self.conn, self.source), random.Random(39), 0
        things = {"tunic eagle": (TUNIC, EAGLE), "tunic tiger": (TUNIC, TIGER), "robe eagle": (ROBE, EAGLE), "cape": (CAPE, EAGLE), "blade": (BLADE, 0),
                  "sabre": (SABRE, 0), "edge": (EDGE, 0), "jerkin": (JERKIN, EAGLE), "hunter": (HUNTER, EAGLE)}
        for _ in range(60):
            up = {}
            try:
                for name, (item, suffix) in things.items():
                    usual = live["items"].get(item, {}).get(suffix, (0, 20_000))[1]
                    low = round(usual * rnd.uniform(0.2, 0.9))
                    rival = rnd.choice([None, None, low, round(usual * rnd.uniform(0.6, 1.4)), round(usual * rnd.choice([0.75, 0.9, 1])) + rnd.choice([-1, 0, 1])])
                    if rival is not None and rival < low:
                        low, rival = rival, low
                    up[item, suffix] = low, rival
                    n = 1 if rival is None else 2
                    self.conn.execute("DELETE FROM ladder WHERE source_id = ? AND variant_id = ?", (self.source, self.v[name]))
                    self.conn.executemany("INSERT INTO ladder VALUES (?, ?, ?, ?, ?)", [(self.source, self.v[name], low, 2, 2)] if rival == low else [
                        (self.source, self.v[name], p, 1, 1) for p in (low, rival) if p is not None])
                    self.conn.execute("UPDATE current SET min_price = ?, quantity = ?, auctions = ? WHERE source_id = ? AND variant_id = ?",
                                      (low, n, n, self.source, self.v[name]))
                quick = {r["variant_id"]: r for r in buying.quick(self.conn, self.source)["rows"] if r["gear"]}
                for name, key in things.items():
                    got, listed = self.found(live, *key, *up[key]), quick.get(self.v[name])
                    self.assertEqual(got is not None, listed is not None, (name, up[key], got, listed and (listed["max"], listed["resale"])))
                    if got:
                        hits += 1
                        self.assertEqual(got[0], listed["resale"], (name, up[key]))
                        self.assertAlmostEqual(got[1], listed["profit"], delta=2)
            finally:
                self.conn.rollback()
        self.assertGreater(hits, 100)

    def test_a_live_look_knows_what_is_sold_out(self):
        """Nobody has it up at the snapshot, but it sold this week: should one come in, the addon knows what it's worth."""
        try:
            self.conn.execute("UPDATE current SET sold7 = 5, sold_day = 0.7, sale_price = 58000 WHERE variant_id = ?", (self.v["blade"],))
            whole = buying.live(self.conn, self.source)
            self.assertEqual((whole["items"][BLADE][0][1], whole["items"][BLADE][0][3]), (58_000, 55_100))
            self.conn.execute("DELETE FROM current WHERE variant_id IN (?, ?)", (self.v["blade"], self.v["robe eagle"]))
            self.assertNotIn(BLADE, buying.live(self.conn, self.source)["items"])
            self.conn.executemany("INSERT INTO sold_week (source_id, variant_id, item_id, taken_at, sold7, sold_day, sale_price, normal) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", [
                (self.source, self.v["blade"], BLADE, T, 5, 0.7, 58_000, 60_000), (self.source, self.v["robe eagle"], ROBE, T, 3, 0.43, 19_000, 20_000)])
            live = buying.live(self.conn, self.source)
            self.assertEqual(live["items"][BLADE], whole["items"][BLADE])
            self.assertEqual(live["items"][ROBE][EAGLE][:3], whole["items"][ROBE][EAGLE][:3])  # (the levels around the robes aren't worked out for what's listed here)
        finally:
            self.conn.rollback()

    def test_comparing_cut_offs_matches_asking_for_each(self):
        plan = buying.plan(self.conn, self.source, budget=20_000, slots=5, compare=True)
        self.assertEqual(len(plan["cutoffs"]), len(buying.CUTOFFS[0]) * len(buying.CUTOFFS[1]))
        for c in plan["cutoffs"]:
            asked = buying.plan(self.conn, self.source, budget=20_000, slots=5, min_return=c["min_return"],
                                min_gain=c["min_gain"])["rows"]
            took = [r for r in asked if r["take"]]
            self.assertEqual((c["passing"], c["lots"], c["cost"], c["profit"], c["slots"]),
                             (sum(r["verdict"] == "buy" for r in asked), len(took), sum(r["spend"] for r in took),
                              sum(r["gain"] for r in took), sum(r["slots"] for r in took)), c)
        self.assertNotIn("cutoffs", buying.plan(self.conn, self.source))  # only when asked: it takes longer

    def test_expected_net_counts_the_cut_the_deposits_and_the_odds(self):
        # always sells: the price after the cut, and no deposit lost
        self.assertAlmostEqual(buying.expected_net(10_000, 0.05, 1.0, 600, 1_000), 9_500)
        # never sells: three deposits lost, then the vendor's price
        self.assertAlmostEqual(buying.expected_net(10_000, 0.05, 0.0, 600, 1_000), 1_000 - 3 * 600)
        # half the time: sold within 3 tries 7/8 of the time; deposits lost 1/2 + 1/4 + 1/8 of a time
        self.assertAlmostEqual(buying.expected_net(10_000, 0.05, 0.5, 600, 1_000),
                               9_500 * 0.875 - 600 * 0.875 + 1_000 * 0.125)
        self.assertEqual((buying.deposit_rate(24, False), buying.deposit_rate(8, False), buying.deposit_rate(2, True)),
                         (0.60, 0.20, 0.75))
        with self.assertRaises(ValueError):
            buying.deposit_rate(12, False)

    def test_sell_chance_leans_on_similar_gear(self):
        chances = buying.sell_chances(self.conn, self.source, [self.v["tunic eagle"], self.v["tunic tiger"], self.v["silk"],
                                                               self.v["cape"]])
        house = (12 + 1 + 40 + 15) / 110  # every fairly priced auction on Alliance that ended: 68 of 110 sold
        leather = (13 + 10 * house) / 50
        eagle = (12 + 10 * leather) / 30
        self.assertAlmostEqual(chances[self.v["tunic eagle"]]["p"], round(eagle, 4))
        self.assertEqual(chances[self.v["tunic eagle"]]["basis"], "similar")  # none of its own: the Eagle chests'
        self.assertAlmostEqual(chances[self.v["tunic tiger"]]["p"], round((1 + 10 * leather) / 30, 4))
        silk_group = (40 + 10 * ((40 + 10 * house) / 60)) / 60
        self.assertAlmostEqual(chances[self.v["silk"]]["p"], round((40 + 4 * silk_group) / 54, 4))
        self.assertEqual(chances[self.v["silk"]]["basis"], "item")
        # a cloth cloak of the Eagle: nothing similar has ended yet, so the house's rate
        self.assertEqual(chances[self.v["cape"]]["basis"], "category")
        self.assertAlmostEqual(chances[self.v["cape"]]["p"], round(house, 4))
        # suffix gear pools by suffix stats, slot, armor type and level bracket; other items stand alone
        self.assertEqual(buying.demand_key(TUNIC, 4, 2, "CHEST", 15, str(EAGLE))[:5], ("suffix", 4, 2, "INVTYPE_CHEST", EAGLE))
        self.assertEqual(buying.demand_key(TUNIC, 4, 2, "ROBE", 19, str(EAGLE)), buying.demand_key(ROBE, 4, 2, "CHEST", 17, str(EAGLE)))
        self.assertNotEqual(buying.demand_key(TUNIC, 4, 2, "CHEST", 15, str(EAGLE)), buying.demand_key(TUNIC, 4, 2, "CHEST", 25, str(EAGLE)))
        self.assertEqual(buying.demand_key(SILK, 7, 5, None, 0, ""), ("item", SILK))

    def test_verdicts(self):
        rows = self.rows()
        tunic = rows["Gypsy Tunic of the Eagle"]
        # sells 52.6% of the time like the other Eagle chests: 2g after the 5% cut, deposit 60% of 5s
        p = tunic["chance"]
        net = buying.expected_net(20_000, 0.05, p, 300, 500)
        self.assertEqual((tunic["verdict"], tunic["deposit"], tunic["net"], tunic["max"]),
                         ("buy", 300, round(net), int(net // 1.15)))
        self.assertEqual((tunic["units"], tunic["cost"], tunic["profit"], tunic["slots"]), (1, 10_000, round(net - 10_000), 1))
        self.assertEqual((tunic["suffix"], tunic["bracket"], tunic["resale_basis"]), ("of the Eagle", [10, 19], "regular"))
        self.assertEqual((tunic["capped"], tunic["rival"]), (None, None))  # its 2g is in line with similar chests
        # just as cheap, but the Tiger ones hardly ever sell: left out
        self.assertEqual(rows["Gypsy Tunic of the Tiger"]["verdict"], "doesn't sell")
        # a cloth cloak of the Eagle: few sales and nothing similar priced to check its 2g against
        self.assertEqual(rows["Sage's Cloak of the Eagle"]["verdict"], "unproven price")
        # the Hunting Tunic's 9g rests on one sale: no more than 1.5x the similar chests' 2.05g median
        hunter = rows["Hunting Tunic of the Eagle"]
        self.assertEqual((hunter["capped"], hunter["resale"], hunter["verdict"]), ("similar", 30_750, "buy"))
        # Silk: its 1.9s average, but once the 70 under the max are bought, 1.7s ones are left: 1c under
        # them. It takes all 70: a quarter of the 280 sold a week
        silk = rows["Silk Cloth"]
        self.assertEqual((silk["verdict"], silk["resale_basis"], silk["resale"], silk["capped"], silk["rival"]),
                         ("buy", "sales", 169, "rival", 170))
        self.assertEqual((silk["units"], silk["cost"], silk["slots"]), (70, 30 * 100 + 40 * 120, 4))
        # Iron Ore: 30 at 1s under a 2s price, but a quarter of a week's sales is 7, and the 23 left at
        # 1s would sell first: posting under them earns nothing
        ore = rows["Iron Ore"]
        self.assertEqual((ore["verdict"], ore["units"], ore["capped"], ore["rival"], ore["resale"]),
                         ("margin too thin", 0, "rival", 100, 99))
        # 5 Linen at 50c: margin enough, profit too small for the clicks
        self.assertEqual(rows["Linen Cloth"]["verdict"], "too small")
        self.assertIsNone(rows["Linen Cloth"]["rival"])  # all 5 listed are the lot: nothing left to undercut
        # no regular price backed by sales or a market: not even a look
        self.assertNotIn("Scouting Robe of the Tiger", rows)
        # neutral houses' deposits are steep: a 24-hour post at Blackwater costs three times the vendor price
        self.assertEqual(buying.deposit_rate(24, True), 3.0)

    def test_listings_past_the_stored_ladder_still_compete(self):
        # the ladder keeps only the cheapest price levels: when a lot takes all of them but more are
        # listed, the next listing is somewhere from the last stored price up, so that's the rival
        conn, vid = self.conn, self.v["linen"]
        with conn:
            conn.execute("UPDATE current SET quantity = 500 WHERE source_id = ? AND variant_id = ?", (self.source, vid))
        try:
            linen = self.rows()["Linen Cloth"]
            self.assertEqual((linen["rival"], linen["resale"], linen["capped"]), (50, 49, "rival"))
            self.assertEqual(linen["verdict"], "margin too thin")  # 1c under what it costs: nothing to make
        finally:
            with conn:
                conn.execute("UPDATE current SET quantity = 5 WHERE source_id = ? AND variant_id = ?", (self.source, vid))

    def test_a_whole_market_bought_resells_at_most_at_its_dearest_ask(self):
        # 100 Thick Leather listed, all of them: 60 at 1s and 40 at 1.5s, against a 3s average sale. Buying
        # them all to sell at 3s would be a reset; the rule buys the 60 cheap ones and posts under 1.5s
        conn, LEATHER = self.conn, 4304
        items.save_items(conn, [{"id": LEATHER, "name": "Thick Leather", "class_id": 7, "class_name": "Trade Goods",
                                 "subclass_id": 6, "sell_price": 20, "stackable": 1, "max_count": 20}])
        vid = db.variant_ids(conn, [(LEATHER, "", 0)])[(LEATHER, "", 0)]
        with conn:
            conn.execute("INSERT INTO current (source_id, variant_id, item_id, taken_at, min_price, market, quantity, auctions, "
                         "normal, spread, sold7, sold_day, sale_price, proven) VALUES (?, ?, ?, ?, 100, 110, 100, 10, 300, 0.1, "
                         "700, 100, 300, 1)", (self.source, vid, LEATHER, T))
            conn.executemany("INSERT INTO ladder VALUES (?, ?, ?, ?, ?)", [(self.source, vid, 100, 60, 6), (self.source, vid, 150, 40, 4)])
        try:
            leather = self.rows()["Thick Leather"]
            self.assertEqual((leather["units"], leather["cost"], leather["rival"], leather["resale"], leather["capped"]),
                             (60, 6_000, 150, 149, "rival"))
            self.assertEqual(leather["verdict"], "buy")
        finally:
            with conn:
                conn.execute("DELETE FROM current WHERE variant_id = ?", (vid,))
                conn.execute("DELETE FROM ladder WHERE variant_id = ?", (vid,))

    def test_buying_order_fits_the_budget_and_the_bags(self):
        plan = self.plan()
        buy = [r for r in plan["rows"] if r["verdict"] == "buy"]
        self.assertEqual([r["name"] for r in buy],  # by profit
                         ["Blade of Hanna", "Hunting Tunic of the Eagle", "Gypsy Tunic of the Eagle", "Silk Cloth"])
        self.assertEqual([r["take"] for r in buy], [1, 1, 1, 70])
        self.assertEqual([(r["gain"], r["spend"]) for r in buy], [(r["profit"], r["cost"]) for r in buy])
        self.assertEqual(plan["rows"][-1]["verdict"] != "buy", True)
        # 80s: only the Silk (78s) fits. Whole lots only: half the Silk would leave the rest under our price
        rows = self.rows(budget=8_000)
        self.assertEqual([rows[n]["take"] for n in ("Blade of Hanna", "Hunting Tunic of the Eagle", "Gypsy Tunic of the Eagle",
                                                    "Silk Cloth")], [0, 0, 0, 70])
        rows = self.rows(budget=5_000)
        self.assertEqual(rows["Silk Cloth"]["take"], 0)
        # two bag slots: the gear with the most profit for a slot first, then nothing else fits
        rows = self.rows(slots=2)
        self.assertEqual([rows[n]["take"] for n in ("Blade of Hanna", "Hunting Tunic of the Eagle", "Gypsy Tunic of the Eagle",
                                                    "Silk Cloth")], [1, 1, 0, 0])
        # seven: everything, the Silk in four stacks
        rows = self.rows(slots=7)
        self.assertEqual(rows["Silk Cloth"]["take"], 70)
        # shorter auctions risk smaller deposits
        self.assertGreater(self.rows(hours=8)["Gypsy Tunic of the Eagle"]["net"], self.rows()["Gypsy Tunic of the Eagle"]["net"])

    def test_gear_without_a_suffix_leans_on_its_kind(self):
        # blues have no random suffix: the item is just the item, pooled with its kind (rare one-handed
        # swords at levels 40-49), then the category
        self.assertEqual(buying.demand_key(BLADE, 2, 7, "WEAPON", 45, "", "RARE"), ("kind", 2, 7, "INVTYPE_WEAPON", "RARE", 4))
        self.assertNotEqual(buying.demand_key(BLADE, 2, 7, "WEAPON", 45, "", "RARE"),
                            buying.demand_key(BLADE, 2, 7, "WEAPON", 45, "", "UNCOMMON"))
        blade = self.rows()["Blade of Hanna"]
        self.assertEqual((blade["kind"], blade["gear"], blade["suffix"], blade["bracket"], blade["chance_basis"]),
                         ("kind", True, None, [40, 49], "similar"))
        self.assertEqual((blade["group_ended"], blade["group_sold"]), (20, 15))
        # 3g against a 6g regular price, in line with the other blue swords' (5.5g to 6.5g), and its kind sells
        self.assertEqual((blade["verdict"], blade["capped"]), ("buy", None))

    def test_blackwater_is_for_arbitrage_and_the_factions_stay_apart(self):
        # Silk bought on Alliance, resold on Blackwater: Blackwater's price, sales, cut and deposits
        plan = buying.plan(self.conn, self.source, sell_source=self.blackwater, hours=2)
        self.assertEqual((plan["sell_name"], plan["cut"], plan["deposit_rate"]), ("PvP · Blackwater", 0.15, 0.75))
        silk = next(r for r in plan["rows"] if r["name"] == "Silk Cloth")
        # its 3.8s average there, but 3.5s ones are listed there now: 1c under them
        self.assertEqual((silk["resale"], silk["capped"], silk["resale_basis"], silk["there_low"], silk["deposit"]),
                         (349, "rival", "sales", 350, 112))
        self.assertEqual(silk["units"], 7)  # a quarter of the 28 Blackwater sells in a week
        # Blackwater's own sell chance: 6 of 10 there, pulled toward its (only) category's, not Alliance's 40 of 50
        self.assertLess(silk["chance"], 0.65)
        # a 24-hour auction at Blackwater risks 3 times the vendor price: 4.5s a try on 1.5s Silk
        silk24 = next(r for r in buying.plan(self.conn, self.source, sell_source=self.blackwater)["rows"]
                      if r["name"] == "Silk Cloth")
        self.assertEqual(silk24["deposit"], 450)
        self.assertLess(silk24["net"], silk["net"])
        # Alliance and Horde can't trade: Horde's 9s Silk is no use to an Alliance character
        with self.assertRaises(ValueError):
            buying.plan(self.conn, self.source, sell_source=self.horde)
        # and Horde's demand never leaks into Alliance's: the Tiger robes sold 40 of 40 there
        self.assertEqual(self.rows()["Gypsy Tunic of the Tiger"]["verdict"], "doesn't sell")
        # back the other way: buy on Blackwater, sell at home
        back = buying.plan(self.conn, self.blackwater, sell_source=self.source)
        self.assertEqual((back["sell_name"], back["cut"]), ("PvP · Alliance", 0.05))

    def test_suffix_demand(self):
        grid = buying.suffix_demand(self.conn, self.source)
        self.assertEqual([k["key"] for k in grid["kinds"]][:4], ["cloth", "leather", "mail", "plate"])
        rows = {r["suffix"]: r for r in grid["rows"]}
        eagle = rows["of the Eagle"]
        self.assertEqual((eagle["cells"]["leather"]["ended"], eagle["cells"]["leather"]["sold"],
                          eagle["cells"]["leather"]["share"], eagle["cells"]["leather"]["items"]), (20, 12, 0.6, 4))
        self.assertEqual(eagle["cells"]["cloak"]["ended"], 0)  # listed, nothing ended yet
        self.assertIsNone(eagle["cells"]["cloak"]["share"])
        self.assertEqual(rows["of the Tiger"]["cells"]["leather"]["share"], 0.05)
        self.assertEqual(grid["rows"][0]["suffix"], "of the Eagle")  # the most sold a day first
        # gear without a suffix comes after the suffixes, by quality
        self.assertEqual([(r["suffix"], r["group"]) for r in grid["rows"]][-1], ("Rare (blue)", "quality"))
        self.assertEqual((rows["Rare (blue)"]["cells"]["one-hand"]["ended"], rows["Rare (blue)"]["cells"]["one-hand"]["items"]),
                         (20, 3))
        self.assertEqual(buying.gear_kind(2, 1, "TWOHWEAPON"), "two-hand")
        self.assertEqual(buying.gear_kind(2, 19, "RANGEDRIGHT"), "ranged")
        self.assertEqual(buying.gear_kind(4, 0, "FINGER"), "jewelry")
        self.assertIsNone(buying.gear_kind(7, 5, None))

    def test_api(self):
        api = web.Api(self.settings)
        server = ThreadingHTTPServer(("127.0.0.1", 0), web.make_handler(api))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        base = f"http://127.0.0.1:{server.server_address[1]}/api/"
        try:
            with urllib.request.urlopen(f"{base}buy?source={self.source}&budget=0.5&hours=8", timeout=10) as r:
                data = json.loads(r.read())
            self.assertEqual((data["budget"], data["hours"], data["deposit_rate"]), (5_000, 8, 0.2))
            tunic = next(r for r in data["rows"] if r["name"] == "Gypsy Tunic of the Eagle")
            self.assertEqual(tunic["slot"], "Chest")
            with urllib.request.urlopen(f"{base}lab/demand?source={self.source}", timeout=10) as r:
                self.assertEqual(json.loads(r.read())["rows"][0]["suffix"], "of the Eagle")
            with urllib.request.urlopen(f"{base}buy?source={self.source}&sell={self.blackwater}", timeout=10) as r:
                self.assertEqual(json.loads(r.read())["sell_name"], "PvP · Blackwater")
            # Itemdex Sync: which snapshot is newest, then the addon's file with a basket made from it
            with urllib.request.urlopen(f"{base}addon/info", timeout=10) as r:
                info = json.loads(r.read())
            self.assertEqual([h["name"] for h in info["houses"]], ["PvP · Alliance", "PvP · Horde", "PvP · Blackwater"])
            self.assertEqual([b["key"] for b in info["baskets"]], ["auto", "best", "sure", "clicks", "try"])
            self.assertRegex(info["addon"], r"^\d+\.\d+\.\d+$")
            self.assertRegex(info["sync"], r"^\d+\.\d+\.\d+$")
            ask = f"{base}addon/sync?source={self.source}&budget=20&slots=10&back=15&gain=10"
            with urllib.request.urlopen(f"{ask}&basket=best", timeout=10) as r:
                said, text = json.loads(r.headers["X-Itemdex-Sync"]), r.read().decode("utf-8")
            wanted = buying.basket(self.plan(budget=200_000, slots=10)["rows"], "best", 200_000, 10)
            self.assertEqual((said["house"], said["basket"], said["budget"]), ("PvP · Alliance", "Most profit", 200_000))
            self.assertEqual((said["lots"], said["cost"], said["profit"]), (len(wanted["rows"]), wanted["cost"], wanted["profit"]))
            for line in (" budget = 200000,", " sync = true,", " daily = true,", ' basket = "Most profit",', ' pick = "best",'):
                self.assertIn(line, text)
            self.assertNotIn(" list = ", text)
            shopping = text.split("\n shopping = {\n")[1].split("\n },")[0]  # the picked list, which older addons read
            self.assertEqual(shopping.count("hold = "), said["lots"])
            for kind in buying.BASKETS:  # every list, for the game to switch between
                got = buying.basket(self.plan(budget=200_000, slots=10)["rows"], kind["key"], 200_000, 10)
                head = (f'  {{ key = "{kind["key"]}", name = "{kind["name"]}", text = "{kind["text"]}", '
                        f'budget = {10_000 if kind["key"] == "try" else 200_000}, daily = true, shopping = {{')
                self.assertIn(head, text)
                block = text.split(head)[1].split("\n  } },")[0]
                self.assertEqual(block.count("max = "), len(got["rows"]), kind["key"])
            # the automatic list: no budget (the game knows your gold), and nothing else to choose from
            quick = buying.quick(self.conn, self.source)
            with urllib.request.urlopen(f"{base}addon/sync?source={self.source}&basket=auto", timeout=10) as r:
                said, text = json.loads(r.headers["X-Itemdex-Sync"]), r.read().decode("utf-8")
            self.assertEqual((said["basket"], said["lots"], said["budget"], said["cost"], said["profit"]),
                             ("Fast money", len(quick["rows"]), 0, quick["cost"], quick["profit"]))
            for line in (" budget = 0,", ' pick = "auto",', '  { key = "auto", name = "Fast money", ', "budget = 0, auto = true, shopping = {"):
                self.assertIn(line, text)
            self.assertNotIn("daily", text)
            self.assertNotIn('key = "best"', text)
            # what a live look goes by, for addon 3.9 on
            net, usual, chance, wait = buying.live(self.conn, self.source)["items"][TUNIC][EAGLE]
            self.assertIn(f"   [{TUNIC}] = {{ [{EAGLE}] = {{ {net}, {usual}, {chance:g}, {wait} }} }},", text)
            self.assertRegex(text, r" live = \{ back = 0\.3, gain = 2500, tries = 3,\n  parts = \{ \{ low = 45, high = 49, most = \d+, up = 1 \}, ")
            with urllib.request.urlopen(f"{ask}&basket=best", timeout=10) as r:  # (you can switch to the automatic list in the game)
                self.assertTrue(" live = {" in r.read().decode("utf-8"))
            self.assertEqual(list(api.looks), [self.source])  # worked out once a snapshot
            kept = api.looks[self.source]
            with urllib.request.urlopen(f"{base}addon/sync?source={self.source}&basket=auto", timeout=10):
                self.assertIs(api.looks[self.source], kept)
            with self.conn:
                self.conn.execute("UPDATE current SET taken_at = taken_at + 3600 WHERE source_id = ?", (self.source,))
            with urllib.request.urlopen(f"{base}addon/sync?source={self.source}&basket=auto", timeout=10):
                self.assertIsNot(api.looks[self.source], kept)
            # Itemdex Sync 1.0 as it came asks for the old default: it gets the automatic list; 1.1 says so (v)
            untouched = f"{base}addon/sync?source={self.source}&basket=best&budget=10&slots=20"
            for ask_, pick in ((untouched, "auto"), (untouched + "&v=2", "best"), (untouched.replace("=20", "=30"), "best")):
                with urllib.request.urlopen(ask_, timeout=10) as r:
                    self.assertIn(f' pick = "{pick}",', r.read().decode("utf-8"))
            top = quick["rows"][0]
            self.assertIn(f"hold = {top['cap']}, gain = {top['profit']}, sells = {top['resale']}, "
                          f"usual = {top['ways']['usual']['price']}, chance = {top['chance']:.2f} }},", text)
            with urllib.request.urlopen(f"{base}quick?source={self.source}", timeout=10) as r:  # the Addon page's preview
                shown = json.loads(r.read())
            self.assertEqual([r["name"] for r in shown["rows"]], [r["name"] for r in quick["rows"]])
            self.assertEqual(next(r["slot"] for r in shown["rows"] if r["name"] == "Gypsy Tunic of the Eagle"), "Chest")
            self.assertIn('name = "Gypsy Tunic of the Eagle", base = "Gypsy Tunic", ', text)
            with urllib.request.urlopen(f"{ask}&basket=try", timeout=10) as r:
                self.assertEqual(json.loads(r.headers["X-Itemdex-Sync"])["budget"], 10_000)  # First try stays small
            with urllib.request.urlopen(f"{base}addon/sync?source={self.source}", timeout=10) as r:  # only selling
                said, text = json.loads(r.headers["X-Itemdex-Sync"]), r.read().decode("utf-8")
            self.assertEqual((said["basket"], said["lots"], said["cost"]), (None, 0, None))
            self.assertIn(" shopping = {\n },", text)
            self.assertNotIn("\n daily = true,", text)  # nothing picked; the lists are there to pick in the game
            self.assertIn(' pick = "none",', text)
            self.assertIn('  { key = "best", ', text)
            for bad, code in (("basket=nope", 400), ("basket=best&hours=5", 400), ("basket=best&budget=-1", 400),
                              ("basket=best&back=5000", 400), ("basket=best&slots=x", 400), ("source=99&basket=best", 404)):
                with self.assertRaises(urllib.error.HTTPError) as caught:
                    urllib.request.urlopen(f"{base}addon/sync?{bad if 'source' in bad else f'source={self.source}&{bad}'}", timeout=10)
                self.assertEqual(caught.exception.code, code, bad)
            for bad in ("hours=12", "budget=-1", f"sell={self.horde}", "sell=999"):
                with self.assertRaises(urllib.error.HTTPError) as caught:
                    urllib.request.urlopen(f"{base}buy?source={self.source}&{bad}", timeout=10)
                self.assertEqual(caught.exception.code, 400)
        finally:
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    unittest.main()
