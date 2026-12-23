"""Command line entry point:  python dex.py <command> [options]"""
from __future__ import annotations

import argparse
import json
import os
import sys
import threading
import time
import traceback
from pathlib import Path

from . import __version__, analyze, collect, db, forever, items, money, report, retention
from .api import ApiError, AuthError, BlizzardAPI
from .config import DATA_DIR, DEMO_DB, Settings, load_settings


def _api(s: Settings) -> BlizzardAPI:
    return BlizzardAPI.from_settings(s)


def shared_api(make_api=None):
    """A maker that builds one Battle.net client and then keeps handing out that one, so the
    collector and the site's Check-now button share its token and its rate limit. If building it
    fails (no keys yet), the next call tries again."""
    make_api = make_api or _api
    lock, made = threading.Lock(), []

    def make(s: Settings) -> BlizzardAPI:
        with lock:
            if not made:
                made.append(make_api(s))
            return made[0]
    return make


def _counts(conn) -> str:
    total, named, icons = conn.execute(
        "SELECT COUNT(*), COUNT(name), COALESCE(SUM(icon IS NOT NULL AND icon != ''), 0) FROM items").fetchone()
    return f"itemdex: {total:,} items, {named:,} with details, {icons:,} with icons"


def _resolve_source(conn, value: str | None) -> int | None:
    if not value:
        return None
    if value.isdigit():
        return int(value)
    row = conn.execute("SELECT id FROM sources WHERE key = ? OR name LIKE ? ORDER BY id LIMIT 1",
                       (value, f"%{value}%")).fetchone()
    if not row:
        raise SystemExit(f"No source matches {value!r}. Known: " + ", ".join(
            f"{r['id']}={r['name']}" for r in conn.execute("SELECT id, name FROM sources")))
    return row[0]


def cmd_check(args, s: Settings) -> None:
    print(f"Itemdex {__version__}")
    print(f"  region {s.region}, flavor {s.flavor}, locale {s.locale}")
    print(f"  namespaces {s.namespace('dynamic')} / {s.namespace('static')}")
    print(f"  database {s.db_path}")
    if s.is_forever:
        print(f"  rulesets: {', '.join(s.rulesets)}" + (f"  houses: {', '.join(s.houses)}" if s.houses else ""))
    else:
        print(f"  realms: {', '.join(s.realms) or '(none set)'}" + (f"  houses: {', '.join(s.houses)}" if s.houses else ""))
    if s.is_retail:
        print(f"  region-wide commodities: {'on' if s.commodities else 'off'}")
    api = _api(s)
    api.token()
    print("  Battle.net credentials: OK")
    try:
        price = (api.dynamic("/data/wow/token/index").data or {}).get("price")
        print(f"  WoW Token price right now: {money.fmt(price)}")
    except ApiError as e:
        print(f"  (WoW Token price not available here: {e})")
    conn = db.connect(s.db_path)
    specs = collect.resolve_sources(conn, api, s)
    for spec in specs:
        print(f"  will track: {report.plain(spec.name)}  ({spec.path})")
    if not specs:
        print("  nothing to track yet: set WOW_REALMS in .env (run `python dex.py realms` to find ids)")


