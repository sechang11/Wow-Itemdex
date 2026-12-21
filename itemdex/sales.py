"""Estimated sales: what the auction house snapshots imply was bought.

Blizzard's API lists what's for sale, never what sold. Between two snapshots, an auction that's
gone, or a commodity listing holding fewer units, was most likely bought. Two things look the
same, and are left out:
  * auctions that ran out: time left comes in bands (under 30 minutes, 30 minutes to 2 hours,
    2 to 12 hours, over 12 hours), and an auction whose band starts below the gap between the
    snapshots may simply have expired. With hourly snapshots that's anything under 2 hours, which
    is where every unsold auction is last seen;
  * cancels: buyers take the cheapest first (commodity purchases always do), so a listing that
    went while a cheaper one of the same item sat untouched was cancelled, not bought. And gear (an
    item that doesn't stack) that went while priced far over its regular price was most likely
    cancelled too, often a mistyped price taken down to list again (CANCEL_SIGMA, CANCEL_RATIO).
    Commodities are left to the first rule: their cheapest listing going at a new high price is
    how a reset sells.
A cancel at the bottom of the list still counts as a sale, so these are estimates.

Each auction keeps count of the units bought from it, as stacks often go a few at a time. When it
ends, it counts for the share of its units bought: a stack of 20 that sold 15 and ran out with 5 is
0.75 of a sale. Counting only stacks bought whole said Thistle Tea sold 5% of the time while 5,600
sold a day. Gear, one item to an auction, is bought or not. (Taking gear
down and putting it up again within the hour doesn't explain much of that: on 2026-12-18, a new
auction of the same item showed up for 17% of the random-suffix gear counted as bought, against
10% for gear that didn't go and 20% for gear that ran out. So there's no rule for it.)
"""
from __future__ import annotations

import math

from . import stats

# seconds left (at least, at most) for each band of time left Blizzard reports
TIME_LEFT = {"SHORT": (0, 1800), "MEDIUM": (1800, 7200), "LONG": (7200, 43200), "VERY_LONG": (43200, 172800)}
WINDOW_DAYS = 7  # sold per day and the average sale price cover this many days
KEEP_DAYS = WINDOW_DAYS + 1  # older sales aren't read, so they're dropped (analyze.compact)
MIN_SALES = 5  # units sold over the window before the average sale price counts as an item's price
MAX_GAP = TIME_LEFT["VERY_LONG"][1]  # snapshots further apart tell nothing: anything could have run out
OUTCOME_DAYS = 14  # how auctions ended (sold or not, by price and listing hour) is kept this long
# A buyer taking over half of what was listed (20 units or more) between two snapshots while the cheapest
# price at least doubles is buying out the market for a reset, not ordinary demand: those sales stay out
# of sold per day and the average price. (A fast market that sells most of its stock at a steady price
# keeps them.)
SWEEP_UNITS = 20
SWEEP_SHARE = 0.5
SWEEP_JUMP = 2.0
# Price levels for those outcomes, as price ÷ regular price: bucket n holds ratios from EDGES[n-1]
# up to EDGES[n] (bucket 0 is under 0.8, the last is 2.0 and over).
PRICE_EDGES = (0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 2.0)
# Gear that goes while priced at least this many spreads and this many times over its regular price
# counts as cancelled: it ended unsold, as if it ran out. (Both, so a rock-steady price doesn't make
# a small premium look like a mistake.)
CANCEL_SIGMA = 3.0
CANCEL_RATIO = 1.5


def cancel_price(normal: float | None, spread: float | None) -> float | None:
    """The price from which gear that went counts as cancelled, or None without a regular price."""
    if not normal or not spread:
        return None
    return normal * max(math.exp(CANCEL_SIGMA * spread), CANCEL_RATIO)


def organic(alias: str = "s") -> tuple[str, str]:
    """(joins, condition) that leave buy-outs (SWEEP_*) out of a query on the sales table aliased
    `alias`: it compares the units bought with what the snapshot before listed, and the cheapest
    price before with the cheapest after."""
    joins = (f" LEFT JOIN snapshots sweep_sn ON sweep_sn.source_id = {alias}.source_id "
             f"AND sweep_sn.taken_at = {alias}.taken_at"
             f" LEFT JOIN stats sweep_st ON sweep_st.source_id = {alias}.source_id "
             f"AND sweep_st.variant_id = {alias}.variant_id AND sweep_st.taken_at = {alias}.taken_at - sweep_sn.sales_gap"
             f" LEFT JOIN stats sweep_now ON sweep_now.source_id = {alias}.source_id "
             f"AND sweep_now.variant_id = {alias}.variant_id AND sweep_now.taken_at = {alias}.taken_at")
    condition = (f"NOT ({alias}.quantity >= {SWEEP_UNITS} AND sweep_st.quantity IS NOT NULL "
                 f"AND {alias}.quantity > {SWEEP_SHARE} * sweep_st.quantity "
                 f"AND sweep_now.min_price >= {SWEEP_JUMP} * sweep_st.min_price)")
    return joins, condition


