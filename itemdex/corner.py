"""Cornering a suffix: experiment E6 (the Lab's playbook), on its own and apart from the buy list and the price rule.

The player's idea: buy every green of one suffix within a level bracket, and put them all up for more. A SHELF is what
one kind of buyer looks through: one suffix, one armor type, ten levels, every slot ("of the Owl", cloth, 10 to 19).
  1. Buy everything on it that's listed under its usual price, the furthest under first, and for two days what comes in,
     too, with a purse of 10g: never more than that in it at once.
  2. Ask double. What comes back unsold goes up again for half more than usual, and after that for its usual price.

This module picks the shelf and says what each green on it is worth. Buying, posting and keeping the books is the
addon's work (Itemdex.lua, "the corner"), and the program Itemdex Sync carries the file.

What it goes by was measured on 47,563 Alliance greens with a suffix, 17 to 23 December 2026, from unmistakable sales
only: a green that was the only one up, seen going up, and gone at an age at which no auction runs out (clean).
  usual   what the middle one of such sales went for, by required level: the same suffix, armor type and slot
  pace    how many an hour of a green go while it's the one up, at its usual price
  LEFT    how many of its buyers are left when it costs more: at double, about a quarter
Tried on the days after, which it hadn't seen, on shelves that 10g can really buy up, each played to its end (four days):
any shelf lost 16% of the gold it took; the ten this module likes best made 45%, and with real luck 1 in 8 of those lost
gold; the three best made 62%. One slot instead of all of them did worse, and so did asking the usual price only. That's with
two looks a day. With four the ten best made 12g each instead of 9g, with one every hour of the day 20g: the same 10g buys
again sooner. It's five days on paper: hence E6.
"""
from __future__ import annotations

import bisect
import collections
import math
import statistics

from . import categories, suffixes

TYPES = {1: "cloth", 2: "leather", 3: "mail", 4: "plate"}  # the armor types, by the game's subclass numbers
SPAN = 10                      # levels on a shelf
LOWEST = (10, 20, 30, 40, 50)  # where one can begin (level 60 is on the last one)
SLOTS = {"ROBE": "CHEST"}      # worn in the same place

PURSE = 100_000     # the experiment's own gold, in copper: 10g
ASKS = (2.0, 1.5, 1.0)  # times the usual price at the first try, the second, and from then on
BUY_HOURS = 48      # how long it buys what comes in
TRY_HOURS = 24      # an auction's length
LIFE_HOURS = 104    # until the last try is over, looking in twice a day
LOOKS = (0, 8)      # the hours of a day the replays look in at
LEAST = 5           # listings under their usual price a shelf needs to be worth a corner
LEAST_COST = 20_000  # ...and what those cost together, at least: under 2g it isn't worth the clicks

PICKS = 10          # a player gets one of this many, the best first
HONEST = 0.75       # of what the replays promise for the best ones (half of "was" and "should" together), what came true

HOURS = 96          # snapshots of history it goes by (up to four days)
NEAR = 7            # levels away a sale still says something about a price
FEW = 12            # hours a green must have been listed for its asking price to say something
ASKED = 0.6         # what such greens sell for, as a share of what they're asked at, when none of its sales was seen
TAKEN_DOWN = 0.0066  # of what's up, how much its seller takes down in an hour: not a sale
USUAL_PACE = 0.065  # units an hour, where a shelf's own history has no sale at all
AGES = frozenset({3, 4, 5, 6, *range(10, 23)})  # hours up at which nothing runs out (2, 8 or 24 hours, or one off)

