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

    def test_sales_and_history(self):
        # each hour's auctions have new ids, so each one gone looks bought, unless it had under 2 hours
        # left and may have run out: the 20 at 700 (long) count, the 5 at 750 (medium) don't
        herb = self.browse(q="Peacebloom")["results"][0]
        self.assertEqual((herb["seen"], herb["sold7"], herb["sold_day"], herb["sale_price"]), (6, 100, 480, 700))
        self.assertEqual(self.names(sort="sold", dir="desc")[0], "Peacebloom")
        helm = self.api.handle("deals", {"source": str(self.sid)})["deals"][0]
        self.assertEqual((helm["name"], helm["seen"], helm["sold7"], helm["sale_price"]), ("Shiny Helm", 6, 5, 600_000))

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
        self.assertEqual([c["name"] for c in f["classes"]], ["Weapons", "Armor", "Trade Goods", "Not in item data yet"])
        self.assertEqual(tree["Weapons"], (2, ["Two-Handed Axes", "Guns"]))  # the game's order, not A to Z
        self.assertEqual([s["name"] for s in f["slots"]], ["Head", "Two-Hand", "Ranged"])
        self.assertEqual((f["counts"]["deals"], f["counts"]["below_vendor"], f["counts"]["items"]), (1, 1, 5))
        self.assertEqual(f["ah_cut"], 0.05)

    def test_filters_list_categories_like_the_game(self):
        self.assertEqual([c["name"] for c in self.api.handle("classes", {})], ["Weapons", "Armor", "Trade Goods"])
        helm = self.api.handle("deals", {"source": str(self.sid)})["deals"][0]
        self.assertEqual((helm["name"], helm["class_id"]), ("Shiny Helm", 4))  # the Addon page sorts by it

    def test_bad_input(self):
        for q in ({"slot": "NOPE"}, {"quality": "SHINY"}, {"sort": "random"}, {"lmin": "ten"}):
            with self.assertRaises(BadRequest):
                self.api.handle("ah", q)
        with self.assertRaises(BadRequest):
            self.api.handle("ah/auctions", {"sort": "qty"})  # one auction has no "available" to sort by

    # --- every auction on its own row, as in the game ---

    def auctions(self, **q):
        return self.api.handle("ah/auctions", {k: str(v) for k, v in q.items()})

    def auction_names(self, **q):
        return [r["name"] for r in self.auctions(**q)["results"]]

    def test_every_auction_cheapest_first_within_an_item(self):
        rows = self.auctions()["results"]
        self.assertEqual([(r["name"], r["unit_price"]) for r in rows], [
            ("Big Axe", 1_000_000), ("Big Axe", None), ("Boomstick", 40_000), ("Peacebloom", 700), ("Peacebloom", 750),
            ("Shiny Helm", 10_000), ("Shiny Helm", 600_000), ("Item #999", 5_000_000)])
        self.assertEqual((rows[0]["bid_each"], rows[0]["time_left_label"]), (800_000, "Long"))
        self.assertEqual((rows[1]["bid_each"], rows[1]["time_left_label"]), (500_000, "Short"))  # bid only
        self.assertEqual((rows[3]["quantity"], rows[3]["bid_each"]), (20, None))  # a commodity has no bid
        page = self.auctions(per=3, page=3)
        self.assertEqual((page["total"], len(page["results"])), (8, 2))
        # 8 auctions of 5 items, as the category counts go: whichever way they're sorted
        self.assertEqual((page["items"], self.auctions(sort="price")["items"]), (5, 5))
        # pages are cut from items, so a page can start or end partway through one item's auctions
        everything = [r["auction_id"] for r in rows]
        for sort in ("name", "quality", "price"):
            full = [r["auction_id"] for r in self.auctions(sort=sort)["results"]]
            for per in (1, 3, 4, 5):
                paged = [r["auction_id"] for page in range(1, 9)
                         for r in self.auctions(sort=sort, per=per, page=page)["results"]]
                self.assertEqual(paged, full, (sort, per))
        self.assertEqual(sorted(everything), sorted(full))
        self.assertEqual([(r["name"], r["unit_price"]) for r in self.auctions(pmin=10_000, pmax=50_000)["results"]],
                         [("Boomstick", 40_000), ("Shiny Helm", 10_000)])

    def test_name_search_stays_in_the_category(self):
        self.assertEqual(self.auction_names(q="o", **{"class": 2}), ["Boomstick"])  # Peacebloom isn't a weapon
        self.assertEqual(self.auction_names(q="peace"), ["Peacebloom", "Peacebloom"])
        self.assertEqual(self.auction_names(q="PEACEBLOOM", exact=1), ["Peacebloom", "Peacebloom"])
        self.assertEqual(self.auction_names(q="peace", exact=1), [])
        self.assertEqual(self.names(q="big axe", exact=1), ["Big Axe"])  # the one-row-per-item view too
        self.assertEqual(self.names(q="big", exact=1), [])

    def test_auction_deals_are_the_cheap_auctions_only(self):
        deals = self.auctions(deals=1)["results"]
        self.assertEqual([(r["name"], r["unit_price"], r["deal"], r["below_vendor"]) for r in deals],
                         [("Shiny Helm", 10_000, "history", True)])
        self.assertEqual([r["deal"] for r in self.auctions(q="Shiny Helm")["results"]], ["history", None])
        self.assertEqual(self.auction_names(vendor=1), ["Shiny Helm"])

    def test_auction_sorting(self):
        prices = [r["unit_price"] for r in self.auctions(sort="price")["results"]]
        self.assertEqual(prices, [700, 750, 10_000, 40_000, 600_000, 1_000_000, 5_000_000, None])
        times = [r["time_left"] for r in self.auctions(sort="time")["results"]]
        self.assertEqual((times[0], times[-1]), ("SHORT", "VERY_LONG"))
        self.assertEqual(self.auction_names(sort="quality", dir="desc")[:2], ["Big Axe", "Big Axe"])  # epic first
        self.assertEqual(self.auction_names(sort="level", dir="desc")[-1], "Item #999")  # unknown level last


