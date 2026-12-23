"""Itemdex Sync, the program for the player's PC (sync/ItemdexSync.ps1), and the website's nav bar."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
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
                         ['"$($Shared.site)/#/addon"', '"$($Shared.site)/#/bags"', '"$($Shared.site)/#/rich"', "$Shared.shell"])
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

    def test_nothing_of_yours_is_sent_unless_you_join_in(self):
        text = self.script.decode("ascii")
        # the two things it ever sends of you are in one place, behind your yes (share), or your goodbye (leave)
        send = text[text.index("function Send-Journey {"):text.index("function Get-GameProcess")]
        self.assertEqual((text.count("'/api/journey'"), send.count("'/api/journey'")), (1, 1))
        self.assertLess(send.index("if (-not ($set.share -or $set.leave)"), send.index("'/api/journey"))
        self.assertIn("share = $null; ", text)  # not asked yet: nothing is sent
        self.assertEqual(text.count("$set.share, $set.leave, $set.shareName, $set.shareFor = $true"), 1)  # only Join-Journey says yes
        # and that's called in two places: the window's button, and the website's page when you click it there
        self.assertEqual(len(re.findall(r"Join-Journey (?:\$w\.JoinName\.Text|\(\[string\]\$in\.name\))", text)), 2)
        self.assertEqual(text.count("Join-Journey "), 2)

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

    def lib(self, script, *args):
        """Runs `script` with the program's own functions (its $Lib) in hand: {word: what it told about it}, and all it said."""
        run = Path(self.tmp.name) / "run.ps1"
        run.write_text(r"""param($Script, $Site, $Settings, $Game, $Later)
$wrong = $null
$tree = [Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$wrong)
$lib = $tree.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and "$($n.Left)" -eq '$Lib' }, $true)
$Shared = [hashtable]::Synchronized(@{ version = '9'; site = $Site; file = $Settings; logged = 0; lock = (New-Object Object); stamp = ''; nearly = ''
  log = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); resend = 0; pause = 30; trouble = ''; send = $false; sending = $false
  have = ''; got = $null; kick = ''; tell = ''; skew = 0; waits = 0; playing = $false; corner = $null })
. $lib.Right.Expression.ScriptBlock.GetScriptBlock()
[Console]::OutputEncoding = $Utf8
function Tell([string]$What, $Thing) { "$What " + (ConvertTo-Json $Thing -Depth 8 -Compress) }
$Shared.set = Read-Choices
$Shared.set.game = $Game
""" + script, encoding="ascii")
        done = subprocess.run([POWERSHELL, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(run), str(addon.SYNC_DIR / "ItemdexSync.ps1"),
                               self.site, str(self.settings), str(self.game), *map(str, args)], capture_output=True, timeout=60)
        said = done.stdout.decode("utf-8", "replace")
        self.assertEqual((done.returncode, done.stderr), (0, b""), said)
        return {line.split(" ", 1)[0]: json.loads(line.split(" ", 1)[1]) for line in said.splitlines()
                if re.match(r"[a-z_0-9]+ (?:[\[{\"\d]|true|false|null)", line)}, said

    def test_which_corner_it_asks_for_and_what_it_tells_you(self):
        # hour by hour, with a pretend website that says each time what's in $its
        got, said = self.lib(r"""
$hour = [long](Get-Unix)
$its = $null
$asked = ''
$gaming = $true
function Update-Addon { }
function Test-GameRunning { $gaming }
function Invoke-Site([string]$Path, [string]$Body) {
  if ($Path -eq '/api/addon/info') {
    return @{ bytes = $Utf8.GetBytes((@{ now = (Get-Unix); addon = '1'; houses = @(@{ id = 7; name = 'Alliance'; faction = 'alliance'; taken = $hour }) } | ConvertTo-Json -Depth 5)) }
  }
  $script:asked = "$Path $Body"
  $head = @{ house = 'Alliance'; taken = $hour; basket = 'Fast money'; lots = 1 }
  if ($its) { $head.corner = $its }
  @{ bytes = $Utf8.GetBytes("-- Itemdex addon data`nItemdexData = {`n}`n"); synced = ($head | ConvertTo-Json -Depth 5 -Compress) }
}
# One look at the website: what it asked for (nothing, when it has it already), what pops up, and the corner it's on
function Look([string]$What) {
  $script:asked, $Shared.tell = '', ''
  Invoke-Round $false
  Tell $What @{ asked = $asked; title = [string]$Shared.tell.title; text = [string]$Shared.tell.text; key = $Shared.set.cornerKey; at = $Shared.set.cornerAt }
}
function Saves([string]$Line) {
  [IO.File]::WriteAllText((Join-Path $Game 'WTF\Account\ME\SavedVariables\Itemdex.lua'), "ItemdexSettings = {`n[`"cornerline`"] = `"$Line`",`n}`n", $Utf8)
}
function Shelf([string]$Key, [long]$At, [int]$New) {
  @{ key = $Key; name = "$(($Key -split ':')[0]), cloth, levels 10 to 19"; at = $At; up = 5; cost = 43210; new = $New; new_cost = 4000 * $New; purse = 100000; hours = 48 }
}
$Shared.set.house = 7
Look off
Set-CornerOn $true
$its = @{ wait = $true }
Look wait
Look again
$its = @{ none = $true }
Look none
Look nothing_new
$hour += 3600; $first = $hour
$its = Shelf 'of the Owl:1:10' $first 5
Look first
Look same
$hour += 3600; $its = Shelf 'of the Owl:1:10' $first 3
Look not_begun
Saves "1;$first;of the Owl:1:10;buying;$(Get-Unix);30000;0;0;4;0"
$hour += 3600; Look three
$hour += 3600; $its = Shelf 'of the Owl:1:10' $first 1
Look one
$Shared.set.tell = $false
$hour += 3600; Look quiet
$hour += 3600; $its = Shelf 'of the Owl:1:10' $first 0
Look no_more
Saves "1;$first;of the Owl:1:10;buying;$(Get-Unix);98000;500;0;14;0"
$hour += 3600; $its = Shelf 'of the Owl:1:10' $first 2
Look purse_empty
Saves "1;$first;of the Owl:1:10;selling;$((Get-Unix) - 90 * 3600);98000;500;90000;14;12"
$hour += 3600; Look selling
$Shared.set.list = @{ id = 5; budget = 100; items = @(@{ variant_id = 1; max = 25; units = 3 }) }
Look own_list
$Shared.set.list = $null
$Shared.set.cornerKey, $Shared.set.cornerAt = '', 0   # its settings got lost: the game still knows
$hour += 3600; Look found_again
Saves "1;$first;of the Owl:1:10;over;$((Get-Unix) - 90 * 3600);98000;500;120000;14;14"
$hour += 3600; $second = $hour; $its = Shelf 'of the Tiger:1:10' $second 5
Look next
$Shared.set.cornerAt = (Get-Unix) - 13 * 3600   # not begun for half a day: a fresh one, but not under your hands
$Shared.playing = $true; Tell keeps (Get-Corner 7)
$Shared.playing = $false; Tell fresh (Get-Corner 7)
$Shared.set.cornerKey, $Shared.set.cornerAt, $Shared.set.cornerHouse = 'of the Tiger:1:10', (Get-Unix), 7
Tell mine (Get-Corner 7)
Tell elsewhere (Get-Corner 8)
Set-CornerOn $false
Tell off_again (Get-Corner 7)
Tell kept ([IO.File]::ReadAllText($Settings) | ConvertFrom-Json)
Tell kick $Shared.kick
$gaming = $false
Tell night ((Get-Date).Hour -lt 8)
$Shared.set.corner = $true
$its = Shelf 'of the Bear:1:10' 99 5
$hour += 3600; Look game_off
$Shared.log
""")
        mine = "&corner=of%20the%20Owl%3A1%3A10&corner_at={}".format(got["first"]["at"])
        self.assertNotIn("corner", got["off"]["asked"])
        self.assertEqual((got["off"]["title"], got["off"]["key"]), ("", ""))
        for look in ("wait", "again", "none", "first"):  # it's still looking: asked again. None: with the next prices
            self.assertTrue(got[look]["asked"].strip().endswith("&corner=auto"), look)
        self.assertEqual((got["nothing_new"]["asked"], got["same"]["asked"]), ("", ""))
        self.assertEqual((got["first"]["title"], got["first"]["key"]), ("Your corner is ready", "of the Owl:1:10"))
        self.assertEqual(got["first"]["text"], "of the Owl, cloth, levels 10 to 19: 5 up for less than usual, 4g 32s for all. In the game, click "
                         "Refresh in the Itemdex window, then open the Corner tab. New prices are in, too.")
        self.assertIn(mine, got["not_begun"]["asked"])
        self.assertEqual(got["not_begun"]["title"], "New prices are in")  # told once is enough, until you begin
        self.assertEqual((got["three"]["title"], got["three"]["text"]), (
            "3 cheaper ones came in for your corner", "of the Owl, cloth, levels 10 to 19: 1g 20s for all. At the auction house, open the Corner tab: "
            "it finds them by itself. New prices are in, too."))
        self.assertEqual(got["one"]["title"], "A cheaper one came in for your corner")
        self.assertIn(": 40s. At the auction house", got["one"]["text"])
        self.assertTrue(got["quiet"]["text"].endswith("it finds them by itself."))  # "tell me when new prices are in" is off
        for look in ("no_more", "purse_empty", "selling", "own_list", "found_again"):
            self.assertEqual(got[look]["title"], "", look)
            self.assertEqual((got[look]["key"], got[look]["at"]), ("of the Owl:1:10", got["first"]["at"]), look)
        for look in ("purse_empty", "selling", "found_again"):
            self.assertIn(mine, got[look]["asked"])
        body = json.loads(got["own_list"]["asked"].split(" ", 1)[1])
        self.assertEqual((body["corner"], body["corner_at"], body["list"]), ("of the Owl:1:10", got["first"]["at"], 5))
        self.assertTrue(got["next"]["asked"].strip().endswith("&corner=auto"))  # that one is over: the next one comes by itself
        self.assertEqual((got["next"]["key"], got["next"]["title"]), ("of the Tiger:1:10", "Your corner is ready"))
        self.assertTrue(got["keeps"].startswith("of the Tiger:1:10@"))
        self.assertTrue(got["mine"].startswith("of the Tiger:1:10@"))
        self.assertEqual((got["fresh"], got["elsewhere"], got["off_again"], got["kick"]), ("auto", "auto", "", "changed"))
        self.assertIs(got["kept"]["corner"], False)
        self.assertEqual(got["game_off"]["title"], "" if got["night"] else "Your corner is ready")  # no messages at night
        self.assertIn("Your corner, of the Owl, cloth, levels 10 to 19: 3 cheaper ones came in, 1g 20s for all.", said)
        self.assertIn("A corner for you: of the Owl, cloth, levels 10 to 19. 5 are up for less than they usually sell for, 4g 32s for all.", said)

    def test_your_journey_goes_there_when_you_join_in_and_goes_when_you_leave(self):
        # the program's own code (its $Lib) against the website, with the file the game saves as the addon writes it: two
        # characters by one name, on two realms, and one with nothing to tell yet
        now = int(time.time())
        points = ";".join(f"{now - 7200 * n},{500000 - 1000 * n},{20000 + n},{30000 + n}" for n in range(5, -1, -1))
        def saves(points):
            self.saved.write_text(
                'ItemdexSettings = {\n["gold"] = {\n["Th\u00f3rn - Mal\'Ganis"] = {\n{\n["v"] = 20000,\n["t"] = %d,\n["m"] = 5,\n["c"] = 499995,\n'
                '}, -- [1]\n},\n},\n["journeys"] = {\n["Player-5123-0A1B2C3D"] = "1;Th\u00f3rn;Mal\'Ganis;ROGUE;43;Horde;%s",\n'
                '["Player-60-0FFFFFFF"] = "1;Th\u00f3rn;Other Realm;MAGE;12;Horde;%d,70000,0,0",\n'
                '["Player-60-0AAAAAAA"] = "1;Newborn;Other Realm;DRUID;1;Horde",\n},\n}\n' % (now, points, now), encoding="utf-8")
        saves(points)
        script = r"""
Watch-Saved; Watch-Saved  # a file that stands still is read the second time
Tell gold $Shared.gold
Tell worth $Shared.worth
Send-Journey
Tell nobody (Get-SiteJson '/api/journeys')
try { Join-Journey ' ??? ' } catch { Tell refused $_.Exception.Message }
Join-Journey "  Kim  the <b>Great, of a name that's too long "
Send-Journey
Tell joined (Get-SiteJson '/api/journeys')
Tell kept ([IO.File]::ReadAllText($Settings) | ConvertFrom-Json)
$sent = $Shared.set.shareSent
$Shared.set.shareSent = 5; Send-Journey; Tell twice ($Shared.set.shareSent -eq 5)  # nothing new: nothing sent
[IO.File]::WriteAllText((Find-Saved).FullName, [IO.File]::ReadAllText($Later, $Utf8), $Utf8)
Watch-Saved; Watch-Saved; Send-Journey
Tell later (Get-SiteJson '/api/journeys')
Exit-Journey
Send-Journey
Tell left (Get-SiteJson '/api/journeys')
Tell after ([IO.File]::ReadAllText($Settings) | ConvertFrom-Json)
$Shared.log
"""
        first = self.saved.read_text(encoding="utf-8")
        later = Path(self.tmp.name) / "later.lua"
        saves(points + f";{now + 1},900000,1,1")
        later.write_text(self.saved.read_text(encoding="utf-8"), encoding="utf-8")
        self.saved.write_text(first, encoding="utf-8")
        got, said = self.lib(script, later)
        self.assertEqual(got["gold"], {"at": now, "copper": 499995})
        self.assertEqual({k: got["worth"][k] for k in ("gold", "things", "count", "name")},
                         {"gold": 570000, "things": 20000, "count": 2, "name": "Th\u00f3rn"})
        self.assertEqual(got["nobody"]["players"], [])  # not asked yet
        self.assertIn("letters and digits", got["refused"])
        (me,) = got["joined"]["players"]
        self.assertEqual((me["name"], me["gold"], me["things"]), ("Kim the bGreat of a name", 570000, 20000))
        self.assertEqual([(c["name"], c["class"], c["level"], c["faction"], c["gold"]) for c in me["characters"]],
                         [("Th\u00f3rn", "ROGUE", 43, "Horde", 500000), ("Th\u00f3rn", "MAGE", 12, "Horde", 70000)])
        self.assertEqual(len({c["id"] for c in me["characters"]}), 2)
        for secret in ("Player-", "0A1B2C3D", "Ganis", "Realm", got["kept"]["shareKey"]):
            self.assertNotIn(secret, json.dumps(got["joined"]))
        self.assertEqual((got["kept"]["share"], got["kept"]["shareId"], got["kept"]["shareName"]), (True, me["id"], me["name"]))
        self.assertRegex(got["kept"]["shareKey"], r"^[0-9A-Za-z_-]{43}$")
        self.assertIs(got["twice"], True)
        self.assertEqual([(p["id"], p["gold"]) for p in got["later"]["players"]], [(me["id"], 970000)])
        self.assertEqual(got["left"]["players"], [])
        self.assertEqual([got["after"][k] for k in ("share", "leave", "shareId", "shareSent")], [False, False, "", 0])
        self.assertIn("your journey is deleted from the website", said)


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
