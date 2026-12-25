"""Buying to resell: does it sell, what do the auction house's fees take, and is the margin worth
the clicks? Then, when the list is longer than the budget or the bags allow, what to buy first.

  sell chance   of an item's auctions that ended while priced fairly (0.9 to 1.1 times its regular
                price, sales.PRICE_EDGES) over the last two weeks, the share that were bought. An
                item with few ended auctions leans on similar ones (demand_key): gear with a random
                suffix (nearly always greens) on the same suffix stats, slot, armor or weapon type
                and level bracket; other gear, which is just the item, on the same slot, type,
                quality and level bracket; then everything on its category, and that on the house.
                Each house is its own market: Alliance and Horde don't share buyers.
  deposit       every listing pays a deposit, a share of the item's vendor price by how long the
                auction runs, handed back only if it sells (DEPOSIT: Classic's rates; the addon
                shows the real one before each post).
  resale price  what it sells for: its average sale price over the week when enough sold, else a
                regular price that a market or sales back. Never above the cheapest listing left
                once the lot is bought (that one sells first: we'd post 1c under it). Gear with
                few sales of its own resells at most at GROUP_CAP times what similar gear goes for,
                and with too few similar items to check against, its price is unproven: one sale
                (or a cancel that looked like one) at an asking price proves little.
  the levels    a green with few sales of its own is also held against the same suffix a level down and
                a level up (levels.py): it never counts on more than the middle of the two. And one
                without any price to trust, which this list used to skip, gets a careful one from them.
  expected net  what one unit brings back: its resale price after the cut if it sells within TRIES
                listings, each unsold listing losing its deposit, else what a vendor pays for it. What
                the addon sends straight to a vendor (addon.to_vendor) is worth what one pays. (While others ask
                more than usual it may go up for that, but this list doesn't count on it.)
  the cut-offs  buy at most where the expected net beats the price by MIN_RETURN (a share: prices
                move and estimates miss), and only lots that make MIN_GAIN or more in all (an
                amount: each lot is about four clicks and a trip to the mailbox). The page can ask
                for others (plan's min_return and min_gain), and compare what several would leave.
  priority      expected profit for the share of the budget and of the bag space a lot takes.
"""
from __future__ import annotations

import math
import statistics

from . import addon, analyze, categories, levels, sales, suffixes

GEAR = (categories.WEAPON, categories.ARMOR)

FAIR = (2, 3)        # price buckets 0.9-1.0x and 1.0-1.1x the regular price: what a fair listing does
TRIES = 3            # listings before giving up and selling to a vendor
MIN_SELL = 0.20      # a fairly priced listing must sell at least this often: else it doesn't sell
# The cut-offs the page starts with; it can ask for others. From the live Alliance list on 2026-12-19:
# lots returning 15% to 30% took half its gold for under a quarter of its profit, and a resale price a
# tenth lower than it looked (prices move, estimates miss) eats most of a 15% margin; lots making under
# 25 silver were 44% of the clicks (buy, confirm, take it from the mail, post) for 15% of the profit.
MIN_RETURN = 0.30    # expected profit at least 30% of what a unit costs...
MIN_GAIN = 2500      # ...and at least 25 silver for the whole lot
LOOK = 0.15          # listed this much under what reselling brings back, or more: worth a look, even if it fails
CUTOFFS = ((0.15, 0.30, 0.50, 1.00), (1000, 2500, 5000, 10_000))  # the returns and gains plan(compare=True) tries
MAX_RETURN, MAX_GAIN = 10.0, 10_000_000  # the most a cut-off may ask for: 1000% back, 1,000 gold a lot
HOURS = (2, 8, 24)   # WoW: Forever's auction lengths
# The deposit, as a share of the vendor price, by auction length: faction houses and the neutral
# (Blackwater) ones, as Classic charged them. Lost when the auction doesn't sell.
DEPOSIT = {False: {2: 0.05, 8: 0.20, 24: 0.60}, True: {2: 0.75, 8: 1.50, 24: 3.00}}
ITEM_WEIGHT = 4       # how many ended auctions of its group an item's own are weighed against...
GROUP_WEIGHT = 10     # ...and a group's against its category's, and a category's against the house's
LEVEL_BRACKET = 10    # gear's required levels pooled together: 10-19, 20-29...
WEEK_SHARE = 0.25     # buy no more than a quarter of what sells in a week: we're one seller among many
RESET_AUCTIONS = 3    # buying out a stackable good's whole market of this many auctions or more is a reset
GROUP_CAP = 1.5       # gear with under sales.MIN_SALES sales a week resells at most at 1.5x similar gear's median...
GROUP_MIN = 3         # ...when at least 3 similar items (itself included) have a price; fewer: its price is unproven
LIMIT = 300           # most lots one plan lists
# Ready-made lists out of the lots that pass, each fitted to a budget and the bag space (basket).
# Picked on the live Alliance list of 2026-12-19 so they differ: few goods sit this far under their
# price, so a basket of goods was nearly always empty. `sure`: only what sells for sure (is_sure);
# `per_lot`: the biggest profit per lot first, not the best for what it uses up; `gold` and `lots`: at
# most that much, that many.
BASKETS = (
    {"key": "best", "name": "Most profit", "text": "The most gold for your budget and bag space, out of everything on the list."},
    {"key": "sure", "name": "Surest sellers", "sure": True,
     "text": "Only items with a good record of their own: 5 or more sold this week, and at least 60% of their auctions "
             "sell. Less profit, fewer surprises."},
    {"key": "clicks", "name": "Fewest clicks", "per_lot": True,
     "text": "The biggest profit per lot, so fewer buys and posts for your time."},
    {"key": "try", "name": "First try", "sure": True, "gold": 10_000, "lots": 5,
     "text": "Up to five cheap, sure lots for at most 1g: enough to learn the addon, little to lose."},
)
# The automatic list (quick): what Itemdex Sync gives the game unless you pick a list yourself. It's made
# for gold that comes back fast, after bags filled up with what the other lists bought (2026-12-22):
QUICK_SELL = 0.40     # only what sells at least this often per listing: 42 of 49 lots, and 60g of 76g profit...
QUICK_DAYS = 0.5      # ...of a stackable good no more than sells in half a day...
QUICK_STACKS = 4      # ...or fills this many bag slots (a list once offered 3,053 cookies: 153 slots)
QUICK_LOTS = 40       # the most lots on it
QUICK_HOURS = 24      # the auctions it counts on, as the addon posts them since 3.1: with a visit or two a day
                      # six in ten of these sell, of 8-hour ones four in ten