# Of a green's buyers, how many are left at a multiple of its usual price (the middles of MULTIPLES), by what it usually
# costs (up to each of TIERS, in copper).
MULTIPLES = (0.4, 0.6, 0.8, 1.0, 1.2, 1.4, 1.73, 2.24, 2.74, 3.46, 4.47, 5.9, 10)
TIERS = (2_000, 4_000, 8_000, 15_000, 30_000)
LEFT = (
    (1.360, 1.360, 1.116, 1.0, 0.751, 0.418, 0.236, 0.198, 0.152, 0.066, 0.066, 0.028, 0.003),
    (1.233, 1.231, 0.944, 0.944, 0.694, 0.508, 0.352, 0.225, 0.132, 0.094, 0.055, 0.003, 0.003),
    (1.099, 1.099, 1.099, 1.0, 0.714, 0.580, 0.232, 0.113, 0.103, 0.028, 0.012, 0.003, 0.003),
    (1.433, 1.314, 1.238, 1.0, 0.764, 0.466, 0.256, 0.138, 0.086, 0.042, 0.042, 0.005, 0.003),
    (1.360, 1.360, 1.176, 1.0, 0.735, 0.461, 0.335, 0.222, 0.136, 0.076, 0.015, 0.003, 0.003),
    (1.417, 1.334, 1.023, 1.0, 0.875, 0.552, 0.468, 0.208, 0.180, 0.094, 0.036, 0.036, 0.015),
)


# --- a shelf and what's on it ------------------------------------------------------------------

def shelf_key(suffix: str, subclass_id: int, lowest: int) -> str:
    return f"{suffix}:{subclass_id}:{lowest}"


def parse_key(key: str) -> tuple[str, int, int]:
    """(suffix, armor type, lowest level) of a shelf's key. ValueError for what isn't one."""
    parts = str(key).split(":")
    if len(parts) == 3 and parts[0] in set(suffixes.names().values()) and parts[1].isdigit() and parts[2].isdigit():
        suffix, subclass_id, lowest = parts[0], int(parts[1]), int(parts[2])
        if subclass_id in TYPES and lowest in LOWEST:
            return suffix, subclass_id, lowest
    raise ValueError("no such shelf: a suffix, an armor type (1 to 4) and its lowest level, like of the Owl:1:10")


def highest(lowest: int) -> int:
    return 60 if lowest == LOWEST[-1] else lowest + SPAN - 1


def shelf_name(key: str) -> str:
    suffix, subclass_id, lowest = parse_key(key)
    return f"{suffix}, {TYPES[subclass_id]}, levels {lowest} to {highest(lowest)}"


def greens(conn, suffix: str | None = None, subclass_id: int | None = None) -> list[dict]:
    """Every green piece of armor with a suffix that was ever seen (of one suffix and armor type): {"vid", "item",
    "suffix", "bonus": its suffix's number, "name": without the suffix, "type", "slot", "level", "vendor", "icon"}."""
    where, params = "", []
    if suffix is not None:
        where, params = " AND v.suffix = ? AND i.subclass_id = ?", [suffix, subclass_id]
    out = []
    for vid, item, bonus_key, text, name, kind, slot, level, vendor, icon in conn.execute(
            "SELECT v.id, v.item_id, v.bonus_key, v.suffix, i.name, i.subclass_id, i.inventory_type, i.required_level, "
            "i.sell_price, i.icon FROM variants v JOIN items i ON i.id = v.item_id WHERE v.suffix IS NOT NULL "
            f"AND v.pet_species = 0 AND i.quality = 'UNCOMMON' AND i.class_id = {categories.ARMOR} "
            f"AND i.subclass_id IN ({', '.join(map(str, TYPES))}) AND i.required_level >= {LOWEST[0] - NEAR} "
            f"AND i.name IS NOT NULL{where}", params):
        out.append({"vid": vid, "item": item, "suffix": text, "bonus": suffixes.suffix_id(bonus_key), "name": name,
                    "type": kind, "slot": SLOTS.get(slot, slot), "level": level, "vendor": vendor or 0, "icon": icon})
    return out


def _on(green: dict, lowest: int) -> bool:
    return lowest <= green["level"] <= highest(lowest)


def listed(conn, source_id: int, vids) -> dict[int, list[tuple[int, int | None]]]:
    """{variant: [(price, the snapshot it first showed up in)]}, the cheapest first, of what's for sale now."""
    out: dict[int, list] = {}
    vids = sorted(vids)
    for start in range(0, len(vids), 900):
        chunk = vids[start:start + 900]
        for vid, price, seen in conn.execute(
                "SELECT variant_id, unit_price, first_seen FROM auctions WHERE source_id = ? AND unit_price IS NOT NULL "
                f"AND variant_id IN ({', '.join('?' * len(chunk))}) ORDER BY unit_price", (source_id, *chunk)):
            out.setdefault(vid, []).append((price, seen))
    return out


