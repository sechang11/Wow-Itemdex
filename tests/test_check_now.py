"""Check now: the website's button that checks Blizzard for a new snapshot right away, the
collector's timing around Blizzard's hourly snapshots, and when the next one is due."""
import json
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from contextlib import closing
from http.server import ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
sys.path.insert(0, str(Path(__file__).resolve().parent))

from itemdex import cli, collect, db, web  # noqa: E402
from itemdex.api import AuthError, BlizzardAPI, RateLimiter  # noqa: E402
from itemdex.config import Settings  # noqa: E402
from test_api_mock import LAST_MODIFIED, FakeBlizzard  # noqa: E402

PUBLISHED = 1797343500  # LAST_MODIFIED as a timestamp


class TimingTests(unittest.TestCase):
    def test_a_round_lands_a_minute_after_the_snapshot_is_due(self):
        now = 1_000_000
        self.assertEqual(cli.next_round_in(10, None, now), 600)            # nothing to go on: every 10 min
        self.assertEqual(cli.next_round_in(10, now + 3000, now), 600)      # due in 50 min: the usual 10
        self.assertEqual(cli.next_round_in(10, now + 180, now), 240)       # due in 3 min: a minute after
        self.assertEqual(cli.next_round_in(10, now - 120, now), 60)        # 2 min late: look each minute
        self.assertEqual(cli.next_round_in(10, now - 1200, now), 600)      # 20 min late: back to every 10
        self.assertEqual(cli.next_round_in(0, now + 180, now), 0)          # tests run rounds back to back


class DueTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.conn = db.connect(Path(self.tmp.name) / "t.db")
        self.sid = db.upsert_source(self.conn, "forever:111", "Normal · Alliance", "house", None, 111,
                                    "normal", "alliance")["id"]

    def tearDown(self):
        self.conn.close()
        self.tmp.cleanup()

    def snapshots(self, times):
        with self.conn:
            self.conn.executemany("INSERT INTO snapshots (source_id, taken_at, fetched_at, auctions, variants) "
                                  "VALUES (?, ?, ?, 0, 0)",
                                  [(self.sid, t, t) for t in times])
            self.conn.execute("UPDATE sources SET last_taken_at = ? WHERE id = ?", (max(times), self.sid))

    def test_nothing_stored_yet(self):
        self.assertIsNone(collect.next_due(self.conn))
        self.assertEqual(collect.publish_interval(self.conn), 3600)

    def test_an_hour_after_the_newest_snapshot(self):
        start = 1_797_300_000
        times = [start + 3600 * i + (i % 3) for i in range(30)]  # Blizzard's few seconds of drift
        times.remove(start + 3600 * 20 + 2)                      # one hour the collector was down
        self.snapshots(times)
        self.assertAlmostEqual(collect.publish_interval(self.conn), 3600, delta=3)
        self.assertAlmostEqual(collect.next_due(self.conn), max(times) + 3600, delta=3)

    def test_follows_another_pace(self):
        self.snapshots([1_797_300_000 + 1800 * i for i in range(10)])
        self.assertEqual(collect.publish_interval(self.conn), 1800)


class FakeBlizzardCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), FakeBlizzard)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.base = f"http://127.0.0.1:{cls.server.server_address[1]}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.settings = Settings(client_id="my-id", client_secret="my-secret", flavor="forever",
                                 namespace_tag="forever", rulesets=["normal"],
                                 db_path=Path(self.tmp.name) / "site.db")
        self.lines = []

    def tearDown(self):
        self.tmp.cleanup()

    def fake_api(self, settings):
        api = BlizzardAPI.from_settings(settings)
        api.base, api.token_url = self.base, f"{self.base}/token"
        api.limiter = RateLimiter(per_second=1000)
        return api

    def finish(self, check, timeout=15):
        deadline = time.monotonic() + timeout
        while check.state()["running"] and time.monotonic() < deadline:
            time.sleep(0.02)
        state = check.state()
        self.assertFalse(state["running"], "the check didn't finish")
        return state