def cmd_houses(args, s: Settings) -> None:
    if not s.is_forever:
        raise SystemExit("`houses` is for WoW: Forever (WOW_FLAVOR=forever). Other flavors use `realms`.")
    api = _api(s)
    conn = db.connect(s.db_path)
    ids = forever.ruleset_ids(conn, api, s)
    print("Rulesets: " + ", ".join(f"{forever.RULESET_LABELS[k]} = {v}" for k, v in ids.items()))
    listed = forever.house_index(conn, api, s, ids.get("normal", forever.RULESET_IDS["normal"]))
    print(f"\nAuction houses ({len(listed)} listed by the API). The ruleset of each house comes from the community "
          "mapping, not the API:")
    for ruleset, trio in forever.HOUSES.items():
        cells = []
        for faction, house_id in zip(forever.FACTIONS, trio):
            missing = " (not listed!)" if listed and str(house_id) not in listed else ""
            cells.append(f"{faction.title()} {house_id}{missing}")
        print(f"  {forever.RULESET_LABELS[ruleset]:<9} {', '.join(cells)}")
    mapped = {str(h) for trio in forever.HOUSES.values() for h in trio}
    extra = sorted(set(listed) - mapped)
    if extra:
        print("  listed but not mapped: " + ", ".join(f"{h} ({listed[h]})" for h in extra))
    print(f"\nTracking: WOW_RULESET={','.join(s.rulesets)}" + (f"  WOW_HOUSES={','.join(s.houses)}" if s.houses else "")
          + "   (set these in .env; WOW_HOUSES takes faction names or house ids)")


def cmd_realms(args, s: Settings) -> None:
    if s.is_forever:
        print("WoW: Forever has no realms: auction houses belong to rulesets.\n")
        return cmd_houses(args, s)
    rows = collect.list_connected_realms(_api(s), s)
    needle = (args.search or "").lower()
    shown = [r for r in rows if not needle or any(needle in name.lower() for name in r[1])]
    for crid, names, pop in shown:
        print(f"{crid:>6}  {', '.join(names)}" + (f"  [{pop}]" if pop else ""))
    print(f"\n{len(shown)} connected realms. Put the id (or a realm name) in .env, e.g.  WOW_REALMS="
          f"{shown[0][0] if shown else 3678}")


def cmd_collect(args, s: Settings) -> None:
    api = _api(s)
    conn = db.connect(s.db_path)
    started = time.time()
    print(f"Collecting {s.region.upper()} {s.flavor} auction data...")
    collect.collect_all(conn, api, s, force=args.force, item_budget=args.item_budget)
    print(f"Done in {time.time() - started:.0f}s ({api.requests:,} API requests). {_counts(conn)}")
    if args.top:
        deals, total = analyze.find_deals(conn, s, limit=args.top)
        print()
        print(report.text_table(deals, total))


CHASE_MINUTES = 10  # a snapshot that's late gets looked for every minute, this long


def next_round_in(every: float, due: int | None, now: float) -> float:
    """Seconds until the collector's next round: `every` minutes, or sooner so that a round lands
    a minute after Blizzard's next snapshot is due. If it's late, one each minute for a while."""
    wait = every * 60
    if due:
        until = due + 60 - now
        if until > 0:
            wait = min(wait, until)
        elif until > -CHASE_MINUTES * 60:
            wait = min(wait, 60)
    return wait


def run_collector(s: Settings, *, every: float, item_budget: float, top: int = 0, log=print,
                  stop: threading.Event | None = None, rounds: int | None = None, make_api=None) -> None:
    """Collect, wait up to `every` minutes (less when Blizzard's next snapshot is due sooner), repeat.
    A round that fails is logged and retried next time. `stop` and `rounds` end it early (for tests);
    `make_api` replaces the real Battle.net client."""
    stop = stop or threading.Event()
    api = (make_api or _api)(s)
    conn = db.connect(s.db_path)
    done = 0
    try:
        while not stop.is_set():
            log(f"[{time.strftime('%H:%M')}] checking...")
            try:
                results = collect.collect_all(conn, api, s, item_budget=item_budget, log=log)
                if top and any(collect.is_new(v) for v in results.values()):
                    deals, total = analyze.find_deals(conn, s, limit=top)
                    log(report.text_table(deals, total))
            except ApiError as e:
                log(f"  error: {e} (will retry next round)")
            except Exception:  # noqa: BLE001 - one bad round shouldn't end collecting
                log(traceback.format_exc().rstrip())
                log("  that round failed; will retry next round")
            done += 1
            if rounds is not None and done >= rounds:
                break
            stop.wait(next_round_in(every, collect.next_due(conn), time.time()))
    finally:
        conn.close()