# --- what the hourly history says --------------------------------------------------------------

def _history(conn, source_id: int, vids, at: int | None) -> tuple[dict[int, dict], int]:
    """({variant: {hour: (cheapest, middle asking price, how many)}}, how many hours) up to `at`, the last HOURS
    snapshots of the house, numbered from 0."""
    hours = [t for t, in conn.execute(
        "SELECT taken_at FROM snapshots WHERE source_id = ? AND taken_at <= ? ORDER BY taken_at DESC LIMIT ?",
        (source_id, at if at is not None else 1 << 40, HOURS))][::-1]
    number = {t: n for n, t in enumerate(hours)}
    out: dict[int, dict] = {vid: {} for vid in vids}
    vids = sorted(out)
    for start in range(0, len(vids) if hours else 0, 900):
        chunk = vids[start:start + 900]
        for vid, taken, low, middle, quantity in conn.execute(
                "SELECT variant_id, taken_at, min_price, median, quantity FROM stats WHERE source_id = ? "
                f"AND variant_id IN ({', '.join('?' * len(chunk))}) AND taken_at BETWEEN ? AND ?",
                (source_id, *chunk, hours[0], hours[-1])):
            if taken in number:
                out[vid][number[taken]] = (low, middle, quantity)
    return out, len(hours)


def _sold(h: dict, n: int) -> int:
    """How many of a green's cheapest went between hour n and the next, and didn't come back within three hours (what's
    taken down to be listed again does)."""
    now, then = h[n], h.get(n + 1)
    if then is None:
        gone = now[2]
    elif then[0] > 1.005 * now[0]:
        gone = max(1, now[2] - then[2])
    elif abs(then[0] / now[0] - 1) < 0.005 and then[2] < now[2]:
        gone = now[2] - then[2]
    else:
        return 0
    back = max(h[m][2] if m in h else 0 for m in range(n + 1, n + 4))
    return min(gone, max(0, now[2] - back))


def _clean(h: dict) -> list[int]:
    """The hours in which a green's going can only be a sale: one was up, it was seen going up, and it's been up for a
    time at which no auction runs out (AGES)."""
    age, out = None, []
    for n in sorted(h):
        now, before = h[n], h.get(n - 1)
        if before is None:
            age = 1 if n > 0 else None
        elif abs(now[0] / before[0] - 1) < 0.005:
            age = age + 1 if age else None
        elif now[0] < before[0]:
            age = 1  # a cheaper one came in
        else:
            age = None  # the cheapest went: since when this one has been up is anyone's guess
        if age in AGES and now[2] == 1:
            out.append(n)
    return out


def left(times: float, usual: float) -> float:
    """The share of a green's buyers that's left at `times` its usual price."""
    curve = LEFT[bisect.bisect_right(TIERS, usual)]
    if times <= MULTIPLES[0]:
        return curve[0]
    for n in range(len(MULTIPLES) - 1):
        a, b = MULTIPLES[n], MULTIPLES[n + 1]
        if times <= b:
            step = math.log(times / a) / math.log(b / a)
            return math.exp(math.log(curve[n]) + step * (math.log(curve[n + 1]) - math.log(curve[n])))
    return curve[-1]


def _usual(slot: list[dict], hist: dict, clean: dict, end: int) -> dict[int, float]:
    """{required level: what such a green usually sells for} for one slot of a suffix and armor type: the middle price of
    its sales, the nearer in level and the more of them the more they count. Where no sale of a green was seen, a
    share of what it's asked at counts for a little."""
    points = []
    for g in slot:
        h = hist[g["vid"]]
        prices = [h[n][0] for n in clean[g["vid"]] if n < end and _sold(h, n)]
        if len(prices) >= 2:
            points.append((g["level"], statistics.median(prices), min(10, len(prices))))
        else:
            asked = [v[1] for n, v in h.items() if n < end]
            if len(asked) >= FEW:
                points.append((g["level"], ASKED * statistics.median(asked), 0.7))
    out = {}
    for level in {g["level"] for g in slot}:
        weights = [(max(0.0, 1 - abs(at - level) / NEAR) ** 2 * k, math.log(price)) for at, price, k in points if price > 0]
        total = sum(w for w, _ in weights)
        if total > 0.5:
            out[level] = math.exp(sum(w * p for w, p in weights) / total)
    return out