# ...and nothing the addon would hold back as soon as it's bought (addon.would_wait): with the next cheapest one listed
# under its average, or no average to go by yet, it would only fill the bags (3 of 29 lots on 22 December 2026).
QUICK = {"key": "auto", "name": "Fast money",
         "text": "What sells often, a little of each, so your gold keeps coming back. Made anew every hour."}
# The live look (live): at the auction house the addon goes through all weapons and armor itself and finds what would make
# that list since the last snapshot, by the same rule. This many required levels at a time, from the highest ones down: of
# 1,845 bargains among the greens on the live Alliance house (19 to 23 December 2026) those at level 50 to 59 made four times
# as much gold per page of results as those under 30.
LIVE_LEVELS, LIVE_TOP = 5, 60
BASKET_BUDGET, BASKET_SLOTS = 100_000, 20  # what a basket is fitted to until you give your own: 10g, 20 slots
SURE_ENDED, SURE_SELL = 5, 0.60            # sells for sure: 5+ of its own auctions ended, 60%+ of them sold


# What's listed on a house, with its prices and the item's details.
LISTED = """
    SELECT c.variant_id, c.item_id, c.min_price, c.normal, c.sale_price, c.sold7, c.sold_day, c.proven,
           c.quantity, c.auctions, c.below_id, c.below, c.above_id, c.above, c.others, c.level_ref,
           v.bonus_key, i.name, i.icon, i.quality, i.class_id, i.class_name, i.subclass_id,
           i.subclass_name, i.inventory_type, i.required_level, i.sell_price, i.stackable, i.max_count
    FROM current c JOIN variants v ON v.id = c.variant_id LEFT JOIN items i ON i.id = c.item_id
    WHERE c.source_id = ? AND v.pet_species = 0 AND i.name IS NOT NULL"""


# Weapons and armor that sold this week and nobody has up now: most greens with a suffix are one of a kind.
SOLD_OUT = f"""
    SELECT s.variant_id, s.item_id, s.normal, s.sale_price, s.sold7, s.sold_day,
           v.bonus_key, i.quality, i.class_id, i.subclass_id, i.inventory_type, i.required_level, i.sell_price, i.stackable
    FROM sold_week s JOIN variants v ON v.id = s.variant_id JOIN items i ON i.id = s.item_id
    LEFT JOIN current c ON c.source_id = s.source_id AND c.variant_id = s.variant_id
    WHERE s.source_id = ? AND c.variant_id IS NULL AND v.pet_species = 0 AND i.name IS NOT NULL
      AND i.class_id IN ({GEAR[0]}, {GEAR[1]})"""


def deposit_rate(hours: int, neutral: bool) -> float:
    if hours not in HOURS:
        raise ValueError(f"auctions last {', '.join(map(str, HOURS))} hours")
    return DEPOSIT[bool(neutral)][hours]


def expected_net(resale: float, cut: float, chance: float, deposit: float, vendor: float,
                 tries: int = TRIES) -> float:
    """What one unit brings back, on average: resold at `resale` after the cut if one of `tries`
    listings sells (each sells with `chance`), each unsold listing losing its `deposit`, and if none
    sells, `vendor` from a vendor."""
    miss = 1.0 - chance
    sold = 1.0 - miss ** tries
    lost = sum(miss ** k for k in range(1, tries + 1))  # listing k happens and doesn't sell
    return resale * (1.0 - cut) * sold - deposit * lost + vendor * miss ** tries


def demand_key(item_id: int, class_id, subclass_id, inventory_type, required_level, bonus_key,
               quality=None) -> tuple:
    """Whose demand an item's leans on. Gear with a random suffix pools with the same suffix stats
    on the same slot and armor or weapon type within a level bracket: a Gypsy Tunic of the Eagle
    with other leather chests of the Eagle at levels 10 to 19 ("suffix"). Other gear is just the
    item, and pools with its kind: the same slot, type and quality within a level bracket, like
    blue leather chests at levels 40 to 49 ("kind"). Anything else stands alone ("item")."""
    slot = addon.equip_slot(inventory_type)
    if class_id in (categories.WEAPON, categories.ARMOR) and slot is not None:
        bracket = (required_level or 0) // LEVEL_BRACKET
        stats = suffixes.stat_group(suffixes.suffix_id(bonus_key))
        if stats is not None:
            return ("suffix", class_id, subclass_id, slot, stats, bracket)
        return ("kind", class_id, subclass_id, slot, quality, bracket)
    return ("item", item_id)