def cmd_watch(args, s: Settings) -> None:
    print(f"Checking for new snapshots every {args.every} minutes (Blizzard publishes about hourly). Ctrl+C stops.")
    run_collector(s, every=args.every, item_budget=args.item_budget, top=args.top)


RETRY_MINUTES = 10


def collect_in_background(s: Settings, *, every: float, item_budget: float, make_api=None,
                          retry_minutes: float = RETRY_MINUTES, log=None,
                          stop: threading.Event | None = None) -> threading.Thread:
    """`serve --collect`: the collector runs next to the website, in the same process, so both use
    the same database file (a Railway volume belongs to one service). If it can't start, for
    example because the API keys aren't set yet, it says why and tries again; the site stays up."""
    stop = stop or threading.Event()
    log = log or (lambda message: print(f"collector: {message}", flush=True))

    def loop() -> None:
        while not stop.is_set():
            try:
                run_collector(s, every=every, item_budget=item_budget, log=log, make_api=make_api, stop=stop)
            except (Exception, SystemExit) as e:  # noqa: BLE001
                log(f"stopped: {e}")
            if not stop.is_set():
                log(f"starting again in {retry_minutes:g} minutes")
                stop.wait(retry_minutes * 60)

    thread = threading.Thread(target=loop, name="collector", daemon=True)
    thread.start()
    return thread


def cmd_items(args, s: Settings) -> None:
    api = _api(s)
    conn = db.connect(s.db_path)
    if args.all:
        print("Loading every item in the game from the item search API (resumable)...")
        items.crawl_all_items(conn, api, s)
        print("Loading icons in bulk from the media search API...")
        items.crawl_icons(conn, api, s)
    if args.all_icons:
        print("Fetching every missing icon one item at a time. Blizzard allows 36,000 requests an hour, "
              "so a full run takes hours; it is safe to stop and resume.")
    items.sync_listed(conn, api, s, limit=args.limit, budget=None, only_listed=not args.all_icons)
    items.refresh_stale(conn, api, s, budget=None)
    items.sync_pets(conn, api, s)
    print(_counts(conn))


def _deal_args(args, s: Settings, conn):
    return dict(
        source_id=_resolve_source(conn, args.source),
        direction="high" if args.spikes else "low",
        signal=args.signal,
        sigma=args.sigma,
        discount=None if args.discount is None else args.discount / 100,
        gap=None if args.gap is None else args.gap / 100,
        min_value=None if args.min_value is None else money.parse(args.min_value),
        text=args.search,
        sort=args.sort,
        limit=args.limit,
        agree=args.agree,
    )


def cmd_deals(args, s: Settings) -> None:
    if not Path(s.db_path).exists():
        raise SystemExit(f"No database at {s.db_path}. Run `python dex.py collect` (or `python dex.py demo`).")
    conn = db.connect(s.db_path)
    retention.enforce(conn, s)  # nothing older than the 30-day limit, even if collecting stopped
    kwargs = _deal_args(args, s, conn)
    deals, total = analyze.find_deals(conn, s, **kwargs)
    if args.json:
        print(json.dumps({"total": total, "deals": deals}, indent=2))
        return
    if args.csv:
        Path(args.csv).write_text(report.csv_text(deals), encoding="utf-8")
        print(f"CSV written to {args.csv}")
    picked = kwargs["source_id"]
    rows = conn.execute("SELECT name, last_taken_at FROM sources WHERE ? IS NULL OR id = ? ORDER BY id",
                        (picked, picked)).fetchall()
    sources = ", ".join(report.plain(r["name"]) for r in rows) or "no data yet"
    newest = max((r["last_taken_at"] or 0 for r in rows), default=0)
    print(f"{'Price spikes' if args.spikes else 'Deals'} - {sources} - snapshot {report.ago(newest)}\n")
    print(report.text_table(deals, total, direction=kwargs["direction"]))
    if args.html is not None:
        path = Path(args.html) if args.html else DATA_DIR / "reports" / f"deals-{time.strftime('%Y%m%d-%H%M')}.html"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(report.html_page(deals, total, direction=kwargs["direction"], subtitle=sources, flavor=s.flavor,
                                         demo=db.meta_get(conn, "demo") == "1"),
                        encoding="utf-8")
        print(f"\nHTML report with icons: {path.resolve()}")


