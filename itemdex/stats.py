"""Price math with no I/O: per-snapshot summaries and robust "regular price" baselines.

Prices move multiplicatively (a 10g item drifting to 12g is like a 100g item drifting
to 120g), so deviations are measured on ln(price). The spread uses robust measures instead
of a plain standard deviation, so the occasional 1-copper troll listing or 50x overpriced
auction cannot drag the regular price around: the median absolute deviation, or the
interquartile range when that's wider. The MAD reads zero when more than half the hours sat at
one price, as when a single listing sits unsold; the quartiles still see the other prices.
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field

MARKET_FRACTION = 0.15  # "market" = average of the cheapest 15% of units on sale
GAP_PERCENTILE = 0.30   # where the rest of the current listings sit, for the gap signal
MAD_TO_SD = 1.4826      # scales a median absolute deviation to a normal standard deviation
IQR_TO_SD = 1.349       # scales an interquartile range to a normal standard deviation
MIN_SPREAD = 0.05       # floor on the ln-price spread (about 5%) so rock-steady prices don't explode


@dataclass
class Summary:
    min_price: int
    market: int
    median: int
    quantity: int
    auctions: int
    levels: list = field(repr=False)  # [(unit price, quantity, auctions)], cheapest first
    gap_ref: int | None


def collapse(listings) -> list[tuple[int, int, int]]:
    """[(unit_price, quantity), ...] -> [(price, total quantity, auctions), ...] by price."""
    levels: list[tuple[int, int, int]] = []
    for price, qty in sorted(listings):
        if levels and levels[-1][0] == price:
            _, q, n = levels[-1]
            levels[-1] = (price, q + qty, n + 1)
        else:
            levels.append((price, qty, 1))
    return levels


def weighted_percentile(levels, total: int, fraction: float) -> int:
    """Price of the unit `fraction` of the way up the quantity-weighted price ladder."""
    target = max(1, math.ceil(total * fraction))
    seen = 0
    for price, qty, _ in levels:
        seen += qty
        if seen >= target:
            return price
    return levels[-1][0]


def summarize(listings) -> Summary:
    levels = collapse(listings)
    total = sum(q for _, q, _ in levels)
    want = max(1, math.ceil(total * MARKET_FRACTION))
    taken = spent = 0
    for price, qty, _ in levels:
        take = min(qty, want - taken)
        spent += price * take
        taken += take
        if taken >= want:
            break
    gap_ref = None
    if len(levels) >= 2:
        first_qty, first_auctions = levels[0][1], levels[0][2]
        if first_qty < total * GAP_PERCENTILE:
            # the cheapest price holds under 30% of what's on sale: compare it with where the rest sit
            gap_ref = weighted_percentile(levels, total, GAP_PERCENTILE)
        elif first_auctions * 2 <= sum(n for _, _, n in levels[1:]):
            # a small market: a lone cheap auction against at least twice as many others
            gap_ref = levels[1][0]
        else:
            gap_ref = levels[0][0]  # most of the supply sits at the cheapest price: that's the market
    return Summary(
        min_price=levels[0][0],
        market=round(spent / taken),
        median=weighted_percentile(levels, total, 0.5),
        quantity=total,
        auctions=sum(n for _, _, n in levels),
        levels=levels,
        gap_ref=gap_ref,
    )


def median(sorted_values):
    n = len(sorted_values)
    mid = n // 2
    return sorted_values[mid] if n % 2 else (sorted_values[mid - 1] + sorted_values[mid]) / 2


def quantile(sorted_values, fraction: float) -> float:
    """The value `fraction` of the way through, interpolating between neighbors."""
    pos = (len(sorted_values) - 1) * fraction
    low = math.floor(pos)
    high = min(low + 1, len(sorted_values) - 1)
    return sorted_values[low] + (sorted_values[high] - sorted_values[low]) * (pos - low)


def robust_baseline(prices, min_spread: float = MIN_SPREAD):
    """(center, spread, n) of ln(price), or None. exp(center) is the regular price."""
    logs = sorted(math.log(p) for p in prices if p and p > 0)
    if not logs:
        return None
    center = median(logs)
    mad = median(sorted(abs(x - center) for x in logs))
    iqr = quantile(logs, 0.75) - quantile(logs, 0.25)
    return center, max(MAD_TO_SD * mad, iqr / IQR_TO_SD, min_spread), len(logs)


def deviations(price: float, center: float, spread: float) -> float:
    """How many spreads `price` sits from the regular price (negative = cheaper)."""
    return (math.log(price) - center) / spread


def cutoff_price(normal: float, spread: float, sigma: float, discount: float) -> float:
    """Highest price that is both `sigma` deviations and `discount` below normal."""
    return normal * min(math.exp(-sigma * spread), 1.0 - discount)