def _rate(sold: float, ended: float, prior: float, weight: float) -> float:
    return (sold + weight * prior) / (ended + weight)


def sell_chances(conn, source_id: int, variant_ids=None) -> dict[int, dict]:
    """{variant_id: {"p": the chance a fairly priced listing sells, "basis": what it mostly rests on
    ("item", "similar", "category"), "ended"/"sold": its own fairly priced auctions that ended and
    were bought, "group_ended"/"group_sold": the same for its group}} for the variants given (or every
    one with ended auctions on the house). Each level is pulled toward the one above it, so a
    handful of auctions can't make or break an item."""
    own: dict[int, tuple[int, int]] = {vid: (ended, sold) for vid, ended, sold in conn.execute(
        f"SELECT variant_id, SUM(ended), SUM(sold) FROM outcomes WHERE source_id = ? "
        f"AND bucket IN ({', '.join(map(str, FAIR))}) GROUP BY variant_id", (source_id,))}
    wanted = set(own) if variant_ids is None else set(variant_ids)
    info: dict[int, tuple] = {}
    groups: dict[tuple, list[int]] = {}
    cats: dict[tuple, list[int]] = {}
    ids = sorted(set(own) | wanted)
    for start in range(0, len(ids), 900):
        chunk = ids[start:start + 900]
        for vid, item_id, bonus_key, class_id, subclass_id, inv, level, quality in conn.execute(
                f"SELECT v.id, v.item_id, v.bonus_key, i.class_id, i.subclass_id, i.inventory_type, i.required_level, "
                f"i.quality FROM variants v LEFT JOIN items i ON i.id = v.item_id "
                f"WHERE v.id IN ({', '.join('?' * len(chunk))})", chunk):
            key = demand_key(item_id, class_id, subclass_id, inv, level, bonus_key, quality)
            cat = (class_id, subclass_id)
            info[vid] = (key, cat)
            ended, sold = own.get(vid, (0, 0))
            for table, k in ((groups, key), (cats, cat)):
                counts = table.setdefault(k, [0, 0])
                counts[0] += ended
                counts[1] += sold
    house_ended = sum(e for e, _ in own.values())
    house = sum(s for _, s in own.values()) / house_ended if house_ended else 0.0
    out = {}
    for vid in wanted:
        if vid not in info:
            continue
        key, cat = info[vid]
        ended, sold = own.get(vid, (0, 0))
        g_ended, g_sold = groups[key]
        c_ended, c_sold = cats[cat]
        p_cat = _rate(c_sold, c_ended, house, GROUP_WEIGHT)
        p_group = _rate(g_sold, g_ended, p_cat, GROUP_WEIGHT)
        p = _rate(sold, ended, p_group, ITEM_WEIGHT)
        basis = "item" if ended >= ITEM_WEIGHT else "similar" if g_ended >= GROUP_WEIGHT else "category"
        out[vid] = {"p": round(p, 4), "basis": basis, "ended": ended, "sold": sold,
                    "group_ended": g_ended, "group_sold": g_sold, "kind": key[0]}
    return out


def resale(normal, sale_price, sold7, proven) -> tuple[int | None, str | None]:
    """(what a unit resells for, why that number): the average sale price over the week when enough
    sold; else the regular price, when a market or sales back it, never above what the few sales
    fetched. None when nothing backs a price: a lone seller's asking price proves nothing."""
    if sale_price and (sold7 or 0) >= sales.MIN_SALES:
        return int(sale_price), "sales"
    if normal and proven:
        return int(min(normal, sale_price) if sale_price else normal), "regular"
    return None, None


def _own_price(there) -> tuple[int | None, str | None, int | None]:
    """(what a unit resells for on the selling house, why that number, the same before the levels around it had their say)
    for one of its rows. The levels cap a price that few sales back, and give a careful one to what has none."""
    usual, basis = resale(there["normal"], there["sale_price"], there["sold7"], there["proven"])
    own = usual
    if basis == "regular":
        usual = levels.capped(usual, there["below"], there["above"])
    elif basis is None and there["level_ref"]:
        usual, basis = there["level_ref"], "levels"
    return usual, basis, own


def _key_of(m) -> tuple:
    return demand_key(m["item_id"], m["class_id"], m["subclass_id"], m["inventory_type"], m["required_level"], m["bonus_key"], m["quality"])


def _medians(rows) -> dict:
    """What similar gear resells for: {demand_key: (the middle one's price, how many have one)}."""
    priced: dict = {}
    for m in rows:
        key = _key_of(m)
        price, _ = resale(m["normal"], m["sale_price"], m["sold7"], m["proven"])
        if price and key[0] != "item":
            priced.setdefault(key, []).append(price)
    return {key: (statistics.median(p), len(p)) for key, p in priced.items()}


def _judge(item, there, usual: int, basis: str, kind: str, similar: tuple) -> dict:
    """What to make of a price before anybody else's listing counts: {"usual", "capped" ("similar" or None), "unproven": too
    little to back it, "to_vendor": the addon would rather sell it to a vendor, "average": what the addon holds it back under
    (addon.waits_under; None: it has none yet)}. `item`: a row with the item's details, `kind`: what its demand is pooled
    with (demand_key), `similar`: what similar gear resells for (_medians)."""
    capped, unproven, green = None, False, kind == "suffix"
    if basis == "regular" and kind in ("suffix", "kind"):  # few sales of its own: check its price against similar gear's
        median, n = similar
        if n < GROUP_MIN:
            unproven = not (there["below"] and there["above"])  # (the levels around it are a check too)
        elif usual > GROUP_CAP * median:
            usual, capped = int(GROUP_CAP * median), "similar"
    value = addon.worth(there["normal"], there["sale_price"], there["sold7"])  # what the addon takes it to be worth
    sold = there["sale_price"] if green and (there["sold7"] or 0) >= sales.MIN_SALES else None
    if green:
        value = addon.value(value, there["below"], there["above"], sold)
    return {"usual": usual, "capped": capped, "unproven": unproven,
            "to_vendor": addon.to_vendor(item["sell_price"] or 0, value, there["sold_day"], bool(item["stackable"]), sure=bool(sold)),
            "average": there["sale_price"] if basis == "sales" else value if green else there["normal"]}