def serve_port(args) -> int:
    """--port, else the PORT variable that hosts such as Railway set, else 8787."""
    return args.port or int(os.environ.get("PORT") or 8787)


def cmd_serve(args, s: Settings) -> None:
    from . import web
    if args.collect and args.demo:
        raise SystemExit("--collect doesn't go with --demo: the demo database has made-up prices.")
    if not Path(s.db_path).exists():
        if args.demo:
            cmd_demo(argparse.Namespace(days=10), s)
        elif not args.collect:
            raise SystemExit("No data yet. Run `python dex.py collect` first, or try `python dex.py serve --demo`.")
    check = None  # the site's Check-now button: only when this process collects
    if args.collect:
        if os.environ.get("RAILWAY_ENVIRONMENT_NAME") and not os.environ.get("RAILWAY_VOLUME_MOUNT_PATH") \
                and not os.environ.get("ITEMDEX_DB"):
            print("WARNING: this service has no volume, so the database is lost on every deploy. "
                  "Add one (README: Hosting on Railway).", flush=True)
        make_api = shared_api()
        collect_in_background(s, every=args.every, item_budget=args.item_budget, make_api=make_api)
        check = collect.CheckNow(s, make_api, log=lambda message: print(message, flush=True))
    web.serve(s, host=args.host, port=serve_port(args), open_browser=args.open, check=check)


def cmd_suffixes(args, s: Settings) -> None:
    from . import suffixes
    print("Reading random suffix names from the newest WoW: Forever client tables on wago.tools...")
    suffixes.rebuild()


def cmd_demo(args, s: Settings) -> None:
    from . import demo
    print(f"Building demo database ({args.days} days of hourly snapshots, made-up prices)...")
    path = demo.build(DEMO_DB, s, days=args.days)
    print(f"Wrote {path}. Look around with:  python dex.py serve --demo")


