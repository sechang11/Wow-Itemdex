"""Item tooltips: built from Blizzard's preview_item, stored with the item, served per variant."""
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import db, items  # noqa: E402
from itemdex.config import Settings  # noqa: E402
from itemdex.web import Api  # noqa: E402

CLOAK = {
    "id": 50, "name": "Abjurer's Cloak", "quality": {"type": "UNCOMMON"}, "level": 40, "required_level": 35,
    "item_class": {"id": 4, "name": "Armor"}, "item_subclass": {"id": 1, "name": "Cloth"},
    "inventory_type": {"type": "CLOAK", "name": "Back"}, "sell_price": 901,
    "preview_item": {
        "binding": {"type": "ON_EQUIP", "name": "Binds when equipped"},
        "inventory_type": {"type": "CLOAK", "name": "Back"}, "item_subclass": {"name": "Cloth"},
        "is_subclass_hidden": True,
        "armor": {"value": 31, "display": {"display_string": "31 Armor"}},
        "stats": [{"type": {"type": "STAMINA"}, "value": 5, "display": {"display_string": "+5 Stamina"}}],
        "spells": [{"description": "Equip: Increases your chance to dodge an attack by 1%."}],
        "durability": {"value": 35, "display_string": "Durability 35 / 35"},
        "requirements": {"level": {"value": 35, "display_string": "Requires Level 35"}},
        "description": "Worn by the wise.",
    },
}


class TooltipTests(unittest.TestCase):
    def test_lines_from_preview_item(self):
        self.assertEqual(items.tooltip_lines(CLOAK["preview_item"], "en_US"), [
            ["Binds when equipped", "", ""],
            ["Back", "", ""],  # subclass hidden, as the game does for cloaks
            ["31 Armor", "", ""],
            ["+5 Stamina", "", ""],
            ["Equip: Increases your chance to dodge an attack by 1%.", "", "green"],
            ["Durability 35 / 35", "", ""],
            ["Requires Level 35", "", ""],
            ['"Worn by the wise."', "", "yellow"],
        ])
        self.assertEqual(items.tooltip_lines(None, "en_US"), [])

    def test_stored_with_the_item_and_never_older_than_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            conn = db.connect(Path(tmp) / "t.db")
            items.save_items(conn, [items.parse_item(CLOAK, "en_US", full=True)])
            stored = conn.execute("SELECT tooltip FROM items WHERE id = 50").fetchone()[0]
            # a search result carries no tooltip: the stored one goes, to be fetched fresh, rather
            # than outliving the item's updated_at (Blizzard's 30-day limit)
            items.save_items(conn, [items.parse_item(CLOAK, "en_US")])
            after_search = conn.execute("SELECT tooltip FROM items WHERE id = 50").fetchone()[0]
            conn.close()
        self.assertEqual(json.loads(stored)[0], ["Binds when equipped", "", ""])
        self.assertIsNone(after_search)

    def test_served_with_suffix_or_from_what_we_know(self):
        with tempfile.TemporaryDirectory() as tmp:
            settings = Settings(db_path=Path(tmp) / "t.db")
            conn = db.connect(settings.db_path)
            items.save_items(conn, [items.parse_item(CLOAK, "en_US", full=True),
                                    {"id": 2589, "name": "Linen Cloth", "class_id": 7, "class_name": "Trade Goods",
                                     "subclass_name": "Cloth", "inventory_type": "NON_EQUIP", "item_level": 5}])
            tiger = db.variant_ids(conn, [(50, "12727", 0)])[(50, "12727", 0)]
            conn.close()
            api = Api(settings)
            cloak = api.handle("tooltip", {"item": "50", "variant": str(tiger)})
            linen = api.handle("tooltip", {"item": "2589"})
        self.assertEqual(cloak["name"], "Abjurer's Cloak of the Tiger")
        self.assertEqual(cloak["suffix_stats"], ["Agility", "Strength"])
        self.assertEqual(cloak["lines"][2], ["31 Armor", "", ""])
        self.assertEqual(cloak["sell_price"], 901)
        self.assertEqual(linen["lines"], [["Cloth", "", ""], ["Item Level 5", "", ""]])  # no tooltip stored yet


if __name__ == "__main__":
    unittest.main()