def _pace(slot: list[dict], hist: dict, clean: dict, usual: dict, end: int) -> dict[int, float]:
    """{variant: how many an hour go at its usual price}, each pulled toward its slot's by two sales' worth."""
    raw = {}
    for g in slot:
        sold = hours = 0.0
        price = usual.get(g["level"])
        if price:
            h, buyers = hist[g["vid"]], {}
            for n in clean[g["vid"]]:
                if n < end:
                    asked = h[n][0]
                    if asked not in buyers:
                        buyers[asked] = left(asked / price, price)
                    sold += max(0, _sold(h, n)) - TAKEN_DOWN
                    hours += buyers[asked]
        raw[g["vid"]] = max(0.0, sold), hours
    all_sold, all_hours = (sum(v[k] for v in raw.values()) for k in (0, 1))
    mean = all_sold / all_hours if all_sold and all_hours else USUAL_PACE
    return {vid: (sold + 2) / (hours + 2 / mean) for vid, (sold, hours) in raw.items()}


def _pieces(h: dict, first: int = 0) -> list[tuple[int, int, int, int]]:
    """A green's listings from hour `first` on, one by one: (the hour it came, the hour it was gone, its price, which
    piece it is). One that's back at the same price within 14 hours is the same piece, listed again."""
    here: list[list] = []
    out, before, count = [], [], 0

    def drop(piece, n):
        here.remove(piece)
        gone = (piece[0], n, piece[1], piece[2])
        out.append(gone)
        before.append(gone)

    def add(n, price):
        nonlocal count
        again = next((p for p in before if abs(p[2] / price - 1) < 0.005 and n - p[1] <= 14), None)
        if again:
            before.remove(again)
            here.append([n, price, again[3]])
        else:
            here.append([n, price, count])
            count += 1

    end = max(h, default=-1) + 1
    for n in range(max(first, min(h, default=0)), end):
        now = h.get(n)
        for piece in list(here):
            if not now or piece[1] < now[0] * 0.995:
                drop(piece, n)
        if not now:
            continue
        low, middle, quantity = now
        if not any(abs(piece[1] / low - 1) < 0.005 for piece in here):
            add(n, low)
        here.sort(key=lambda piece: piece[1])
        while len(here) > quantity:
            drop(here[-1], n)
        while len(here) < quantity:
            add(n, max(low, middle))
    for piece in list(here):
        drop(piece, end)
    return out


