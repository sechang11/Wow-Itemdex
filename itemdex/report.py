"""Deal lists as plain text, CSV, or a standalone HTML page with item icons."""
from __future__ import annotations

import csv
import html
import io
import time

from . import money

QUALITY_COLORS = {
    "POOR": "#9d9d9d", "COMMON": "#ffffff", "UNCOMMON": "#1eff00", "RARE": "#3d8eff",
    "EPIC": "#b35cff", "LEGENDARY": "#ff8000", "ARTIFACT": "#e6cc80", "HEIRLOOM": "#00ccff",
    "WOW_TOKEN": "#00ccff",
}


def ago(ts: int | None, now: float | None = None) -> str:
    if not ts:
        return "never"
    secs = max(0, int((now or time.time()) - ts))
    if secs < 90:
        return "just now"
    if secs < 5400:
        return f"{secs // 60}m ago"
    if secs < 172800:
        return f"{secs // 3600}h ago"
    return f"{secs // 86400}d ago"


def plain(text) -> str:
    """ASCII-safe text for terminals (PowerShell garbles some characters when output is piped)."""
    return (text or "").replace(" · ", " - ").replace("·", "-")


def _trunc(text: str, width: int) -> str:
    text = plain(text)
    return text if len(text) <= width else text[: width - 3] + "..."


def _pct(change) -> str:
    return "-" if change is None else f"{change * 100:+.0f}%"


def _dev(d: dict) -> str:
    if d["signal"] in ("gap", "levels") or d["z"] is None:
        return "levels" if d["signal"] == "levels" else "gap"
    return f"{d['z']:+.1f}sd"


def _label(d: dict) -> str:
    return d["name"] + (f" ({d['variant']})" if d["variant"] and d["variant"] != "battle pet" else "")


def text_table(deals: list[dict], total: int, *, direction: str = "low") -> str:
    if not deals:
        return "Nothing matches these filters right now."
    spikes = direction == "high"
    head = ["#", "Item", "Source", "Now", "Normal", "Change", "Dev", "Listed" if spikes else "Deal qty",
            "Seen" if spikes else "Est. profit"]
    rows = []
    for i, d in enumerate(deals, 1):
        rows.append([
            str(i), _trunc(_label(d), 38), _trunc(d["source"], 24), money.fmt(d["price"], short=True),
            money.fmt(d["normal"], short=True) + ("*" if d["ref_kind"] == "listings" else ""),
            _pct(d["change"]), _dev(d),
            f"{d['quantity']:,}" if spikes else f"{d['deal_qty'] or 0:,}",
            ago(d["taken_at"]) if spikes else (money.fmt(d["profit"], short=True) if d["profit"] else "-"),
        ])
    widths = [max(len(r[c]) for r in [head] + rows) for c in range(len(head))]
    right = {0, 3, 4, 5, 6, 7, 8}

    def line(cells):
        return "  ".join(cell.rjust(widths[c]) if c in right else cell.ljust(widths[c])
                         for c, cell in enumerate(cells)).rstrip()

    out = [line(head), line(["-" * w for w in widths])] + [line(r) for r in rows]
    note = f"{len(deals)} of {total} shown." if total > len(deals) else f"{total} found."
    if any(d["ref_kind"] == "listings" for d in deals):
        note += "  * = no price history yet; compared with the other current listings (gap)."
    out += ["", note]
    return "\n".join(out)


def csv_text(deals: list[dict]) -> str:
    buf = io.StringIO()
    fields = ["item_id", "name", "variant", "quality", "source", "price", "normal", "change", "z", "gap",
              "signal", "deal_qty", "profit", "quantity", "taken_at", "icon"]
    writer = csv.DictWriter(buf, fieldnames=fields, extrasaction="ignore", lineterminator="\n")
    writer.writeheader()
    writer.writerows(deals)
    return buf.getvalue()


SOURCE_NOTE = ("Auction and item data from the Blizzard Developer API, provided as is. Itemdex is a fan project, "
               "not affiliated with or endorsed by Blizzard Entertainment. World of Warcraft is a trademark of "
               "Blizzard Entertainment, Inc.")
