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


def _settle(listings: list, could_expire: set, ended: list | None = None) -> tuple[int, int]:
    """(units, copper) bought from one item's listings: (unit price, units taken, time left, gone,
    first seen). `ended`, if given, gets (unit price, bought, first seen) for each auction that's gone."""
    untouched = [price for price, taken, *_ in listings if taken == 0]
    floor = min(untouched) if untouched else None
    units = value = 0
    for price, taken, left, gone, first_seen in listings:
        bought = not (taken == 0 or (gone and left in could_expire) or (floor is not None and price > floor))
        if gone and ended is not None:
            ended.append((price, bought, first_seen))
        if bought:
            units += taken
            value += taken * price
    return units, value


def detect(conn, source_id: int, now_quantity: dict[int, int], gap: int,
           ended: dict | None = None) -> dict[int, tuple[int, int]]:
    """{variant_id: (units, copper)} bought between the auctions stored for a house and its new
    snapshot. now_quantity: auction id -> units in the new snapshot. gap: seconds between them.
    `ended`, if given, gets {variant_id: [(unit price, bought, first seen), ...]} for the auctions
    that are gone: bought, or run out or cancelled."""
    if gap <= 0 or gap > MAX_GAP:
        return {}
    could_expire = {left for left, (least, _) in TIME_LEFT.items() if least < gap}
    out: dict[int, tuple[int, int]] = {}
    current, listings = None, []

    def close():
        gone: list | None = [] if ended is not None else None
        units, value = _settle(listings, could_expire, gone)
        if units:
            out[current] = (units, value)
        if gone:
            ended[current] = gone

    for vid, auction_id, qty, price, left, first_seen in conn.execute(
            "SELECT variant_id, auction_id, quantity, unit_price, time_left, first_seen FROM auctions "
            "WHERE source_id = ? AND unit_price IS NOT NULL AND auction_id > 0 ORDER BY variant_id", (source_id,)):
        if vid != current:
            if listings:
                close()
            current, listings = vid, []
        still = now_quantity.get(auction_id)
        listings.append((price, qty if still is None else max(0, qty - still), left, still is None, first_seen))
    if listings:
        close()
    return out
