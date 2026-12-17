"""Estimated sales: what the auction house snapshots imply was bought.

Blizzard's API lists what's for sale, never what sold. Between two snapshots, an auction that's
gone, or a commodity listing holding fewer units, was most likely bought. Two things look the
same, and are left out:
  * auctions that ran out: time left comes in bands (under 30 minutes, 30 minutes to 2 hours,
    2 to 12 hours, over 12 hours), and an auction whose band starts below the gap between the
    snapshots may simply have expired. With hourly snapshots that's anything under 2 hours, which
    is where every unsold auction is last seen;
  * cancels: buyers take the cheapest first (commodity purchases always do), so a listing that
    went while a cheaper one of the same item sat untouched was cancelled, not bought.
A cancel at the bottom of the list still counts as a sale, so these are estimates.
"""
from __future__ import annotations

# seconds left (at least, at most) for each band of time left Blizzard reports
TIME_LEFT = {"SHORT": (0, 1800), "MEDIUM": (1800, 7200), "LONG": (7200, 43200), "VERY_LONG": (43200, 172800)}
WINDOW_DAYS = 7  # sold per day and the average sale price cover this many days
KEEP_DAYS = WINDOW_DAYS + 1  # older sales aren't read, so they're dropped (analyze.compact)
MIN_SALES = 5  # units sold over the window before the average sale price counts as an item's price
MAX_GAP = TIME_LEFT["VERY_LONG"][1]  # snapshots further apart tell nothing: anything could have run out


def _settle(listings: list, could_expire: set) -> tuple[int, int]:
    """(units, copper) bought from one item's listings: (unit price, units taken, time left, gone)."""
    untouched = [price for price, taken, _, _ in listings if taken == 0]
    floor = min(untouched) if untouched else None
    units = value = 0
    for price, taken, left, gone in listings:
        if taken == 0 or (gone and left in could_expire) or (floor is not None and price > floor):
            continue
        units += taken
        value += taken * price
    return units, value


def detect(conn, source_id: int, now_quantity: dict[int, int], gap: int) -> dict[int, tuple[int, int]]:
    """{variant_id: (units, copper)} bought between the auctions stored for a house and its new
    snapshot. now_quantity: auction id -> units in the new snapshot. gap: seconds between them."""
    if gap <= 0 or gap > MAX_GAP:
        return {}
    could_expire = {left for left, (least, _) in TIME_LEFT.items() if least < gap}
    out: dict[int, tuple[int, int]] = {}
    current, listings = None, []
    for vid, auction_id, qty, price, left in conn.execute(
            "SELECT variant_id, auction_id, quantity, unit_price, time_left FROM auctions "
            "WHERE source_id = ? AND unit_price IS NOT NULL AND auction_id > 0 ORDER BY variant_id", (source_id,)):
        if vid != current:
            if listings:
                units, value = _settle(listings, could_expire)
                if units:
                    out[current] = (units, value)
            current, listings = vid, []
        still = now_quantity.get(auction_id)
        listings.append((price, qty if still is None else max(0, qty - still), left, still is None))
    if listings:
        units, value = _settle(listings, could_expire)
        if units:
            out[current] = (units, value)
    return out