def build_parser() -> argparse.ArgumentParser:
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--db", help="SQLite file to use (default: data/itemdex.db)")
    common.add_argument("--demo", action="store_true", help="use the demo database (data/demo.db)")

    parser = argparse.ArgumentParser(
        prog="dex",
        description="Itemdex: auction house price tracker and deal finder. Data comes from the Blizzard "
                    "Developer API; Itemdex is not affiliated with or endorsed by Blizzard Entertainment.")
    parser.add_argument("--version", action="version", version=f"Itemdex {__version__}")
    sub = parser.add_subparsers(dest="command", metavar="command")
    sub.required = True

    p = sub.add_parser("check", parents=[common], help="check credentials and settings")
    p.set_defaults(func=cmd_check)

    p = sub.add_parser("houses", parents=[common], help="WoW: Forever: list rulesets and auction houses")
    p.set_defaults(func=cmd_houses)

    p = sub.add_parser("realms", parents=[common], help="list connected realms and their ids")
    p.add_argument("search", nargs="?", help="only realms whose name contains this")
    p.set_defaults(func=cmd_realms)

    p = sub.add_parser("collect", parents=[common], help="fetch the latest auction snapshots once")
    p.add_argument("--force", action="store_true", help="ingest even if the snapshot hasn't changed")
    p.add_argument("--item-budget", type=float, default=120, help="seconds to spend fetching item details (default 120)")
    p.add_argument("--top", type=int, default=15, help="deals to print afterwards (0 = none)")
    p.set_defaults(func=cmd_collect)

    p = sub.add_parser("watch", parents=[common], help="keep collecting; check every few minutes")
    p.add_argument("--every", type=float, default=10,
                   help="minutes between checks (default 10; sooner when Blizzard's next snapshot is due)")
    p.add_argument("--item-budget", type=float, default=300, help="seconds per round for item details")
    p.add_argument("--top", type=int, default=15, help="deals to print after each new snapshot")
    p.set_defaults(func=cmd_watch)

    p = sub.add_parser("items", parents=[common], help="fill in item names and icons")
    p.add_argument("--all", action="store_true", help="load every item in the game, not just ones seen on the AH")
    p.add_argument("--all-icons", action="store_true", help="also fetch icons for items never seen on the AH (slow)")
    p.add_argument("--limit", type=int, default=1_000_000, help="max items to fetch one by one")
    p.set_defaults(func=cmd_items)

    p = sub.add_parser("deals", parents=[common], help="print current deals (or --spikes)")
    p.add_argument("--spikes", action="store_true", help="items priced far ABOVE normal instead (good time to sell)")
    p.add_argument("--sigma", type=float, help="deviations from regular price (default 3)")
    p.add_argument("--discount", type=float, help="minimum %% below (or above) regular price (default 25)")
    p.add_argument("--gap", type=float, help="gap signal: minimum %% below the other listings (default 50)")
    p.add_argument("--min-value", help="ignore items normally worth less than this, e.g. 1g, 50s (default 1g)")
    p.add_argument("--signal", choices=["any", "history", "levels", "gap"], default="any")
    p.add_argument("--agree", type=int, choices=[1, 2, 3], default=1,
                   help="only what's cheap at least this many ways: against its usual price, the same suffix a level "
                        "down and up, the others for sale (default 1)")
    p.add_argument("--source", help="source id or part of its name (default: all)")
    p.add_argument("--search", help="only items whose name contains this")
    p.add_argument("--sort", choices=["sigma", "discount", "profit", "value", "sure"], default="sigma")
    p.add_argument("--limit", type=int, default=40)
    p.add_argument("--html", nargs="?", const="", metavar="PATH", help="also write an HTML report with icons")
    p.add_argument("--csv", metavar="PATH", help="also write the list as CSV")
    p.add_argument("--json", action="store_true", help="print JSON instead of a table")
    p.set_defaults(func=cmd_deals)

    p = sub.add_parser("serve", parents=[common], help="run the web UI (--collect: and keep collecting)")
    p.add_argument("--host", default="127.0.0.1", help="address to listen on (0.0.0.0 on a server)")
    p.add_argument("--port", type=int, help="default: $PORT if set, else 8787")
    p.add_argument("--open", action="store_true", help="open it in your browser")
    p.add_argument("--collect", action="store_true",
                   help="also run the collector in this process, as `watch` does (for hosting, e.g. on Railway)")
    p.add_argument("--every", type=float, default=10,
                   help="with --collect: minutes between checks (default 10; sooner when a snapshot is due)")
    p.add_argument("--item-budget", type=float, default=300,
                   help="with --collect: seconds per round for item details (default 300)")
    p.set_defaults(func=cmd_serve)

    p = sub.add_parser("suffixes", parents=[common],
                       help="WoW: Forever: refresh random suffix names (of the Tiger...) from the game client's tables")
    p.set_defaults(func=cmd_suffixes)

    p = sub.add_parser("demo", parents=[common], help="build a demo database with made-up prices")
    p.add_argument("--days", type=int, default=10)
    p.set_defaults(func=cmd_demo)
    return parser


def main(argv=None) -> int:
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(errors="replace")
        except AttributeError:
            pass
    args = build_parser().parse_args(argv)
    settings = load_settings()
    if args.demo:
        settings.db_path = DEMO_DB
    if args.db:
        settings.db_path = Path(args.db).expanduser()
    try:
        args.func(args, settings)
    except AuthError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2
    except ApiError as e:
        print(f"Blizzard API error: {e}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\nstopped.")
        return 130
    return 0
