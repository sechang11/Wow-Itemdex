"""Itemdex Sync, the program for the player's PC (sync/ItemdexSync.ps1), and the website's nav bar."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from itemdex import addon, collect, db, items, web  # noqa: E402
from itemdex.config import Settings  # noqa: E402

NOW = 1_800_000_000
STATIC = web.STATIC_DIR
POWERSHELL = shutil.which("powershell") if os.name == "nt" else None


class ScriptTests(unittest.TestCase):
    def setUp(self):
        self.script = (addon.SYNC_DIR / "ItemdexSync.ps1").read_bytes()

    def test_windows_powershell_can_read_it(self):
        # Windows PowerShell 5.1 takes a script without a byte order mark for the PC's old code page
        self.assertEqual([hex(b) for b in self.script if b > 126], [])
        self.assertRegex(addon.sync_version(), r"^\d+\.\d+\.\d+$")
        self.assertEqual(addon.addon_version(), re.search(
            r"(?m)^## Version: (\S+)", (addon.ADDON_DIR / "Itemdex.toc").read_text(encoding="utf-8")).group(1))

    def test_the_only_download_it_runs_is_its_own_next_version(self):
        text = self.script.decode("ascii")
        for word in ("Invoke-Expression", "iex ", "DownloadString", "ScriptBlock]::Create", "Start-Job", "Add-Type -TypeDefinition"):
            self.assertNotIn(word, text)
        # what it starts: your browser, on the website, and itself
        self.assertEqual(sorted(set(re.findall(r"Start-Process (\S+)", text))),
                         ['"$($Shared.site)/#/addon"', '"$($Shared.site)/#/bags"', "$Shared.shell"])
        self.assertIn("$Shell = Join-Path $env:SystemRoot 'System32\\WindowsPowerShell\\v1.0\\powershell.exe'", text)
        update = text[text.index("function Update-Self("):text.index("# The newest file the game saved")]
        self.assertEqual(text.count("Start-Process $Shared.shell"), update.count("Start-Process $Shared.shell"))
        # in this order: you haven't turned it off, a safe connection, only its three files, no mistakes in it, the version
        # the website named, it works on this PC; only then its files are replaced and the new one starts
        steps = [update.index(step) for step in (
            "if (-not $Shared.set.update)", "'^(https://|http://(127\\.0\\.0\\.1|localhost)(:\\d+)?$)'",
            "'^Itemdex Sync/(ItemdexSync\\.ps1|Itemdex Sync\\.cmd|README\\.txt)$'", "if ($files.Count -ne 3)", "Parser]::ParseInput(",
            "$wrong.Count -or $text -notmatch", '-File `"$trial`" -Check"', "if ($run.ExitCode -ne 0)", "Set-WholeFile (Join-Path $here $name)",
            "-Next $($Shared.version)")]
        self.assertEqual(steps, sorted(steps))
        self.assertIn("[Net.IPAddress]::Loopback", text)  # reached from this PC only
        self.assertIn("if ($origin -ne $Shared.site)", text)  # and only from the website's pages

    @unittest.skipUnless(POWERSHELL, "runs on Windows only")
    def test_its_window_can_be_built(self):
        # every page of the window in every state, laid out but not shown: what a new version must pass on your PC, too
        with tempfile.TemporaryDirectory() as tmp:
            done = subprocess.run([POWERSHELL, "-NoProfile", "-ExecutionPolicy", "Bypass", "-STA", "-File", str(addon.SYNC_DIR / "ItemdexSync.ps1"),
                                   "-Check", "-SettingsFile", str(Path(tmp) / "none.json")], capture_output=True, timeout=90)
            self.assertEqual((done.returncode, list(Path(tmp).iterdir())), (0, []), done.stderr.decode("utf-8", "replace"))
            self.assertIn(f"Itemdex Sync {addon.sync_version()} works here.", done.stdout.decode("utf-8", "replace"))

    def test_nothing_to_choose_in_its_window(self):
        text = self.script.decode("ascii")
        self.assertNotIn("ComboBox", text)  # no drop-downs
        named = set(re.findall(r'<(?:Button|CheckBox|RadioButton|ContentControl) x:Name="(\w+)"', text[text.index("</Window.Resources>"):]))
        self.assertGreater(len(named), 15)
        tipped = set(re.findall(r"Set-(?:Tip|Step) \$w\.(\w+) ", text))
        self.assertEqual(named - tipped, set())  # whatever you point at says what it is


@unittest.skipUnless(POWERSHELL, "runs on Windows only")
class RoundTests(unittest.TestCase):
    """One round of the real program (-Once) against a website with one house, in a pretend game folder."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        settings = Settings(db_path=root / "s.db", min_samples=3)
        conn = db.connect(settings.db_path)
        self.addCleanup(conn.close)
        items.save_items(conn, [{"id": 2589, "name": "Linen Cloth", "quality": "COMMON", "class_id": 7, "class_name": "Trade Goods",
                                 "inventory_type": "NON_EQUIP", "item_level": 5, "required_level": 0, "sell_price": 13}])
        for house, faction in ((110, "alliance"), (113, "horde")):
            source = db.upsert_source(conn, f"forever:{house}", f"PvP · {faction.title()}", "house", house_id=house, ruleset="pvp",
                                      faction=faction)["id"]
            for hour in range(4):
                collect.ingest(conn, source, [{"id": house * 100 + hour, "item": {"id": 2589}, "unit_price": 30, "quantity": 20,
                                               "time_left": "LONG"}], NOW + hour * 3600, settings)
        server = ThreadingHTTPServer(("127.0.0.1", 0), web.make_handler(web.Api(settings)))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.site = f"http://127.0.0.1:{server.server_address[1]}"
        self.game = root / "Some [odd] place" / "World of Warcraft" / "_forever_"
        self.saved = self.game / "WTF" / "Account" / "ME" / "SavedVariables" / "Itemdex.lua"
        self.saved.parent.mkdir(parents=True)
        self.saved.write_text('ItemdexSettings = {\n\t["bags"] = {\n\t\t["Me - Forever"] = {\n\t\t\t["faction"] = "Horde",\n\t\t},\n\t},\n}\n')
        self.files = self.game / "Interface" / "AddOns" / "Itemdex"
        self.settings = root / "settings.json"

    def once(self, site=None):
        done = subprocess.run([POWERSHELL, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(addon.SYNC_DIR / "ItemdexSync.ps1"),
                               "-Once", "-Site", site or self.site, "-SettingsFile", str(self.settings), "-Game", str(self.game.parent)],
                              capture_output=True, timeout=60)
        return done.returncode, done.stdout.decode("utf-8", "replace") + done.stderr.decode("utf-8", "replace")

    def test_a_round_installs_the_addon_and_its_data(self):
        code, said = self.once()
        self.assertEqual(code, 0, said)
        self.assertEqual(sorted(f.name for f in self.files.iterdir()),
                         ["Bindings.xml", "Data.lua", "HOW-TO.txt", "Itemdex.lua", "Itemdex.toc"])
        data = (self.files / "Data.lua").read_text(encoding="utf-8")
        self.assertIn('house = "PvP · Horde",', data)  # the character's faction said which house
        self.assertIn('["2589"] = 30,', data)
        self.assertIn(" sync = true,", data)
        self.assertIn(' pick = "auto",', data)  # nothing to choose: the automatic list, and no other
        self.assertIn("budget = 0, auto = true, shopping = {", data)
        self.assertNotIn('key = "best"', data)
        chosen = json.loads(self.settings.read_text(encoding="utf-8"))
        self.assertEqual((chosen["basket"], chosen["budget"], Path(chosen["game"])), ("auto", 10, self.game))
        # an older addon is replaced; a list of your own (sent from the website) is asked for again, with its id
        toc = self.files / "Itemdex.toc"
        toc.write_text(toc.read_text(encoding="utf-8").replace(addon.addon_version(), "2.7.0"), encoding="utf-8")
        chosen.update(basket="own", list={"id": NOW, "budget": 500, "items": [{"variant_id": 1, "max": 25, "units": 3}]})
        self.settings.write_text(json.dumps(chosen), encoding="utf-8")
        code, said = self.once()
        self.assertEqual(code, 0, said)
        self.assertIn(f"Updated the addon to {addon.addon_version()}", said)
        data = (self.files / "Data.lua").read_text(encoding="utf-8")
        for line in (f" list = {NOW},", " budget = 500,", "max = 25, units = 3 },", " targets = {\n },", ' pick = "own",',
                     f'name = "Your own list", text = "What you ticked on the website and sent to the game. Itemdex Sync '
                     f'keeps its prices fresh.", budget = 500, list = {NOW}, shopping = {{', '  { key = "auto", '):
            self.assertIn(line, data)
        chosen["basket"] = "sure"  # your list comes along when you buy from a ready-made one
        self.settings.write_text(json.dumps(chosen), encoding="utf-8")
        code, said = self.once()
        self.assertEqual(code, 0, said)
        data = (self.files / "Data.lua").read_text(encoding="utf-8")
        self.assertIn(' pick = "sure",', data)
        self.assertIn('  { key = "best", ', data)  # picking by hand: they all come
        self.assertIn(f'budget = 500, list = {NOW}, shopping = {{', data)
        self.assertNotIn(f" list = {NOW},\n", data)
        chosen["basket"] = "own"
        self.settings.write_text(json.dumps(chosen), encoding="utf-8")
        chosen["list"]["targets"] = [{"variant_id": 1, "price": 40, "floor": 28, "note": "E1"}]  # an experiment's plan
        self.settings.write_text(json.dumps(chosen), encoding="utf-8")
        code, said = self.once()
        self.assertEqual(code, 0, said)
        data = (self.files / "Data.lua").read_text(encoding="utf-8")
        self.assertIn('["2589"] = { price = 40, floor = 28, note = "E1" },', data)
        # settings from version 1.0, which had you pick a list: the automatic one takes over
        old = {k: v for k, v in chosen.items() if k not in ("made", "list")}
        self.settings.write_text(json.dumps({**old, "basket": "clicks"}), encoding="utf-8")
        code, said = self.once()
        self.assertEqual(code, 0, said)
        now = json.loads(self.settings.read_text(encoding="utf-8")) if '"made"' in self.settings.read_text(encoding="utf-8") else None
        data = (self.files / "Data.lua").read_text(encoding="utf-8")
        self.assertIn(' pick = "auto",', data)
        self.assertTrue(now is None or now["basket"] == "auto")
        # a website that's away leaves what's there alone
        code, said = self.once("http://127.0.0.1:9")
        self.assertEqual(code, 1, said)
        self.assertIn("couldn't reach the website", said)
        self.assertEqual((self.files / "Data.lua").read_text(encoding="utf-8"), data)
        self.assertEqual(list(self.files.glob("*.new")), [])


class NavTests(unittest.TestCase):
    def test_every_page_is_in_the_nav_bar(self):
        app = (STATIC / "app.js").read_text(encoding="utf-8")
        html = (STATIC / "index.html").read_text(encoding="utf-8")
        router = app[app.index("async function render() {"):app.index("async function getStatus(")]
        pages = set(re.findall(r"view === '(\w+)'", router)) - {"item", "lab"}  # an item's page is the itemdex's
        lab = app[app.index("const LAB_PAGES = {"):app.index("const labTab = ")]
        pages |= {f"lab:{name}" for name in re.findall(r"(?m)^  (\w+): (?:null|\[)", lab)}
        self.assertGreaterEqual(len(pages), 14)
        self.assertEqual(set(re.findall(r'data-nav="([\w:]+)"', html)), pages)
        for name in pages:
            view, _, tab = name.partition(":")
            self.assertIn(f'href="#/{view}{f"?tab={tab}" if tab else ""}" data-nav="{name}"', html)


if __name__ == "__main__":
    unittest.main()
