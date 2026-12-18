"""End-to-end tests of the collector against a local fake of Blizzard's API.

They check the plumbing that can't be tested without real credentials: the OAuth token
request, bearer auth, gzip, Last-Modified / If-Modified-Since (304), item/media fetching,
404 handling, and the two API shapes:
  * WoW: Forever: rulesets, a house index that needs its trailing slash, per-house item and
    commodity endpoints, empty houses, and items only found in the Classic Era namespace.
  * Retail: region commodities, connected realms looked up by name, bulk search crawls.
"""
import base64
import gzip
import json
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import collect, db, items, web  # noqa: E402
from itemdex.api import BlizzardAPI, RateLimiter  # noqa: E402
from itemdex.config import Settings  # noqa: E402

LAST_MODIFIED = "Tue, 15 Dec 2026 14:05:00 GMT"
ITEMS = {  # id: (name, quality, class id, class name, namespaces that know it)
    2589: ("Linen Cloth", "COMMON", 7, "Tradeskill", {"static-us", "static-forever-us"}),
    12784: ("Arcanite Reaper", "RARE", 2, "Weapon", {"static-us", "static-forever-us"}),
    82800: ("Pet Cage", "RARE", 17, "Battle Pets", {"static-us"}),
    4368: ("Flying Tiger Goggles", "UNCOMMON", 4, "Armor", {"static-classic1x-us"}),  # missing from Forever's data
}
HOUSE_NAMES = {i: n for ids in ((110, 111, 112, 119, 123), (113, 114, 115, 120, 124), (116, 117, 118, 121, 125))
               for i, n in zip(ids, ["Alliance"] * 5 if ids[0] == 110 else ["Horde"] * 5 if ids[0] == 113 else ["Blackwater"] * 5)}