def armor(item_id, name, subclass_id, subclass_name, inventory_type):
    return {"id": item_id, "name": name, "quality": "UNCOMMON", "class_id": 4, "class_name": "Armor",
            "subclass_id": subclass_id, "subclass_name": subclass_name, "inventory_type": inventory_type,
            "item_level": 30, "required_level": 25, "sell_price": 100}


ARMOR = [
    armor(11, "Gold Ring", 0, "Miscellaneous", "FINGER"),
    armor(12, "Jade Necklace", 0, "Miscellaneous", "NECK"),
    armor(13, "Wool Cloak", 1, "Cloth", "CLOAK"),  # cloth armor in Blizzard's data, Miscellaneous in game
    armor(14, "Silk Robe", 1, "Cloth", "ROBE"),
    armor(15, "Wool Hat", 1, "Cloth", "HEAD"),
    armor(16, "Tower Shield", 6, "Shield", "SHIELD"),
]


class ArmorCategoryTest(unittest.TestCase):
    """Armor's category tree goes down to slots, like the in-game auction house. The game files
    cloaks and shields under Miscellaneous."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        settings = Settings(db_path=Path(cls.tmp.name) / "armor.db")
        conn = db.connect(settings.db_path)
        items.save_items(conn, ARMOR)
        sid = db.upsert_source(conn, "forever:111", "Normal · Alliance", "house", house_id=111,
                               ruleset="normal", faction="alliance")["id"]
        collect.ingest(conn, sid, [{"id": n, "item": {"id": it["id"]}, "buyout": 10_000, "quantity": 1,
                                    "time_left": "LONG"} for n, it in enumerate(ARMOR, 1)], 1_700_000_000, settings)
        conn.close()
        cls.api = Api(settings)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def names(self, **q):
        return sorted(r["name"] for r in self.api.handle("ah/auctions", {k: str(v) for k, v in q.items()})["results"])

    def test_slots_under_armor_with_cloaks_in_miscellaneous(self):
        facets = self.api.handle("ah/facets", {})
        armor_node = next(c for c in facets["classes"] if c["name"] == "Armor")
        subclasses = {s["name"]: (s["id"], s["n"], [x["name"] for x in s["slots"]]) for s in armor_node["subclasses"]}
        self.assertEqual(subclasses["Miscellaneous"], (0, 4, ["Neck", "Cloak", "Ring", "Shield"]))
        self.assertEqual(subclasses["Cloth"], (1, 2, ["Head", "Chest"]))  # a robe is a chest piece
        self.assertEqual(list(subclasses), ["Cloth", "Miscellaneous"])  # the game's order

    def test_filters_follow_the_tree(self):
        self.assertEqual(self.names(**{"class": 4, "subclass": 0}),
                         ["Gold Ring", "Jade Necklace", "Tower Shield", "Wool Cloak"])
        self.assertEqual(self.names(**{"class": 4, "subclass": 0, "slot": "CLOAK"}), ["Wool Cloak"])
        self.assertEqual(self.names(**{"class": 4, "subclass": 0, "slot": "SHIELD"}), ["Tower Shield"])
        self.assertEqual(self.names(**{"class": 4, "subclass": 1}), ["Silk Robe", "Wool Hat"])
        self.assertEqual(self.names(**{"class": 4, "subclass": 1, "slot": "CHEST"}), ["Silk Robe"])
        grouped = self.api.handle("ah", {"class": "4", "subclass": "0", "view": "items"})["results"]
        self.assertEqual(sorted(r["name"] for r in grouped), ["Gold Ring", "Jade Necklace", "Tower Shield", "Wool Cloak"])


def item(item_id, name, class_id, class_name, subclass_id=0, subclass_name="", inventory_type="NON_EQUIP"):
    return {"id": item_id, "name": name, "quality": "COMMON", "class_id": class_id, "class_name": class_name,
            "subclass_id": subclass_id, "subclass_name": subclass_name, "inventory_type": inventory_type,
            "item_level": 20, "required_level": 15, "sell_price": 10}


EVERY_CLASS = [  # one item in each of Forever's item classes, in A-to-Z order of Blizzard's names
    item(31, "Hand Axe", 2, "Weapon", 0, "Axe", "WEAPON"),  # Blizzard calls both of these "Axe"
    item(32, "Great Axe", 2, "Weapon", 1, "Axe", "TWOHWEAPON"),
    item(33, "Dirk", 2, "Weapon", 15, "Dagger", "WEAPON"),
    item(34, "Short Sword", 2, "Weapon", 7, "Sword", "WEAPON"),
    item(35, "Linen Shirt", 4, "Armor", 1, "Cloth", "BODY"),
    item(36, "Minor Healing Potion", 0, "Consumable", 1, "Potions"),
    item(37, "Small Pouch", 1, "Container", 0, "Bag", "BAG"),
    item(38, "Skeleton Key", 13, "Key", 0, "Key"),
    item(39, "Rat Tail", 15, "Miscellaneous", 0, "Junk"),
    item(40, "Rough Arrow", 6, "Projectile", 2, "Arrow", "AMMO"),
    item(41, "Head of Onyxia", 12, "Quest", 0, "Quest"),
    item(42, "Light Quiver", 11, "Quiver", 2, "Quiver", "BAG"),
    item(43, "Symbol of Kings", 5, "Reagent", 0, "Reagent"),
    item(44, "Recipe: Elixir of Fortitude", 9, "Recipe", 6, "Alchemy"),
    item(45, "Copper Bar", 7, "Trade Goods", 7, "Metal & Stone"),
    item(46, "Book of Wisdom", 9, "Recipe", 0, "Book"),
]


class CategoryOrderTest(unittest.TestCase):
    """Categories come as WoW: Forever's auction house lists them, with the game's names."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        settings = Settings(db_path=Path(cls.tmp.name) / "order.db")
        conn = db.connect(settings.db_path)
        items.save_items(conn, EVERY_CLASS)
        sid = db.upsert_source(conn, "forever:111", "Normal · Alliance", "house", house_id=111,
                               ruleset="normal", faction="alliance")["id"]
        listed = [it["id"] for it in EVERY_CLASS] + [999]  # 999: details not fetched yet
        collect.ingest(conn, sid, [{"id": n, "item": {"id": i}, "buyout": 10_000, "quantity": 1, "time_left": "LONG"}
                                   for n, i in enumerate(listed, 1)], 1_700_000_000, settings)
        conn.close()
        cls.api = Api(settings)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_top_level_order(self):
        classes = self.api.handle("ah/facets", {})["classes"]
        self.assertEqual([c["name"] for c in classes], [
            "Weapons", "Armor", "Containers", "Consumables", "Trade Goods", "Projectile", "Recipes", "Quest Items",
            "Miscellaneous", "Reagents", "Keys", "Not in item data yet"])  # the last three have no category in game
        self.assertEqual([c["name"] for c in self.api.handle("classes", {})],
                         [c["name"] for c in classes[:-1]])

    def subclasses(self, name):
        node = next(c for c in self.api.handle("ah/facets", {})["classes"] if c["name"] == name)
        return [(s["id"], s["name"]) for s in node["subclasses"]]

    def names(self, endpoint="ah/auctions", key="results", **q):
        return sorted(r["name"] for r in self.api.handle(endpoint, {k: str(v) for k, v in q.items()})[key])

    def test_weapons_one_handed_first_and_told_apart(self):
        self.assertEqual(self.subclasses("Weapons"),
                         [(0, "One-Handed Axes"), (7, "One-Handed Swords"), (15, "Daggers"), (1, "Two-Handed Axes")])

    def test_quivers_are_containers(self):
        self.assertEqual(self.subclasses("Containers"), [(0, "Bag"), (102, "Quiver")])
        self.assertEqual(self.names(**{"class": 1}), ["Light Quiver", "Small Pouch"])
        self.assertEqual(self.names(**{"class": 1, "subclass": 102}), ["Light Quiver"])
        self.assertEqual(self.names(**{"class": 1, "subclass": 0}), ["Small Pouch"])
        self.assertEqual(self.names("items", "items", **{"class": 1}), ["Light Quiver", "Small Pouch"])  # Itemdex

    def test_books_last_in_recipes(self):
        self.assertEqual(self.subclasses("Recipes"), [(6, "Alchemy"), (0, "Book")])


if __name__ == "__main__":
    unittest.main()