def _house(conn, source_id: int):
    row = conn.execute("SELECT id, name, faction, ruleset FROM sources WHERE id = ?", (source_id,)).fetchone()
    if row is None:
        raise LookupError("unknown auction house")
    return row


def plan(conn, source_id: int, *, sell_source: int | None = None, hours: int = 24, budget: int = 0,
         slots: int = 0, limit: int | None = LIMIT, min_return: float | None = None, min_gain: int | None = None,
         compare: bool = False) -> dict:
    """What to buy on one house (`source_id`) to resell: on the same house, or for an arbitrage on
    the neutral one (`sell_source`: Blackwater from Alliance or Horde, or back). Alliance and Horde
    are separate markets that can't trade with each other. The resale price, the sell chance, the
    cut and the deposits are the selling house's; the listings and their prices the buying house's.
    Every item listed under its resale price after the cut is worth a look, and gets a verdict. A
    lot that passes the cut-offs (`min_return`, `min_gain`: MIN_RETURN and MIN_GAIN unless given) has
    `max` (the most to pay for a unit and still clear the return), the units listed at or under it
    (no more than a quarter of what sells in a week where it's sold), what they cost and the
    expected profit. Then the buying order: the best expected profit for the budget and the bag
    space each lot takes (0 = no limit), and which lots fit, whole. `baskets` are BASKETS made from
    these rows and `fitted` what they were fitted to: the budget and the bag space, or a basket's own
    where none is given. With `compare`, `cutoffs` says what each pair of CUTOFFS would leave within
    that budget and those bags."""
    min_return = MIN_RETURN if min_return is None else float(min_return)
    min_gain = MIN_GAIN if min_gain is None else int(min_gain)
    if not 0 <= min_return <= MAX_RETURN or not 0 <= min_gain <= MAX_GAIN:
        raise ValueError(f"ask for 0% to {MAX_RETURN:.0%} back and 0 to {MAX_GAIN // 10000:,} gold a lot")
    market = _market(conn, source_id, sell_source, hours, min(LOOK, min_return))
    budget, slots = max(0, int(budget or 0)), max(0, int(slots or 0))
    rows = _lots(market, min_return, min_gain)
    _order(rows, budget, slots)
    out = {"source": source_id, "sell_source": market["sell"]["id"], "sell_name": market["sell"]["name"],
           "cut": market["cut"], "hours": hours, "deposit_rate": market["rate"], "budget": budget, "slots": slots,
           "rules": {"min_sell": MIN_SELL, "min_return": min_return, "min_gain": min_gain, "tries": TRIES,
                     "week_share": WEEK_SHARE, "group_cap": GROUP_CAP, "group_min": GROUP_MIN},
           "rows": rows[:limit], "total": len(rows)}
    out["fitted"] = {"budget": budget or BASKET_BUDGET, "slots": slots or BASKET_SLOTS}
    out["baskets"] = []
    for kind in BASKETS:
        b = basket(out["rows"], kind["key"], budget, slots)
        out["baskets"].append({**{k: b[k] for k in ("key", "name", "text", "cost", "slots", "profit", "chance")},
                               "ids": [r["variant_id"] for r in b["rows"]]})
    if compare:
        out["cutoffs"] = _compare(market, budget, slots)
    return out


def is_sure(r: dict) -> bool:
    """Does a lot's item sell for sure, as far as its own record says: not similar gear's, nor at a
    price that rests on a few odd sales?"""
    return (r["chance_basis"] == "item" and r["ended"] >= SURE_ENDED and r["chance"] >= SURE_SELL
            and r["resale_basis"] == "sales")


def basket(rows: list, key: str, budget: int = 0, slots: int = 0) -> dict:
    """One of BASKETS out of a plan's rows, whole lots only: the best expected profit for the share of
    the budget and the bags each takes first, as _order hands them out (or the biggest profit per
    lot). {"key", "name", "text", "rows": the lots, "cost", "slots", "profit", "chance": how often
    they sell per listing, weighted by what each costs}."""
    kind = next((b for b in BASKETS if b["key"] == key), None)
    if kind is None:
        raise ValueError(f"a basket is one of {', '.join(b['key'] for b in BASKETS)}")
    gold = min(budget or BASKET_BUDGET, kind.get("gold", math.inf))
    room = slots or BASKET_SLOTS
    picks = [r for r in rows if r["verdict"] == "buy" and r["cost"] and (not kind.get("sure") or is_sure(r))]
    if kind.get("per_lot"):
        picks.sort(key=lambda r: -r["profit"])
    else:
        picks.sort(key=lambda r: -r["profit"] / (r["cost"] / gold + r["slots"] / room))
    out = {**{k: kind[k] for k in ("key", "name", "text")}, "rows": [], "cost": 0, "slots": 0, "profit": 0}
    for r in picks:
        if len(out["rows"]) >= kind.get("lots", math.inf):
            break
        if out["cost"] + r["cost"] > gold or out["slots"] + r["slots"] > room:
            continue
        out["rows"].append(r)
        for k in ("cost", "slots", "profit"):
            out[k] += r[k]
    out["chance"] = round(sum(r["chance"] * r["cost"] for r in out["rows"]) / out["cost"], 3) if out["cost"] else 0.0
    return out