class FakeBlizzard(BaseHTTPRequestHandler):
    log = []

    def log_message(self, *args):
        pass

    def _json(self, data, code=200, headers=None, compress=False):
        body = json.dumps(data).encode()
        if compress:
            body = gzip.compress(body)
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        if compress:
            self.send_header("Content-Encoding", "gzip")
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _not_modified(self):
        if self.headers.get("If-Modified-Since") == LAST_MODIFIED:
            self.send_response(304)
            self.end_headers()
            return True
        return False

    def do_POST(self):
        # Read the body first: the client sends it after the headers, and closing the connection with
        # it unread makes Windows reset the connection, sometimes before the client reads the answer
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        expected = "Basic " + base64.b64encode(b"my-id:my-secret").decode()
        if self.path != "/token" or self.headers.get("Authorization") != expected:
            return self._json({"error": "unauthorized"}, 401)
        self._json({"access_token": "tok-123", "token_type": "bearer", "expires_in": 86399})

    def do_GET(self):
        url = urlsplit(self.path)
        q = {k: v[-1] for k, v in parse_qs(url.query).items()}
        ns = q.get("namespace", "")
        FakeBlizzard.log.append((url.path, ns))
        if self.headers.get("Authorization") != "Bearer tok-123":
            return self._json({"error": "bad token"}, 401)
        path = url.path
        lm = {"Last-Modified": LAST_MODIFIED}

        # --- items, shared by both flavors (each namespace knows different items)
        if path.startswith("/data/wow/item/") or path.startswith("/data/wow/media/item/"):
            item_id = int(path.rsplit("/", 1)[1])
            known = ITEMS.get(item_id)
            if not known or ns not in known[4]:
                return self._json({"code": 404}, 404)
            if "/media/" in path:
                return self._json({"id": item_id, "assets": [{"key": "icon", "value": f"https://icons.test/{ns}/{item_id}.jpg"}]})
            name, quality, class_id, class_name, _ = known
            return self._json({"id": item_id, "name": name, "quality": {"type": quality}, "level": 10, "required_level": 5,
                               "item_class": {"id": class_id, "name": class_name}, "item_subclass": {"id": 0, "name": "Sub"},
                               "inventory_type": {"type": "HEAD"}, "is_stackable": True, "sell_price": 25})

        # --- WoW: Forever
        if ns == "dynamic-forever-us":
            if path == "/data/wow/ruleset/index":
                return self._json({"rulesets": [{"id": 1, "name": "PvP"}, {"id": 2, "name": "Normal"},
                                                {"id": 3, "name": "Roleplay"}, {"id": 15, "name": "Roleplay PvP"}]})
            if path == "/data/wow/ruleset/2/auctions/":  # the trailing slash is required
                return self._json({"auctions": [{"id": h, "name": n} for h, n in HOUSE_NAMES.items()]})
            if path == "/data/wow/ruleset/2/auctions/111":
                if self._not_modified():
                    return None
                return self._json({"id": 111, "auctions": [
                    {"id": 1, "item": {"id": 12784, "context": 0, "bonus_lists": [], "modifiers": []},
                     "buyout": 1_800_000, "bid": 1_500_000, "quantity": 1, "time_left": "LONG"},
                    {"id": 2, "item": {"id": 4368}, "bid": 5_000, "quantity": 1, "time_left": "SHORT"},  # bid only
                ]}, headers=lm, compress=True)
            if path == "/data/wow/ruleset/2/auctions/111/commodities":
                return self._json({"auctions": [{"id": 3, "item": {"id": 2589}, "quantity": 20, "unit_price": 900,
                                                 "time_left": "VERY_LONG"}]}, headers=lm)
            if path in ("/data/wow/ruleset/2/auctions/114", "/data/wow/ruleset/2/auctions/117"):
                if self._not_modified():
                    return None
                return self._json({"id": int(path.rsplit("/", 1)[1])}, headers=lm)  # empty house: no "auctions"
            return self._json({"code": 404}, 404)

        # --- retail
        if path == "/data/wow/auctions/commodities":
            if self._not_modified():
                return None
            auctions = [{"id": i, "item": {"id": 2589}, "quantity": 20, "unit_price": 900 + i} for i in range(5)]
            return self._json({"auctions": auctions}, headers=lm, compress=True)
        if path == "/data/wow/realm/test-realm":
            return self._json({"connected_realm": {"href": "https://us.api.blizzard.com/data/wow/connected-realm/77?namespace=dynamic-us"}})
        if path == "/data/wow/connected-realm/77":
            return self._json({"id": 77, "realms": [{"name": "Test Realm"}, {"name": "Other Realm"}]})
        if path == "/data/wow/connected-realm/77/auctions":
            return self._json({"auctions": [
                {"id": 1, "item": {"id": 12784, "bonus_lists": [1]}, "buyout": 1_800_000, "quantity": 1},
                {"id": 2, "item": {"id": 82800, "pet_species_id": 39}, "buyout": 950_000, "quantity": 1},
                {"id": 3, "item": {"id": 999}, "buyout": 5, "quantity": 1},
            ]}, headers=lm)
        if path == "/data/wow/pet/39":
            return self._json({"id": 39, "name": "Mechanical Squirrel", "icon": "https://icons.test/squirrel.jpg"})
        if path == "/data/wow/search/item":
            start = int(q["id"].strip("[]").split(",")[0])
            ids = [i for i in sorted(ITEMS) if i >= start and "static-us" in ITEMS[i][4]][:2]  # two per page
            return self._json({"results": [{"data": {"id": i, "name": {"en_US": ITEMS[i][0], "de_DE": "x"},
                                                     "quality": {"type": ITEMS[i][1]},
                                                     "item_class": {"id": ITEMS[i][2], "name": {"en_US": ITEMS[i][3]}}}}
                                           for i in ids]})
        if path == "/data/wow/search/media":
            return self._json({"code": 400, "detail": "bad search"}, 400)
        if path == "/data/wow/search/connected-realm":
            return self._json({"results": [{"data": {"id": 77, "realms": [{"name": {"en_US": "Test Realm"}}],
                                                     "population": {"name": {"en_US": "High"}}}}]})
        return self._json({"code": 404}, 404)


class FakeApiCase(unittest.TestCase):
    settings_kwargs: dict = {}

    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), FakeBlizzard)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.base = f"http://127.0.0.1:{cls.server.server_address[1]}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.settings = Settings(client_id="my-id", client_secret="my-secret",
                                 db_path=Path(self.tmp.name) / "t.db", **self.settings_kwargs)
        self.conn = db.connect(self.settings.db_path)
        self.api = BlizzardAPI.from_settings(self.settings)
        self.api.base, self.api.token_url = self.base, f"{self.base}/token"
        self.api.limiter = RateLimiter(per_second=1000)
        FakeBlizzard.log.clear()

    def tearDown(self):
        self.conn.close()
        self.tmp.cleanup()