DEMO_NOTE = ("Demo: made-up prices for real Classic items. Itemdex is a fan project, not affiliated with or "
             "endorsed by Blizzard Entertainment.")


def html_page(deals: list[dict], total: int, *, direction: str = "low", subtitle: str = "", flavor: str = "forever",
              demo: bool = False) -> str:
    wowhead = "https://www.wowhead.com/item=" if flavor == "retail" else "https://www.wowhead.com/classic/item="
    spikes = direction == "high"
    esc = html.escape
    rows = []
    for d in deals:
        color = QUALITY_COLORS.get(d["quality"] or "", "#ffffff")
        icon = (f'<img src="{esc(d["icon"])}" alt="" width="36" height="36" loading="lazy">'
                if d["icon"] else '<span class="noicon">?</span>')
        variant = f'<div class="sub">{esc(d["variant"])}</div>' if d["variant"] else ""
        ref = money.fmt(d["normal"]) + (' <span class="sub">(other listings)</span>' if d["ref_kind"] == "listings" else "")
        tail = (f"<td>{d['quantity']:,}</td>" if spikes else
                f"<td>{d['deal_qty'] or 0:,}</td><td>{esc(money.fmt(d['profit'])) if d['profit'] else '-'}</td>")
        rows.append(
            f'<tr><td class="icon" style="border-color:{color}">{icon}</td>'
            f'<td><a href="{wowhead}{d["item_id"]}" style="color:{color}">{esc(d["name"])}</a>{variant}'
            f'<div class="sub">{esc(d["source"])}</div></td>'
            f'<td class="num">{esc(money.fmt(d["price"]))}</td><td class="num">{ref}</td>'
            f'<td class="num {"up" if spikes else "down"}">{_pct(d["change"])}</td>'
            f'<td class="num">{esc(_dev(d).replace("sd", "σ"))}</td>{tail.replace("<td>", "<td class=num>")}</tr>')
    head_tail = '<th class="num">Listed</th>' if spikes else '<th class="num">Deal qty</th><th class="num">Est. profit</th>'
    title = "Price spikes" if spikes else "Auction house deals"
    generated = time.strftime("%Y-%m-%d %H:%M")
    return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Itemdex: {title}</title>
<style>
body{{margin:0;padding:32px;background:#0e1117;color:#dfe5ee;font:14px/1.45 system-ui,-apple-system,"Segoe UI",sans-serif}}
h1{{margin:0 0 4px;font-size:24px;font-weight:650;color:#f0c552}} .meta{{color:#8a96a8;margin-bottom:20px}}
table{{border-collapse:collapse;width:100%;max-width:1100px}} th{{text-align:left;color:#8a96a8;font-weight:500;padding:8px 10px;border-bottom:1px solid #2a3443}}
td{{padding:8px 10px;border-bottom:1px solid #1d2531;vertical-align:middle}} th.num{{text-align:right}} td.num{{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}}
td.icon{{width:36px;padding:4px}} td.icon img,td.icon .noicon{{display:block;width:36px;height:36px;border-radius:4px;border:1px solid;border-color:inherit}}
.noicon{{text-align:center;line-height:36px;color:#8a96a8;background:#151b23}} a{{text-decoration:none;font-weight:600}}
.sub{{color:#8a96a8;font-size:12px}} .down{{color:#4fd18b}} .up{{color:#ff7b72}}
.foot{{max-width:1100px;margin-top:24px;color:#8a96a8;font-size:12px}}
</style></head><body>
<h1>{title}</h1>
<div class="meta">{esc(subtitle)} · {total} found · generated {generated}</div>
<table><thead><tr><th></th><th>Item</th><th class="num">Now</th><th class="num">Normal</th><th class="num">Change</th><th class="num">Deviation</th>{head_tail}</tr></thead>
<tbody>{''.join(rows) or '<tr><td colspan=8>Nothing matches these filters right now.</td></tr>'}</tbody></table>
<p class="foot">{esc(DEMO_NOTE if demo else SOURCE_NOTE)}</p>
</body></html>"""