def _compare(market: dict, budget: int, slots: int) -> list[dict]:
    """For each pair of CUTOFFS: how many lots pass, and the ones that fit the budget and the bags
    (`lots`, `cost`, `profit`, `slots`), in the buying order."""
    out = []
    for least in CUTOFFS[0]:
        rows = _lots(market, least, 0)
        for gain in CUTOFFS[1]:
            lots = [dict(r) for r in rows if r["verdict"] == "buy" and r["profit"] >= gain]
            _order(lots, budget, slots)
            took = [r for r in lots if r["take"]]
            out.append({"min_return": least, "min_gain": gain, "passing": len(lots), "lots": len(took),
                        "cost": sum(r["spend"] for r in took), "profit": sum(r["gain"] for r in took),
                        "slots": sum(r["slots"] for r in took)})
    return out


def _market(conn, source_id: int, sell_source: int | None, hours: int, least: float) -> dict:
    """What plan needs of the two houses, gathered once: {"sell": the selling house, "cut", "rate"
    (deposits), "same", "looks": everything listed under its resale price after the cut by `least`
    or more, each with its listing (r), the selling house's prices (there), its resale price before
    any cap but the levels around it (usual, basis: "sales", "regular" or "levels"), its sell chance
    (demand), what similar gear resells for (similar: median, how many have a price) and the buying
    house's price ladder}."""
    buy_house = _house(conn, source_id)
    sell_house = _house(conn, sell_source) if sell_source not in (None, source_id) else buy_house
    if sell_house["id"] != buy_house["id"]:
        factions = {buy_house["faction"], sell_house["faction"]}
        if "blackwater" not in factions:
            raise ValueError("Alliance and Horde can't trade with each other: resell on the same house or on Blackwater")
        if buy_house["ruleset"] != sell_house["ruleset"]:
            raise ValueError("those auction houses are on different realms")
    cut = analyze.ah_cut(sell_house["faction"])
    rate = deposit_rate(hours, sell_house["faction"] == "blackwater")
    same = sell_house["id"] == buy_house["id"]
    rows = conn.execute(LISTED, (source_id,)).fetchall()
    # where it's resold: that house's prices and sales
    market = {r["variant_id"]: r for r in (rows if same else conn.execute(LISTED, (sell_house["id"],)))}
    medians = _medians(market.values())
    looks: list = []  # listed under the resale price after the cut: worth a look
    for r in rows:
        there = market.get(r["variant_id"])
        usual, basis, own = _own_price(there) if there else (None, None, None)
        if usual and r["min_price"] <= usual * (1 - cut) / (1 + least):
            looks.append({"r": r, "there": there, "usual": usual, "basis": basis,
                          "capped": "levels" if own and usual < own else None,
                          "similar": medians.get(_key_of(r), (None, 0))})
    chances = sell_chances(conn, sell_house["id"], [look["r"]["variant_id"] for look in looks])
    for look in looks:
        vid = look["r"]["variant_id"]
        look["demand"] = chances.get(vid) or {"p": 0.0, "basis": None, "ended": 0, "sold": 0, "group_ended": 0,
                                              "group_sold": 0, "kind": "item"}
        look["ladder"] = conn.execute(
            "SELECT price, quantity FROM ladder WHERE source_id = ? AND variant_id = ? ORDER BY price",
            (source_id, vid)).fetchall()
    return {"sell": sell_house, "cut": cut, "rate": rate, "same": same, "looks": looks}


def quick(conn, source_id: int) -> dict:
    """The automatic list (QUICK): of everything worth buying to resell on this house, what sells often,
    in lots small enough to sell within about a day. It isn't fitted to a budget or to bags: the game
    knows your gold and what you still have to sell, and buys down the list as far as those go. {"key",
    "name", "text", "rows": the lots, the most profit for its gold and place first, "cost", "slots",
    "profit", "chance"}."""
    lots = _lots(_market(conn, source_id, None, QUICK_HOURS, MIN_RETURN), MIN_RETURN, MIN_GAIN, small=True)
    lots = [r for r in lots if r["verdict"] == "buy" and r["chance"] >= QUICK_SELL]
    lots.sort(key=lambda r: -r["profit"] / (r["cost"] / BASKET_BUDGET + 1 / BASKET_SLOTS))
    lots = lots[:QUICK_LOTS]
    cost = sum(r["cost"] for r in lots)
    return {**QUICK, "rows": lots, "cost": cost, "slots": sum(r["slots"] for r in lots),
            "profit": sum(r["profit"] for r in lots),
            "chance": round(sum(r["chance"] * r["cost"] for r in lots) / cost, 3) if cost else 0.0}


