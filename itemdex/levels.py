"""Three ways to see that something is cheap, and which of them say so ("ways"):

  usual    far under its own usual price: the first test, which every deal has to pass if we know that price
  levels   way under the same suffix a level down and a level up: the same kind of green (suffix stats, slot, armor
           or weapon type, quality) with the nearest required level under its own, and the nearest over it
  others   way under what the others for sale ask: three are listed and one costs far less than the other two

The last two are how players shop. Tried on real prices before they went in (Alliance, 17 to 22 December 2026: every
new cheapest listing of 2,602 greens, 29,431 in all, against what the middle one of the week's sales went for). A real
bargain here leaves 30% or more after the auction house's cut. Alone they don't do: of what was 30% or more under the
next one for sale 24% were real, under the levels around it 49%, and of what was cheap that way but not against its own
usual price, 1% and 2%. On top of the usual price they sort the real bargains from the rest: of the greens at a deal
price by the first test 31% were real when only that one said cheap, 52% when two did, 91% when all three did.

They also find what the first test can't: a green whose own price nobody can trust (one or two listed at a time, too
few sold near it), or that's too new to have one, was never a deal. The levels around it say what to count on
(careful): of those that flags, worth 1g or more, 78% were real bargains and 14% lost money.
"""
from __future__ import annotations

import math

from . import categories, suffixes

WAY = 0.30        # "way cheaper": this much under the cheaper of the levels around it, or under the others, or more
REACH = 10        # how many levels away the next one down or up may be (as good a measure at 7 to 10 as at 1 to 4)
FEW_SALES = 3     # a neighbour with this many sales or more this week is worth what the middle one went for...
OWN_SHARE = 0.95  # ...else this share of its regular price, if that's proven: where such greens sell
# What to count on for a green without a price of its own to trust: the least of these. Its own unproven price is
# about twice what such greens sell for, and the ones that look cheapest are the ones we're most wrong about.
CAREFUL_OWN = 0.60    # of its own unproven usual price
CAREFUL_LEVEL = 0.75  # of the cheaper of the levels around it
SLOTS = {"ROBE": "CHEST"}  # worn in the same place


def family(class_id, subclass_id, inventory_type, quality, bonus_key) -> tuple | None:
    """What the levels around a green have to share with it, or None for what has no suffix (or isn't gear)."""
    stats = suffixes.stat_group(suffixes.suffix_id(bonus_key))
    if stats is None or class_id not in (categories.WEAPON, categories.ARMOR) or not inventory_type:
        return None
    return class_id, subclass_id, SLOTS.get(inventory_type, inventory_type), quality, stats


def trusted(normal, proven, sale_price, sold) -> float | None:
    """What a green is worth by its own record, or None when that proves nothing."""
    if sale_price and (sold or 0) >= FEW_SALES:
        return sale_price
    return normal * OWN_SHARE if normal and proven else None


def around(conn, worth: dict, wanted) -> dict[int, tuple[int | None, int | None, int | None, int | None]]:
    """{variant: (the one a level down, what it's worth, the one a level up, what that's worth)} for the `wanted`
    variants that are greens with a suffix and have at least one of the two. `worth`: {variant: trusted}. Of several
    on the same level, the cheapest: that's the one a buyer would take instead."""
    families: dict[tuple, dict[int, tuple[float, int]]] = {}
    asked = []
    for vid, bonus_key, class_id, subclass_id, inv, quality, level in conn.execute(
            "SELECT v.id, v.bonus_key, i.class_id, i.subclass_id, i.inventory_type, i.quality, i.required_level "
            "FROM variants v JOIN items i ON i.id = v.item_id "
            f"WHERE v.suffix IS NOT NULL AND v.pet_species = 0 AND i.class_id IN ({categories.WEAPON}, {categories.ARMOR}) "
            "AND i.required_level IS NOT NULL"):
        value, want = worth.get(vid), vid in wanted
        if not value and not want:
            continue
        key = family(class_id, subclass_id, inv, quality, bonus_key)
        if key is None:
            continue
        if want:
            asked.append((vid, key, level))
        if value:
            cheapest = families.setdefault(key, {})
            if level not in cheapest or (value, vid) < cheapest[level]:
                cheapest[level] = (value, vid)
    out = {}
    for vid, key, level in asked:
        known = families.get(key)
        if not known:
            continue
        down = max((at for at in known if level - REACH <= at < level), default=None)
        up = min((at for at in known if level < at <= level + REACH), default=None)
        if down is None and up is None:
            continue
        low, high = known.get(down), known.get(up)
        out[vid] = (low[1] if low else None, round(low[0]) if low else None,
                    high[1] if high else None, round(high[0]) if high else None)
    return out