class CheckNowTests(FakeBlizzardCase):
    def test_check_stores_a_new_snapshot_once(self):
        check = collect.CheckNow(self.settings, cli.shared_api(self.fake_api), log=self.lines.append)
        self.assertTrue(check.start())
        state = self.finish(check)
        self.assertEqual((state["new"], state["failed"], state["error"]), (True, [], None))
        with closing(db.connect(self.settings.db_path)) as conn:
            taken = [r[0] for r in conn.execute("SELECT last_taken_at FROM sources")]
            self.assertEqual(taken, [PUBLISHED] * 3)
            self.assertEqual(conn.execute("SELECT name FROM items WHERE id = 12784").fetchone()[0], "Arcanite Reaper")
        self.assertTrue(any(line.startswith("check now: Normal · Alliance: 3 auctions") for line in self.lines))

        self.assertFalse(check.start())  # within the minute: the last answer, no new request
        self.assertEqual(check.state(), state)

        check.COOLDOWN = 0
        self.assertTrue(check.start())
        again = self.finish(check)
        self.assertEqual((again["new"], again["failed"], again["error"]), (False, [], None))
        self.assertTrue(any(line.endswith("no new snapshot yet") for line in self.lines))

    def test_never_alongside_the_collector(self):
        check = collect.CheckNow(self.settings, self.fake_api, log=self.lines.append)
        with collect.CHECK_LOCK:  # the background collector is checking
            self.assertTrue(check.start())
            time.sleep(0.3)
            self.assertTrue(check.state()["running"])
            self.assertFalse(check.start())
        self.assertTrue(self.finish(check)["new"])

    def test_says_why_it_could_not_check(self):
        def no_keys(settings):
            raise AuthError("BLIZZARD_CLIENT_ID / BLIZZARD_CLIENT_SECRET are not set")

        check = collect.CheckNow(self.settings, no_keys, log=self.lines.append)
        self.assertTrue(check.start())
        state = self.finish(check)
        self.assertEqual(state["error"], "BLIZZARD_CLIENT_ID / BLIZZARD_CLIENT_SECRET are not set")
        self.assertFalse(state["new"])

    def test_one_client_for_the_collector_and_the_button(self):
        made = []

        def flaky(settings):
            made.append(1)
            if len(made) == 1:
                raise AuthError("not yet")
            return self.fake_api(settings)

        make = cli.shared_api(flaky)
        with self.assertRaises(AuthError):
            make(self.settings)
        first = make(self.settings)
        self.assertIs(make(self.settings), first)
        self.assertEqual(len(made), 2)


class EndpointTests(FakeBlizzardCase):
    def serve(self, site):
        server = ThreadingHTTPServer(("127.0.0.1", 0), web.make_handler(site))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return f"http://127.0.0.1:{server.server_address[1]}"

    @staticmethod
    def call(url, method="GET"):
        req = urllib.request.Request(url, method=method)
        try:
            with urllib.request.urlopen(req, timeout=10) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read())

    def test_post_starts_a_check_and_get_reports_it(self):
        check = collect.CheckNow(self.settings, self.fake_api, log=self.lines.append)
        site = web.Api(self.settings, check=check)
        base = self.serve(site)
        self.assertIsNone(site.handle("status", {})["next_due"])

        code, body = self.call(base + "/api/check", "POST")
        self.assertEqual(code, 200)
        self.assertTrue(body["started"])
        self.finish(check)
        code, body = self.call(base + "/api/check")
        self.assertEqual(code, 200)
        self.assertEqual((body["running"], body["new"], body["newest"]), (False, True, PUBLISHED))
        self.assertEqual(body["next_due"], PUBLISHED + 3600)  # one snapshot each: the usual hour

        code, body = self.call(base + "/api/check", "POST")  # within the minute
        self.assertEqual((code, body["started"], body["new"]), (200, False, True))

        status = site.handle("status", {})
        self.assertEqual(status["next_due"], PUBLISHED + 3600)
        self.assertFalse(status["check"]["running"])

    def test_no_button_without_a_collector(self):
        site = web.Api(self.settings)
        base = self.serve(site)
        self.assertIsNone(site.handle("status", {})["check"])
        code, body = self.call(base + "/api/check", "POST")
        self.assertEqual(code, 404)
        self.assertIn("isn't collecting", body["error"])
        self.assertEqual(self.call(base + "/api/check")[0], 404)


if __name__ == "__main__":
    unittest.main()