def live(conn, source_id: int) -> dict:
    """What the addon goes by when it looks for bargains itself (its live look): every weapon and piece of armor listed now
    or sold this week that could make the automatic list (quick), and what one brings by that list's rule. {"items": {item id:
    {the suffix's bonus ID, or 0: what one brings}}, "parts": the required levels to look through, in that order}.

    What one brings is (net, usual, chance, wait): `net`, what it brings back (expected_net) while nobody else's listing is in
    the way; `usual`, what it resells for then; `chance`, how often it sells per listing; and `wait`: while somebody asks less than
    this, the addon would hold it back, so it isn't worth having. With the next cheapest one up at `rival`, under `usual`, it
    resells at rival - 1, and each copper of that costs (1 - cut) * (1 - (1 - chance) ** TRIES) of `net`. It's worth buying where
    net beats the price by MIN_RETURN and MIN_GAIN. What the addon would only sell to a vendor isn't in it: in 131 hours nobody
    put any of 47,563 greens up for that much less than a vendor pays.

    A part is {"low", "high" (None: no end), "most": the most any of its things is worth paying, "up": about how many are listed
    for that or less}: with the cheapest first, the addon can stop there. "back", "gain" and "tries" are the rule's numbers."""
    house = _house(conn, source_id)
    cut, rate = analyze.ah_cut(house["faction"]), deposit_rate(QUICK_HOURS, house["faction"] == "blackwater")
    listed = conn.execute(LISTED, (source_id,)).fetchall()
    medians = _medians(listed)
    rows = [r for r in listed if r["class_id"] in GEAR]
    # what nobody has up now gets the numbers it would have if somebody had (analyze.refresh_current)
    gone = [dict(r) for r in conn.execute(SOLD_OUT, (source_id,))]
    for r in gone:
        r["proven"] = bool(r["normal"] and r["sale_price"] and r["sale_price"] >= analyze.PROVEN_SALE * r["normal"])
    trusted = {r["variant_id"]: levels.trusted(r["normal"], r["proven"], r["sale_price"], r["sold7"]) for r in (*rows, *gone)}
    around = levels.around(conn, trusted, {r["variant_id"] for r in gone})
    for r in gone:
        _, r["below"], _, r["above"] = around.get(r["variant_id"], (None, None, None, None))
        r["level_ref"] = None if r["proven"] else levels.careful(r["normal"], r["sale_price"], r["below"], r["above"])
    rows += gone
    chances = sell_chances(conn, source_id, [r["variant_id"] for r in rows])
    items: dict[int, dict[int, tuple]] = {}
    most: dict[int, int] = {}  # a part's number -> the most worth paying for any of its things
    for r in sorted(rows, key=lambda r: -(r["sold_day"] or 0)):  # variants that share a key: the best seller's
        demand = chances.get(r["variant_id"])
        usual, basis, _ = _own_price(r)
        if not usual or not demand or demand["p"] < QUICK_SELL:
            continue
        known = _judge(r, r, usual, basis, demand["kind"], medians.get(_key_of(r), (None, 0)))
        if known["unproven"] or known["to_vendor"] or not known["average"]:
            continue
        vendor, usual, green = r["sell_price"] or 0, known["usual"], demand["kind"] == "suffix"
        net = expected_net(usual, cut, demand["p"], vendor * rate, vendor)
        pay = min(math.floor(net / (1 + MIN_RETURN)), math.floor(net - MIN_GAIN))
        if pay <= 0:
            continue
        key = suffixes.suffix_id(r["bonus_key"]) or 0
        if key in items.setdefault(r["item_id"], {}):
            continue
        items[r["item_id"]][key] = (round(net), usual, round(demand["p"], 3),
                                    math.ceil(addon.waits_under(known["average"], basis == "sales", green, False)))
        part = min(r["required_level"] or 0, LIVE_TOP) // LIVE_LEVELS
        most[part] = max(most.get(part, 0), pay)
    up: dict[int, int] = {}
    for r in listed:
        part = min(r["required_level"] or 0, LIVE_TOP) // LIVE_LEVELS
        if r["class_id"] in GEAR and r["min_price"] <= most.get(part, 0):
            up[part] = up.get(part, 0) + 1
    return {"back": MIN_RETURN, "gain": MIN_GAIN, "tries": TRIES, "items": {i: keys for i, keys in items.items() if keys},
            "parts": [{"low": p * LIVE_LEVELS, "high": None if p * LIVE_LEVELS >= LIVE_TOP else p * LIVE_LEVELS + LIVE_LEVELS - 1,
                       "most": most[p], "up": up.get(p, 0)} for p in sorted(most, reverse=True)]}