def careful(normal, sale_price, below, above) -> int | None:
    """What to count on for a green without a price of its own to trust: by the levels around it, never over its own
    average (a share of its unproven usual price, or what its few sales fetched). None without both levels."""
    if not below or not above:
        return None
    return int(min([CAREFUL_LEVEL * min(below, above)] + ([CAREFUL_OWN * normal] if normal else [])
                   + ([sale_price] if sale_price else [])))


def capped(price, below, above) -> int:
    """A green's own regular price, never over the middle of the two levels around it, when both are known. Of the ones
    worth buying by their own price 40% were real bargains, of those left with this 66%, and of those that go 29%."""
    return int(min(price, math.sqrt(below * above))) if below and above else int(price)


def others(summary) -> int | None:
    """What the others for sale ask: the next cheapest one, or for what's listed by the dozen, where the rest starts
    (stats.summarize's gap_ref). None when there's nobody else, or everybody asks the same."""
    if len(summary.levels) < 2:
        return None
    return summary.levels[1][0] if summary.auctions == 2 else summary.gap_ref


def ways(r, discount: float = 0.25) -> dict:
    """What a row of `current` says about its cheapest one: {"usual", "levels", "others"}, each None when there's nothing
    to compare with, else {"cheap": does it say cheap, "off": how far under (negative: over), and the prices}.
    `discount`: how far under its usual price counts (as for a deal: Settings.deal_discount)."""
    price, normal, below, above, rest = r["min_price"], r["normal"], r["below"], r["above"], r["others"]
    out: dict = {"usual": None, "levels": None, "others": None}
    if normal:
        off = 1 - price / normal
        out["usual"] = {"cheap": off >= discount, "off": off, "price": normal, "proven": bool(r["proven"])}
    if below and above:
        off = 1 - price / min(below, above)
        out["levels"] = {"cheap": off >= WAY, "off": off, "below": {"variant_id": r["below_id"], "price": below},
                         "above": {"variant_id": r["above_id"], "price": above}}
    if rest:
        off = 1 - price / rest
        out["others"] = {"cheap": off >= WAY, "off": off, "price": rest, "listed": r["auctions"] - 1}
    return out


# The same count, in SQL on `current` as c (:discount as in ways).
COUNT_SQL = (f"(COALESCE(c.discount >= :discount, 0) + COALESCE(c.min_price <= {1 - WAY} * MIN(c.below, c.above), 0) "
             f"+ COALESCE(c.min_price <= {1 - WAY} * c.others, 0))")


def count(found: dict) -> int:
    """How many of the ways say cheap."""
    return sum(1 for w in found.values() if w and w["cheap"])


def name_levels(conn, rows: list[dict]) -> None:
    """Put the names and required levels of the levels around it on each row's "ways"."""
    sides = [w[side] for r in rows if (w := (r.get("ways") or {}).get("levels")) for side in ("below", "above")]
    ids = sorted({s["variant_id"] for s in sides})
    found = {}
    for start in range(0, len(ids), 900):
        chunk = ids[start:start + 900]
        for vid, item_id, suffix, name, level in conn.execute(
                "SELECT v.id, v.item_id, v.suffix, i.name, i.required_level FROM variants v LEFT JOIN items i ON i.id = v.item_id "
                f"WHERE v.id IN ({', '.join('?' * len(chunk))})", chunk):
            found[vid] = {"item_id": item_id, "level": level, "name": f"{name or f'Item #{item_id}'} {suffix or ''}".strip()}
    for s in sides:
        s.update(found.get(s["variant_id"]) or {"item_id": None, "level": None, "name": ""})