class ForeverTest(FakeApiCase):
    settings_kwargs = {"flavor": "forever", "namespace_tag": "forever", "rulesets": ["normal"]}

    def test_collect_houses(self):
        quiet = lambda *a: None  # noqa: E731
        first = collect.collect_all(self.conn, self.api, self.settings, log=quiet)
        self.assertEqual(set(first), {"forever:111", "forever:114", "forever:117"})
        self.assertTrue(first["forever:111"].startswith("3 auctions, 2 items priced"), first)
        self.assertTrue(first["forever:114"].startswith("0 auctions"), first)
        names = {r["key"]: (r["name"], r["faction"], r["ruleset"]) for r in self.conn.execute("SELECT * FROM sources")}
        self.assertEqual(names["forever:111"], ("Normal · Alliance", "alliance", "normal"))
        self.assertEqual(names["forever:117"], ("Normal · Blackwater", "blackwater", "normal"))

        rows = self.conn.execute("SELECT item_id, quantity, unit_price, buyout, bid, time_left FROM auctions ORDER BY item_id").fetchall()
        self.assertEqual([tuple(r) for r in rows], [
            (2589, 20, 900, 18_000, None, "VERY_LONG"),
            (4368, 1, None, None, 5_000, "SHORT"),
            (12784, 1, 1_800_000, 1_800_000, 1_500_000, "LONG"),
        ])
        # Flying Tiger Goggles isn't in Forever's item data: found in the Classic Era namespace instead
        goggles = self.conn.execute("SELECT name, icon FROM items WHERE id = 4368").fetchone()
        self.assertEqual(tuple(goggles), ("Flying Tiger Goggles", "https://icons.test/static-classic1x-us/4368.jpg"))
        self.assertIn(("/data/wow/item/4368", "static-forever-us"), FakeBlizzard.log)
        self.assertIn(("/data/wow/item/4368", "static-classic1x-us"), FakeBlizzard.log)
        reaper = self.conn.execute("SELECT name, icon FROM items WHERE id = 12784").fetchone()
        self.assertEqual(tuple(reaper), ("Arcanite Reaper", "https://icons.test/static-forever-us/12784.jpg"))

        second = collect.collect_all(self.conn, self.api, self.settings, log=quiet)
        self.assertTrue(all(v.startswith("no new snapshot") for v in second.values()), second)

    def test_logs_the_fields_blizzard_sends(self):
        lines = []
        collect.collect_all(self.conn, self.api, self.settings, log=lines.append)
        self.assertIn("  Normal · Alliance auctions: fields bid, buyout, id, quantity, time_left, "
                      "item(bonus_lists, context, id, modifiers)", lines)
        self.assertIn("  Normal · Alliance commodities: fields id, quantity, time_left, unit_price, item(id)", lines)
        self.assertFalse(any("player data" in line for line in lines))
        status = web.Api(self.settings).handle("status", {})
        self.assertEqual(status["auction_fields"]["forever:111:commodities"], "id, quantity, time_left, unit_price, item(id)")
        again = []
        collect.collect_all(self.conn, self.api, self.settings, log=again.append)  # nothing new, nothing logged
        self.assertFalse(any("fields" in line for line in again))
        spec = collect.SourceSpec("test:1", "Test house", "house", "/x")
        warned = []
        collect.note_fields(self.conn, spec, "auctions", [{"id": 1, "item": {"id": 2}, "owner": "Bob", "owner_realm": "X"}],
                            warned.append)
        self.assertEqual(warned[-1], "  Test house auctions: these look like player data (not stored): owner, owner_realm")

    def test_switching_rulesets_takes_the_old_houses_off_the_site(self):
        quiet = lambda *a: None  # noqa: E731
        collect.collect_all(self.conn, self.api, self.settings, log=quiet)  # Normal's three houses
        normal = self.conn.execute("SELECT id FROM sources WHERE key = 'forever:111'").fetchone()[0]
        self.settings.rulesets = ["pvp"]
        lines = []
        collect.collect_all(self.conn, self.api, self.settings, log=lines.append)
        active = {r["key"]: r["active"] for r in self.conn.execute("SELECT key, active FROM sources")}
        self.assertEqual(active, {"forever:111": 0, "forever:114": 0, "forever:117": 0,
                                  "forever:110": 1, "forever:113": 1, "forever:116": 1})
        self.assertIn("  no longer tracked, so off the website: Normal · Alliance, Normal · Horde, Normal · Blackwater",
                      lines)
        for table in ("current", "ladder", "auctions"):  # its listings are gone...
            self.assertEqual(self.conn.execute(f"SELECT COUNT(*) FROM {table} WHERE source_id = ?", (normal,)).fetchone()[0], 0)
        self.assertGreater(self.conn.execute("SELECT COUNT(*) FROM stats WHERE source_id = ?", (normal,)).fetchone()[0], 0)
        site = web.Api(self.settings)  # ...and the website lists the houses tracked now
        self.assertEqual([s["key"] for s in site.handle("status", {})["sources"]], ["forever:110", "forever:113", "forever:116"])

        self.settings.rulesets = ["normal"]  # back again: downloaded afresh, not skipped as unchanged
        again = collect.collect_all(self.conn, self.api, self.settings, log=quiet)
        self.assertTrue(again["forever:111"].startswith("3 auctions"), again)
        self.assertEqual(self.conn.execute("SELECT active FROM sources WHERE id = ?", (normal,)).fetchone()[0], 1)

    def test_house_filter(self):
        self.settings.houses = ["horde"]
        specs = collect.resolve_sources(self.conn, self.api, self.settings)
        self.assertEqual([(s.house_id, s.name) for s in specs], [(114, "Normal · Horde")])
        self.settings.houses, self.settings.rulesets = ["123"], ["normal"]
        specs = collect.resolve_sources(self.conn, self.api, self.settings)
        self.assertEqual([(s.house_id, s.name) for s in specs], [(123, "RP-PvP · Alliance")])


