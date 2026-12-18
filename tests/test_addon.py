"""The in-game addon's data file (addon.py) and the website's routes for it."""
import io
import json
import math
import re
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
OPENERS = {"function", "if", "do", "repeat"}  # `for` and `while` blocks open with their `do`
CLOSERS = {"end": {"function", "if", "do"}, "until": {"repeat"}, ")": {"("}, "]": {"["}, "}": {"{"}}


def lua_balance(source: str) -> list[str]:
    """What's unbalanced in a Lua file: blocks not closed by `end` (or `until`), and brackets.
    Strings and comments are skipped. The addon can't be run here, so this catches the usual
    editing slips before the game does."""
    problems, stack, line, i = [], [], 1, 0
    long_open = re.compile(r"\[(=*)\[")
    while i < len(source):
        ch = source[i]
        if ch == "\n":
            line += 1
            i += 1
        elif source.startswith("--", i):
            m = long_open.match(source, i + 2)
            if m:  # --[[ long comment ]]
                close = "]" + m.group(1) + "]"
                end = source.find(close, i)
                if end < 0:
                    return problems + [f"line {line}: long comment never closed"]
                end += len(close)
            else:  # -- to the end of the line
                end = source.find("\n", i)
                end = len(source) if end < 0 else end
            line += source.count("\n", i, end)
            i = end
        elif ch in "\"'":
            j = i + 1
            while j < len(source) and source[j] != ch:
                if source[j] == "\n":
                    problems.append(f"line {line}: string not closed on its line")
                    break
                j += 2 if source[j] == "\\" else 1
            i = j + 1
        elif long_open.match(source, i):
            m = long_open.match(source, i)
            end = source.find("]" + m.group(1) + "]", i)
            if end < 0:
                return problems + [f"line {line}: long string never closed"]
            line += source.count("\n", i, end)
            i = end + len(m.group(0))
        elif ch.isalpha() or ch == "_":
            m = re.compile(r"[A-Za-z_][A-Za-z0-9_]*").match(source, i)
            word = m.group(0)
            if word in OPENERS:
                stack.append((word, line))
            elif word in CLOSERS:
                if not stack or stack[-1][0] not in CLOSERS[word]:
                    problems.append(f"line {line}: '{word}' closes {stack[-1] if stack else 'nothing'}")
                else:
                    stack.pop()
            i = m.end()
        elif ch in "([{":
            stack.append((ch, line))
            i += 1
        elif ch in ")]}":
            if not stack or stack[-1][0] not in CLOSERS[ch]:
                problems.append(f"line {line}: '{ch}' closes {stack[-1] if stack else 'nothing'}")
            else:
                stack.pop()
            i += 1
        else:
            i += 1
    return problems + [f"line {l}: '{w}' never closed" for w, l in stack]


