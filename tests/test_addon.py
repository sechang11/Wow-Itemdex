"""The in-game addon's data file (addon.py) and the website's routes for it."""
import io
import json
import math
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
import zipfile
from http.server import ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import addon, analyze, collect, db, items, longterm, web  # noqa: E402
from itemdex.config import Settings  # noqa: E402

NOW = 1_800_000_000


class LuaTests(unittest.TestCase):
    def test_strings(self):
        self.assertEqual(addon.lua_string('Abjurer\'s "Cloak"\n\\'), '"Abjurer\'s \\"Cloak\\"\\n\\\\"')
        self.assertEqual(addon.lua_string("a\tb"), '"a\\009b"')
        self.assertEqual(addon.lua_string("Normal · Alliance"), '"Normal · Alliance"')

    def test_keys(self):
        self.assertEqual(addon.price_key(50, "12727"), "50:12727")
        self.assertEqual(addon.price_key(50, "5250:12727"), "50:12727")  # only the suffix counts
        self.assertEqual(addon.price_key(2589, ""), "2589")


class DataFileTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.settings = Settings(db_path=Path(cls.tmp.name) / "a.db", min_samples=3)
        conn = db.connect(cls.settings.db_path)
        items.save_items(conn, [
            {"id": 50, "name": "Abjurer's Cloak", "quality": "UNCOMMON", "class_id": 4, "class_name": "Armor",
             "inventory_type": "CLOAK", "item_level": 40, "required_level": 35, "sell_price": 900},
            {"id": 2589, "name": "Linen Cloth", "quality": "COMMON", "class_id": 7, "class_name": "Trade Goods",
             "inventory_type": "NON_EQUIP", "item_level": 5, "required_level": 0, "sell_price": 13},
        ])
        cls.source = db.upsert_source(conn, "forever:111", "Normal · Alliance", "house", house_id=111,
                                      ruleset="normal", faction="alliance")["id"]
        for hour in range(5):  # enough snapshots for regular prices
            auctions = [{"id": hour * 10 + 1, "item": {"id": 50, "bonus_lists": [12727]}, "buyout": 40_000,
                         "quantity": 1, "time_left": "LONG"},
                        {"id": hour * 10 + 2, "item": {"id": 2589}, "unit_price": 30, "quantity": 20, "time_left": "LONG"}]
            if hour == 4:  # now: a cheap Tiger cloak
                auctions.append({"id": 99, "item": {"id": 50, "bonus_lists": [12727]}, "buyout": 9_000, "quantity": 1,
                                 "time_left": "SHORT"})
            collect.ingest(conn, cls.source, auctions, NOW + hour * 3600, cls.settings)
        # a variant that's only known from its long-term average
        vid = db.variant_ids(conn, [(50, "12751", 0)])[(50, "12751", 0)]
        with conn:
            conn.execute(longterm.UPSERT, (cls.source, vid, 52_000, math.log(52_000), 1.0, 30, NOW // 86400 * 86400))
        cls.tiger = conn.execute("SELECT id FROM variants WHERE item_id = 50 AND bonus_key = '12727'").fetchone()[0]
        cls.conn = conn
        cls.api = web.Api(cls.settings)

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        cls.tmp.cleanup()

    def test_prices_and_shopping_list(self):
        text = addon.data_file(self.conn, self.source, [{"variant_id": self.tiger, "max": 30_000, "units": 1}],
                               500_000, now=NOW)
        self.assertIn('house = "Normal · Alliance",', text)
        self.assertIn(f"generated = {NOW},", text)
        self.assertIn("budget = 500000,", text)
        self.assertIn('[12727] = "of the Tiger",', text)
        self.assertIn('{ key = "50:12727", item = 50, suffix = 12727, name = "Abjurer\'s Cloak of the Tiger", '
                      'base = "Abjurer\'s Cloak", max = 30000, units = 1 },', text)
        self.assertIn('["50:12727"] = 40000,', text)   # the regular price
        self.assertIn('["2589"] = 30,', text)
        self.assertIn('["50:12751"] = 52000,', text)   # long-term average when there's no regular price
        self.assertTrue(text.rstrip().endswith("}"))

    def test_bad_lists(self):
        with self.assertRaises(ValueError):
            addon.data_file(self.conn, self.source, [{"variant_id": self.tiger, "max": 0}], 0)
        with self.assertRaises(ValueError):
            addon.data_file(self.conn, self.source, [{"max": 100}], 0)
        with self.assertRaises(LookupError):
            addon.data_file(self.conn, 999, [], 0)
        text = addon.data_file(self.conn, self.source, [{"variant_id": 123456, "max": 5}], 0)  # gone since: skipped
        self.assertIn(" shopping = {\n },", text)

    def test_deals_carry_what_the_list_needs(self):
        deals, _ = analyze.find_deals(self.conn, self.settings, source_id=self.source, sort="profit")
        cloak = next(d for d in deals if d["variant_id"] == self.tiger)
        self.assertEqual((cloak["deal_qty"], cloak["deal_cost"]), (1, 9_000))
        self.assertEqual(cloak["name"], "Abjurer's Cloak of the Tiger")

    def test_website_routes(self):
        server = ThreadingHTTPServer(("127.0.0.1", 0), web.make_handler(self.api))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        base = f"http://127.0.0.1:{server.server_address[1]}"

        def post(body, raw=None):
            data = raw if raw is not None else json.dumps(body).encode()
            req = urllib.request.Request(base + "/api/addon/data", data=data, method="POST",
                                         headers={"Content-Type": "application/json"})
            try:
                with urllib.request.urlopen(req, timeout=10) as r:
                    return r.status, r.headers.get("Content-Disposition"), r.read().decode()
            except urllib.error.HTTPError as e:
                return e.code, None, e.read().decode()

        try:
            code, disposition, text = post({"source": self.source, "budget": 100_000,
                                            "items": [{"variant_id": self.tiger, "max": 30_000, "units": 1}]})
            self.assertEqual((code, disposition), (200, 'attachment; filename="Data.lua"'))
            self.assertIn("ItemdexData = {", text)
            self.assertEqual(post({}, raw=b"not json")[0], 400)
            self.assertEqual(post({"source": 999})[0], 404)
            self.assertEqual(post({"source": self.source, "items": "nope"})[0], 400)
            with urllib.request.urlopen(base + "/downloads/Itemdex.zip", timeout=10) as r:
                names = zipfile.ZipFile(io.BytesIO(r.read())).namelist()
            self.assertEqual(sorted(names), ["Itemdex/Data.lua", "Itemdex/Itemdex.lua", "Itemdex/Itemdex.toc"])
        finally:
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    unittest.main()
