"""Random suffix names for WoW: Forever bonus IDs (suffixes.py) and where they show up."""
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import analyze, collect, db, items, suffixes  # noqa: E402
from itemdex.config import Settings  # noqa: E402
from itemdex.web import Api  # noqa: E402


class LookupTests(unittest.TestCase):
    def test_names_from_the_client_tables(self):
        self.assertEqual(suffixes.of_key("12727"), "of the Tiger")
        self.assertEqual(suffixes.of_key("5250:12751"), "of the Bandit")  # other bonus IDs around it
        self.assertIsNone(suffixes.of_key("5250"))
        self.assertIsNone(suffixes.of_key("r-19"))  # Classic Era's random enchant ids are something else
        self.assertEqual(suffixes.other_ids("5250:12751"), ["5250"])

    def test_names_and_variant_labels(self):
        self.assertEqual(analyze.display_name("Abjurer's Cloak", 1, bonus_key="12727"), "Abjurer's Cloak of the Tiger")
        self.assertEqual(analyze.display_name(None, 7, bonus_key="12727"), "Item #7 of the Tiger")
        self.assertEqual(analyze.variant_label("12727", 0), "")  # the suffix is in the name instead
        self.assertEqual(analyze.variant_label("5250:12727", 0), "bonus 5250")
        self.assertEqual(analyze.variant_label("r-19", 0), "bonus r-19")
        self.assertEqual(analyze.variant_label("", 5), "battle pet")

    def test_rebuild_reads_the_newest_build(self):
        builds = {"wowf": [{"version": "1.60.1.1", "created_at": "2026-11-01"},
                           {"version": "1.60.1.2", "created_at": "2026-12-01"}]}
        tables = {
            "ItemBonus": "ID,Value_0,Value_1,Value_2,Value_3,ParentItemBonusListID,Type,OrderIndex\n"
                         "1,3,6666,0,0,500,2,0\n"     # a stat: not a name
                         "2,900,0,0,0,500,5,1\n"      # bonus 500 is "of the Tiger"
                         "3,901,0,0,0,501,5,0\n"      # a placeholder name
                         "4,902,0,0,0,502,4,0\n",     # a description, not a suffix
            "ItemNameDescription": "ID,Description_lang,Color\n900,of the Tiger,0\n901,Test,0\n902,Heroic,0\n",
        }
        asked = []

        def fetch(url):
            asked.append(url)
            if url.endswith("/api/builds"):
                return json.dumps(builds).encode()
            return tables[url.split("/db2/")[1].split("/")[0]].encode()

        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "suffixes.json"
            found = suffixes.rebuild(path=path, fetch=fetch, log=lambda *_: None)
            data = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(found, 1)
        self.assertEqual(data["suffixes"], {"500": "of the Tiger"})
        self.assertEqual(data["budgets"], {"500": [[3, 6666]]})  # Agility, two thirds of the item's budget
        self.assertTrue(all("build=1.60.1.2" in url for url in asked[1:]))

    def test_suffixes_are_grouped_by_their_stats_not_their_name(self):
        # "of the Eagle" comes in six sizes: 12718 adds 66.66% of the budget as Intellect and as Stamina,
        # 12945 only 48%. Each is its own group
        self.assertEqual(suffixes.of_key("12718"), suffixes.of_key("12945"))
        self.assertEqual((suffixes.stat_group(12718), suffixes.stat_group(12945)), (12718, 12945))
        # two "of the Owl" ids with the same stats and shares are one group, under the lower id
        self.assertEqual(suffixes.stat_group(13202), 12691)
        self.assertEqual(suffixes.twins(), {13060: 13025, 13202: 12691})
        self.assertIsNone(suffixes.stat_group(5250))  # not a suffix
        self.assertIsNone(suffixes.stat_group(None))


class SiteTests(unittest.TestCase):
    """Names with suffixes on the auction house pages, the item page and in searches."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        settings = Settings(db_path=Path(cls.tmp.name) / "s.db")
        conn = db.connect(settings.db_path)
        items.save_items(conn, [{"id": 50, "name": "Abjurer's Cloak", "quality": "UNCOMMON", "class_id": 4,
                                 "class_name": "Armor", "subclass_id": 1, "subclass_name": "Cloth",
                                 "inventory_type": "CLOAK", "item_level": 40, "required_level": 35, "sell_price": 900}])
        sid = db.upsert_source(conn, "forever:111", "Normal · Alliance", "house", house_id=111,
                               ruleset="normal", faction="alliance")["id"]
        cloak = lambda n, bonus: {"id": n, "item": {"id": 50, "bonus_lists": bonus}, "buyout": 40_000 + n,  # noqa: E731
                                  "quantity": 1, "time_left": "LONG"}
        collect.ingest(conn, sid, [cloak(1, [12727]), cloak(2, [12751]), cloak(3, [])], 1_700_000_000, settings)
        conn.close()
        cls.api = Api(settings)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def names(self, route="ah/auctions", **q):
        return [r["name"] for r in self.api.handle(route, q)["results"]]

    def test_names_carry_the_suffix(self):
        expected = ["Abjurer's Cloak", "Abjurer's Cloak of the Bandit", "Abjurer's Cloak of the Tiger"]
        self.assertEqual(self.names(), expected)
        self.assertEqual(self.names("ah"), expected)  # one row per item
        self.assertEqual({r["variant"] for r in self.api.handle("ah", {})["results"]}, {""})
        markets = self.api.handle("item", {"id": "50"})["markets"]
        self.assertEqual(sorted((m["suffix"] or "", m["name"]) for m in markets), [
            ("", "Abjurer's Cloak"), ("of the Bandit", "Abjurer's Cloak of the Bandit"),
            ("of the Tiger", "Abjurer's Cloak of the Tiger")])

    def test_search_finds_the_suffix(self):
        self.assertEqual(self.names(q="tiger"), ["Abjurer's Cloak of the Tiger"])
        self.assertEqual(self.names(q="cloak of the b"), ["Abjurer's Cloak of the Bandit"])
        self.assertEqual(self.names(q="abjurer's cloak of the tiger", exact="1"), ["Abjurer's Cloak of the Tiger"])
        self.assertEqual(len(self.names(q="Abjurer's Cloak", exact="1")), 3)  # the base name finds every suffix
        self.assertEqual(self.names("ah", q="bandit"), ["Abjurer's Cloak of the Bandit"])


if __name__ == "__main__":
    unittest.main()
