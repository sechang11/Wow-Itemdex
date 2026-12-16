"""Hosting: `serve --collect` (collector and website in one process, as on Railway), the port
and the database location a host provides."""
import argparse
import os
import sys
import tempfile
import threading
import time
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
sys.path.insert(0, str(Path(__file__).resolve().parent))

from itemdex import cli, config, web  # noqa: E402
from itemdex.api import AuthError, BlizzardAPI, RateLimiter  # noqa: E402
from itemdex.config import Settings  # noqa: E402
from test_api_mock import FakeBlizzard  # noqa: E402


class SettingsTests(unittest.TestCase):
    def load(self, env: dict) -> Settings:
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(config, "PROJECT_ROOT", Path(tmp)), \
                mock.patch.dict(os.environ, env):
            for key in ("ITEMDEX_DB", "RAILWAY_VOLUME_MOUNT_PATH"):
                if key not in env:
                    os.environ.pop(key, None)
            return config.load_settings()

    def test_database_goes_on_the_railway_volume(self):
        self.assertEqual(self.load({"RAILWAY_VOLUME_MOUNT_PATH": "/data"}).db_path, Path("/data") / "itemdex.db")
        self.assertEqual(self.load({"RAILWAY_VOLUME_MOUNT_PATH": "/data", "ITEMDEX_DB": "/x/my.db"}).db_path,
                         Path("/x/my.db"))
        self.assertEqual(self.load({}).db_path, config.DEFAULT_DB)

    def test_port_comes_from_the_host(self):
        with mock.patch.dict(os.environ, {"PORT": "4321"}):
            self.assertEqual(cli.serve_port(argparse.Namespace(port=None)), 4321)
            self.assertEqual(cli.serve_port(argparse.Namespace(port=9000)), 9000)
        with mock.patch.dict(os.environ, {}, clear=True):
            self.assertEqual(cli.serve_port(argparse.Namespace(port=None)), 8787)

    def test_collect_is_not_for_the_demo(self):
        args = cli.build_parser().parse_args(["serve", "--collect", "--demo"])
        with self.assertRaises(SystemExit):
            cli.cmd_serve(args, Settings())


class CollectorTests(unittest.TestCase):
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

    def tearDown(self):
        self.tmp.cleanup()

    def fake_api(self, settings):
        api = BlizzardAPI.from_settings(settings)
        api.base, api.token_url = self.base, f"{self.base}/token"
        api.limiter = RateLimiter(per_second=1000)
        return api

    def test_one_round_fills_the_website(self):
        cli.run_collector(self.settings, every=0, item_budget=10, rounds=1, log=lambda *_: None,
                          make_api=self.fake_api)
        site = web.Api(self.settings)
        status = site.handle("status", {})
        self.assertEqual(len(status["sources"]), 3)
        ah = site.handle("ah", {"source": str(status["sources"][0]["id"])})
        self.assertGreater(ah["total"], 0)

    def test_background_collector_keeps_trying(self):
        calls, lines, stop = [], [], threading.Event()

        def no_keys(settings):
            calls.append(time.monotonic())
            raise AuthError("BLIZZARD_CLIENT_ID / BLIZZARD_CLIENT_SECRET are not set")

        thread = cli.collect_in_background(self.settings, every=10, item_budget=1, make_api=no_keys,
                                           retry_minutes=0.0005, log=lines.append, stop=stop)
        deadline = time.monotonic() + 5
        while len(calls) < 3 and time.monotonic() < deadline:
            time.sleep(0.01)
        stop.set()
        thread.join(5)
        self.assertFalse(thread.is_alive())
        self.assertGreaterEqual(len(calls), 3)
        self.assertIn("stopped: BLIZZARD_CLIENT_ID / BLIZZARD_CLIENT_SECRET are not set", lines)

    def test_a_failed_round_is_retried(self):
        rounds = []

        def flaky(conn, api, settings, **kwargs):
            rounds.append(1)
            if len(rounds) == 1:
                raise ValueError("something unexpected")
            return {}

        lines = []
        with mock.patch.object(cli.collect, "collect_all", flaky):
            cli.run_collector(self.settings, every=0, item_budget=1, rounds=2, log=lines.append,
                              make_api=self.fake_api)
        self.assertEqual(len(rounds), 2)
        self.assertTrue(any("ValueError: something unexpected" in line for line in lines))


if __name__ == "__main__":
    unittest.main()
