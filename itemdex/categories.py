"""The in-game auction house's categories: their order, their names and what each one holds.

Taken from WoW: Forever's own auction house (Blizzard_AuctionHouseUI/Camelot/Blizzard_AuctionData.lua
in the game's UI code): Weapons, Armor, Containers, Consumables, Trade Goods, Projectile, Recipes,
Quest Items, Miscellaneous, WoW Token. The game files quivers and ammo pouches under Containers, and
cloaks and shields under Armor › Miscellaneous. Classes Forever doesn't have (Gems, Glyphs, Battle
Pets...) keep retail's places, for the other flavors. Where the game nests subcategories under a
heading (Weapons › One-Handed › Daggers), the site lists them flat, in the same order.
"""
from __future__ import annotations

CONSUMABLE, CONTAINER, WEAPON, ARMOR, RECIPE, QUIVER = 0, 1, 2, 4, 9, 11  # Blizzard's item class ids
SHIELD = 6  # armor subclass
QUIVER_SUB = 100  # quivers and ammo pouches are Containers' subcategories 100 + their own subclass id

CLASSES = [  # (item class id, name in game), in the game's order
    (2, "Weapons"), (4, "Armor"), (1, "Containers"), (3, "Gems"), (8, "Item Enhancements"), (0, "Consumables"),
    (16, "Glyphs"), (7, "Trade Goods"), (6, "Projectile"), (9, "Recipes"), (19, "Profession Equipment"),
    (17, "Battle Pets"), (12, "Quest Items"), (15, "Miscellaneous"),
    (5, "Reagents"), (13, "Keys"),  # no category in game: only its name search finds these
    (18, "WoW Token"),
]
NAMES = dict(CLASSES)
_RANK = {class_id: n for n, (class_id, _) in enumerate(CLASSES)}

# Subcategories in the game's order, by subclass id. Any others follow, by id.
SUBCLASS_ORDER = {
    WEAPON: [0, 4, 7, 15, 13, 19,  # one-handed: axes, maces, swords, daggers, fist weapons, wands
             1, 5, 8, 6, 10,       # two-handed: axes, maces, swords, polearms, staves
             2, 18, 3, 16,         # ranged: bows, crossbows, guns, thrown
             20, 14],              # fishing poles, other
    ARMOR: [4, 3, 2, 1, 8, 7, 9, 0],  # plate, mail, leather, cloth, idols, librams, totems, miscellaneous
    CONTAINER: [0, 1, QUIVER_SUB + 2, QUIVER_SUB + 3,  # bag, soul bag, quiver, ammo pouch
                2, 3, 4, 6, 7, 9, 10, 11],  # profession bags: herb, enchanting, engineering, mining,
                                            # leatherworking, tackle box, cooking, reagent
    CONSUMABLE: [0, 1, 2, 3, 4, 5, 7, 6, 8],  # item enhancements come right after bandages
}
# The game's names where Blizzard's item data has others: it calls a one-handed axe and a
# two-handed one both "Axe".
SUBCLASS_NAMES = {
    (WEAPON, 0): "One-Handed Axes", (WEAPON, 1): "Two-Handed Axes", (WEAPON, 2): "Bows", (WEAPON, 3): "Guns",
    (WEAPON, 4): "One-Handed Maces", (WEAPON, 5): "Two-Handed Maces", (WEAPON, 6): "Polearms",
    (WEAPON, 7): "One-Handed Swords", (WEAPON, 8): "Two-Handed Swords", (WEAPON, 9): "Warglaives",
    (WEAPON, 10): "Staves", (WEAPON, 13): "Fist Weapons", (WEAPON, 14): "Miscellaneous", (WEAPON, 15): "Daggers",
    (WEAPON, 16): "Thrown", (WEAPON, 17): "Spears", (WEAPON, 18): "Crossbows", (WEAPON, 19): "Wands",
    (WEAPON, 20): "Fishing Poles",
    (ARMOR, 0): "Miscellaneous", (ARMOR, 7): "Librams", (ARMOR, 8): "Idols", (ARMOR, 9): "Totems",
}
# Armor slots in the game's order: under Plate, Mail, Leather and Cloth, and under Miscellaneous.
ARMOR_SLOTS = ["HEAD", "SHOULDER", "CHEST", "WAIST", "LEGS", "FEET", "WRIST", "HAND", "RELIC"]
MISC_SLOTS = ["NECK", "CLOAK", "FINGER", "TRINKET", "HOLDABLE", "SHIELD", "BODY"]

# The class and subclass the game files an item under (SQL on items as i; NULL without item data).
CLASS_SQL = f"(CASE WHEN i.class_id = {QUIVER} THEN {CONTAINER} ELSE i.class_id END)"
SUBCLASS_SQL = (f"(CASE WHEN i.class_id = {QUIVER} THEN {QUIVER_SUB} + i.subclass_id "
                f"WHEN i.class_id = {ARMOR} AND (i.inventory_type = 'CLOAK' OR i.subclass_id = {SHIELD}) THEN 0 "
                f"ELSE i.subclass_id END)")


def ah_class(class_id):
    """The category the game files an item class under."""
    return CONTAINER if class_id == QUIVER else class_id


def class_order(class_id) -> tuple:
    """Sort key: the game's order, then classes it doesn't list, then items not in item data (-1)."""
    return class_id == -1, _RANK.get(class_id, len(CLASSES)), class_id


def subclass_order(class_id, subclass_id) -> tuple:
    """Sort key for a category's subcategories, as the game lists them."""
    if class_id == RECIPE:
        return 0, subclass_id == 0, subclass_id  # by profession, books last
    order = SUBCLASS_ORDER.get(class_id) or []
    return (0, False, order.index(subclass_id)) if subclass_id in order else (1, False, subclass_id)


def slot_order(subclass_id, slot: str, fallback: list) -> tuple:
    """Sort key for the slots under an armor subcategory; `fallback` (all slots in body order)
    places any the game doesn't list."""
    order = MISC_SLOTS if subclass_id == 0 else ARMOR_SLOTS
    return (0, order.index(slot)) if slot in order else (1, fallback.index(slot) if slot in fallback else 0)


def condition(class_id: int, subclass_id: int | None = None) -> str:
    """SQL condition on items (as i) for one of the game's categories. The ids are inlined, so
    they must be ints."""
    class_id = int(class_id)
    if class_id == CONTAINER and subclass_id is not None and int(subclass_id) >= QUIVER_SUB:
        return f"(i.class_id = {QUIVER} AND i.subclass_id = {int(subclass_id) - QUIVER_SUB})"
    members = f"i.class_id IN ({CONTAINER}, {QUIVER})" if class_id == CONTAINER else f"i.class_id = {class_id}"
    if subclass_id is None:
        return f"({members})"
    return f"({members} AND {SUBCLASS_SQL} = {int(subclass_id)})"
