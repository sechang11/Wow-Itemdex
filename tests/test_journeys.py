"""Who's getting rich: what Itemdex Sync sends for a player who joined in, what the website makes of it, and
that nobody gets mixed up or can write on somebody else's journey."""
import json
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from contextlib import closing
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import journeys, web  # noqa: E402
from itemdex.config import Settings  # noqa: E402

NOW = 1_797_300_000
HOUR, DAY, G = 3600, 86400, 10_000
KEY, OTHER = "a" * 32, "B-_9" * 8
ME, ALT = "0123456789abcdef" * 2, "f" * 32


def character(own=ME, name="Testchar", points=((NOW, 5 * G, 3 * G, 4 * G),), **more):
    return {"id": own, "name": name, "class": "ROGUE", "level": 43, "faction": "Alliance", "points": [list(p) for p in points], **more}


def sent(*characters, key=KEY, name="Kim"):
    return {"key": key, "name": name, "characters": list(characters) or [character()]}


class JourneyCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name) / "t.journeys.db"
        self.conn = journeys.connect(self.path, init=True)

    def tearDown(self):
        self.conn.close()
        self.tmp.cleanup()

    def count(self, table):
        return self.conn.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]


class SavingTests(JourneyCase):
    def test_a_journey_comes_in_and_shows(self):
        got = journeys.save(self.conn, sent(character(points=[(NOW - DAY, 4 * G, 2 * G, 3 * G), (NOW, 5 * G, 3 * G, 4 * G)])), NOW)
        self.assertEqual((got["name"], got["characters"], got["points"]), ("Kim", 1, 2))
        [p] = journeys.everyone(self.conn, NOW)["players"]
        self.assertEqual({k: p[k] for k in ("id", "name", "gold", "things", "if_sold", "grown", "since", "nr")},
                         dict(id=got["id"], name="Kim", gold=5 * G, things=3 * G, if_sold=4 * G, since=NOW - DAY, nr=0,
                              grown={"day": 2 * G, "week": None, "all": 2 * G}))
        self.assertEqual(p["points"], [[NOW - DAY, 4 * G, 2 * G, 3 * G, 0], [NOW, 5 * G, 3 * G, 4 * G, 2 * G]])
        [c] = p["characters"]
        self.assertEqual((c["name"], c["class"], c["level"], c["faction"], c["gold"]), ("Testchar", "ROGUE", 43, "Alliance", 5 * G))
        self.assertNotIn("points", c)

    def test_the_secret_and_the_characters_own_id_arent_shown(self):
        journeys.save(self.conn, sent(), NOW)
        everyone = journeys.everyone(self.conn, NOW)
        text = json.dumps([everyone, journeys.one(self.conn, everyone["players"][0]["id"], NOW)])
        self.assertNotIn(KEY, text)
        self.assertNotIn(ME, text)

    def test_two_with_the_same_name_are_two(self):
        # two players, both with a Testchar that even has the same id in the game's file: made up, or a shared account
        a = journeys.save(self.conn, sent(), NOW)["id"]
        b = journeys.save(self.conn, sent(character(points=[(NOW, 9 * G, 0, 0)]), key=OTHER), NOW)["id"]
        self.assertNotEqual(a, b)
        got = {p["id"]: p for p in journeys.everyone(self.conn, NOW)["players"]}
        self.assertEqual({k: p["gold"] for k, p in got.items()}, {a: 5 * G, b: 9 * G})
        self.assertNotEqual(got[a]["characters"][0]["id"], got[b]["characters"][0]["id"])
        # and one player's two characters by the same name (on two realms)
        journeys.save(self.conn, sent(character(), character(ALT, points=[(NOW, G, 0, 0)])), NOW)
        self.assertEqual(len(journeys.one(self.conn, a, NOW)["characters"]), 2)

    def test_sending_again_replaces_what_it_covers(self):
        old = [(NOW - k * HOUR, k * G, 0, 0) for k in range(9, 0, -1)]
        journeys.save(self.conn, sent(character(points=old)), NOW)
        journeys.save(self.conn, sent(character(points=old)), NOW)  # the same again: nothing twice
        self.assertEqual(self.count("worth"), 9)
        journeys.save(self.conn, sent(character(points=[(NOW - 5 * HOUR - 10, 7, 0, 0), (NOW, 8, 0, 0)], level=44), name="Kim B."), NOW + 5)
        rows = [tuple(r) for r in self.conn.execute("SELECT t, gold FROM worth ORDER BY t")]
        self.assertEqual(rows, [(NOW - 9 * HOUR, 9 * G), (NOW - 8 * HOUR, 8 * G), (NOW - 7 * HOUR, 7 * G), (NOW - 6 * HOUR, 6 * G),
                                (NOW - 5 * HOUR - 10, 7), (NOW, 8)])
        [p] = journeys.everyone(self.conn, NOW)["players"]
        self.assertEqual((p["name"], p["joined"], p["seen"], p["characters"][0]["level"]), ("Kim B.", NOW, NOW + 5, 44))

    def test_older_points_are_kept_one_a_day(self):
        points = [(NOW - 40 * DAY + k * 3 * HOUR, k, 0, 0) for k in range(320)]  # one every 3 hours
        journeys.save(self.conn, sent(character(points=points)), NOW)
        t = [r[0] for r in self.conn.execute("SELECT t FROM worth ORDER BY t")]
        self.assertEqual(t[0], points[0][0])  # where it began stays
        early = [x // DAY for x in t[1:] if x < NOW - 14 * DAY]
        self.assertEqual(len(early), len(set(early)))
        self.assertGreaterEqual(len(early), 26)
        self.assertEqual([x for x in t if x >= NOW - 14 * DAY], [p[0] for p in points if p[0] >= NOW - 14 * DAY])

    def test_leaving_deletes_everything(self):
        journeys.save(self.conn, sent(), NOW)
        journeys.save(self.conn, sent(character(ALT, "Other"), key=OTHER, name="Sam"), NOW)
        self.assertEqual(journeys.leave(self.conn, {"key": KEY}), {"left": True})
        self.assertEqual([p["name"] for p in journeys.everyone(self.conn, NOW)["players"]], ["Sam"])
        self.assertEqual((self.count("players"), self.count("characters"), self.count("worth")), (1, 1, 1))
        self.assertEqual(journeys.leave(self.conn, {"key": KEY}), {"left": False})

    def test_who_goes_silent_is_deleted(self):
        journeys.save(self.conn, sent(), NOW)
        journeys.save(self.conn, sent(key=OTHER, name="Sam"), NOW + 30 * DAY)
        self.assertEqual(journeys.prune(self.conn, NOW + 90 * DAY), 0)
        self.assertEqual(journeys.prune(self.conn, NOW + 90 * DAY + 1), 1)
        self.assertEqual((self.count("players"), self.count("characters"), self.count("worth")), (1, 1, 1))

    def test_what_makes_no_sense_is_refused(self):
        bad = [
            ({"key": "short", "name": "Kim", "characters": [character()]}, "key must be the secret"),
            ({"name": "Kim", "characters": [character()]}, "key must be the secret"),
            ("text", "key must be the secret"),
            ({"key": KEY, "name": "Kim", "characters": []}, "characters must be a list of 1 to 50"),
            ({"key": KEY, "name": "Kim", "characters": [character()] * 51}, "characters must be a list of 1 to 50"),
            (sent("text"), "a character is an object"),
            (sent(character("Player-5123-0A1B2C3D")), "16 to 64 hex digits"),
            (sent(character(points=[(NOW, 1, 2)])), "a point is"),
            (sent(character(points=[(NOW, -1, 0, 0)])), "gold must be a number"),
            (sent(character(points=[(NOW, 0, 10 ** 11, 0)])), "things must be a number"),
            (sent(character(points=[(NOW, 0, 0, float("nan"))])), "if they all sold must be a number"),
            (sent(character(points=[(NOW, True, 0, 0)])), "gold must be a number"),
            (sent(character(points=[(NOW + k, 0, 0, 0) for k in range(501)])), "at most 500"),
        ]
        for body, why in bad:
            with self.subTest(why=why), self.assertRaisesRegex(ValueError, why):
                journeys.save(self.conn, body, NOW)
        self.assertEqual((self.count("players"), self.count("characters"), self.count("worth")), (0, 0, 0))

    def test_names_are_only_letters_digits_and_a_few_signs(self):
        for name, want in (("Kim", "Kim"), ("  Émile   d'Arc-2. ", "Émile d'Arc-2."), ("<script>alert(1)</script>", "scriptalert1script"),
                           ("a" * 40, "a" * 24), ("\n\t<>", ""), (None, ""), (5, "")):
            self.assertEqual(journeys.clean_name(name), want)
        got = journeys.save(self.conn, sent(character(name="<>", **{"class": "HACKER", "level": 900, "faction": "<b>"}), name="<>"), NOW)
        self.assertEqual(got["name"], "Someone")
        [c] = journeys.one(self.conn, got["id"], NOW)["characters"]
        self.assertEqual((c["name"], c["class"], c["level"], c["faction"]), ("Someone", None, None, None))

    def test_a_clock_thats_ahead_doesnt_get_into_the_future(self):
        journeys.save(self.conn, sent(character(points=[(NOW - 3 * 365 * DAY, 1, 0, 0), (NOW, 2, 0, 0), (NOW + 60, 3, 0, 0), (NOW + 2 * DAY, 4, 0, 0)])), NOW)
        self.assertEqual([r[0] for r in self.conn.execute("SELECT gold FROM worth ORDER BY t")], [2, 3])

    def test_no_more_players_than_fit(self):
        with mock.patch.object(journeys, "MAX_PLAYERS", 1):
            journeys.save(self.conn, sent(), NOW)
            with self.assertRaisesRegex(ValueError, "no more fit"):
                journeys.save(self.conn, sent(key=OTHER), NOW)
            journeys.save(self.conn, sent(), NOW + 1)  # who's in stays in
        with mock.patch.object(journeys, "MAX_ROWS", 1):  # as many points as fit: the same
            with self.assertRaisesRegex(ValueError, "no more fit"):
                journeys.save(self.conn, sent(key=OTHER), NOW)
            journeys.save(self.conn, sent(), NOW + 2)

    def test_no_more_characters_than_one_can_have(self):
        with mock.patch.object(journeys, "MAX_CHARACTERS", 2):
            journeys.save(self.conn, sent(character(), character(ALT)), NOW)
            journeys.save(self.conn, sent(character(ALT)), NOW)
            with self.assertRaisesRegex(ValueError, "2 characters are the most"):  # not one more with each send, either
                journeys.save(self.conn, sent(character("a" * 32)), NOW)
        self.assertEqual(self.conn.execute("SELECT COUNT(*) FROM characters").fetchone()[0], 2)


class ShowingTests(JourneyCase):
    def test_a_second_character_isnt_something_you_earned(self):
        a = character(points=[(NOW - 10 * DAY, 10 * G, 0, 0), (NOW - 8 * DAY, 12 * G, 0, 0), (NOW, 20 * G, 5 * G, 6 * G)])
        b = character(ALT, "Bank", points=[(NOW - 3 * DAY, 100 * G, 0, 0), (NOW - HOUR, 101 * G, 0, 0)])
        got = journeys.save(self.conn, sent(a, b), NOW)
        p = journeys.one(self.conn, got["id"], NOW)
        self.assertEqual((p["gold"], p["things"]), (121 * G, 5 * G))
        # ten days: 15g and 1g. A week: from 12g to 25g, and Bank's 1g. A day: from 12g, and Bank's 100g
        self.assertEqual(p["grown"], {"day": 14 * G, "week": 14 * G, "all": 16 * G})
        self.assertEqual([x[1:] for x in p["points"]], [[10 * G, 0, 0, 0], [12 * G, 0, 0, 2 * G], [112 * G, 0, 0, 2 * G], [113 * G, 0, 0, 3 * G],
                                                        [121 * G, 5 * G, 6 * G, 16 * G]])
        self.assertEqual([(c["name"], c["grown"]["all"], len(c["points"])) for c in p["characters"]], [("Bank", 1 * G, 2), ("Testchar", 15 * G, 3)])

    def test_the_richest_first_and_colors_go_by_who_joined_first(self):
        for i, gold in enumerate((5, 50, 20)):
            journeys.save(self.conn, sent(character(points=[(NOW, gold * G, 0, 0)]), key=chr(97 + i) * 40, name=f"P{i}"), NOW + i)
        self.assertEqual([(p["name"], p["nr"]) for p in journeys.everyone(self.conn, NOW)["players"]], [("P1", 1), ("P2", 2), ("P0", 0)])

    def test_who_has_nothing_to_show_yet_isnt_in_it(self):
        got = journeys.save(self.conn, sent(character(points=[])), NOW)
        self.assertEqual(journeys.everyone(self.conn, NOW), {"now": NOW, "players": []})
        self.assertIsNone(journeys.one(self.conn, got["id"], NOW))
        self.assertIsNone(journeys.one(self.conn, "nobody", NOW))

    def test_long_journeys_are_drawn_with_fewer_points(self):
        points = [(NOW - 12 * DAY + k * 2100, k, 0, 0) for k in range(490)]
        got = journeys.save(self.conn, sent(character(points=points)), NOW)
        [p] = journeys.everyone(self.conn, NOW)["players"]
        self.assertLessEqual(len(p["points"]), 60)
        self.assertGreater(len(p["points"]), 50)
        self.assertEqual((p["points"][0][:2], p["points"][-1][:2]), ([points[0][0], 0], [points[-1][0], 489]))
        one = journeys.one(self.conn, got["id"], NOW)
        self.assertTrue(200 < len(one["points"]) <= 400, len(one["points"]))
        self.assertLessEqual(len(one["characters"][0]["points"]), 200)


class SiteTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.settings = Settings(db_path=Path(self.tmp.name) / "itemdex.db")
        self.start()

    def start(self):
        self.api = web.Api(self.settings)
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), web.make_handler(self.api))
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.base = f"http://127.0.0.1:{self.server.server_address[1]}"

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.tmp.cleanup()

    def ask(self, path, body=None):
        data = None if body is None else json.dumps(body).encode()
        try:
            with urllib.request.urlopen(urllib.request.Request(self.base + path, data=data), timeout=20) as r:
                return r.status, json.load(r)
        except urllib.error.HTTPError as e:
            with e:
                return e.code, json.load(e)

    def points(self):
        import time
        now = int(time.time())
        return [(now - 2 * DAY, 5 * G, 0, 0), (now, 7 * G, G, G)]

    def test_join_look_and_leave(self):
        self.assertEqual(self.ask("/api/journeys")[1]["players"], [])
        code, got = self.ask("/api/journey", sent(character(points=self.points())))
        self.assertEqual((code, got["name"]), (200, "Kim"))
        code, all_ = self.ask("/api/journeys")
        self.assertEqual([p["id"] for p in all_["players"]], [got["id"]])
        code, one = self.ask(f"/api/journey?id={got['id']}")
        self.assertEqual((code, one["name"], one["grown"]["day"], len(one["characters"][0]["points"])), (200, "Kim", 3 * G, 2))
        self.assertEqual(self.ask("/api/journey?id=nobody")[0], 404)
        self.assertEqual(self.ask("/api/journey/leave", {"key": KEY}), (200, {"left": True}))
        self.assertEqual(self.ask("/api/journeys")[1]["players"], [])

    def test_its_worked_out_once_for_all_who_look(self):
        with mock.patch.object(journeys, "everyone", wraps=journeys.everyone) as made:
            for _ in range(3):
                self.assertEqual(self.ask("/api/journeys")[1]["players"], [])
            self.assertEqual(made.call_count, 1)
            self.ask("/api/journey", sent())  # somebody new: again
            self.assertEqual([len(self.ask("/api/journeys")[1]["players"]) for _ in range(3)], [1, 1, 1])
            self.assertEqual(made.call_count, 2)
            self.ask("/api/journey/leave", {"key": KEY})
            self.assertEqual(self.ask("/api/journeys")[1]["players"], [])
            self.assertEqual(made.call_count, 3)
            # so many that it takes long: not at every send, but a while later
            self.api.rich = (self.api.rich[0], self.api.rich[1], 3.0)
            self.ask("/api/journey", sent())
            self.assertEqual((self.ask("/api/journeys")[1]["players"], made.call_count), ([], 3))
            self.api.rich = (self.api.rich[0], self.api.rich[1] - 31, 3.0)
            self.assertEqual((len(self.ask("/api/journeys")[1]["players"]), made.call_count), (1, 4))

    def test_its_kept_apart_from_the_auction_house(self):
        self.ask("/api/journey", sent(character(points=self.points())))
        self.assertTrue((Path(self.tmp.name) / "itemdex.journeys.db").exists())
        from itemdex import db
        with closing(db.connect(self.settings.db_path, init=False)) as conn:
            tables = {r[0] for r in conn.execute("SELECT name FROM sqlite_master")}
        self.assertFalse(tables & {"players", "characters", "worth"})

    def test_what_makes_no_sense_gets_an_answer(self):
        self.assertEqual(self.ask("/api/journey", {"key": "x"}), (400, {"error": "key must be the secret your Itemdex Sync made"}))
        self.assertEqual(self.ask("/api/journey", [1])[0], 400)
        self.assertEqual(self.ask("/api/journey/nothing", {})[0], 404)

    def test_nobody_can_flood_it(self):
        self.api.sends, self.api.joins = web.Pace(4, 600), web.Pace(2, 600)
        one = character(points=self.points())
        self.assertEqual([self.ask("/api/journey", sent(one, key=k * 40))[0] for k in "aabc"], [200, 200, 200, 429])  # two new ones a day
        code, got = self.ask("/api/journey", sent(one, key="a" * 40))
        self.assertEqual((code, got["error"][:30]), (429, "too many journeys from here at"))

    def test_the_sites_owner_can_hide_a_player(self):
        got = self.ask("/api/journey", sent(character(points=self.points())))[1]
        self.server.shutdown()
        self.server.server_close()
        with mock.patch.dict("os.environ", {"JOURNEY_HIDE": f"abc, {got['id']}"}):
            self.start()
        self.assertEqual(self.ask("/api/journeys")[1]["players"], [])
        self.assertEqual(self.ask(f"/api/journey?id={got['id']}")[0], 404)


if __name__ == "__main__":
    unittest.main()