class RetailTest(FakeApiCase):
    settings_kwargs = {"flavor": "retail", "namespace_tag": "", "realms": ["Test Realm"]}

    def test_collect_twice(self):
        quiet = lambda *a: None  # noqa: E731
        first = collect.collect_all(self.conn, self.api, self.settings, log=quiet)
        self.assertTrue(first["commodities"].startswith("5 auctions"), first)
        self.assertTrue(first["realm:77"].startswith("3 auctions"), first)
        self.assertIn(("/data/wow/auctions/commodities", "dynamic-us"), FakeBlizzard.log)
        self.assertIn(("/data/wow/item/2589", "static-us"), FakeBlizzard.log)

        row = self.conn.execute("SELECT name, quality, class_name, icon FROM items WHERE id = 2589").fetchone()
        self.assertEqual(tuple(row), ("Linen Cloth", "COMMON", "Tradeskill", "https://icons.test/static-us/2589.jpg"))
        self.assertEqual(self.conn.execute("SELECT missing FROM items WHERE id = 999").fetchone()[0], 1)
        pet = self.conn.execute("SELECT name, icon FROM pets WHERE species_id = 39").fetchone()
        self.assertEqual(tuple(pet), ("Mechanical Squirrel", "https://icons.test/squirrel.jpg"))
        src = self.conn.execute("SELECT name, last_taken_at FROM sources WHERE key = 'realm:77'").fetchone()
        self.assertEqual(src["name"], "Other Realm / Test Realm")
        self.assertEqual(src["last_taken_at"], 1797343500)  # the Last-Modified time

        second = collect.collect_all(self.conn, self.api, self.settings, log=quiet)
        self.assertEqual(second, {"commodities": "no new snapshot yet", "realm:77": "no new snapshot yet"})

    def test_crawls_and_realm_list(self):
        quiet = lambda *a: None  # noqa: E731
        self.assertTrue(items.crawl_all_items(self.conn, self.api, self.settings, log=quiet))
        names = [r[0] for r in self.conn.execute("SELECT name FROM items ORDER BY id")]
        self.assertEqual(names, ["Linen Cloth", "Arcanite Reaper", "Pet Cage"])
        self.assertFalse(items.crawl_icons(self.conn, self.api, self.settings, log=quiet))  # falls back cleanly
        realms = collect.list_connected_realms(self.api, self.settings)
        self.assertEqual(realms, [(77, ["Test Realm"], "High")])


if __name__ == "__main__":
    unittest.main()