def play(rows: list[tuple], start: int, *, purse: float = PURSE, asks=ASKS) -> dict:
    """A corner from hour `start` to its end, on paper. rows: (usual price, pace, pieces as _pieces gives them, vendor
    price) for each green. Looking in at LOOKS each day: gold back from what sold, what came back goes up again for less,
    and for BUY_HOURS everything there under its usual price is bought, the furthest under first, while the purse lasts.
    Sales come in shares of a piece: what to expect, luck aside. {"spent", "back" (after the cut and lost deposits),
    "worth" (what's left over, at half its usual price), "bought", "sold", "tries": [[put up, sold] for each ask]}."""
    gold, mail, spent, back, deposits, sold = purse, 0.0, 0.0, 0.0, 0.0, 0.0
    lots: list[list] = []  # [green, how much of it is left, its try, up until]
    mine: set = set()
    tries = [[0.0, 0.0] for _ in asks]
    pace = [[min(0.9, each * left(ask, usual)) for ask in asks] for usual, each, *_ in rows]  # an hour, at each ask
    for hour in range(LIFE_HOURS):
        if hour % 24 in LOOKS:
            gold, mail = gold + mail, 0.0
            for lot in lots:
                if lot[1] > 0.02 and lot[3] <= hour:
                    lot[2], lot[3] = min(lot[2] + 1, len(asks) - 1), hour + TRY_HOURS
                    tries[lot[2]][0] += lot[1]
            if hour < BUY_HOURS:
                now = start + hour
                there = sorted((price / usual, price, n, piece) for n, (usual, _, pieces, _) in enumerate(rows)
                               for came, gone, price, piece in pieces
                               if came <= now < gone and price < usual and (n, piece) not in mine)
                for _, price, n, piece in there:
                    if price <= gold:
                        gold -= price
                        spent += price
                        mine.add((n, piece))
                        lots.append([n, 1.0, 0, hour + TRY_HOURS])
                        tries[0][0] += 1
        up = collections.Counter(lot[0] for lot in lots if lot[1] > 0.02 and lot[3] > hour)
        for lot in lots:
            if lot[1] <= 0.02 or lot[3] <= hour:
                continue
            usual, _, _, vendor = rows[lot[0]]
            went = lot[1] * (1 - math.exp(-pace[lot[0]][lot[2]] / up[lot[0]]))
            lot[1] -= went
            tries[lot[2]][1] += went
            got = went * asks[lot[2]] * usual * 0.95
            sold, back, mail = sold + went, back + got, mail + got
            deposits += lot[1] * vendor * 0.6 / TRY_HOURS
    rest = sum(lot[1] * max(0.5 * rows[lot[0]][0], rows[lot[0]][3]) for lot in lots)
    return {"spent": spent, "back": back - deposits, "worth": rest, "bought": len(lots), "sold": sold, "tries": tries}


def _measure(conn, source_id: int, family: list[dict], at: int | None = None) -> tuple[dict, dict, dict, int]:
    """({variant: its usual price}, {variant: its pace}, the history, how many hours of it) for the greens of one suffix
    and armor type (`family`), as of `at`."""
    hist, hours = _history(conn, source_id, [g["vid"] for g in family], at)
    clean = {vid: _clean(h) for vid, h in hist.items()}
    end = hours - 4  # later than that, what went can still come back
    slots: dict[str, list] = {}
    for g in family:
        slots.setdefault(g["slot"], []).append(g)
    prices, paces = {}, {}
    for slot in slots.values():
        usual = _usual(slot, hist, clean, end)
        pace = _pace(slot, hist, clean, usual, end)
        for g in slot:
            if usual.get(g["level"]):
                prices[g["vid"]], paces[g["vid"]] = usual[g["level"]], pace[g["vid"]]
    return prices, paces, hist, hours


# --- which shelf -------------------------------------------------------------------------------

