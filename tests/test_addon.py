"""The in-game addon's data file (addon.py) and the website's routes for it."""
import io
import json
import math
import re
import sys
import tempfile
import threading
import unittest
import unittest.mock
import urllib.error
import urllib.request
import zipfile
from http.server import ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import addon, analyze, collect, db, items, levels, longterm, web  # noqa: E402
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


def lua_words(source: str):
    """A Lua file's words and symbols, in order, with its strings and comments left out."""
    word, long_open, i = re.compile(r"[A-Za-z_][A-Za-z0-9_]*"), re.compile(r"\[(=*)\["), 0
    while i < len(source):
        ch = source[i]
        if source.startswith("--", i):
            m = long_open.match(source, i + 2)
            end = source.find("]" + m.group(1) + "]", i) + len(m.group(0)) if m else source.find("\n", i)
            i = len(source) if end < 0 else end
        elif ch in "\"'":
            j = i + 1
            while j < len(source) and source[j] not in (ch, "\n"):
                j += 2 if source[j] == "\\" else 1
            i = j + 1
        elif long_open.match(source, i):
            m = long_open.match(source, i)
            i = source.find("]" + m.group(1) + "]", i) + len(m.group(0))
        elif ch.isalpha() or ch == "_":
            m = word.match(source, i)
            yield m.group(0)
            i = m.end()
        else:
            if not ch.isspace():
                yield ch
            i += 1