def price_bucket(price: int, reference: int | float | None) -> int | None:
    """Which PRICE_EDGES bucket a price falls in against a reference price (None without one)."""
    if not reference or not price:
        return None
    ratio = price / reference
    return next((n for n, edge in enumerate(PRICE_EDGES) if ratio < edge), len(PRICE_EDGES))


def _settle(listings: list, could_expire: set, ended: list | None = None,
            cancel_at: float | None = None, progress: dict | None = None) -> tuple[int, int, int | None]:
    """(units, copper, the middle one's price) bought from one item's listings: (unit price, units
    taken, time left, gone, first seen, gear, auction id, units bought from it before). `ended`, if
    given, gets (unit price, the share of its units bought, first seen, bought at the end) for each
    auction that's gone; `progress` the units bought from each one still up, where that grew. Gear
    gone at `cancel_at` or more was cancelled (cancel_price)."""
    untouched = [price for price, taken, *_ in listings if taken == 0]
    floor = min(untouched) if untouched else None
    sold = []
    for price, taken, left, gone, first_seen, gear, auction_id, before in listings:
        cancelled = gone and gear and cancel_at is not None and price >= cancel_at
        bought = not (taken == 0 or (gone and left in could_expire) or (floor is not None and price > floor)
                      or cancelled)
        total = before + (taken if bought else 0)
        if gone and ended is not None:  # what it had: what was bought before, and what went now
            ended.append((price, total / (before + taken) if before + taken else 0.0, first_seen, bought))
        elif not gone and progress is not None and total != before:
            progress[auction_id] = total
        if bought:
            sold.append((price, taken, 1))
    units = sum(taken for _, taken, _ in sold)
    value = sum(price * taken for price, taken, _ in sold)
    return units, value, stats.weighted_percentile(sorted(sold), units, 0.5) if units else None


def detect(conn, source_id: int, now_quantity: dict[int, int], gap: int,
           ended: dict | None = None, progress: dict | None = None) -> dict[int, tuple[int, int, int]]:
    """{variant_id: (units, copper, the middle one's price)} bought between the auctions stored for
    a house and its new snapshot. now_quantity: auction id -> units in the new snapshot. gap: seconds between them.
    `ended`, if given, gets {variant_id: [(unit price, share of its units bought, first seen, bought
    at the end), ...]} for the auctions that are gone: bought, or run out or cancelled. `progress`,
    if given, gets {auction id: units bought from it so far} for those still up whose count grew."""
    if gap <= 0 or gap > MAX_GAP:
        return {}
    could_expire = {left for left, (least, _) in TIME_LEFT.items() if least < gap}
    # regular prices as the snapshot before had them (current isn't refreshed yet)
    cancel_at = {vid: cancel_price(normal, spread) for vid, normal, spread in conn.execute(
        "SELECT variant_id, normal, spread FROM current WHERE source_id = ? AND normal IS NOT NULL", (source_id,))}
    out: dict[int, tuple[int, int]] = {}
    current, listings = None, []

    def close():
        gone: list | None = [] if ended is not None else None
        units, value, price = _settle(listings, could_expire, gone, cancel_at.get(current), progress)
        if units:
            out[current] = (units, value, price)
        if gone:
            ended[current] = gone

    for vid, auction_id, qty, price, left, first_seen, gear, before in conn.execute(
            "SELECT a.variant_id, a.auction_id, a.quantity, a.unit_price, a.time_left, a.first_seen, "
            "i.stackable = 0, a.bought FROM auctions a LEFT JOIN items i ON i.id = a.item_id "
            "WHERE a.source_id = ? AND a.unit_price IS NOT NULL AND a.auction_id > 0 ORDER BY a.variant_id",
            (source_id,)):
        if vid != current:
            if listings:
                close()
            current, listings = vid, []
        still = now_quantity.get(auction_id)
        listings.append((price, qty if still is None else max(0, qty - still), left, still is None, first_seen,
                         bool(gear), auction_id, before or 0))
    if listings:
        close()
    return out