class LuaTests(unittest.TestCase):
    def test_strings(self):
        self.assertEqual(addon.lua_string('Abjurer\'s "Cloak"\n\\'), '"Abjurer\'s \\"Cloak\\"\\n\\\\"')
        self.assertEqual(addon.lua_string("a\tb"), '"a\\009b"')
        self.assertEqual(addon.lua_string("Normal · Alliance"), '"Normal · Alliance"')

    def test_keys(self):
        self.assertEqual(addon.price_key(50, "12727"), "50:12727")
        self.assertEqual(addon.price_key(50, "5250:12727"), "50:12727")  # only the suffix counts
        self.assertEqual(addon.price_key(2589, ""), "2589")

    def test_balance_checker(self):
        self.assertEqual(lua_balance('local s = "end ( {" -- if then\nfor i = 1, 2 do f(i) end\n'), [])
        self.assertEqual(lua_balance("local t = { f = function() return [[ end ]] end }\nrepeat x() until y\n"), [])
        self.assertEqual(lua_balance("--[[ if\n do ]] if a then b() end"), [])
        self.assertTrue(lua_balance("if a then\n  b()\n"))         # missing end
        self.assertTrue(lua_balance("local t = { f(1) \n"))        # missing }
        self.assertTrue(lua_balance("while x do y() end end\n"))   # one end too many
        self.assertTrue(lua_balance('local s = "unclosed\n'))

    def test_addon_files(self):
        folder = addon.ADDON_DIR
        lua = (folder / "Itemdex.lua").read_text(encoding="utf-8")
        self.assertEqual(lua_balance(lua), [])
        self.assertEqual(lua_balance((folder / "Data.lua").read_text(encoding="utf-8")), [])
        self.assertIn("version = 2", (folder / "Data.lua").read_text(encoding="utf-8"))
        toc = (folder / "Itemdex.toc").read_text(encoding="utf-8").splitlines()
        self.assertIn("## Interface: 16001, 16002", toc)
        self.assertIn("## SavedVariables: ItemdexSettings", toc)
        self.assertNotIn("AllowLoadGameType", "\n".join(toc))  # "forever" isn't a game type the client knows
        self.assertEqual([x for x in toc if x and not x.startswith("#")], ["Data.lua", "Itemdex.lua"])
        howto = (folder / "HOW-TO.txt").read_text(encoding="utf-8")
        for words in ("_forever_\\Interface\\AddOns", "Itemdex\\Itemdex", "Load out of date AddOns", "Data.lua",
                      "/reload", "/itemdex undercut 1", "Confirm post", "Skip"):
            self.assertIn(words, howto)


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
        self.assertIn(" version = 2,", text)
        self.assertIn('house = "Normal · Alliance",', text)
        self.assertIn(" cut = 0.05,", text)
        self.assertIn(f"generated = {NOW},", text)
        self.assertIn("budget = 500000,", text)
        self.assertIn('[12727] = "of the Tiger",', text)
        self.assertIn('{ key = "50:12727", item = 50, suffix = 12727, name = "Abjurer\'s Cloak of the Tiger", '
                      'base = "Abjurer\'s Cloak", max = 30000, units = 1 },', text)
        self.assertIn(" targets = {\n },", text)  # no sell plan
        self.assertIn('["50:12727"] = 40000,', text)   # the regular price
        self.assertIn('["2589"] = 30,', text)
        self.assertIn('["50:12751"] = 52000,', text)   # long-term average when there's no regular price
        self.assertTrue(text.rstrip().endswith("}"))
        self.assertEqual(lua_balance(text), [])

    def test_bad_lists(self):
        with self.assertRaises(ValueError):
            addon.data_file(self.conn, self.source, [{"variant_id": self.tiger, "max": 0, "units": 1}], 0)
        with self.assertRaises(ValueError):
            addon.data_file(self.conn, self.source, [{"max": 100}], 0)
        for units in (0, -1, None, "x"):  # the addon never buys without a count
            with self.assertRaises(ValueError):
                addon.data_file(self.conn, self.source, [{"variant_id": self.tiger, "max": 100, "units": units}], 0)
        with self.assertRaises(ValueError):
            addon.data_file(self.conn, self.source, [{"variant_id": self.tiger, "max": 100}], 0)
        with self.assertRaises(LookupError):
            addon.data_file(self.conn, 999, [], 0)
        text = addon.data_file(self.conn, self.source, [{"variant_id": 123456, "max": 5, "units": 1}], 0)  # gone: skipped
        self.assertIn(" shopping = {\n },", text)

    def test_sell_plan(self):
        linen = self.conn.execute("SELECT id FROM variants WHERE item_id = 2589").fetchone()[0]
        monkey = self.conn.execute("SELECT id FROM variants WHERE item_id = 50 AND bonus_key = '12751'").fetchone()[0]
        targets = [{"variant_id": self.tiger, "price": 45_000, "note": 'hold "45g" line\nweekends'},
                   {"variant_id": linen, "price": 33, "floor": 30},
                   {"variant_id": self.tiger, "price": 1},           # same key again: the first wins
                   {"variant_id": 123456, "price": 5},               # gone since: skipped
                   {"variant_id": monkey, "price": 60_000, "note": "x" * 500}]
        text = addon.data_file(self.conn, self.source, [], 0, now=NOW, targets=targets)
        self.assertIn(' ["50:12727"] = { price = 45000, note = "hold \\"45g\\" line\\nweekends" },', text)
        self.assertIn(' ["2589"] = { price = 33, floor = 30, note = "" },', text)
        self.assertIn(f' ["50:12751"] = {{ price = 60000, note = "{"x" * addon.MAX_NOTE}" }},', text)
        self.assertEqual(text.count("price = "), 3)
        self.assertEqual(lua_balance(text), [])
        for bad in ("nope", [{"variant_id": self.tiger}], [{"variant_id": self.tiger, "price": 0}],
                    [{"variant_id": -4, "price": 10}], [{"price": 10}], ["x"],
                    [{"variant_id": linen, "price": 10, "floor": 11}],    # a floor over the price
                    [{"variant_id": linen, "price": 10, "floor": "low"}]):
            with self.assertRaises(ValueError):
                addon.data_file(self.conn, self.source, [], 0, targets=bad)
        many = [{"variant_id": linen, "price": 10}] * (addon.MAX_ITEMS + 5)
        self.assertEqual(len(addon.target_table(self.conn, many)), 1)
        self.assertEqual(addon.target_table(self.conn, None), {})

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
                                            "items": [{"variant_id": self.tiger, "max": 30_000, "units": 1}],
                                            "targets": [{"variant_id": self.tiger, "price": 44_000, "note": "plan"}]})
            self.assertEqual((code, disposition), (200, 'attachment; filename="Data.lua"'))
            self.assertIn("ItemdexData = {", text)
            self.assertIn('["50:12727"] = { price = 44000, note = "plan" },', text)
            self.assertEqual(post({}, raw=b"not json")[0], 400)
            self.assertEqual(post({"source": 999})[0], 404)
            self.assertEqual(post({"source": self.source, "items": "nope"})[0], 400)
            self.assertEqual(post({"source": self.source, "targets": "nope"})[0], 400)
            self.assertEqual(post({"source": self.source, "targets": [{"variant_id": self.tiger, "price": 0}]})[0], 400)
            self.assertEqual(post({"source": self.source, "items": [{"variant_id": self.tiger, "max": 9, "units": 0}]})[0], 400)
            with urllib.request.urlopen(base + "/downloads/Itemdex.zip", timeout=10) as r:
                archive = zipfile.ZipFile(io.BytesIO(r.read()))
            self.assertEqual(sorted(archive.namelist()), ["Itemdex/Data.lua", "Itemdex/HOW-TO.txt", "Itemdex/Itemdex.lua",
                                                          "Itemdex/Itemdex.toc"])
            self.assertIn("HOW TO USE IT", archive.read("Itemdex/HOW-TO.txt").decode("utf-8"))
        finally:
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    unittest.main()