def lua_main_locals(source: str) -> int:
    """The most local variables alive at once in a Lua file's main body. WoW's Lua (5.1) won't load a
    file that has over 200: each `local` adds its names until the block it's in ends, a `for` adds
    three hidden ones and its own while it runs, and what's declared inside functions doesn't count."""
    words = list(lua_words(source))

    def names_from(k):  # how many names a list starting at words[k] has: a, b, c
        n = 1
        while k + 2 < len(words) and words[k + 1] == ",":
            n, k = n + 1, k + 2
        return n

    stack, active, most, loop = [], 0, 0, None  # stack: [kind, locals it added]; loop: the next do's
    for n, w in enumerate(words):
        main = all(kind != "function" for kind, _ in stack)
        if w in ("function", "if", "repeat"):
            stack.append([w, 0])
        elif w == "for":
            loop = 3 + names_from(n + 1)
        elif w == "do":
            added = (loop or 0) if main else 0
            stack.append(["do", added])
            active, loop = active + added, None
        elif w in ("elseif", "else") and stack and stack[-1][0] == "if":
            active -= stack[-1][1]
            stack[-1][1] = 0
        elif w in ("end", "until") and stack:
            active -= stack.pop()[1]
        elif w == "local" and main:
            added = 1 if words[n + 1] == "function" else names_from(n + 1)
            active += added
            if stack:
                stack[-1][1] += added
        most = max(most, active)
    return most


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

    def test_the_game_can_load_it(self):
        # WoW's Lua won't load a file whose main body has over 200 local variables alive at once:
        # 2.9.0 had 216, and nothing of it showed in game. The test interpreter has no such limit,
        # so count them here, and keep room for what comes next (the sections' do ... end blocks).
        lua = (addon.ADDON_DIR / "Itemdex.lua").read_text(encoding="utf-8")
        self.assertLessEqual(lua_main_locals(lua), 185)
        # most at once inside the for: a, b, f, the loop's 3 hidden ones, i, v, y (c, d, e are f's own)
        self.assertEqual(lua_main_locals("local a, b = 1, 2\nlocal function f() local c, d, e end\n"
                                         "do local x end\nfor i, v in pairs(t) do local y end\nlocal z"), 9)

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
        self.assertIn(f'local My = {{ version = "{addon.addon_version()}", ', lua)  # what the window's title says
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

    def test_the_cheapest_of_everything(self):
        # what's in your bank goes by it: the cheapest one up now, and since when that's known. What isn't there, nobody has up
        low = addon.data_file(self.conn, self.source, [], 0, now=NOW).split(f" listed = {NOW + 4 * 3600},\n low = {{\n")[1].split(" },")[0]
        self.assertEqual(sorted(low.splitlines()), ['  ["2589"] = 30,', '  ["50:12727"] = 9000,'])
        # one with another bonus to it is the same thing to the addon: the cheapest of the two. What only takes bids has no price
        conn = db.connect(Path(self.tmp.name) / "low.db")
        self.addCleanup(conn.close)
        house, other = (db.upsert_source(conn, f"forever:{n}", str(n), "house", faction="alliance")["id"] for n in (1, 2))
        up = [{"id": n, "item": {"id": item, "bonus_lists": bonus}, "quantity": 1, "time_left": "LONG", kind: price} for n, (item, bonus, kind, price) in enumerate((
            (50, [12727], "buyout", 7_000), (50, [1, 12727], "buyout", 6_000), (50, [12751], "bid", 100), (50, [12752], "buyout", 8_000)))]
        collect.ingest(conn, house, up, NOW, self.settings)
        collect.ingest(conn, other, up[:1], NOW, self.settings)
        self.assertEqual(addon.low_table(conn, house), {"50:12727": 6_000, "50:12752": 8_000})
        self.assertEqual(addon.low_table(conn, other), {"50:12727": 7_000})

    def test_what_things_are_worth_and_how_fast_they_go(self):
        # what it's normally listed at, not its middle sale: bargains go first
        self.assertEqual((addon.worth(10_000, 5_000, 20), addon.worth(None, 5_000, 5), addon.worth(None, 5_000, 4),
                          addon.worth(10_000, None, None)), (10_000, 5_000, None, 10_000))  # four sales say too little
        conn = db.connect(Path(self.tmp.name) / "worth.db")
        self.addCleanup(conn.close)
        items.save_items(conn, [{"id": 70, "name": "Ring", "class_id": 4, "inventory_type": "FINGER", "sell_price": 10}])
        house = db.upsert_source(conn, "forever:1", "A", "house", faction="alliance")["id"]
        # listed at 1g every hour for eight hours and bought each time; then, twice, none is up
        for hour in range(10):
            up = [{"id": 99, "item": {"id": 71}, "buyout": 50, "quantity": 1, "time_left": "VERY_LONG"}]
            if hour < 8:
                up.append({"id": hour + 1, "item": {"id": 70, "bonus_lists": [12727]}, "buyout": 10_000, "quantity": 1, "time_left": "VERY_LONG"})
            collect.ingest(conn, house, up, NOW + hour * 3600, Settings(db_path=Path("x"), min_samples=3))
        self.assertIsNone(conn.execute("SELECT 1 FROM current WHERE item_id = 70").fetchone())  # sold out: its price is known all the same
        worth, pace = addon.market_table(conn, house)["70:12727"]
        self.assertEqual((worth, addon.price_table(conn, house)["70:12727"]), (10_000, 10_000))
        self.assertAlmostEqual(pace, 8 / 9 * 24, delta=0.1)
        with conn:
            conn.execute("UPDATE sold_week SET sale_price = 5000")  # most of them went cheap
        text = addon.data_file(conn, house, [], 0, now=NOW)
        self.assertEqual(lua_balance(text), [])
        self.assertIn('  ["70:12727"] = 5000,', text.split(" prices = {")[1].split(" worth = {")[0])
        self.assertIn(' worth = {\n  ["70:12727"] = 10000,\n },\n sales = true,\n pace = {\n  ["70:12727"] = 21.33,\n },', text)
        # how many sell a day, also under one: the addon's Sold a day (`pace_all` says that what isn't there didn't sell)
        for day, said in ((1 / 7, "0.14"), (0.996, "1"), (1, "1"), (12.345, "12.35"), (0, None)):
            with conn:
                conn.execute("UPDATE sold_week SET sold_day = ?", (day,))
            pace = addon.data_file(conn, house, [], 0, now=NOW).split(" pace = {\n")[1].split(" listed = ")[0]
            self.assertEqual(pace, (f'  ["70:12727"] = {said},\n' if said else "") + " },\n pace_all = true,\n")
        # `worth` tells what has a sales average: also when the two are the same, and not for what sold too rarely
        for sold, price, there in ((8, 10_000, True), (4, 5_000, False)):
            with conn:
                conn.execute("UPDATE sold_week SET sale_price = ?, sold7 = ?", (price, sold))
            text = addon.data_file(conn, house, [], 0, now=NOW)
            self.assertIn('  ["70:12727"] = 10000,', text.split(" prices = {")[1].split(" worth = {")[0])
            self.assertEqual('["70:12727"]' in text.split(" worth = {")[1].split(" sales = true,")[0], there, sold)

    def test_what_waits_for_a_better_price(self):
        # (what the cheapest one asks, average, from sales, a suffix, stacks): right on its share it goes up, a copper less and it waits
        for average, from_sales, suffix, stacks, share in ((1_000, True, True, False, 950), (1_000, True, False, False, 950),
                                                           (1_000, False, True, False, 750), (1_000, False, False, False, 900),
                                                           (1_000, True, False, True, 900), (1_000, False, False, True, 810)):
            self.assertEqual([addon.would_wait(share + n, average, from_sales, suffix, stacks) for n in (-1, 0)], [True, False], share)
        # the addon and the site's hints go by the same numbers
        lua = (addon.ADDON_DIR / "Itemdex.lua").read_text(encoding="utf-8")
        fast = lua[lua.index("local FAST = {"):].split("\n}")[0]
        self.assertEqual({k: float(re.search(rf"\b{k} = ([\d.]+)", fast)[1]) for k in addon.ASK}, addon.ASK)
        self.assertEqual([float(re.search(rf"\b{k} = ([\d.]+)", fast)[1]) for k in ("young", "lean", "reach")], [addon.YOUNG, addon.LEAN, levels.REACH])
        app = (Path(addon.__file__).parent / "static" / "app.js").read_text(encoding="utf-8")
        self.assertIn(f"const ASK = {{ {', '.join(f'{k}: {v}' for k, v in addon.ASK.items())} }};", app)
        self.assertIn(f"const YOUNG = {addon.YOUNG};", app)
        # what you left unsold waits in your bank for so much more, or so long: the page says what the game does
        better, rest = re.search(r"\bbetter = ([\d.]+), rest = ([\d* ]+),", fast).groups()
        self.assertIn(f"const FETCH = {{ better: {better}, rest: {rest} }};", app)

    def test_what_a_green_is_worth(self):
        self.assertEqual([addon.lean(None, None), addon.lean(5, None), addon.lean(None, 7)], [None, 5, 7])
        self.assertAlmostEqual(addon.lean(10_000, 160_000), 20_000)  # three quarters of the way to the cheaper one
        self.assertAlmostEqual(addon.lean(160_000, 10_000), 20_000)
        # last week's sales say it best; without them its own price together with the levels under and over it
        self.assertEqual(addon.value(90_000, 10_000, 20_000, sold=50_000), 50_000)
        self.assertAlmostEqual(addon.value(160_000, 10_000, 10_000), 20_000)
        self.assertAlmostEqual(addon.value(None, 10_000, 160_000), 20_000)
        self.assertEqual((addon.value(30_000, None, None), addon.value(None, None, None)), (30_000, None))

    def test_what_goes_to_a_vendor(self):
        # gear, gear that sells under once a day while others have one up, a green we know the sales of, and what stacks: just
        # under its share, and on it
        for day, stacks, alone, sure, share in ((1, False, False, False, 600), (0.9, False, False, False, 500), (None, False, False, False, 500),
                                                (0.9, False, True, False, 600), (5, False, False, True, 700), (0.9, False, True, True, 700),
                                                (0.9, False, False, True, 500), (50, True, False, False, 800)):
            self.assertEqual([addon.to_vendor(share + n, 1_000, day, stacks, alone=alone, sure=sure) for n in (-1, 0)], [False, True],
                             (day, stacks, alone, sure))
        self.assertEqual((addon.to_vendor(0, 0, 5, False), addon.to_vendor(None, 100, 5, False), addon.to_vendor(50, None, 5, False)), (False,) * 3)
        # others ask its average or more: a vendor has to pay 60% of what it goes up for, too, but not for what stacks
        for price, day, stacks, sure, share in ((1_500, 1, False, False, 900), (1_500, 0.9, False, False, 900), (1_500, 5, False, True, 900),
                                                (1_000, 5, False, True, 700), (700, 0.9, False, False, 500), (2_000, 50, True, False, 800)):
            self.assertEqual([addon.to_vendor(share + n, 1_000, day, stacks, sure=sure, price=price) for n in (-1, 0)], [False, True],
                             (price, day, stacks, sure))
        # the addon and the site's hints go by the same numbers
        lua = (addon.ADDON_DIR / "Itemdex.lua").read_text(encoding="utf-8")
        fast = lua[lua.index("local FAST = {"):].split("\n}")[0]
        found = {key: float(re.search(rf"\b{name} = ([\d.]+)", fast)[1]) for key, name in (("gear", "vendor"), ("slow", "slow"), ("sure", "sure"), ("stack", "stack"))}
        self.assertEqual(found, addon.VENDOR_SHARE)
        app = (Path(addon.__file__).parent / "static" / "app.js").read_text(encoding="utf-8")
        self.assertIn(f"const VENDOR_SHARE = {{ {', '.join(f'{k}: {v}' for k, v in addon.VENDOR_SHARE.items())} }};", app)

    def test_a_file_for_itemdex_sync(self):
        cloak = {"variant_id": self.tiger, "max": 30_000, "units": 1}
        text = addon.data_file(self.conn, self.source, [{**cloak, "hold": 4}], 100_000, now=NOW,
                               sync={"due": NOW + 1200, "daily": True, "basket": 'Most "profit"'})
        self.assertEqual(lua_balance(text), [])
        for line in (" sync = true,", f" due = {NOW + 1200},", " daily = true,", ' basket = "Most \\"profit\\"",'):
            self.assertIn(line, text)
        self.assertIn("max = 30000, units = 1, hold = 4 },", text)
        self.assertIn("Itemdex Sync put this file here", text)
        # what a live look goes by, since 3.9: nothing without it, and only for Itemdex Sync
        self.assertNotIn(" live = {", text)
        live = {"back": 0.3, "gain": 2500, "tries": 3, "items": {61: {0: (900, 1200, 0.5, 1140)}, 60: {12727: (16813, 20000, 0.528, 15000), 0: (1, 2, 1.0, 3)}},
                "parts": [{"low": 60, "high": None, "most": 5000, "up": 12}, {"low": 55, "high": 59, "most": 700, "up": 0}]}
        text = addon.data_file(self.conn, self.source, [cloak], 0, now=NOW, sync={"due": NOW, "live": live})
        self.assertEqual(lua_balance(text), [])
        self.assertIn("\n live = { back = 0.3, gain = 2500, tries = 3,\n"
                      "  parts = { { low = 60, most = 5000, up = 12 }, { low = 55, high = 59, most = 700, up = 0 } },\n  items = {\n"
                      "   [60] = { [0] = { 1, 2, 1, 3 }, [12727] = { 16813, 20000, 0.528, 15000 } },\n   [61] = { [0] = { 900, 1200, 0.5, 1140 } },\n  } },\n", text)
        self.assertNotIn(" list = ", text)
        mine = addon.data_file(self.conn, self.source, [cloak], 100_000, now=NOW, sync={"due": None, "list": NOW - 60})
        self.assertIn(f" list = {NOW - 60},", mine)
        for gone in ("daily", "basket", " due = ", "hold = "):  # your own list: your count, your budget
            self.assertNotIn(gone, mine)
        plain = addon.data_file(self.conn, self.source, [cloak], 100_000, now=NOW)  # by hand: as it always was
        for gone in ("sync = ", "daily", "hold = ", "Itemdex Sync", " live = "):
            self.assertNotIn(gone, plain)
        with self.assertRaises(ValueError):
            addon.data_file(self.conn, self.source, [{**cloak, "hold": "lots"}], 0)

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

    def test_bag_prices(self):
        found = addon.bag_prices(self.conn, [{"id": 50, "bonus": [12727]}, {"id": 50, "bonus": [5250, 12727]},
                                             {"id": 2589, "bonus": []}, {"id": 777}])
        self.assertEqual([h["name"] for h in found["houses"]], ["Normal · Alliance"])
        self.assertEqual(sorted(found["items"]), ["2589", "50:12727", "777"])  # the cloak's two links are one key
        self.assertEqual(found["keys"], ["50:12727", "50:12727", "2589", "777"])  # each entry's, in order
        here = str(self.source)
        cloak = found["items"]["50:12727"]
        self.assertEqual((cloak["name"], cloak["quality"], cloak["vendor"]), ("Abjurer's Cloak of the Tiger", "UNCOMMON", 900))
        self.assertEqual(cloak["houses"][here], {"avg": 40_000, "basis": "regular", "worth": 40_000, "value": 40_000, "cheapest": 9_000, "listed": 2,
                                                 "sold_day": cloak["houses"][here]["sold_day"]})  # the 9,000 one listed now
        self.assertEqual(found["items"]["2589"]["houses"][here]["avg"], 30)
        week = addon.bag_prices(self.conn, [{"id": 2589}, {"id": 50, "bonus": [12751]}, {"id": 777}])["items"]
        self.assertEqual([week[k]["houses"][here]["sold_day"] for k in ("2589", "50:12751", "777")], [480, 0, None])  # none sold isn't "not known"
        self.assertEqual([found["items"][k]["stacks"] for k in ("50:12727", "777")], [False, False])
        unknown = found["items"]["777"]  # never seen here: no name, no prices
        self.assertEqual((unknown["known"], unknown["variant_id"], unknown["houses"][here]["avg"]), (False, None, None))
        for bad in ([{"bonus": [1]}], [{"id": "x"}], [{"id": 50, "bonus": ["of the Tiger"]}], ["x"]):
            with self.assertRaises(ValueError):
                addon.bag_prices(self.conn, bad)
        self.assertEqual(len(addon.bag_prices(self.conn, [{"id": 2589}] * (addon.MAX_BAG_ITEMS + 9))["items"]), 1)

    def test_every_auction_of_your_things(self):
        # for the Your auctions page: the browser finds yours among them, the website isn't told which those are
        asked = [{"id": 50, "bonus": [12727]}, {"id": 2589}, {"id": 777}]
        found, here = addon.bag_prices(self.conn, asked, listings=True), str(self.source)
        self.assertEqual({k: (it["houses"][here]["up"], it["houses"][here]["more"]) for k, it in found["items"].items()},
                         {"50:12727": ([[99, 1, 9_000], [41, 1, 40_000]], False), "2589": ([[42, 20, 30]], False), "777": ([], False)})
        self.assertEqual([h["taken"] for h in found["houses"]], [NOW + 4 * 3600])  # what went up since isn't in it
        with unittest.mock.patch.object(addon, "MAX_LISTINGS", 1):
            few = addon.bag_prices(self.conn, asked, listings=True)["items"]["50:12727"]["houses"][here]
        self.assertEqual((few["up"], few["more"]), ([[99, 1, 9_000]], True))
        plain = addon.bag_prices(self.conn, asked)["items"]["50:12727"]["houses"][here]  # the bags page doesn't need them
        self.assertNotIn("up", plain)
        self.assertEqual({k: v for k, v in found["items"]["50:12727"]["houses"][here].items() if k not in ("up", "more")}, plain)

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
            # the Your bags page's price lookup, and with every auction of those things for Your auctions
            for more, up in (({}, None), ({"listings": True}, [[42, 20, 30]]), ({"listings": "x"}, None)):
                req = urllib.request.Request(base + "/api/bags", data=json.dumps({"items": [{"id": 2589, "bonus": []}], **more}).encode(),
                                             method="POST", headers={"Content-Type": "application/json"})
                with urllib.request.urlopen(req, timeout=10) as r:
                    linen = json.loads(r.read())["items"]["2589"]["houses"][str(self.source)]
                self.assertEqual((linen["avg"], linen.get("up")), (30, up))
            for body in (b'{"items": "nope"}', b"[]"):
                req = urllib.request.Request(base + "/api/bags", data=body, method="POST")
                with self.assertRaises(urllib.error.HTTPError) as caught:
                    urllib.request.urlopen(req, timeout=10)
                self.assertEqual(caught.exception.code, 400)
            with urllib.request.urlopen(base + "/downloads/Itemdex.zip", timeout=10) as r:
                archive = zipfile.ZipFile(io.BytesIO(r.read()))
            self.assertEqual(sorted(archive.namelist()), ["Itemdex/Bindings.xml", "Itemdex/Data.lua", "Itemdex/HOW-TO.txt",
                                                          "Itemdex/Itemdex.lua", "Itemdex/Itemdex.toc"])
            self.assertIn("ItemdexNext()", archive.read("Itemdex/Bindings.xml").decode("utf-8"))  # a key per buy or post
            self.assertIn("HOW TO USE IT", archive.read("Itemdex/HOW-TO.txt").decode("utf-8"))
            # your own list through Itemdex Sync: the same file, and what's in it for the program to say
            req = urllib.request.Request(base + "/api/addon/data", method="POST", data=json.dumps(
                {"source": self.source, "budget": 70_000, "list": NOW, "items": [{"variant_id": self.tiger, "max": 30_000, "units": 1}]}).encode())
            with urllib.request.urlopen(req, timeout=10) as r:
                said, text = json.loads(r.headers["X-Itemdex-Sync"]), r.read().decode("utf-8")
            self.assertEqual((said["basket"], said["lots"], said["budget"], said["cost"]), ("Your own list", 1, 70_000, None))
            self.assertIn(f" list = {NOW},", text)
            # ...and with every ready-made list, for the game to switch to: your own is picked unless Sync says
            own = {"source": self.source, "budget": 70_000, "list": NOW, "items": [{"variant_id": self.tiger, "max": 30_000, "units": 1}]}
            for pick, top in ((None, "Your own list"), ("best", "Most profit"), ("", None)):
                req = urllib.request.Request(base + "/api/addon/data", method="POST", data=json.dumps(
                    {**own, "baskets": {"pick": pick, "budget": 5, "slots": 10, "back": None}}).encode())
                with urllib.request.urlopen(req, timeout=10) as r:
                    said, text = json.loads(r.headers["X-Itemdex-Sync"]), r.read().decode("utf-8")
                self.assertEqual(lua_balance(text), [])
                self.assertEqual(said["basket"], top, pick)
                self.assertIn(f' pick = "{ {None: "own", "": "none"}.get(pick, pick) }",', text)
                self.assertIn(f'  {{ key = "own", name = "Your own list", text = "What you ticked on the website', text)
                self.assertIn(f"budget = 70000, list = {NOW}, shopping = {{", text)
                self.assertIn('  { key = "auto", ', text)
                for key in ("best", "sure", "clicks", "try"):  # only for who picks lists by hand
                    self.assertEqual(f'  {{ key = "{key}", ' in text, pick is not None, key)
                self.assertEqual(f" list = {NOW},\n" in text, pick is None)  # what older addons read: the picked one
            # the program itself, for this website's address, with the line ends Windows needs
            with urllib.request.urlopen(base + "/downloads/ItemdexSync.zip", timeout=10) as r:
                archive = zipfile.ZipFile(io.BytesIO(r.read()))
            self.assertEqual(sorted(archive.namelist()), ["Itemdex Sync/Itemdex Sync.cmd", "Itemdex Sync/ItemdexSync.ps1",
                                                          "Itemdex Sync/README.txt", "Itemdex Sync/site.txt"])
            self.assertEqual(archive.read("Itemdex Sync/site.txt").decode(), base + "\r\n")
            for name in archive.namelist():
                self.assertEqual(archive.read(name).count(b"\n"), archive.read(name).count(b"\r\n"), name)
            with unittest.mock.patch.dict("os.environ", {"RAILWAY_PUBLIC_DOMAIN": "itemdex.example"}):
                with urllib.request.urlopen(base + "/downloads/ItemdexSync.zip", timeout=10) as r:
                    archive = zipfile.ZipFile(io.BytesIO(r.read()))
            self.assertEqual(archive.read("Itemdex Sync/site.txt").decode().strip(), "https://itemdex.example")
            req = urllib.request.Request(base + "/downloads/ItemdexSync.zip", headers={"X-Forwarded-Proto": "https", "Host": "my.site"})
            with urllib.request.urlopen(req, timeout=10) as r:  # behind a host's proxy
                self.assertEqual(zipfile.ZipFile(io.BytesIO(r.read())).read("Itemdex Sync/site.txt").strip(), b"https://my.site")
        finally:
            server.shutdown()
            server.server_close()