def _lots(market: dict, min_return: float, min_gain: int, *, small: bool = False) -> list[dict]:
    """The lot each look makes at these cut-offs, and its verdict. `small`: lots that sell within about
    a day (QUICK_DAYS, QUICK_STACKS)."""
    cut, rate, same = market["cut"], market["rate"], market["same"]
    out = []
    for look in market["looks"]:
        r, there, usual, basis, demand, ladder, capped = (
            look[k] for k in ("r", "there", "usual", "basis", "demand", "ladder", "capped"))
        vid = r["variant_id"]
        gear = demand["kind"] in ("suffix", "kind")
        known = _judge(r, there, usual, basis, demand["kind"], look["similar"])
        usual, capped, unproven, to_vendor, average = (
            known["usual"], known["capped"] or capped, known["unproven"], known["to_vendor"], known["average"])
        vendor = r["sell_price"] or 0
        deposit = vendor * rate
        stackable = bool(r["stackable"])
        week = (there["sold_day"] or 0) * sales.WINDOW_DAYS
        cap = max(1, round(week * WEEK_SHARE)) if stackable else 1  # gear: one at a time, sold before the next
        if small and stackable:
            cap = max(1, min(round((there["sold_day"] or 0) * QUICK_DAYS), QUICK_STACKS * max(1, r["max_count"] or 1)))
        # the ladder keeps only the cheapest price levels (collect.LADDER_LEVELS): past them more may be
        # listed, from the last level's price up. A stackable good whose whole market of RESET_AUCTIONS
        # or more auctions gets bought out resells at most at the dearest ask there was: when many
        # sellers ask less than the week's average, the market has moved, and buying all of it to name
        # its price is a reset, not this rule's business. One or two cheap auctions bought out is just a
        # snipe: the usual price stands.
        if ladder and sum(q for _, q in ladder) < (r["quantity"] or 0):
            beyond = ladder[-1][0]
        elif ladder and stackable and (r["auctions"] or 0) >= RESET_AUCTIONS:
            beyond = ladder[-1][0] + 1
        else:
            beyond = None

        def buy_up_to(most):
            """(units, cost, the cheapest listing left on the buying house): the cheapest first, up to cap"""
            units = cost = 0
            for level_price, qty in ladder:
                if level_price > most or units >= cap:
                    return units, cost, level_price
                n = min(qty, cap - units)
                units, cost = units + n, cost + level_price * n
                if n < qty:
                    return units, cost, level_price
            return units, cost, beyond

        # The resale price can't beat the cheapest listing left once the lot is bought: that one sells
        # first. A lower price lowers the max, which can leave a cheaper listing: until it settles.
        price, rival = usual, None
        for _ in range(8):
            net = vendor if to_vendor else expected_net(price, cut, demand["p"], deposit, vendor)
            most = math.floor(net / (1 + min_return))
            units, cost, left = buy_up_to(most)
            if to_vendor:
                price, capped, rival = vendor, "vendor", None
                break
            rival = left if same else there["min_price"]
            lower = min(usual, rival - 1) if rival else usual
            if lower >= price:
                break
            price, capped = lower, "rival"
        profit = round(net * units - cost)
        # would the addon hold it back once it's yours?
        waits = not to_vendor and (not average or rival is not None and addon.would_wait(
            rival, average, basis == "sales", demand["kind"] == "suffix", stackable))
        if demand["p"] < MIN_SELL:
            verdict = "doesn't sell"
        elif unproven:
            verdict = "unproven price"
        elif units == 0:
            verdict = "margin too thin"
        elif small and waits:
            verdict = "would wait"
        elif profit < min_gain:
            verdict = "too small"
        else:
            verdict = "buy"
        stack = max(1, r["max_count"] or 1) if stackable else 1
        out.append({
            "stack": stack,
            "variant_id": vid, "item_id": r["item_id"],
            "name": analyze.display_name(r["name"], r["item_id"], bonus_key=r["bonus_key"]),
            "icon": r["icon"], "quality": r["quality"], "class_id": categories.ah_class(r["class_id"]),
            "class_name": r["class_name"], "subclass_name": r["subclass_name"],
            "required_level": r["required_level"], "price": r["min_price"], "listed": r["quantity"],
            # the resale price used, and why it's lower than the usual one if it is: the cheapest listing left
            # ("rival", at `rival`), the levels around it ("levels"), similar gear's prices ("similar"), or a vendor
            # gets it ("vendor"). `resale_basis` "levels": it has no price of its own to trust, so it's theirs
            "resale": price, "resale_basis": basis, "capped": capped, "rival": rival,
            "ways": levels.ways(r) if same else None,  # which of the three ways it's cheap (levels.py)
            "sold_day": there["sold_day"], "sold7": there["sold7"],
            "there_low": there["min_price"], "there_listed": there["quantity"],  # on the selling house now
            # sold: auctions' worth, a partly bought stack counting in part (rounded to show)
            "chance": demand["p"], "chance_basis": demand["basis"], "ended": demand["ended"], "sold": round(demand["sold"]),
            "group_ended": demand["group_ended"], "group_sold": round(demand["group_sold"]),
            # what its demand is pooled with (demand_key): a random suffix's stats ("suffix") or, for
            # gear that's just the item, its kind ("kind"): either way the slot, type and level bracket
            "kind": demand["kind"], "gear": gear,
            "suffix": suffixes.of_key(r["bonus_key"]) if demand["kind"] == "suffix" else None,
            "inventory_type": r["inventory_type"] if gear else None,
            "bracket": [(r["required_level"] or 0) // LEVEL_BRACKET * LEVEL_BRACKET,
                        (r["required_level"] or 0) // LEVEL_BRACKET * LEVEL_BRACKET + LEVEL_BRACKET - 1]
                       if gear else None,
            "vendor": vendor, "deposit": round(deposit), "net": round(net), "max": most,
            "units": units, "cost": cost, "profit": profit,
            "cap": cap,  # the most worth holding at once: a list remade every hour stops there
            "return": round(profit / cost, 3) if cost else None,
            "slots": math.ceil(units / stack) if units else 0, "verdict": verdict,
        })
    return out


# The demand chart's columns: what kind of gear, (key, name), in the game's order.
GEAR_KINDS = [("cloth", "Cloth"), ("leather", "Leather"), ("mail", "Mail"), ("plate", "Plate"), ("cloak", "Cloaks"),
              ("jewelry", "Rings, necks, trinkets"), ("shield", "Shields, off-hands"),
              ("one-hand", "One-hand weapons"), ("two-hand", "Two-hand weapons"), ("ranged", "Ranged, wands")]
_ARMOR_KINDS = {1: "cloth", 2: "leather", 3: "mail", 4: "plate", 6: "shield", 0: "jewelry"}
_TWO_HANDED = {1, 5, 6, 8, 10}       # weapon subclasses: two-handed axes, maces, polearms, swords, staves
_RANGED = {2, 3, 16, 18, 19}         # bows, guns, thrown, crossbows, wands


def gear_kind(class_id, subclass_id, inventory_type) -> str | None:
    """Which of the demand chart's columns gear goes in (GEAR_KINDS), or None."""
    if class_id == categories.ARMOR:
        if inventory_type == "CLOAK":
            return "cloak"
        if inventory_type == "HOLDABLE":
            return "shield"
        return _ARMOR_KINDS.get(subclass_id)
    if class_id == categories.WEAPON:
        if subclass_id in _TWO_HANDED or inventory_type == "TWOHWEAPON":
            return "two-hand"
        if subclass_id in _RANGED or inventory_type in ("RANGED", "RANGEDRIGHT", "THROWN"):
            return "ranged"
        return "one-hand"
    return None


# The demand chart's rows for gear without a random suffix, which is just the item: by quality.
QUALITY_ROWS = [("EPIC", "Epic (purple)"), ("RARE", "Rare (blue)"), ("UNCOMMON", "Uncommon, no suffix"),
                ("COMMON", "Common (white)"), ("POOR", "Poor (grey)")]


def suffix_demand(conn, source_id: int) -> dict:
    """Weapons and armor on one house, by kind of gear (gear_kind) and, as rows, random suffix (only
    greens have one) or, for gear that's just the item, quality: of the auctions that ended while
    priced fairly over the last two weeks, how many and the share bought; how many sold a day over
    the last week (estimated); how many are listed now. Suffixes with the most sales first, then the
    gear without a suffix by quality (`group` says which)."""
    fair = {vid: (ended, sold) for vid, ended, sold in conn.execute(
        f"SELECT variant_id, SUM(ended), SUM(sold) FROM outcomes WHERE source_id = ? "
        f"AND bucket IN ({', '.join(map(str, FAIR))}) GROUP BY variant_id", (source_id,))}
    now = {vid: (sold_day or 0, qty or 0) for vid, sold_day, qty in conn.execute(
        "SELECT variant_id, sold_day, quantity FROM current WHERE source_id = ?", (source_id,))}
    by_quality = dict(QUALITY_ROWS)
    cells: dict = {}
    for vid, item_id, suffix, class_id, subclass_id, inv, quality in conn.execute(
            "SELECT v.id, v.item_id, v.suffix, i.class_id, i.subclass_id, i.inventory_type, i.quality FROM variants v "
            f"JOIN items i ON i.id = v.item_id WHERE v.pet_species = 0 "
            f"AND i.class_id IN ({categories.WEAPON}, {categories.ARMOR})"):
        if vid not in fair and vid not in now:
            continue
        kind = gear_kind(class_id, subclass_id, inv)
        row = suffix or by_quality.get(quality)
        if kind is None or row is None:
            continue
        ended, sold = fair.get(vid, (0, 0))
        units, listed = now.get(vid, (0, 0))
        c = cells.setdefault((row, kind), {"ended": 0, "sold": 0, "units_day": 0.0, "listed": 0, "items": set()})
        c["ended"] += ended
        c["sold"] += sold
        c["units_day"] += units
        c["listed"] += listed
        c["items"].add(item_id)
    quality_order = {label: n for n, (_, label) in enumerate(QUALITY_ROWS)}
    rows: dict = {}
    for (label, kind), c in cells.items():
        row = rows.setdefault(label, {"suffix": label, "group": "quality" if label in quality_order else "suffix",
                                      "ended": 0, "sold": 0, "units_day": 0.0, "listed": 0, "cells": {}})
        row["cells"][kind] = {"ended": c["ended"], "sold": round(c["sold"]),
                              "share": round(c["sold"] / c["ended"], 3) if c["ended"] else None,
                              "units_day": round(c["units_day"], 2), "listed": c["listed"], "items": len(c["items"])}
        for k in ("ended", "sold", "units_day", "listed"):
            row[k] += c[k]
    out = sorted(rows.values(), key=lambda r: (r["group"] == "quality", quality_order.get(r["suffix"], 0), -r["units_day"]))
    for r in out:
        r["share"] = round(r["sold"] / r["ended"], 3) if r["ended"] else None
        r["sold"] = round(r["sold"])
        r["units_day"] = round(r["units_day"], 2)
    return {"source": source_id, "kinds": [{"key": k, "name": n} for k, n in GEAR_KINDS], "rows": out}


def _order(rows: list, budget: int, slots: int) -> None:
    """Sort the lots that pass by expected profit for what they use up (their share of the budget
    plus their share of the bag space; with neither limit, by profit alone), then hand out the
    budget and the bags in that order, whole lots only: `take` units of each and `gain`, what they
    should make. Part of a cheap lot isn't worth buying: what's left of it stays under the resale
    price and sells first. Lots that don't pass follow, the cheapest against their resale price first."""
    for r in rows:
        used = (r["cost"] / budget if budget else 0) + (r["slots"] / slots if slots else 0)
        r["score"] = round(r["profit"] / used) if r["verdict"] == "buy" and used else r["profit"]
    rows.sort(key=lambda r: (0, -r["score"]) if r["verdict"] == "buy" else (1, r["price"] / max(1, r["resale"])))
    money = budget or math.inf
    room = slots or math.inf
    for r in rows:
        fits = r["verdict"] == "buy" and r["cost"] <= money and r["slots"] <= room
        if fits:
            money -= r["cost"]
            room -= r["slots"]
        r["take"], r["spend"], r["gain"] = (r["units"], r["cost"], r["profit"]) if fits else (0, 0, 0)