def rank(conn, source_id: int, *, purse: int = PURSE) -> list[dict]:
    """The shelves worth cornering on a house now, the best first: those with LEAST or more listings under their usual
    price that the purse can buy up, by what a corner begun two days ago would have made and what one begun now should
    (play). {"key", "name", "greens", "up": listings under their usual price, "cost", "was", "should": gold made,
    "makes": what to really expect of it, "spent", "bought", "sold", "tries": how the one begun two days ago would have
    gone}. It looks at some 150 suffixes in 4 armor types: 10 seconds or more, so once a snapshot will do
    (web.Api._corners)."""
    families: dict[tuple, list] = {}
    for g in greens(conn):
        families.setdefault((g["suffix"], g["type"]), []).append(g)
    prices = listed(conn, source_id, [g["vid"] for family in families.values() for g in family])
    asked = {vid: normal for vid, normal in conn.execute(
        "SELECT variant_id, normal FROM current WHERE source_id = ? AND normal IS NOT NULL", (source_id,))}
    out = []
    for (suffix, subclass_id), family in families.items():
        shelves = []
        for lowest in LOWEST:  # at first sight: is there anything on it to buy, and could the purse pay for it?
            low = [price for g in family if _on(g, lowest) for price, _ in prices.get(g["vid"], ())
                   if price < asked.get(g["vid"], 0)]
            if len(low) >= LEAST and sum(sorted(low)[:LEAST]) <= purse and sum(low) >= LEAST_COST:
                shelves.append(lowest)
        if not shelves:
            continue
        usual, pace, hist, hours = _measure(conn, source_id, family)
        for lowest in shelves:
            key = shelf_key(suffix, subclass_id, lowest)
            on = [g for g in family if g["vid"] in usual and _on(g, lowest)]
            under = [price for g in on for price, _ in prices.get(g["vid"], ()) if price < usual[g["vid"]]]
            if len(under) < LEAST or not LEAST_COST <= sum(under) <= purse:
                continue
            begun = max(0, hours - 1 - BUY_HOURS)
            past = [(usual[g["vid"]], pace[g["vid"]], _pieces(hist[g["vid"]], begun), g["vendor"]) for g in on]
            now = [(usual[g["vid"]], pace[g["vid"]],
                    [(0, 1, price, n) for n, (price, _) in enumerate(prices.get(g["vid"], ()))], g["vendor"]) for g in on]
            was = play(past, begun, purse=purse)
            should = play(now, 0, purse=purse)
            made = [p["back"] + p["worth"] - p["spent"] for p in (was, should)]
            out.append({"key": key, "name": shelf_name(key), "greens": len(on), "up": len(under), "cost": sum(under),
                        "was": round(made[0]), "should": round(made[1]), "makes": round(HONEST * sum(made) / 2),
                        "spent": round(was["spent"]),
                        "bought": was["bought"], "sold": round(was["sold"], 1),
                        "tries": [[round(a, 1), round(b, 1)] for a, b in was["tries"]]})
    out.sort(key=lambda r: -(r["was"] + r["should"]))
    return out


def choose(ranked: list[dict], given: dict[str, int], now: int) -> str | None:
    """The shelf for the next player who asks: the best that's worth it and nobody was given lately (`given`: {key: when}),
    as two players on one shelf would bid each other's profit away. With all of them given, the one given longest ago."""
    good = [r["key"] for r in ranked[:PICKS] if r["was"] > 0 and r["should"] > 0]
    free = [key for key in good if given.get(key, 0) < now - LIFE_HOURS * 3600]
    return (free or sorted(good, key=lambda key: given[key]) or [None])[0]


def shelf(conn, source_id: int, key: str, at: int | None = None) -> dict:
    """A shelf as the addon and the page need it: {"key", "name", "suffix", "type", "low", "high", "items": [{"vid",
    "item", "bonus", "name", "level", "slot", "icon", "vendor", "usual", "up": prices of what's for sale now}], the
    cheapest usual price first, "up", "cost": what's under its usual price now, "new", "new_cost": of that, what came
    in with the newest snapshot}. The usual prices are as they were at `at`, when the corner began: the sales it makes
    itself, at double, mustn't push them up."""
    suffix, subclass_id, lowest = parse_key(key)
    family = greens(conn, suffix, subclass_id)
    usual, *_ = _measure(conn, source_id, family, at)
    family = [g for g in family if g["vid"] in usual and _on(g, lowest)]
    prices = listed(conn, source_id, [g["vid"] for g in family])
    newest = conn.execute("SELECT last_taken_at FROM sources WHERE id = ?", (source_id,)).fetchone()[0]
    out = {"key": key, "name": shelf_name(key), "suffix": suffix, "type": TYPES[subclass_id], "low": lowest,
           "high": highest(lowest), "items": [], "up": 0, "cost": 0, "new": 0, "new_cost": 0}
    for g in family:
        price = round(usual[g["vid"]])
        up = prices.get(g["vid"], [])
        for asked, seen in up:
            if asked < price:
                out["up"], out["cost"] = out["up"] + 1, out["cost"] + asked
                if seen == newest:
                    out["new"], out["new_cost"] = out["new"] + 1, out["new_cost"] + asked
        out["items"].append({"vid": g["vid"], "item": g["item"], "bonus": g["bonus"], "name": g["name"], "level": g["level"],
                             "slot": g["slot"], "icon": g["icon"], "vendor": g["vendor"], "usual": price,
                             "up": [asked for asked, _ in up]})
    out["items"].sort(key=lambda i: (i["usual"], i["name"]))
    return out