class SimilarTests(unittest.TestCase):
    """Data.lua's similar table: random-suffix gear grouped by suffix stats, slot, armor or weapon
    type and quality, per item level (the same added stats) and required level."""
    EAGLE, EAGLE_SMALLER, TIGER = 12718, 12945, 12727  # "of the Eagle" at 66.66% of the budget, and at 48%
    OWL, OWL_TWIN = 12691, 13202                         # two "of the Owl" ids with the same stats and shares

    def test_groups_by_suffix_stats_slot_type_and_level(self):
        with tempfile.TemporaryDirectory() as tmp:
            settings = Settings(db_path=Path(tmp) / "s.db", min_samples=3)
            conn = db.connect(settings.db_path)
            leather = {"class_id": 4, "subclass_id": 2, "quality": "UNCOMMON"}
            items.save_items(conn, [
                {"id": 60, "name": "Gypsy Tunic", "inventory_type": "CHEST", "required_level": 15, "item_level": 20, **leather},
                {"id": 61, "name": "Scouting Robe", "inventory_type": "ROBE", "required_level": 17, "item_level": 22, **leather},
                {"id": 62, "name": "Ridgeback Tunic", "inventory_type": "CHEST", "required_level": 30, "item_level": 35, **leather},
                {"id": 63, "name": "Mail Vest", "inventory_type": "CHEST", "required_level": 15, "item_level": 20, "class_id": 4,
                 "subclass_id": 3, "quality": "UNCOMMON"},
                {"id": 64, "name": "Plain Tunic", "inventory_type": "CHEST", "required_level": 15, "item_level": 20, **leather},
                {"id": 65, "name": "Unseen Tunic", "inventory_type": "CHEST", "required_level": 15, "item_level": 20, **leather},
                {"id": 66, "name": "Silk Robe", "inventory_type": "ROBE", "required_level": 15, "item_level": 20, "class_id": 4,
                 "subclass_id": 1, "quality": "UNCOMMON"},
                {"id": 67, "name": "Owl Tunic", "inventory_type": "CHEST", "required_level": 16, "item_level": 21, **leather},
                {"id": 68, "name": "Wise Tunic", "inventory_type": "CHEST", "required_level": 16, "item_level": 21, **leather},
                # an Eagle tunic one item level up: a point more of each stat, so not the same
                {"id": 69, "name": "Hunting Tunic", "inventory_type": "CHEST", "required_level": 16, "item_level": 21, **leather},
            ])
            source = db.upsert_source(conn, "forever:110", "PvP · Alliance", "house", house_id=110,
                                      ruleset="pvp", faction="alliance")["id"]

            def gear(aid, item, price, suffix=None):
                a = {"id": aid, "item": {"id": item}, "buyout": price, "quantity": 1, "time_left": "VERY_LONG"}
                if suffix:
                    a["item"]["bonus_lists"] = [suffix]
                return a
            for hour in range(5):  # five hours for regular prices; the robe sells, a cheaper one shows up last
                listed = [gear(1, 60, 20_000, self.EAGLE), gear(3, 62, 50_000, self.EAGLE),
                          gear(4, 63, 15_000, self.EAGLE), gear(5, 64, 9_000), gear(6, 60, 40_000, self.TIGER),
                          gear(8, 66, 12_000, self.EAGLE), gear(9, 67, 18_000, self.OWL),
                          gear(10, 68, 16_000, self.OWL_TWIN), gear(11, 69, 26_000, self.EAGLE)]
                listed.append(gear(2, 61, 30_000, self.EAGLE_SMALLER) if hour < 4 else gear(7, 61, 24_000, self.EAGLE_SMALLER))
                collect.ingest(conn, source, listed, NOW + hour * 3600, settings)
            db.variant_ids(conn, [(65, str(self.EAGLE), 0)])  # known, but neither priced nor listed here
            prices = addon.price_table(conn, source)
            table = addon.similar_table(conn, source, prices)

            eagle = table["4:2:INVTYPE_CHEST:2:12718"]  # leather chests of the Eagle, the 66.66% size
            self.assertEqual(sorted(eagle), [20, 21, 35])  # by item level: the same added stats
            self.assertEqual(eagle[20], {15: {"n": 1, "avg": prices["60:12718"], "low": 20_000, "key": "60:12718",
                                              "name": "Gypsy Tunic of the Eagle"}})
            self.assertEqual((sorted(eagle[21]), eagle[21][16]["name"]), ([16], "Hunting Tunic of the Eagle"))
            # the smaller Eagle is its own group (the robe counts as a chest): same name, fewer stats
            smaller = table["4:2:INVTYPE_CHEST:2:12945"]
            self.assertEqual((sorted(smaller), smaller[22][17]["low"], smaller[22][17]["name"]),
                             ([22], 24_000, "Scouting Robe of the Eagle"))  # the cheapest listed now, not its average
            self.assertIn("4:1:INVTYPE_CHEST:2:12718", table)  # cloth is its own group...
            self.assertIn("4:3:INVTYPE_CHEST:2:12718", table)  # ...and so is mail
            self.assertIn("4:2:INVTYPE_CHEST:2:12727", table)  # of the Tiger
            owls = table["4:2:INVTYPE_CHEST:2:12691"]          # the two Owl ids are one group
            self.assertEqual((owls[21][16]["n"], owls[21][16]["low"], owls[21][16]["name"]),
                             (2, 16_000, "Wise Tunic of the Owl"))
            # and the next cheapest, another item, for when the addon prices the cheapest one itself
            self.assertEqual((owls[21][16]["low2"], owls[21][16]["key2"], owls[21][16]["name2"]),
                             (18_000, "67:12691", "Owl Tunic of the Owl"))
            self.assertNotIn("low2", eagle[20][15])  # only one listed
            self.assertEqual(len(table), 6)  # no suffix: not grouped; the unseen tunic adds nothing

            text = addon.data_file(conn, source, [], 0, now=NOW)
            self.assertIn(f" listed = {NOW + 4 * 3600},", text)
            self.assertIn(" same_stats = {\n  [13060] = 13025,\n  [13202] = 12691,\n },", text)
            self.assertIn(" similar_v = 2,", text)
            self.assertIn('  ["4:2:INVTYPE_CHEST:2:12718"] = { [20] = { [15] = { n = 1, avg = '
                          f'{prices["60:12718"]}, low = 20000, key = "60:12718", name = "Gypsy Tunic of the Eagle" }} }}, '
                          '[21] = { [16] = {', text)
            self.assertEqual(lua_balance(text), [])
            conn.close()

    def test_group_names_match_the_game(self):
        self.assertEqual(addon.equip_slot("TWOHWEAPON"), "INVTYPE_2HWEAPON")
        self.assertEqual(addon.equip_slot("ROBE"), "INVTYPE_CHEST")
        self.assertEqual(addon.equip_slot("FINGER"), "INVTYPE_FINGER")
        self.assertIsNone(addon.equip_slot("NON_EQUIP"))
        self.assertEqual(addon.similar_group(2, 7, "WEAPON", "RARE", 12727), "2:7:INVTYPE_WEAPON:3:12727")
        self.assertEqual(addon.similar_group(4, 2, "CHEST", "UNCOMMON", 13202), "4:2:INVTYPE_CHEST:2:12691")
        self.assertIsNone(addon.similar_group(4, 2, "CHEST", "UNCOMMON", None))  # no suffix
        self.assertIsNone(addon.similar_group(4, 2, "CHEST", "UNCOMMON", 5250))  # a bonus id that isn't one
        self.assertIsNone(addon.similar_group(4, None, "CHEST", "UNCOMMON", 12727))


if __name__ == "__main__":
    unittest.main()
