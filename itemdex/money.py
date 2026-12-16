"""Copper <-> "12g 34s 56c"."""
from __future__ import annotations

import re

_MONEY = re.compile(r"(?:(\d+(?:\.\d+)?)g)?(?:(\d+)s)?(?:(\d+)c)?")


def fmt(copper, *, short: bool = False) -> str:
    if copper is None:
        return "-"
    c = int(round(copper))
    sign = "-" if c < 0 else ""
    c = abs(c)
    gold, rest = divmod(c, 10_000)
    silver, cop = divmod(rest, 100)
    if gold >= 10_000 or (short and gold >= 100):
        return f"{sign}{gold:,}g"
    parts = []
    if gold:
        parts.append(f"{gold:,}g")
    if silver:
        parts.append(f"{silver}s")
    if cop and gold < (1 if short else 100):
        parts.append(f"{cop}c")
    return sign + (" ".join(parts) or "0c")


def parse(text) -> int:
    """'1g', '50s', '1g50s', '2.5g' or plain copper '12345' -> copper."""
    t = str(text).strip().lower().replace(",", "").replace(" ", "")
    if t.isdigit():
        return int(t)
    m = _MONEY.fullmatch(t)
    if not t or not m or not any(m.groups()):
        raise ValueError(f"can't read {text!r} as money (try 1g, 50s, 1g50s or copper)")
    gold, silver, cop = m.groups()
    return round(float(gold or 0) * 10_000) + int(silver or 0) * 100 + int(cop or 0)
