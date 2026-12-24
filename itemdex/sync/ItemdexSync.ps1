# Itemdex Sync: keeps the Itemdex addon up to date by itself, for World of Warcraft: Forever.
#
# After every hourly auction house snapshot it puts fresh prices and a fresh shopping list (Data.lua)
# in the addon's folder, and the addon itself when there's a newer one. In game, the Refresh button of
# the Itemdex window (or /reload) loads them. The game saves the addon's file then too: your bags, your
# auctions and what you're worth, which the website's Your bags page can show by itself while this runs.
#
# It only reads and writes files. It never touches the game: no clicks, no keys, nothing in its memory.
#   writes  <game>\Interface\AddOns\Itemdex\               the addon and its Data.lua
#           its own three files, when the website has a newer version of it (Update-Self says how, and
#           "update": false in the settings turns it off)
#   reads   <game>\WTF\Account\*\SavedVariables\Itemdex.lua   your bags and auctions, for your browser
#   asks    the website in site.txt for the files. It tells it which auction house, list, budget and bag
#           space you picked (and which suffix you corner, with that experiment switched on): never your bags or
#           your auctions.
#   sends   your journey, only if you join in on the website's page Who's getting rich? (Send-Journey): the name you
#           pick there, and your characters' names, class, level, side and what they were worth over time. Everybody
#           who opens the website sees that. Not your realm or your account. Leave, and it's deleted there.
# Your browser reaches it on this PC only (127.0.0.1), and only from that website's pages.
param(
  [string]$Site,           # the website's address (default: the one in site.txt)
  [string]$SettingsFile,   # where your choices are kept (default: %APPDATA%\Itemdex Sync\settings.json)
  [string]$Game,           # the game's folder, when it isn't found by itself
  [int]$Port = 47815,      # where the website's pages find this program, on this PC only
  [switch]$Tray,           # start without the window (what "Start with Windows" does)
  [switch]$Once,           # no window: get the files once, say what happened, and stop
  [switch]$Check,          # build everything, show nothing, and stop: a new version must pass this before it's used
  [string]$Next            # the version before this one, which has just updated itself and is on its way out
)

$Version = '1.4.2'
$ErrorActionPreference = 'Stop'
$Script = $MyInvocation.MyCommand.Path
$Here = Split-Path -Parent $Script
$Shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'  # what runs it

if (-not $Site) {
  $file = Join-Path $Here 'site.txt'
  if (Test-Path -LiteralPath $file) { $Site = (Get-Content -LiteralPath $file -TotalCount 1).Trim() }
}
if (-not $Site) { $Site = 'https://masters-itemdex.up.railway.app' }
if (-not $SettingsFile) { $SettingsFile = Join-Path $env:APPDATA 'Itemdex Sync\settings.json' }

# How to start this program again as it was started now, for "Start with Windows" and after an update
$Start = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$Script`""
foreach ($p in 'Site', 'SettingsFile', 'Game', 'Port') {
  if ($PSBoundParameters.ContainsKey($p)) { $Start += " -$p `"$($PSBoundParameters[$p])`"" }
}

# What the window, the worker and the website's connection share. Each runs on its own.
$Shared = [hashtable]::Synchronized(@{
  version = $Version; site = $Site.TrimEnd('/'); file = $SettingsFile; port = $Port; script = $Script; shell = $Shell; start = $Start
  log = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); logged = 0; lock = (New-Object Object)
  set = $null           # your choices: game, house, tell, update; and from the website basket (which list), budget (gold
                        # a day), slots, back and gain, the least a unit (%) and a lot (silver) must make, and list, your own;
                        # share: whether you joined in on Who's getting rich? (nothing: not asked yet), under what name, the
                        # secret that makes you you there (shareKey), and what the website knows you by (shareId);
                        # corner: is that experiment on, with the shelf you were given (cornerKey, cornerName), when
                        # (cornerAt) and for which house (cornerHouse)
  info = $null          # what the website last said: the houses and their snapshots, the lists to pick from
  got = $null           # what's in the Data.lua last written, and when (written)
  have = ''             # what it was made for: another one is fetched when that changes
  state = 'start'; problem = ''; busy = $false; skew = 0
  saved = $null; stamp = ''; nearly = ''; gold = $null
  worth = $null         # what your characters are worth together, and which of their names fits you best
  corner = $null        # your corner, as the game last saved it (Read-Corner)
  waits = 0             # how often the website has said since the last prices that it's still looking for one
  # your journey: send it now, it's on its way, what went wrong, when to try again and how long to wait after that
  send = $false; sending = $false; trouble = ''; resend = 0; pause = 30
  playing = $false; since = 0  # is the game on, and since when
  addon = ''            # the version of the addon in it
  newcomer = $false     # the addon came while the game was on: it finds a new addon only when it starts
  kick = ''; show = $false; open = $false; tell = ''; quit = $false; bridge = ''
  tried = ''            # the newer version of this program that was tried already
})

# The parts all three use ------------------------------------------------------------------------
$Lib = {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'
  $Utf8 = New-Object Text.UTF8Encoding $false
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072  # TLS 1.2

  function Say([string]$Text) {
    [void]$Shared.log.Add(('{0}  {1}' -f (Get-Date).ToString('t'), $Text))
    while ($Shared.log.Count -gt 200) { $Shared.log.RemoveAt(0) }
    $Shared.logged++
  }

  function Get-Unix { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
  function Get-FileTime([string]$Path) { [DateTimeOffset]::new([IO.File]::GetLastWriteTimeUtc($Path)).ToUnixTimeSeconds() }
  function Format-Clock($Unix) { [DateTimeOffset]::FromUnixTimeSeconds([long]$Unix).LocalDateTime.ToString('t') }

  function Format-Gold($Copper) {
    $c = [long][Math]::Round([double]$Copper)
    $gold, $silver, $rest = [long][Math]::Floor($c / 10000), [long][Math]::Floor(($c % 10000) / 100), ($c % 100)
    if ($gold -ge 100) { return "$($gold.ToString('N0'))g" }
    $parts = @()
    if ($gold) { $parts += "${gold}g" }
    if ($silver) { $parts += "${silver}s" }
    if ($rest -and -not $gold) { $parts += "${rest}c" }
    if ($parts.Count) { $parts -join ' ' } else { '0g' }
  }

  # Your choices --------------------------------------------------------------------------------
  function Read-Choices {
    $c = @{ game = ''; house = 0; basket = 'auto'; budget = 10; slots = 20; back = $null; gain = $null; tell = $true; list = $null
      made = 0; update = $true; left = $null; top = $null; have = ''; got = $null; written = 0
      share = $null; shareName = ''; shareKey = ''; shareId = ''; shareSent = 0; shareFor = ''; leave = $false
      corner = $false; cornerKey = ''; cornerName = ''; cornerAt = 0; cornerHouse = 0 }
    if (Test-Path -LiteralPath $Shared.file) {
      try {
        $saved = [IO.File]::ReadAllText($Shared.file, $Utf8) | ConvertFrom-Json
        foreach ($k in @($c.Keys)) {
          if ($saved.PSObject.Properties[$k] -and $null -ne $saved.$k) { $c[$k] = $saved.$k }
        }
      } catch { Say "Couldn't read your settings, so they start over: $($_.Exception.Message)" }
    }
    if ($c.made -lt 2) {  # from 1.0, which had you pick a list: the automatic one takes over (your own list, or none, stays)
      if ($c.basket -notin '', 'own') { $c.basket = 'auto' }
      $c.made = 2
    }
    [hashtable]::Synchronized($c)
  }

  function Save-Choices {
    $c = [ordered]@{}
    foreach ($k in 'game', 'house', 'basket', 'budget', 'slots', 'back', 'gain', 'tell', 'update', 'list', 'made', 'left', 'top',
      'have', 'got', 'written', 'share', 'shareName', 'shareKey', 'shareId', 'shareSent', 'shareFor', 'leave',
      'corner', 'cornerKey', 'cornerName', 'cornerAt', 'cornerHouse') { $c[$k] = $Shared.set[$k] }
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Shared.file))
    [Threading.Monitor]::Enter($Shared.lock)  # the window and the worker both save
    try { [IO.File]::WriteAllText($Shared.file, ($c | ConvertTo-Json -Depth 6), $Utf8) } finally { [Threading.Monitor]::Exit($Shared.lock) }
  }

  # What it put in the game's folder last time, when that's still there: started again, it doesn't fetch the same twice,
  # and doesn't ask you to load in the game what you have loaded.
  function Restore-Got {
    $set = $Shared.set
    if (-not $set.game -or -not $set.have -or -not $set.got) { return }
    $path = Join-Path (Get-AddonDir) 'Data.lua'
    if (-not (Test-Path -LiteralPath $path)) { return }
    if ([Math]::Abs((Get-FileTime $path) - [long]$set.written) -gt 5) { return }  # another one since
    $Shared.have, $Shared.got, $Shared.written = [string]$set.have, $set.got, [long]$set.written
  }

  # The game's folder ---------------------------------------------------------------------------
  # World of Warcraft keeps each version of the game in a folder of its own: _forever_ is Forever's.
  # Takes that folder, one inside it (Interface, AddOns...) or the World of Warcraft folder around it.
  function Resolve-Game([string]$Path) {
    if (-not $Path) { return $null }
    $p = $Path.TrimEnd('\', '/')
    if (Test-Path -LiteralPath (Join-Path $p '_forever_') -PathType Container) { return (Join-Path $p '_forever_') }
    for ($up = $p; $up; $up = Split-Path -Parent $up) {
      if ((Split-Path -Leaf $up) -match '^_.+_$' -and (Test-Path -LiteralPath $up -PathType Container)) { return $up }
    }
    if (Test-Path -LiteralPath (Join-Path $p 'Interface\AddOns') -PathType Container) { return $p }
    $null
  }

  function Find-Game {
    $roots = New-Object Collections.Generic.List[string]
    foreach ($p in @(Get-GameProcess)) {  # it's running
      try { if ($p.Path) { $roots.Add((Split-Path -Parent $p.Path)) } } catch { }
    }
    foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft',
                     'HKLM:\SOFTWARE\Blizzard Entertainment\World of Warcraft') {  # where its installer says it is
      $at = (Get-ItemProperty -Path $key -ErrorAction SilentlyContinue).InstallPath
      if ($at) { $roots.Add($at) }
    }
    $db = Join-Path $env:ProgramData 'Battle.net\Agent\product.db'  # and where Battle.net keeps its games
    if (Test-Path -LiteralPath $db) {
      try {
        $text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($db))
        foreach ($m in [regex]::Matches($text, '[A-Za-z]:[/\\][ -~]*?World of Warcraft')) { $roots.Add($m.Value.Replace('/', '\')) }
      } catch { }
    }
    foreach ($d in [IO.DriveInfo]::GetDrives()) {  # and the usual places
      if ($d.DriveType -notin 'Fixed', 'Removable' -or -not $d.IsReady) { continue }
      foreach ($at in '', 'Program Files (x86)\', 'Program Files\', 'Games\', 'Blizzard\', 'Battle.net\', 'Games\Battle.net\',
                      'Games\Blizzard\', 'Program Files (x86)\Battle.net\') {
        $roots.Add($d.Name + $at + 'World of Warcraft')
      }
    }
    $found = @()
    foreach ($root in $roots) {
      if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
      $around = if ((Split-Path -Leaf $root) -match '^_.+_$') { Split-Path -Parent $root } else { $root }
      $found += @(Get-ChildItem -LiteralPath $around -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^_.+_$' })
    }
    # Forever's folder by its name, or the one that has the addon already
    $best = $found | Where-Object { $_.Name -eq '_forever_' } | Select-Object -First 1
    if (-not $best) {
      $best = $found | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'Interface\AddOns\Itemdex\Itemdex.toc') } |
        Select-Object -First 1
    }
    if ($best) { $best.FullName } else { '' }
  }

  function Get-AddonDir { Join-Path $Shared.set.game 'Interface\AddOns\Itemdex' }

  function Get-AddonVersion {
    $toc = Join-Path (Get-AddonDir) 'Itemdex.toc'
    if (-not (Test-Path -LiteralPath $toc)) { return '' }
    $line = Get-Content -LiteralPath $toc | Where-Object { $_ -match '^## Version:\s*(\S+)' } | Select-Object -First 1
    if ($line -and $line -match '^## Version:\s*(\S+)') { $Matches[1] } else { '0.0' }
  }

  # A file of the addon's, whole or not at all: the game may read it any moment.
  function Set-WholeFile([string]$Path, [byte[]]$Bytes) {
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    $new = "$Path.new"
    for ($try = 1; $true; $try++) {
      try {
        [IO.File]::WriteAllBytes($new, $Bytes)
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($new, $Path, [NullString]::Value) } else { [IO.File]::Move($new, $Path) }
        return
      } catch {
        if ($try -ge 6) { throw }
        Start-Sleep -Milliseconds 400  # the game is reading it: a moment
      }
    }
  }

  # The website ---------------------------------------------------------------------------------
  function Invoke-Site([string]$Path, [string]$Body = '') {
    $request = [Net.WebRequest]::Create($Shared.site + $Path)
    $request.UserAgent = "ItemdexSync/$($Shared.version)"
    $request.Timeout = 90000
    $request.ReadWriteTimeout = 90000
    $request.AutomaticDecompression = 'GZip, Deflate'
    try {
      if ($Body) {
        $bytes = $Utf8.GetBytes($Body)
        $request.Method = 'POST'
        $request.ContentType = 'application/json'
        $request.ContentLength = $bytes.Length
        $stream = $request.GetRequestStream()
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Close()
      }
      $response = $request.GetResponse()
    } catch [Net.WebException] {
      $why = $_.Exception.Message
      if ($_.Exception.Response) {  # the website says why, as {"error": "..."}
        try {
          $reader = New-Object IO.StreamReader ($_.Exception.Response.GetResponseStream(), $Utf8)
          $why = ($reader.ReadToEnd() | ConvertFrom-Json).error
        } catch { }
        throw "the website said: $why"
      }
      throw "couldn't reach the website ($why)"
    }
    try {
      $memory = New-Object IO.MemoryStream
      $response.GetResponseStream().CopyTo($memory)
      @{ bytes = $memory.ToArray(); synced = $response.Headers['X-Itemdex-Sync'] }
    } finally { $response.Close() }
  }

  # A number as the website reads it, whatever Windows' own number format is
  function Format-Number($Number) { ([double]$Number).ToString([Globalization.CultureInfo]::InvariantCulture) }

  function Get-SiteJson([string]$Path) { $Utf8.GetString((Invoke-Site $Path).bytes) | ConvertFrom-Json }

  function Test-Newer([string]$A, [string]$B) { try { [version]$A -gt [version]$B } catch { $A -ne $B } }

  # The files of one of the website's zips: their names, by a pattern that says which ones it may have, and what's in them.
  function Read-Zip([string]$Path, [string]$Pattern) {
    Add-Type -AssemblyName System.IO.Compression
    $memory = New-Object IO.MemoryStream (, (Invoke-Site $Path).bytes)
    $zip = New-Object IO.Compression.ZipArchive ($memory, [IO.Compression.ZipArchiveMode]::Read)
    $files = [ordered]@{}
    try {
      foreach ($entry in $zip.Entries) {
        if ($entry.FullName -cnotmatch $Pattern) { continue }
        $name = $Matches[1]
        $stream = $entry.Open()
        try {
          $file = New-Object IO.MemoryStream
          $stream.CopyTo($file)
        } finally { $stream.Close() }
        $files[$name] = $file.ToArray()
      }
    } finally { $zip.Dispose() }
    $files
  }

  # The addon itself, when the website has a newer one. Only its own files, only into its own folder;
  # your Data.lua stays, as the zip's is empty.
  function Update-Addon($Info) {
    $have = Get-AddonVersion
    if ($have -and -not (Test-Newer $Info.addon $have)) { return }
    $files = Read-Zip '/downloads/Itemdex.zip' '^Itemdex/([A-Za-z0-9_-]+\.(?:lua|toc|txt|xml))$'
    foreach ($name in $files.Keys) {
      $path = Join-Path (Get-AddonDir) $name
      if ($name -eq 'Data.lua' -and (Test-Path -LiteralPath $path)) { continue }
      Set-WholeFile $path $files[$name]
    }
    if ($have) { Say "Updated the addon to $($Info.addon) (it was $have)." }
    else {
      Say "Installed the addon, $($Info.addon). If the game is running, restart it once: /reload doesn't find a new addon."
      $Shared.newcomer = Test-GameRunning
    }
  }

  # This program itself, when the website has a newer one. It's the only thing from the internet it ever runs, so: only its
  # own three files, only from your website, over a connection nobody can change on the way (https), and only the version
  # the website named. The new one has to work on this PC (-Check) before it takes this one's place. One try for each.
  function Update-Self($Info) {
    $new = [string]$Info.sync
    if ($new -notmatch '^\d+\.\d+\.\d+$' -or -not (Test-Newer $new $Shared.version) -or $Shared.tried -eq $new) { return }
    $Shared.tried = $new
    $by = "Get it from the website's Addon page: put its files over these."
    if (-not $Shared.set.update) { Say "There's a newer Itemdex Sync, $new. $by"; return }
    $here = Split-Path -Parent $Shared.script
    $trial = Join-Path $here 'ItemdexSync.new.ps1'
    try {
      if ($Shared.site -notmatch '^(https://|http://(127\.0\.0\.1|localhost)(:\d+)?$)') { throw "the website's connection isn't safe (no https)" }
      $files = Read-Zip '/downloads/ItemdexSync.zip' '^Itemdex Sync/(ItemdexSync\.ps1|Itemdex Sync\.cmd|README\.txt)$'
      if ($files.Count -ne 3) { throw 'the download has other files than it should' }
      $text = [Text.Encoding]::ASCII.GetString($files['ItemdexSync.ps1'])
      $wrong = $null
      [void][Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$wrong)
      if ($wrong.Count -or $text -notmatch ('(?m)^\$Version = ''' + [regex]::Escape($new) + '''\r?$')) { throw "the download isn't version $new" }
      [IO.File]::WriteAllBytes($trial, $files['ItemdexSync.ps1'])
      $run = Start-Process $Shared.shell -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$trial`" -Check"
      $null = $run.Handle  # (or its exit code gets lost)
      if (-not $run.WaitForExit(90000)) { $run.Kill(); throw "the new version didn't start on this PC" }
      if ($run.ExitCode -ne 0) { throw "the new version doesn't work on this PC" }
      foreach ($name in $files.Keys) { Set-WholeFile (Join-Path $here $name) $files[$name] }
      Say "Updating to Itemdex Sync $new..."
      Start-Process $Shared.shell -WindowStyle Hidden -ArgumentList "$($Shared.start) -Next $($Shared.version)$(if (-not $Shared.open) { ' -Tray' })"
      $Shared.quit = $true
    } catch {
      Say "There's a newer Itemdex Sync, $new, but it couldn't update itself: $($_.Exception.Message). $by"
    } finally {
      Remove-Item -LiteralPath $trial -ErrorAction SilentlyContinue
    }
  }

  # The newest file the game saved for the addon, over all accounts on this PC.
  function Find-Saved {
    if (-not $Shared.set.game) { return $null }
    Get-ChildItem -LiteralPath (Join-Path $Shared.set.game 'WTF\Account') -Directory -ErrorAction SilentlyContinue |
      ForEach-Object { Get-Item -LiteralPath (Join-Path $_.FullName 'SavedVariables\Itemdex.lua') -ErrorAction SilentlyContinue } |
      Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
  }

  function Read-Saved {
    $file = Find-Saved
    if (-not $file) { return $null }
    $stream = [IO.File]::Open($file.FullName, 'Open', 'Read', 'ReadWrite, Delete')  # the game may be writing it
    try {
      $memory = New-Object IO.MemoryStream
      $stream.CopyTo($memory)
      , $memory.ToArray()
    } finally { $stream.Close() }
  }

  # Your gold when the game last saved the addon's file, from its record of it: the latest point.
  function Read-Gold {
    $bytes = Read-Saved
    if (-not $bytes) { return $null }
    $best = $null
    foreach ($m in [regex]::Matches($Utf8.GetString($bytes), '\{[^{}]*\["c"\] = (\d+)[^{}]*\}')) {  # its fields come in any order
      $copper = [long]$m.Groups[1].Value
      if ($m.Value -notmatch '\["t"\] = (\d+)') { continue }
      $at = [long]$Matches[1]
      if (-not $best -or $at -ge $best.at) { $best = @{ at = $at; copper = $copper } }
    }
    $best
  }

  # Your characters' journeys, as the addon wrote them down (My.Journey in Itemdex.lua): who each one is, and its points, from
  # the first to the `last`: when, its gold, what its things count for, and what they'd bring if they all sold.
  function Read-Journeys {
    $bytes = Read-Saved
    if (-not $bytes) { return }
    $one = '\["(Player-\d+-[0-9A-Fa-f]+)"\]\s*=\s*"1;([^;"]*);[^;"]*;([A-Z]*);(\d*);([A-Za-z]*)((?:;\d+,\d+,\d+,\d+)+)"'
    foreach ($m in [regex]::Matches($Utf8.GetString($bytes), $one)) {
      $part = $m.Groups
      $points = $part[6].Value.TrimStart(';')
      @{ id = $part[1].Value; name = $part[2].Value; class = $part[3].Value; level = [int]"0$($part[4].Value)"; side = $part[5].Value
         points = $points; last = @($points.Substring($points.LastIndexOf(';') + 1) -split ',' | ForEach-Object { [long]$_ }) }
    }
  }

  # What they're worth together, and the name that fits you best: your highest character's.
  function Get-Worth {
    $all = @(Read-Journeys)
    if (-not $all.Count) { return $null }
    $sum = @{ at = 0; gold = 0; things = 0; count = $all.Count; name = '' }
    foreach ($c in $all) {
      $sum.at, $sum.gold, $sum.things = [Math]::Max($sum.at, $c.last[0]), ($sum.gold + $c.last[1]), ($sum.things + $c.last[2])
    }
    $sum.name = ($all | Sort-Object { $_.level }, { $_.last[1] + $_.last[2] } -Descending | Select-Object -First 1).name
    $sum
  }

  # Joining in on the website's page Who's getting rich?, under this name, and leaving it. The secret is made here, once: whoever
  # has it is you there, so it stays on this PC (and goes to that website, nowhere else).
  function Join-Journey([string]$Name) {
    $set = $Shared.set
    $Name = ($Name -replace '[^\w .''-]|_', '' -replace '\s+', ' ').Trim()
    if (-not $Name) { throw 'a name is needed: letters and digits' }
    if (-not $set.shareKey) {
      $bytes = New-Object byte[] 32
      $dice = [Security.Cryptography.RandomNumberGenerator]::Create()
      try { $dice.GetBytes($bytes) } finally { $dice.Dispose() }
      $set.shareKey = [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    }
    $set.share, $set.leave, $set.shareName, $set.shareFor = $true, $false, $Name.Substring(0, [Math]::Min(24, $Name.Length)).Trim(), ''
    Save-Choices
    $Shared.trouble, $Shared.resend, $Shared.sending, $Shared.send = '', 0, $true, $true
  }

  function Exit-Journey {
    $set = $Shared.set
    $set.leave = [bool]$set.shareKey  # until the website says it's deleted
    $set.share, $set.shareFor = $false, ''
    Save-Choices
    $Shared.trouble, $Shared.resend, $Shared.sending, $Shared.send = '', 0, [bool]$set.leave, $true
  }

  # Sends your journey when you joined in: right away, and again each time the game has saved. All of it each time, so nothing is
  # missed. Your characters go by a scrambled form of the id the game gives them: enough to tell two with the same name apart.
  function Send-Journey {
    $set = $Shared.set
    $Shared.send = $false
    if (-not ($set.share -or $set.leave) -or (Get-Unix) -lt $Shared.resend) { return }
    if ($set.leave) {
      $Shared.sending = $true
      [void](Invoke-Site '/api/journey/leave' (@{ key = $set.shareKey } | ConvertTo-Json -Compress))
      $set.leave, $set.shareId, $set.shareSent = $false, '', 0
      Save-Choices
      Say "You left Who's getting rich?: your journey is deleted from the website."
    } elseif ($Shared.stamp -and $set.shareFor -ne $Shared.stamp) {
      $Shared.sending = $true
      $for, $sha = $Shared.stamp, [Security.Cryptography.SHA256]::Create()
      try {
        $characters = foreach ($c in Read-Journeys) {
          $id = [BitConverter]::ToString($sha.ComputeHash($Utf8.GetBytes("$($set.shareKey) $($c.id.ToUpper())"))).Replace('-', '').Substring(0, 32).ToLower()
          $who = [ordered]@{ id = $id; name = $c.name; class = $c.class; level = $c.level; faction = $c.side } | ConvertTo-Json -Compress
          $who.TrimEnd('}') + ',"points":[[' + $c.points.Replace(';', '],[') + ']]}'
        }
      } finally { $sha.Dispose() }
      if ($characters) {
        $who = @{ key = $set.shareKey; name = $set.shareName } | ConvertTo-Json -Compress
        $answer = $Utf8.GetString((Invoke-Site '/api/journey' ($who.TrimEnd('}') + ',"characters":[' + (@($characters) -join ',') + ']}')).bytes) | ConvertFrom-Json
        if (-not $set.shareSent) { Say "You're on Who's getting rich? on the website, as $($answer.name)." }
        $set.shareId, $set.shareName, $set.shareSent = [string]$answer.id, [string]$answer.name, (Get-Unix)
      }
      $set.shareFor = $for
      Save-Choices
    }
    $Shared.trouble, $Shared.sending, $Shared.resend, $Shared.pause = '', $false, 0, 30
  }

  # Cornering a suffix: the Lab's experiment E6, off until you tick it under Options. The website picks a shelf (one suffix, one
  # armor type, ten levels) and what's cheap on it goes in the game's file every hour; buying and selling it is yours, in the game.
  # How your corner stands, as the addon noted it down when the game last saved (corner.Save in Itemdex.lua): the last one you began.
  function Read-Corner {
    $bytes = Read-Saved
    $one = '\["cornerline"\]\s*=\s*"1;(\d+);([^;"]+);(buying|selling|over);(\d+);(\d+);(\d+);(\d+);(\d+);(\d+)"'
    if (-not $bytes -or $Utf8.GetString($bytes) -notmatch $one) { return $null }
    @{ at = [long]$Matches[1]; key = $Matches[2]; how = $Matches[3]; since = [long]$Matches[4]; spent = [long]$Matches[5]
       lost = [long]$Matches[6]; back = [long]$Matches[7]; bought = [int]$Matches[8]; sold = [int]$Matches[9] }
  }

  # What to ask the website for: nothing with it switched off; the shelf of the corner you're on until that's over, or the one it
  # gave you last; 'auto' for a new one, also when you didn't begin that one within half a day (what was cheap on it is gone by then).
  function Get-Corner([int]$House) {
    $set, $mine, $now = $Shared.set, $Shared.corner, ((Get-Unix) + $Shared.skew)
    if (-not $set.corner) { return '' }
    if ($mine -and $mine.how -ne 'over' -and $now -lt $mine.since + 6 * 86400) {  # (the addon ends them after five days)
      if ($set.cornerAt -ne $mine.at) { $set.cornerKey, $set.cornerAt, $set.cornerName, $set.cornerHouse = $mine.key, $mine.at, '', $House }
    } elseif ($set.cornerKey) {
      $age = $now - [long]$set.cornerAt
      if (($mine -and $mine.at -eq $set.cornerAt) -or $set.cornerHouse -ne $House -or $age -gt 86400 -or ($age -gt 43200 -and -not $Shared.playing)) {
        $set.cornerKey, $set.cornerAt, $set.cornerName = '', 0, ''
      }
    }
    if ($set.cornerKey) { "$($set.cornerKey)@$($set.cornerAt)" } else { 'auto' }
  }

  function Set-CornerOn([bool]$On) {
    $Shared.set.corner = $On
    Save-Choices
    $Shared.kick = 'changed'
  }

  # What the website said about it with the new file: noted down, in the diary, and worth a message by the clock when there's a new
  # shelf, or when cheaper ones came in on yours and its purse can still pay for one. With the game off it's silent at night.
  function Set-Corner($Got, [int]$House, [bool]$New) {
    $set, $its, $mine = $Shared.set, $Got.corner, $Shared.corner
    if (-not $its.key) {
      if ($its.none) { Say 'No suffix is worth cornering right now. It looks again with the next prices.' }
      return
    }
    $another = $set.cornerKey -ne $its.key -or [long]$set.cornerAt -ne [long]$its.at
    $set.cornerKey, $set.cornerAt, $set.cornerName, $set.cornerHouse = [string]$its.key, [long]$its.at, [string]$its.name, $House
    $tell = $null
    if ($another) {
      $tell = @{ title = 'Your corner is ready'
        text = "$($its.name): $($its.up) up for less than usual, $(Format-Gold $its.cost) for all. In the game, click Refresh in the Itemdex window, then open the Corner tab." }
      Say "A corner for you: $($its.name). $($its.up) are up for less than they usually sell for, $(Format-Gold $its.cost) for all."
    } elseif ($New -and $its.new -and $mine -and $mine.at -eq $its.at -and $mine.how -eq 'buying' -and
        (Get-Unix) + $Shared.skew -lt $mine.since + $its.hours * 3600) {
      $what = if ($its.new -eq 1) { 'A cheaper one' } else { "$($its.new) cheaper ones" }
      $cost = "$(Format-Gold $its.new_cost)$(if ($its.new -gt 1) { ' for all' })"
      Say "Your corner, $($its.name): $($what.ToLower()) came in, $cost."
      if ($its.purse - ($mine.spent + $mine.lost - $mine.back) -ge $its.new_cost / $its.new) {
        $tell = @{ title = "$what came in for your corner"; text = "$($its.name): $cost. At the auction house, open the Corner tab: it finds them by itself." }
      }
    }
    if ($tell -and ((Test-GameRunning) -or (Get-Date).Hour -ge 8)) { $tell }
  }

  # Your characters' faction, when they all have the same one: it says which auction house is yours.
  function Get-Faction {
    try {
      $bytes = Read-Saved
      if (-not $bytes) { return '' }
      $all = @([regex]::Matches($Utf8.GetString($bytes), '\["faction"\]\s*=\s*"(Alliance|Horde)"') |
        ForEach-Object { $_.Groups[1].Value.ToLower() } | Sort-Object -Unique)
      if ($all.Count -eq 1) { $all[0] } else { '' }
    } catch { '' }
  }

  function Get-GameProcess {  # (wowreg32 is a part of Windows, WowUp an addon manager, and the others are the game's helpers)
    Get-Process -Name 'Wow*', 'World of Warcraft*' -ErrorAction SilentlyContinue |
      Where-Object { $_.ProcessName -notmatch '^(wowreg32|WowUp|WowVoice|WowError|World of Warcraft Launcher)' }
  }
  function Test-GameRunning { [bool]@(Get-GameProcess).Count }

  # Is the game on, and since when? Started after the addon came, it has found it.
  function Watch-Game {
    $games = @(Get-GameProcess)
    $since = 0
    foreach ($g in $games) { try { $since = [Math]::Max($since, [DateTimeOffset]::new($g.StartTime).ToUnixTimeSeconds()) } catch { } }
    $Shared.playing, $Shared.since = [bool]$games.Count, $since
    if (-not $games.Count) { $Shared.newcomer = $false }
  }

  # Has the game loaded the newest prices? It reads the addon's files when you log in and on /reload, and saves the addon's
  # own file on the way.
  function Test-Loaded {
    $at = [long]$Shared.written
    $at -and (($Shared.saved -and $Shared.saved.at -ge $at) -or $Shared.since -ge $at)
  }

  # One round: a newer addon, then a new Data.lua when there's a new snapshot or you changed your mind.
  function Invoke-Round([bool]$Force) {
    $set = $Shared.set
    $info = Get-SiteJson '/api/addon/info'
    $Shared.info = $info
    $Shared.skew = [long]$info.now - (Get-Unix)
    if (-not $set.game) { $Shared.state = 'game'; return }
    $house = $info.houses | Where-Object { $_.id -eq $set.house } | Select-Object -First 1
    if (-not $house) {
      $faction = Get-Faction
      $mine = @($info.houses | Where-Object { $faction -and $_.faction -eq $faction })
      if ($mine.Count -ne 1) { $Shared.state = 'house'; return }
      $house = $mine[0]
      $set.house = $house.id
      Save-Choices
      Say "Your auction house is $($house.name): your characters are on that side."
    }
    Update-Addon $info
    if (-not $house.taken) { $Shared.state = 'empty'; return }  # the website has no snapshot of it yet
    $own = [bool]$set.list  # your own list from the website comes too, whichever list you buy from
    $for = ($house.id, $house.taken, $set.basket, $set.budget, $set.slots, $set.back, $set.gain,
      $(if ($own) { $set.list.id })) -join '|'
    if ($set.corner) { try { $Shared.corner = Read-Corner } catch { } }  # (the game may be writing it: then what it said before)
    $corner = Get-Corner $house.id
    $want = $for + $(if ($corner) { "|$corner" })
    $path = Join-Path (Get-AddonDir) 'Data.lua'
    if (-not $Force -and $want -eq $Shared.have -and (Test-Path -LiteralPath $path)) { $Shared.state = 'ok'; return }
    if ($own) {  # yours, sent from the website, with this snapshot's prices, and every ready-made list to switch to
      $order = @{ source = $house.id; budget = [long]$set.list.budget; items = @($set.list.items); list = [long]$set.list.id
        baskets = @{ pick = [string]$set.basket; budget = $set.budget; slots = $set.slots; back = $set.back; gain = $set.gain } }
      $targets = @($set.list.targets | Where-Object { $_ })  # a plan that says where to post, too
      if ($targets.Count) { $order.targets = $targets }
      if ($corner) { $order.corner, $order.corner_at = $(if ($set.cornerKey) { $set.cornerKey } else { 'auto' }), [long]$set.cornerAt }
      $answer = Invoke-Site '/api/addon/data' ($order | ConvertTo-Json -Depth 5 -Compress)
    } else {
      $basket = if ($set.basket -eq 'own') { '' } else { [string]$set.basket }
      $ask = '/api/addon/sync?v=2&source={0}&basket={1}&budget={2}&slots={3}' -f $house.id, [Uri]::EscapeDataString($basket),
        (Format-Number $set.budget), [int]$set.slots
      if ($null -ne $set.back) { $ask += "&back=$(Format-Number $set.back)" }
      if ($null -ne $set.gain) { $ask += "&gain=$(Format-Number $set.gain)" }
      if ($corner) { $ask += if ($set.cornerKey) { "&corner=$([Uri]::EscapeDataString($set.cornerKey))&corner_at=$($set.cornerAt)" } else { '&corner=auto' } }
      $answer = Invoke-Site $ask
    }
    $text = $Utf8.GetString($answer.bytes)
    if (-not $text.StartsWith('-- Itemdex addon data') -or $text -notmatch '(?m)^ItemdexData = \{' -or -not $text.TrimEnd().EndsWith('}')) {
      throw "what the website sent isn't an Itemdex data file, so yours was left alone"
    }
    Set-WholeFile $path $answer.bytes
    $got = $answer.synced | ConvertFrom-Json
    $new = $Shared.got -and [long]$got.taken -gt [long]$Shared.got.taken
    $Shared.got = $got
    $Shared.written = Get-FileTime $path
    $things = "$($got.lots) $(if ($got.lots -eq 1) { 'thing' } else { 'things' })"
    $list = if (-not $got.basket) { 'for selling only' }
      elseif (-not $got.lots) { 'nothing worth buying right now' }
      elseif ($set.basket -eq 'auto') { "$things worth buying" }
      else { "$things to buy ($($got.basket)" + $(if ($null -ne $got.cost) { ", $(Format-Gold $got.cost), should make $(Format-Gold $got.profit)" }) + ')' }
    Say "New prices went in your game: $($got.house) at $(Format-Clock $got.taken), $list."
    if ($new) { $Shared.waits = 0 }
    $tell = if ($corner -and $got.corner) { Set-Corner $got $house.id $new }
    if ($got.corner.wait -and $Shared.waits -lt 5) { $Shared.waits++; $want = '' }  # the website is still looking for one: again in a minute
    elseif ($corner -and $set.cornerKey) { $want = "$for|$($set.cornerKey)@$($set.cornerAt)" }
    $Shared.have = $want
    $Shared.state = 'ok'
    $set.have, $set.got, $set.written = $want, $got, $Shared.written
    Save-Choices
    if ($new -and $set.tell -and (Test-GameRunning)) {
      if ($tell) { $tell.text += ' New prices are in, too.' }
      else {
        $tell = @{ title = 'New prices are in'; text = $(if ($got.lots) { "And $things worth buying. " }) + 'In the game, click Refresh in the Itemdex window.' }
      }
    }
    if ($tell) { $Shared.tell = $tell }
  }

  # Did the game save the addon's file (on /reload and logout)? Only once it's done writing it.
  function Watch-Saved {
    $file = Find-Saved
    if (-not $file) { return }
    $stamp = '{0}|{1}|{2}' -f $file.FullName, $file.LastWriteTimeUtc.Ticks, $file.Length
    if ($stamp -eq $Shared.stamp) { return }
    if ($stamp -ne $Shared.nearly) { $Shared.nearly = $stamp; return }
    $first = -not $Shared.stamp
    $Shared.stamp = $stamp
    $Shared.saved = @{ at = Get-FileTime $file.FullName; size = $file.Length }
    try { $Shared.gold = Read-Gold } catch { $Shared.gold = $null }
    try { $Shared.worth = Get-Worth } catch { $Shared.worth = $null }
    if (-not $first) { Say 'The game saved: your bags, your auctions and your gold are up to date here and on the website.' }
    if ($Shared.set.corner) { $Shared.kick = 'changed' }  # how does your corner stand? When it's over, the next one can come
  }
}

# The worker: a round when a snapshot is due, when you ask, or when you change a choice.
$Worker = {
  $next = 0
  $look = 0
  $wait = 60
  try { Restore-Got } catch { }
  try { $Shared.corner = Read-Corner } catch { }
  while (-not $Shared.quit) {
    if ((Get-Unix) -ge $look) {
      $look = (Get-Unix) + 6
      try { Watch-Game; $Shared.addon = $(if ($Shared.set.game) { Get-AddonVersion } else { '' }) } catch { }
    }
    $kick = $Shared.kick
    if ($kick -or (Get-Unix) -ge $next) {
      $Shared.kick = ''
      $Shared.busy = $true
      try {
        Invoke-Round ($kick -eq 'force')
        $Shared.problem = ''
        $wait = 60
        # Blizzard's next snapshot is out around `due`, and the website has it a few minutes later: from
        # then on ask every minute, until then now and then
        $now = Get-Unix
        $due = if ($Shared.info -and $Shared.info.due) { [long]$Shared.info.due - $Shared.skew + 60 } else { 0 }
        $next = if ($due -gt $now + 60 -and $Shared.have) { [Math]::Min($due, $now + 900) } else { $now + 60 }
      } catch {
        $Shared.problem = $_.Exception.Message
        $Shared.state = 'problem'
        Say "It didn't work: $($_.Exception.Message). Trying again in $([Math]::Round($wait / 60)) min."
        $next = (Get-Unix) + $wait
        $wait = [Math]::Min($wait * 2, 600)
      }
      $Shared.busy = $false
      if ($Shared.info -and -not $Shared.problem) { Update-Self $Shared.info }
    }
    try { Watch-Saved } catch { }
    try { Send-Journey } catch {  # again later: in half a minute at first, in ten at most
      $pause = [Math]::Max(30, [int]$Shared.pause)
      $Shared.trouble, $Shared.sending, $Shared.resend, $Shared.pause = $_.Exception.Message, $false, ((Get-Unix) + $pause), [Math]::Min($pause * 2, 600)
      if ($pause -eq 30) { Say "Your journey didn't get to the website: $($_.Exception.Message). It keeps trying." }
    }
    for ($n = 0; $n -lt 5 -and -not $Shared.kick -and -not $Shared.send -and -not $Shared.quit; $n++) { Start-Sleep -Milliseconds 300 }
  }
}

# The website's connection: its pages, open in a browser on this PC, ask here for your bags' file and
# send your list. Only that website's (the browser says which page asks: Origin), and only this PC.
$Bridge = {
  function New-Answer([int]$Code, [byte[]]$Body = @(), [string]$Type = 'application/json; charset=utf-8', [string]$Extra = '') {
    $name = @{ 200 = 'OK'; 204 = 'No Content'; 400 = 'Bad Request'; 403 = 'Forbidden'; 404 = 'Not Found' }[$Code]
    $head = "HTTP/1.1 $Code $name`r`nContent-Type: $Type`r`nContent-Length: $($Body.Length)`r`nCache-Control: no-store`r`n" +
      "X-Content-Type-Options: nosniff`r`nConnection: close`r`n$Extra`r`n"
    $all = New-Object IO.MemoryStream
    $top = [Text.Encoding]::ASCII.GetBytes($head)
    $all.Write($top, 0, $top.Length)
    $all.Write($Body, 0, $Body.Length)
    , $all.ToArray()
  }
  function New-JsonAnswer([int]$Code, $Data, [string]$Extra = '') {
    New-Answer $Code $Utf8.GetBytes(($Data | ConvertTo-Json -Depth 6 -Compress)) -Extra $Extra
  }

  # A whole request out of the bytes so far, or nothing yet: @{ method; path; head (by lowercase name); body }
  function Read-Request([byte[]]$Bytes) {
    $text = [Text.Encoding]::ASCII.GetString($Bytes, 0, [Math]::Min($Bytes.Length, 16384))
    $end = $text.IndexOf("`r`n`r`n")
    if ($end -lt 0) { return $null }
    $lines = $text.Substring(0, $end) -split "`r`n"
    $first = $lines[0] -split ' '
    $head = @{}
    foreach ($line in $lines | Select-Object -Skip 1) {
      $at = $line.IndexOf(':')
      if ($at -gt 0) { $head[$line.Substring(0, $at).Trim().ToLower()] = $line.Substring($at + 1).Trim() }
    }
    $length = 0
    [void][int]::TryParse([string]$head['content-length'], [ref]$length)
    if ($Bytes.Length -lt $end + 4 + $length) { return $null }
    @{ method = $first[0]; path = ($first[1] -split '\?')[0]; head = $head; body = $Utf8.GetString($Bytes, $end + 4, $length) }
  }

  function Get-Status {
    $set = $Shared.set
    @{ app = 'Itemdex Sync'; version = $Shared.version; state = $Shared.state; problem = $Shared.problem; busy = $Shared.busy
       house = $set.house; basket = $set.basket; budget = $set.budget; slots = $set.slots; back = $set.back; gain = $set.gain
       got = $Shared.got; written = $Shared.written; saved = $(if ($Shared.saved) { $Shared.saved.at } else { $null })
       addon = $(if ($set.game) { Get-AddonVersion } else { '' })
       corner = @{ on = [bool]$set.corner; key = $set.cornerKey; at = $set.cornerAt; name = $set.cornerName }
       journey = @{ on = [bool]$set.share; id = $set.shareId; sent = $set.shareSent; busy = [bool]$Shared.sending; trouble = $Shared.trouble
         name = $(if ($set.shareName) { $set.shareName } elseif ($Shared.worth) { $Shared.worth.name } else { '' }) } }
  }

  # A number the website sent, from $Least to $Most; anything else is refused
  function Read-Number($Value, [double]$Least, [double]$Most) {
    $n = 0.0
    if (-not [double]::TryParse([string]$Value, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n) -or
        $n -lt $Least -or $n -gt $Most) { throw "a number from $Least to $Most is needed, not '$Value'" }
    $n
  }

  function Get-Answer($Request) {
    $origin = [string]$Request.head['origin']
    $hosts = "127.0.0.1:$($Shared.port)", "localhost:$($Shared.port)"
    if ($Request.head['host'] -notin $hosts) { return New-JsonAnswer 403 @{ error = 'not for you' } }
    if ($Request.head['x-itemdex-sync'] -eq 'show' -and -not $origin) {  # started twice: the first one shows itself
      $Shared.show = $true
      return New-JsonAnswer 200 @{ shown = $true }
    }
    if ($Request.head['x-itemdex-sync'] -eq 'quit' -and -not $origin) {  # a newer version was started: this one goes
      $Shared.quit = $true
      return New-JsonAnswer 200 @{ quit = $true }
    }
    if ($origin -ne $Shared.site) { return New-JsonAnswer 403 @{ error = "only $($Shared.site) can ask" } }
    $cors = "Access-Control-Allow-Origin: $($Shared.site)`r`nVary: Origin`r`nAccess-Control-Expose-Headers: X-Saved-At`r`n"
    if ($Request.method -eq 'OPTIONS') {
      return New-Answer 204 -Extra ($cors + "Access-Control-Allow-Methods: GET, POST`r`nAccess-Control-Allow-Headers: Content-Type`r`n" +
        "Access-Control-Allow-Private-Network: true`r`nAccess-Control-Max-Age: 600`r`n")
    }
    $set = $Shared.set
    switch ("$($Request.method) $($Request.path)") {
      'GET /status' { return New-JsonAnswer 200 (Get-Status) $cors }
      'GET /saved' {
        $bytes = Read-Saved
        if (-not $bytes) { return New-JsonAnswer 404 @{ error = "the game hasn't saved the addon's file yet" } $cors }
        $at = [DateTimeOffset]::new((Find-Saved).LastWriteTimeUtc).ToUnixTimeSeconds()
        return New-Answer 200 $bytes 'text/plain; charset=utf-8' ($cors + "X-Saved-At: $at`r`n")
      }
      'POST /refresh' {
        $Shared.kick = 'force'
        return New-JsonAnswer 200 (Get-Status) $cors
      }
      'POST /journey' {  # Who's getting rich?: you join in there under a name, or you leave
        $in = $Request.body | ConvertFrom-Json
        if ($in.on) { Join-Journey ([string]$in.name) } else { Exit-Journey }
        return New-JsonAnswer 200 (Get-Status) $cors
      }
      'POST /corner' {  # cornering a suffix (the Lab's page Corner): on or off
        Set-CornerOn ([bool]($Request.body | ConvertFrom-Json).on)
        return New-JsonAnswer 200 (Get-Status) $cors
      }
      'POST /settings' {  # the hourly list: which house, basket, budget a day (gold), bag slots, cut-offs
        $in = $Request.body | ConvertFrom-Json
        $basket, $house = [string]$in.basket, [int](Read-Number $in.house 1 1e9)
        if ($house -notin @($Shared.info.houses.id) -or $basket -notin (@('') + @($Shared.info.baskets | ForEach-Object { $_.key }))) {
          return New-JsonAnswer 400 @{ error = 'no such auction house or basket' } $cors
        }
        $gold, $room = (Read-Number $in.budget 0.01 100000), [int](Read-Number $in.slots 1 1000)
        $back = if ($null -ne $in.back) { Read-Number $in.back 0 1000 } else { $null }
        $gain = if ($null -ne $in.gain) { Read-Number $in.gain 0 100000 } else { $null }
        $set.house, $set.basket, $set.budget, $set.slots, $set.back, $set.gain = $house, $basket, $gold, $room, $back, $gain
        Save-Choices
        $Shared.kick = 'changed'
        return New-JsonAnswer 200 (Get-Status) $cors
      }
      'POST /list' {  # your own list, as you ticked it: what to buy, at most at what price, how many (and, for
                      # an experiment's plan, at what price to post each)
        $in = $Request.body | ConvertFrom-Json
        $items = @($in.items | Where-Object { $_ } | ForEach-Object { @{ variant_id = [long]$_.variant_id; max = [long]$_.max; units = [long]$_.units } })
        $targets = @($in.targets | Where-Object { $_ } | ForEach-Object {
            @{ variant_id = [long]$_.variant_id; price = [long]$_.price; floor = $(if ($null -ne $_.floor) { [long]$_.floor } else { $null }); note = [string]$_.note } })
        if (-not $items.Count -or $items.Count -gt 2000 -or $targets.Count -gt 2000 -or [int]$in.house -notin @($Shared.info.houses.id)) {
          return New-JsonAnswer 400 @{ error = 'send a house and what to buy' } $cors
        }
        $id = (Get-Unix) + $Shared.skew  # when it was sent; two in one second are still two lists
        if ($set.list -and [long]$set.list.id -ge $id) { $id = [long]$set.list.id + 1 }
        $set.list = @{ id = $id; budget = [Math]::Max(0, [long]$in.budget); items = $items; targets = $targets }
        $set.house, $set.basket = [int]$in.house, 'own'
        Save-Choices
        $Shared.kick = 'changed'
        return New-JsonAnswer 200 (Get-Status) $cors
      }
    }
    New-JsonAnswer 404 @{ error = 'nothing here' } $cors
  }

  $listener = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback, $Shared.port)
  try { $listener.Start() } catch {
    $Shared.bridge = $_.Exception.Message
    Say "The website can't reach this program: another one uses port $($Shared.port). The prices still come in."
    return
  }
  $buffer = New-Object byte[] 65536
  $open = New-Object Collections.ArrayList
  while (-not $Shared.quit) {
    if (-not $open.Count) { [void]$listener.Server.Poll(500000, 'SelectRead') }  # asleep until a page asks (or half a second)
    while ($listener.Pending()) {
      [void]$open.Add(@{ client = $listener.AcceptTcpClient(); got = (New-Object IO.MemoryStream); since = [DateTime]::UtcNow })
    }
    foreach ($o in @($open)) {
      $done = $false
      try {
        $stream = $o.client.GetStream()
        while ($stream.DataAvailable) {
          $n = $stream.Read($buffer, 0, $buffer.Length)
          if ($n -le 0) { break }
          $o.got.Write($buffer, 0, $n)
        }
        $request = if ($o.got.Length) { Read-Request $o.got.ToArray() }
        if ($request) {
          $done = $true
          $answer = try { Get-Answer $request } catch {  # what it sent makes no sense: say so, to that website only
            New-JsonAnswer 400 @{ error = $_.Exception.Message } $(if ($request.head['origin'] -eq $Shared.site) {
                "Access-Control-Allow-Origin: $($Shared.site)`r`nVary: Origin`r`n" } else { '' })
          }
          $stream.WriteTimeout = 5000
          $stream.Write($answer, 0, $answer.Length)
        } elseif ($o.got.Length -gt 2MB -or ([DateTime]::UtcNow - $o.since).TotalSeconds -gt 20) { $done = $true }
      } catch { $done = $true }
      if ($done) {
        try { $o.client.Close() } catch { }
        $open.Remove($o)
      }
    }
    if ($open.Count) { Start-Sleep -Milliseconds 20 }
  }
  $listener.Stop()
}

. $Lib

# One of these at a time. Started twice, the first one shows its window. But when that's an older version, it goes, and
# this one takes its place: a newer download only has to be started.
$mutex = New-Object Threading.Mutex ($false, "Local\ItemdexSync-$Port")
function Wait-Turn([int]$Ms) { try { $mutex.WaitOne($Ms) } catch [Threading.AbandonedMutexException] { $true } }

function Ask-First([string]$Path, [hashtable]$Head) {  # what the one that runs already says; nothing, when it doesn't
  try {
    $ask = [Net.WebRequest]::Create("http://127.0.0.1:$Port$Path")
    foreach ($name in $Head.Keys) { $ask.Headers[$name] = $Head[$name] }
    $ask.Timeout = 3000
    $answer = $ask.GetResponse()
    try { (New-Object IO.StreamReader $answer.GetResponseStream()).ReadToEnd() | ConvertFrom-Json } finally { $answer.Close() }
  } catch { }
}

if (-not $Once -and -not $Check -and -not (Wait-Turn $(if ($Next) { 60000 } else { 0 }))) {
  $mine = $false
  $first = Ask-First '/status' @{ Origin = $Shared.site }
  if ($first -and $first.app -eq 'Itemdex Sync' -and (Test-Newer $Version $first.version)) {
    [void](Ask-First '/quit' @{ 'X-Itemdex-Sync' = 'quit' })
    $mine = Wait-Turn 8000
    if (-not $mine) {  # 1.1 and older can't be asked: it's the program that answered on this port
      $at = Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
      $old = if ($at) { Get-Process -Id $at.OwningProcess -ErrorAction SilentlyContinue }
      if ($old -and $old.ProcessName -eq 'powershell') { $old | Stop-Process -Force }
      $mine = Wait-Turn 8000
    }
  }
  if (-not $mine) {
    if (-not $Next) { [void](Ask-First '/show' @{ 'X-Itemdex-Sync' = 'show' }) }
    exit
  }
}

$Shared.set = Read-Choices
if ($Game) { $Shared.set.game = [string](Resolve-Game $Game) }
if (-not $Shared.set.game -or -not (Test-Path -LiteralPath $Shared.set.game)) { $Shared.set.game = Find-Game }

if ($Once) {
  $ok = $true
  try { Invoke-Round $true } catch { Say "It didn't work: $($_.Exception.Message)."; $ok = $false }
  if ($Shared.set.game) { Save-Choices }
  $Shared.log
  switch ($Shared.state) {
    'game' { "The game's folder wasn't found: say where it is with -Game." ; $ok = $false }
    'house' { 'Pick your side first: open Itemdex Sync without -Once.' ; $ok = $false }
    'empty' { 'The website has no snapshot of that auction house yet.' ; $ok = $false }
  }
  exit $(if ($ok) { 0 } else { 1 })
}

# The window -------------------------------------------------------------------------------------
# Drawn like one of the game's own: what to do now on top, a check for everything that's in place, a bar to the next
# prices, and your gold. $Look is how it looks, Show-State what it says. Point at anything: it says what it is.
Add-Type -AssemblyName PresentationFramework, System.Windows.Forms, System.Drawing
[Windows.Media.RenderOptions]::ProcessRenderMode = 'SoftwareOnly'  # the graphics card is the game's
[Windows.Forms.Application]::EnableVisualStyles()

$Look = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    Title="Itemdex Sync" Width="500" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
    ResizeMode="CanMinimize" UseLayoutRounding="True" FontFamily="Segoe UI" FontSize="13.5" Foreground="#EADFC8">
  <Window.Resources>
    <FontFamily x:Key="Title">Palatino Linotype, Book Antiqua, Georgia</FontFamily>
    <SolidColorBrush x:Key="Yellow" Color="#FFD100"/>
    <SolidColorBrush x:Key="Dim" Color="#A89A7E"/>
    <SolidColorBrush x:Key="Ink" Color="#3B2413"/>
    <LinearGradientBrush x:Key="Rim" StartPoint="0,0" EndPoint="1,1">
      <GradientStop Offset="0" Color="#F4DE9E"/><GradientStop Offset="0.22" Color="#A67C35"/><GradientStop Offset="0.5" Color="#E6C375"/>
      <GradientStop Offset="0.78" Color="#7C5A23"/><GradientStop Offset="1" Color="#CFA455"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="Stone" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Offset="0" Color="#2D2620"/><GradientStop Offset="0.55" Color="#1F1A16"/><GradientStop Offset="1" Color="#15120F"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="Paper" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Offset="0" Color="#F1E2BB"/><GradientStop Offset="0.6" Color="#E6D0A0"/><GradientStop Offset="1" Color="#D6B980"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="Red" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Offset="0" Color="#A3261A"/><GradientStop Offset="0.48" Color="#7B130C"/><GradientStop Offset="0.52" Color="#660D08"/>
      <GradientStop Offset="1" Color="#410604"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="RedLit" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Offset="0" Color="#C93A28"/><GradientStop Offset="0.48" Color="#9A1C12"/><GradientStop Offset="0.52" Color="#83140C"/>
      <GradientStop Offset="1" Color="#560A06"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="Xp" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Offset="0" Color="#C98BF0"/><GradientStop Offset="0.45" Color="#8A35C4"/><GradientStop Offset="0.55" Color="#7426AC"/>
      <GradientStop Offset="1" Color="#4A1370"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="Side_alliance" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Offset="0" Color="#3D72D0"/><GradientStop Offset="1" Color="#12296B"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="Side_horde" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Offset="0" Color="#C5331F"/><GradientStop Offset="1" Color="#5A0A06"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="Side_other" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Offset="0" Color="#4E8A6A"/><GradientStop Offset="1" Color="#173D2C"/>
    </LinearGradientBrush>
    <RadialGradientBrush x:Key="CoinGold" GradientOrigin="0.35,0.3" Center="0.45,0.4" RadiusX="0.65" RadiusY="0.65">
      <GradientStop Offset="0" Color="#FFF3B8"/><GradientStop Offset="0.45" Color="#F0C552"/><GradientStop Offset="1" Color="#9A6B12"/>
    </RadialGradientBrush>
    <RadialGradientBrush x:Key="CoinSilver" GradientOrigin="0.35,0.3" Center="0.45,0.4" RadiusX="0.65" RadiusY="0.65">
      <GradientStop Offset="0" Color="#FFFFFF"/><GradientStop Offset="0.45" Color="#C3C9D0"/><GradientStop Offset="1" Color="#666E78"/>
    </RadialGradientBrush>
    <RadialGradientBrush x:Key="CoinCopper" GradientOrigin="0.35,0.3" Center="0.45,0.4" RadiusX="0.65" RadiusY="0.65">
      <GradientStop Offset="0" Color="#FFD9B8"/><GradientStop Offset="0.45" Color="#CB7C48"/><GradientStop Offset="1" Color="#6E3514"/>
    </RadialGradientBrush>

    <Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate>
      <Rectangle Margin="-2" RadiusX="6" RadiusY="6" Stroke="#FFD100" StrokeThickness="1.5" StrokeDashArray="2 2"/>
    </ControlTemplate></Setter.Value></Setter></Style>

    <Style x:Key="Tip" TargetType="ToolTip">
      <Setter Property="Foreground" Value="#F2EBDD"/><Setter Property="FontSize" Value="13"/><Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="HasDropShadow" Value="False"/><Setter Property="Placement" Value="Mouse"/>
      <Setter Property="VerticalOffset" Value="6"/><Setter Property="HorizontalOffset" Value="10"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToolTip">
        <Border CornerRadius="5" Background="#F20B0D1A" BorderBrush="#8D8F9C" BorderThickness="1.5" Padding="11,8,11,9"><ContentPresenter/></Border>
      </ControlTemplate></Setter.Value></Setter>
    </Style>

    <Style x:Key="RedButton" TargetType="Button">
      <Setter Property="FontFamily" Value="{StaticResource Title}"/><Setter Property="FontSize" Value="17"/><Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Foreground" Value="{StaticResource Yellow}"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Padding" Value="16,7,16,8"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border CornerRadius="6" Background="{StaticResource Rim}" Padding="1.5">
          <Border CornerRadius="5" Background="#160302" Padding="1.5">
            <Border x:Name="Face" CornerRadius="4" Background="{StaticResource Red}" BorderBrush="#40FFB08A" BorderThickness="0,1,0,0">
              <ContentPresenter x:Name="Word" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
            </Border>
          </Border>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Face" Property="Background" Value="{StaticResource RedLit}"/>
            <Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="Face" Property="Background" Value="#4B0805"/>
            <Setter TargetName="Word" Property="RenderTransform"><Setter.Value><TranslateTransform X="1" Y="1.5"/></Setter.Value></Setter></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Face" Property="Background" Value="#3A3530"/>
            <Setter Property="Foreground" Value="#8E8674"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="SmallRed" TargetType="Button" BasedOn="{StaticResource RedButton}">
      <Setter Property="FontSize" Value="14"/><Setter Property="Padding" Value="12,4,12,5"/>
    </Style>

    <Style x:Key="Corner" TargetType="Button">
      <Setter Property="Width" Value="24"/><Setter Property="Height" Value="24"/><Setter Property="Margin" Value="4,0,0,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border CornerRadius="5" Background="{StaticResource Rim}" Padding="1.5">
          <Border x:Name="Face" CornerRadius="4" Background="{StaticResource Red}">
            <Path Data="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" Stroke="#FFD100" StrokeThickness="2.4" StrokeStartLineCap="Round"
              StrokeEndLineCap="Round" Width="11" Height="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
        </Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Face" Property="Background" Value="{StaticResource RedLit}"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>

    <Style x:Key="Tab" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#C9A94B"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FontFamily" Value="{StaticResource Title}"/>
      <Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="Margin" Value="0,0,3,0"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border CornerRadius="0,0,7,7" Background="{StaticResource Rim}" Padding="1.5,0,1.5,1.5">
          <Border x:Name="Face" CornerRadius="0,0,6,6" Background="#14100D" Padding="16,5,16,7"><ContentPresenter/></Border>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
          <Trigger Property="IsChecked" Value="True"><Setter TargetName="Face" Property="Background" Value="#3A3028"/><Setter Property="Foreground" Value="#FFD100"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>

    <Style x:Key="Tick" TargetType="CheckBox">
      <Setter Property="Foreground" Value="#EADFC8"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,5,0,5"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border Width="22" Height="22" CornerRadius="4" Background="{StaticResource Rim}" Padding="1.5">
            <Border x:Name="Hole" CornerRadius="3" Background="#0F0C0A">
              <Path x:Name="Mark" Data="M1,7 L5.5,12 L14,0.5" Stroke="#FFD100" StrokeThickness="3" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden"/>
            </Border>
          </Border>
          <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsChecked" Value="True"><Setter TargetName="Mark" Property="Visibility" Value="Visible"/></Trigger>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Hole" Property="Background" Value="#2C241C"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>

    <Style x:Key="Step" TargetType="ContentControl">
      <Setter Property="Focusable" Value="False"/><Setter Property="Foreground" Value="{StaticResource Ink}"/><Setter Property="ToolTipService.ShowOnDisabled" Value="True"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ContentControl">
        <Border x:Name="Row" CornerRadius="4" Background="#00FFFFFF" Padding="6,3,6,4">
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="25"/><ColumnDefinition Width="104"/><ColumnDefinition/></Grid.ColumnDefinitions>
            <Path x:Name="Yes" Data="M1,7 L5.2,11.5 L13.5,0.8" Stroke="#2F7D22" StrokeThickness="3" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"
              HorizontalAlignment="Left" VerticalAlignment="Center"/>
            <Ellipse x:Name="No" Width="11" Height="11" Stroke="#A4814C" StrokeThickness="2" HorizontalAlignment="Left" Margin="2,0,0,0" VerticalAlignment="Center" Visibility="Hidden"/>
            <TextBlock Grid.Column="1" Text="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" Foreground="#7A5B34"/>
            <TextBlock Grid.Column="2" Text="{Binding Content, RelativeSource={RelativeSource TemplatedParent}}" Foreground="{TemplateBinding Foreground}" FontWeight="SemiBold"
              TextTrimming="CharacterEllipsis"/>
          </Grid>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Yes" Property="Visibility" Value="Hidden"/>
            <Setter TargetName="No" Property="Visibility" Value="Visible"/></Trigger>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Row" Property="Background" Value="#30FFFFFF"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>

    <ControlTemplate x:Key="Pennant" TargetType="ContentControl">
      <Grid Width="40" Height="52">
        <Path Stretch="Fill" Fill="{TemplateBinding Background}" Stroke="{StaticResource Rim}" StrokeThickness="2" StrokeLineJoin="Round" Data="M0,0 L40,0 L40,52 L20,42 L0,52 Z"/>
        <TextBlock Text="{TemplateBinding Content}" FontFamily="{StaticResource Title}" FontWeight="Bold" FontSize="25" Foreground="#FFE9A8" HorizontalAlignment="Center" Margin="0,3,0,0"/>
      </Grid>
    </ControlTemplate>
    <Style x:Key="SideButton" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Width" Value="126"/><Setter Property="Margin" Value="4,0,4,0"/><Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="FontFamily" Value="{StaticResource Title}"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="FontSize" Value="14"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="Edge" CornerRadius="6" BorderBrush="#A4814C" BorderThickness="1.5" Background="#38FFFFFF" Padding="6,10,6,8">
          <StackPanel>
            <ContentControl Template="{StaticResource Pennant}" Background="{TemplateBinding Background}" Content="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}"
              Focusable="False" HorizontalAlignment="Center"/>
            <TextBlock Text="{TemplateBinding Content}" HorizontalAlignment="Center" Margin="0,7,0,0"/>
          </StackPanel>
        </Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Edge" Property="Background" Value="#90FFFFFF"/>
          <Setter TargetName="Edge" Property="BorderBrush" Value="#6B3D10"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="SidePick" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Width" Value="126"/><Setter Property="Margin" Value="0,0,8,0"/><Setter Property="Foreground" Value="#B9AA8C"/>
      <Setter Property="GroupName" Value="Houses"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="Edge" CornerRadius="6" BorderBrush="#4D3D26" BorderThickness="1.5" Background="#30000000" Padding="4,7,4,6">
          <StackPanel>
            <ContentControl x:Name="Flag" Template="{StaticResource Pennant}" Background="{TemplateBinding Background}" Content="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}"
              Focusable="False" HorizontalAlignment="Center" Opacity="0.5"/>
            <TextBlock Text="{TemplateBinding Content}" HorizontalAlignment="Center" Margin="0,5,0,0" FontSize="12.5"/>
          </StackPanel>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Edge" Property="BorderBrush" Value="#A67C35"/><Setter TargetName="Flag" Property="Opacity" Value="0.85"/></Trigger>
          <Trigger Property="IsChecked" Value="True"><Setter TargetName="Edge" Property="BorderBrush" Value="#FFD100"/><Setter TargetName="Edge" Property="Background" Value="#28FFD100"/>
            <Setter TargetName="Flag" Property="Opacity" Value="1"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="11"/><Setter Property="MinWidth" Value="11"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
        <Border Background="#50000000" CornerRadius="5">
          <Track x:Name="PART_Track" IsDirectionReversed="True"><Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb">
            <Border CornerRadius="4" Margin="1.5" Background="#A67C35"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track>
        </Border>
      </ControlTemplate></Setter.Value></Setter>
    </Style>

    <Style x:Key="Heading" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="{StaticResource Title}"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="FontSize" Value="16"/>
      <Setter Property="Foreground" Value="{StaticResource Yellow}"/>
    </Style>
  </Window.Resources>

  <Grid Margin="22,24,22,16">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <Border CornerRadius="10" Background="#000000"><Border.Effect><DropShadowEffect BlurRadius="20" ShadowDepth="3" Opacity="0.75"/></Border.Effect></Border>
    <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="24,-2,0,0">
      <RadioButton x:Name="TabHome" Style="{StaticResource Tab}" GroupName="Tabs" Content="Home" IsChecked="True"/>
      <RadioButton x:Name="TabOptions" Style="{StaticResource Tab}" GroupName="Tabs" Content="Options"/>
      <RadioButton x:Name="TabDiary" Style="{StaticResource Tab}" GroupName="Tabs" Content="Diary"/>
    </StackPanel>
    <Border x:Name="Frame" CornerRadius="10" Background="{StaticResource Rim}" Padding="2.5">
      <Border CornerRadius="8" Background="{StaticResource Stone}">
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="42"/><RowDefinition Height="486"/></Grid.RowDefinitions>
          <Rectangle x:Name="Grain" Grid.RowSpan="2" RadiusX="8" RadiusY="8" IsHitTestVisible="False"/>

          <Border x:Name="Bar" CornerRadius="8,8,0,0" BorderBrush="#8C6A2B" BorderThickness="0,0,0,1.5">
            <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Offset="0" Color="#4A3B28"/><GradientStop Offset="1" Color="#241C13"/></LinearGradientBrush></Border.Background>
            <Grid>
              <TextBlock Text="Itemdex Sync" FontFamily="{StaticResource Title}" FontWeight="Bold" FontSize="18" Foreground="#000000" Opacity="0.8" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="2,2,0,0"/>
              <TextBlock Text="Itemdex Sync" FontFamily="{StaticResource Title}" FontWeight="Bold" FontSize="18" Foreground="{StaticResource Yellow}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,9,0">
                <Button x:Name="Down" Style="{StaticResource Corner}" Tag="M0,9 L11,9"/>
                <Button x:Name="Close" Style="{StaticResource Corner}" Tag="M1,1 L10,10 M10,1 L1,10"/>
              </StackPanel>
            </Grid>
          </Border>

          <Grid x:Name="Home" Grid.Row="1" Margin="18,16,18,14">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
            <Border CornerRadius="6" Background="#2A1B0C" Padding="1.5">
              <Grid>
                <Border CornerRadius="5" Background="{StaticResource Paper}"/>
                <Rectangle x:Name="PaperGrain" RadiusX="5" RadiusY="5"/>
                <Rectangle RadiusX="5" RadiusY="5"><Rectangle.Fill><RadialGradientBrush RadiusX="0.75" RadiusY="0.85"><GradientStop Offset="0.55" Color="#00704010"/><GradientStop Offset="1" Color="#58704010"/></RadialGradientBrush></Rectangle.Fill></Rectangle>
                <StackPanel Margin="14,14,14,12">
                  <Grid x:Name="Plaque" Background="Transparent" MinHeight="70">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition/></Grid.ColumnDefinitions>
                    <Canvas x:Name="MarkGo" Width="30" Height="58" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden">
                      <Path Data="M5,4 Q15,-3 25,4 L20.5,36 Q15,40 9.5,36 Z" Stroke="#4A2C00" StrokeThickness="2.5" StrokeLineJoin="Round">
                        <Path.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Offset="0" Color="#FFF6B0"/><GradientStop Offset="0.45" Color="#FFCB1F"/><GradientStop Offset="1" Color="#D98500"/></LinearGradientBrush></Path.Fill></Path>
                      <Ellipse Canvas.Left="8" Canvas.Top="42" Width="14" Height="14" Stroke="#4A2C00" StrokeThickness="2.5">
                        <Ellipse.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Offset="0" Color="#FFF6B0"/><GradientStop Offset="0.5" Color="#FFCB1F"/><GradientStop Offset="1" Color="#D98500"/></LinearGradientBrush></Ellipse.Fill></Ellipse>
                    </Canvas>
                    <Canvas x:Name="MarkOk" Width="46" Height="40" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden">
                      <Path Data="M7,22 L18,33 L39,7" Stroke="#143A0C" StrokeThickness="13" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
                      <Path Data="M7,22 L18,33 L39,7" StrokeThickness="8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round">
                        <Path.Stroke><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Offset="0" Color="#9BEB6A"/><GradientStop Offset="1" Color="#2F9420"/></LinearGradientBrush></Path.Stroke></Path>
                    </Canvas>
                    <Canvas x:Name="MarkWait" Width="34" Height="46" HorizontalAlignment="Center" VerticalAlignment="Center">
                      <Path Data="M5,5 L29,5 Q29,16 19,23 Q29,30 29,41 L5,41 Q5,30 15,23 Q5,16 5,5 Z" Fill="#90FFFFFF" Stroke="#6B4A1E" StrokeThickness="2"/>
                      <Path Data="M9.5,12 L24.5,12 Q22,18 17,21.5 Q12,18 9.5,12 Z M8,39 Q10,32 17,29 Q24,32 26,39 Z" Fill="#D9A02B"/>
                      <Path Data="M2,4 L32,4 M2,42 L32,42" Stroke="#6B4A1E" StrokeThickness="4.5" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                    </Canvas>
                    <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="8,0,0,0">
                      <TextBlock x:Name="Head" FontFamily="{StaticResource Title}" FontWeight="Bold" FontSize="22" Foreground="#5A1A0A" TextWrapping="Wrap" Text="One moment..."/>
                      <TextBlock x:Name="Words" Foreground="{StaticResource Ink}" FontSize="14" LineHeight="19.5" TextWrapping="Wrap" Margin="0,2,0,0"/>
                    </StackPanel>
                  </Grid>
                  <Rectangle Height="1.5" Margin="0,11,0,7"><Rectangle.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Offset="0" Color="#008C6A2B"/><GradientStop Offset="0.5" Color="#A08C5A1E"/><GradientStop Offset="1" Color="#008C6A2B"/></LinearGradientBrush></Rectangle.Fill></Rectangle>
                  <Grid MinHeight="112">
                    <StackPanel x:Name="Steps" VerticalAlignment="Center">
                      <ContentControl x:Name="StepGame" Style="{StaticResource Step}" Tag="Game" IsEnabled="False"/>
                      <ContentControl x:Name="StepAddon" Style="{StaticResource Step}" Tag="Addon" IsEnabled="False"/>
                      <ContentControl x:Name="StepHouse" Style="{StaticResource Step}" Tag="Auction house" IsEnabled="False"/>
                      <ContentControl x:Name="StepPrices" Style="{StaticResource Step}" Tag="Prices" IsEnabled="False"/>
                      <ContentControl x:Name="StepCorner" Style="{StaticResource Step}" Tag="Corner" IsEnabled="False" Visibility="Collapsed"/>
                    </StackPanel>
                    <StackPanel x:Name="Sides" Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
                    <Button x:Name="Find" Style="{StaticResource RedButton}" Content="Show me the folder" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
                  </Grid>
                </StackPanel>
              </Grid>
            </Border>

            <Grid x:Name="Xp" Grid.Row="1" Margin="0,16,0,0" Background="Transparent">
              <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <Border CornerRadius="5" Background="{StaticResource Rim}" Padding="1.5" Height="26">
                <Border x:Name="Track" CornerRadius="4" Background="#0C0811" ClipToBounds="True">
                  <Grid>
                    <Border x:Name="Fill" CornerRadius="3" HorizontalAlignment="Left" Width="0" Background="{StaticResource Xp}"/>
                    <Rectangle><Rectangle.Fill><DrawingBrush TileMode="Tile" Viewport="0,0,0.05,1" ViewportUnits="RelativeToBoundingBox" Viewbox="0,0,20,20" ViewboxUnits="Absolute" Stretch="Fill">
                      <DrawingBrush.Drawing><GeometryDrawing Brush="#70000000" Geometry="M19,0 L20,0 L20,20 L19,20 Z"/></DrawingBrush.Drawing></DrawingBrush></Rectangle.Fill></Rectangle>
                    <TextBlock x:Name="NextShade" Foreground="#000000" FontWeight="SemiBold" FontSize="12.5" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="1.5,1.5,0,0"/>
                    <TextBlock x:Name="NextWords" Foreground="#FFFFFF" FontWeight="SemiBold" FontSize="12.5" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Grid>
                </Border>
              </Border>
              <Button x:Name="Now" Grid.Column="1" Style="{StaticResource Corner}" Width="26" Height="26" Margin="7,0,0,0" Tag="M9.5,3 A4.6,4.6 0 1 0 10,7 M10,0 L10,3.6 L6.4,3.6"/>
            </Grid>

            <Grid x:Name="Purse" Grid.Row="2" Margin="2,13,2,0" MinHeight="46" Background="Transparent">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition/></Grid.ColumnDefinitions>
              <TextBlock x:Name="PurseName" Text="Your gold" Style="{StaticResource Heading}" VerticalAlignment="Center"/>
              <StackPanel Grid.Column="1" HorizontalAlignment="Right" VerticalAlignment="Center">
                <StackPanel x:Name="Coins" Orientation="Horizontal" HorizontalAlignment="Right">
                  <TextBlock x:Name="Gold" FontSize="21" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                  <Ellipse x:Name="GoldCoin" Width="17" Height="17" Margin="5,4,10,0" Fill="{StaticResource CoinGold}" Stroke="#5E4008"/>
                  <TextBlock x:Name="Silver" FontSize="21" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                  <Ellipse x:Name="SilverCoin" Width="17" Height="17" Margin="5,4,10,0" Fill="{StaticResource CoinSilver}" Stroke="#3F454C"/>
                  <TextBlock x:Name="Copper" FontSize="21" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                  <Ellipse x:Name="CopperCoin" Width="17" Height="17" Margin="5,4,0,0" Fill="{StaticResource CoinCopper}" Stroke="#4A2410"/>
                </StackPanel>
                <TextBlock x:Name="GoldWhen" Foreground="{StaticResource Dim}" FontSize="12" HorizontalAlignment="Right"/>
              </StackPanel>
            </Grid>

            <Grid Grid.Row="3" Margin="0,14,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="8"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="8"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <Button x:Name="Bags" Style="{StaticResource RedButton}" Content="My bags"/>
              <Button x:Name="Rich" Grid.Column="2" Style="{StaticResource RedButton}" Content="Who's rich?"/>
              <Button x:Name="How" Grid.Column="4" Style="{StaticResource RedButton}" Content="How to play"/>
            </Grid>

            <Grid x:Name="Offer" Grid.Row="4" Margin="2,10,0,0" VerticalAlignment="Center" Visibility="Collapsed">
              <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <TextBlock Text="Who's getting rich? Show your friends how you're doing." TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,10,0"/>
              <Button x:Name="OfferYes" Grid.Column="1" Style="{StaticResource SmallRed}" Content="Join in" VerticalAlignment="Center"/>
              <Button x:Name="OfferNo" Grid.Column="2" Style="{StaticResource Corner}" Tag="M1,1 L10,10 M10,1 L1,10" Margin="8,0,0,0" VerticalAlignment="Center"/>
            </Grid>
            <TextBlock x:Name="Hint" Grid.Row="4" Foreground="{StaticResource Dim}" FontSize="12.5" TextWrapping="Wrap" TextAlignment="Center" VerticalAlignment="Center" Margin="6,8,6,0" Cursor="Hand"/>
          </Grid>

          <StackPanel x:Name="Options" Grid.Row="1" Margin="22,18,22,10" Visibility="Collapsed">
            <TextBlock Style="{StaticResource Heading}" Text="Your auction house"/>
            <StackPanel x:Name="Houses" Orientation="Horizontal" Margin="0,8,0,0"/>
            <TextBlock Style="{StaticResource Heading}" Text="Your game" Margin="0,14,0,0"/>
            <Grid Margin="0,6,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <TextBlock x:Name="Folder" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="0,0,12,0" Background="Transparent"/>
              <Button x:Name="Change" Grid.Column="1" Style="{StaticResource SmallRed}" Content="Change"/>
            </Grid>
            <TextBlock Style="{StaticResource Heading}" Text="This program" Margin="0,14,0,4"/>
            <CheckBox x:Name="Tell" Style="{StaticResource Tick}" Content="Tell me when new prices are in, while I play"/>
            <CheckBox x:Name="Boot" Style="{StaticResource Tick}" Content="Start with Windows"/>
            <CheckBox x:Name="Self" Style="{StaticResource Tick}" Content="Keep itself up to date"/>
            <CheckBox x:Name="Share" Style="{StaticResource Tick}" Content="Show my journey on Who's getting rich?"/>
            <CheckBox x:Name="CornerOn" Style="{StaticResource Tick}" Content="Corner a suffix (an experiment, up to 10g)"/>
            <Grid x:Name="Listed" Margin="0,10,0,0" Visibility="Collapsed">
              <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <TextBlock x:Name="ListName" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,12,0"/>
              <Button x:Name="ListAuto" Grid.Column="1" Style="{StaticResource SmallRed}" Content="Automatic again"/>
            </Grid>
            <TextBlock x:Name="About" Foreground="{StaticResource Dim}" FontSize="12.5" TextWrapping="Wrap" Margin="0,14,0,0"/>
          </StackPanel>

          <Grid x:Name="Journey" Grid.Row="1" Margin="18,16,18,16" Visibility="Collapsed">
            <Border CornerRadius="6" Background="#2A1B0C" Padding="1.5">
              <Grid>
                <Border CornerRadius="5" Background="{StaticResource Paper}"/>
                <Rectangle x:Name="JourneyGrain" RadiusX="5" RadiusY="5"/>
                <Rectangle RadiusX="5" RadiusY="5"><Rectangle.Fill><RadialGradientBrush RadiusX="0.75" RadiusY="0.85"><GradientStop Offset="0.55" Color="#00704010"/><GradientStop Offset="1" Color="#58704010"/></RadialGradientBrush></Rectangle.Fill></Rectangle>
                <DockPanel Margin="22,16,22,16" TextElement.Foreground="{StaticResource Ink}">
                  <Grid DockPanel.Dock="Bottom" Margin="0,12,0,0">
                    <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="10"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                    <Button x:Name="JoinYes" Style="{StaticResource RedButton}" Content="Show my journey"/>
                    <Button x:Name="JoinNo" Grid.Column="2" Style="{StaticResource RedButton}" Content="Not for me"/>
                  </Grid>
                  <StackPanel>
                    <TextBlock Text="Who's getting rich?" FontFamily="{StaticResource Title}" FontWeight="Bold" FontSize="22" Foreground="#5A1A0A"/>
                    <TextBlock Text="A page on the website where you and your friends see how everyone is doing." FontSize="14" LineHeight="19.5" TextWrapping="Wrap" Margin="0,2,0,0"/>
                    <TextBlock x:Name="JoinLabel" FontWeight="Bold" Margin="0,13,0,4"/>
                    <Border CornerRadius="4" Background="#FFF9EA" BorderBrush="#8C6A2B" BorderThickness="1.5">
                      <TextBox x:Name="JoinName" MaxLength="24" FontSize="16" Padding="7,5" BorderThickness="0" Background="Transparent" Foreground="{StaticResource Ink}" CaretBrush="#3B2413"/>
                    </Border>
                    <TextBlock Text="Everyone who opens the website sees" FontWeight="Bold" Margin="0,13,0,2"/>
                    <TextBlock Text="&#x2022; this name" LineHeight="19.5"/>
                    <TextBlock Text="&#x2022; your characters: name, class, level and side" LineHeight="19.5"/>
                    <TextBlock Text="&#x2022; how much gold they have and what their things are worth, over time" LineHeight="19.5" TextWrapping="Wrap"/>
                    <TextBlock Text="Nobody sees" FontWeight="Bold" Margin="0,10,0,2"/>
                    <TextBlock Text="&#x2022; your realm, your account, or what's in your bags" LineHeight="19.5"/>
                    <TextBlock Text="Leave any time, under Options: that deletes it from the website." TextWrapping="Wrap" Margin="0,11,0,0"/>
                  </StackPanel>
                </DockPanel>
              </Grid>
            </Border>
          </Grid>

          <Grid x:Name="Diary" Grid.Row="1" Margin="18,16,18,16" Visibility="Collapsed">
            <Border CornerRadius="6" Background="#70000000" BorderBrush="#4D3D26" BorderThickness="1.5" Padding="2">
              <TextBox x:Name="Lines" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" Background="Transparent" Foreground="#E7D9B8" BorderThickness="0"
                Padding="8,6" FontSize="12.5" CaretBrush="#E7D9B8" SelectionBrush="#8A35C4"/>
            </Border>
          </Grid>
        </Grid>
      </Border>
    </Border>

    <Grid x:Name="Coin" Width="66" Height="66" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="-14,-16,0,0">
      <Ellipse Fill="#000000" Margin="1"/>
      <Ellipse Fill="{StaticResource Rim}" Margin="1.5"/>
      <Ellipse Fill="#1A120A" Margin="5.5"/>
      <Ellipse Fill="{StaticResource CoinGold}" Margin="8" Stroke="#5E4008" StrokeThickness="1"/>
      <Ellipse Margin="13" Stroke="#A87B12" StrokeThickness="1.5"/>
      <TextBlock Text="i" FontFamily="{StaticResource Title}" FontWeight="Bold" FontSize="33" Foreground="#7A5208" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,-1,0,5"/>
      <Ellipse Width="13" Height="9" Fill="#90FFFFFF" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="17,15,0,0"><Ellipse.RenderTransform><RotateTransform Angle="-35"/></Ellipse.RenderTransform></Ellipse>
    </Grid>
  </Grid>
</Window>
'@
$window = [Windows.Markup.XamlReader]::Parse($Look)
$w = @{}  # its named parts
foreach ($m in [regex]::Matches($Look, ' x:Name="(\w+)"')) {
  $part = $window.FindName($m.Groups[1].Value)
  if ($part) { $w[$m.Groups[1].Value] = $part }
}
$ui = @{ houses = ''; options = ''; logged = -1; hinted = $false; hint = -1; wrong = ''; joined = $false; turns = -1; marks = @($w.MarkGo, $w.MarkOk, $w.MarkWait) }

# A little grain, so that stone looks like stone and paper like paper
function New-Grain([int]$Most) {
  $size = 128
  $random = New-Object Random 7
  $dots = New-Object byte[] ($size * $size * 4)
  for ($i = 0; $i -lt $dots.Length; $i += 4) {
    $light = if ($random.Next(2)) { 255 } else { 0 }
    $dots[$i], $dots[$i + 1], $dots[$i + 2], $dots[$i + 3] = $light, $light, $light, $random.Next($Most)
  }
  $tile = New-Object Windows.Media.ImageBrush ([Windows.Media.Imaging.BitmapSource]::Create($size, $size, 96, 96, [Windows.Media.PixelFormats]::Bgra32, $null, $dots, $size * 4))
  $tile.TileMode, $tile.ViewportUnits, $tile.Viewport = 'Tile', 'Absolute', (New-Object Windows.Rect 0, 0, $size, $size)
  $tile
}
$w.Grain.Fill = New-Grain 11
$w.PaperGrain.Fill = $w.JourneyGrain.Fill = New-Grain 17

# The coin by the clock
$bitmap = New-Object Drawing.Bitmap 32, 32
$draw = [Drawing.Graphics]::FromImage($bitmap)
$draw.SmoothingMode = 'AntiAlias'
$draw.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(168, 123, 18))), 1, 1, 30, 30)
$draw.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(240, 197, 82))), 3, 3, 26, 26)
$draw.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, 233, 166))), 8, 6, 9, 9)
$draw.Dispose()
$handle = $bitmap.GetHicon()
$coin = [Drawing.Icon]::FromHandle($handle)
$window.Icon = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($handle, [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())

function Set-Text($Part, [string]$Text) { if ($Part.Text -cne $Text) { $Part.Text = $Text } }
function Set-Seen($Part, [bool]$On) {
  $to = if ($On) { 'Visible' } else { 'Collapsed' }
  if ("$($Part.Visibility)" -ne $to) { $Part.Visibility = $to }
}

# What a part is, when you point at it: a title and a few words, in a box like the game's
function Set-Tip($Part, [string]$Title, [string]$Text) {
  if (-not $Part.ToolTip) {
    $box = New-Object Windows.Controls.StackPanel
    $box.MaxWidth = 300
    $first, $rest = (New-Object Windows.Controls.TextBlock), (New-Object Windows.Controls.TextBlock)
    $first.Foreground, $first.FontWeight, $first.TextWrapping = $window.FindResource('Yellow'), 'SemiBold', 'Wrap'
    $rest.TextWrapping, $rest.Margin = 'Wrap', '0,3,0,0'
    [void]$box.Children.Add($first)
    [void]$box.Children.Add($rest)
    $tip = New-Object Windows.Controls.ToolTip
    $tip.Style, $tip.Content = $window.FindResource('Tip'), $box
    $Part.ToolTip = $tip
    [Windows.Controls.ToolTipService]::SetInitialShowDelay($Part, 250)
    [Windows.Controls.ToolTipService]::SetShowDuration($Part, 60000)
  }
  $lines = $Part.ToolTip.Content.Children
  Set-Text $lines[0] $Title
  Set-Text $lines[1] $Text
}

Set-Tip $w.Coin 'Itemdex Sync' 'Keeps Itemdex in your game fresh. It only moves files: it never touches the game itself.'
Set-Tip $w.Close 'Close' 'Only this window. The program goes on, as a gold coin by the clock: double-click it to come back, right-click it to quit.'
Set-Tip $w.Down 'Minimize' 'Puts this window on the taskbar.'
Set-Tip $w.Xp 'The next prices' 'The auction house can be looked at once an hour. When the bar is full, the newest prices go in your game by themselves.'
Set-Tip $w.Now 'Look right now' 'Checks for new prices and puts them in your game again. It does that by itself, too: you never have to.'
Set-Tip $w.Bags 'My bags' "Opens the website: what you're worth and how fast that grows, what sold, and what's been sitting for days."
Set-Tip $w.Rich "Who's getting rich?" 'Opens the website: everyone who joined in, what they are worth, and how fast it grows.'
Set-Tip $w.How 'How to play' 'Opens the website: what to do in the game, step by step. It takes a minute to read.'
Set-Tip $w.OfferYes 'Join in' 'Shows you first what others will see. Nothing is sent before you say so.'
Set-Tip $w.OfferNo 'Not for me' "It won't ask again. You find it under Options if you change your mind."
Set-Tip $w.JoinYes 'Show my journey' 'Puts your journey on the website now, and adds to it each time the game saves.'
Set-Tip $w.JoinNo 'Not for me' "Nothing is sent. You find it under Options if you change your mind."
Set-Tip $w.Hint 'Good to know' 'Click for the next one.'
Set-Tip $w.Sides 'Your side' 'The side of the character you play. You can change it under Options.'
Set-Tip $w.Find 'Your game folder' 'It is called World of Warcraft. Pick that one, or the _forever_ folder in it.'
Set-Tip $w.TabHome 'Home' "How things are, and what's next."
Set-Tip $w.TabOptions 'Options' "A few switches. You don't need them: it works as it is."
Set-Tip $w.TabDiary 'Diary' 'What it did, the newest on top.'
Set-Tip $w.Change 'Another folder' "Only when it found the wrong one: pick your World of Warcraft folder."
Set-Tip $w.Tell 'New prices' 'A small message by the clock, once an hour at most, and only while the game is on.'
Set-Tip $w.Boot 'Start with Windows' "It starts with your PC, as a coin by the clock. Then you never have to think of it."
Set-Tip $w.Self 'Keep itself up to date' "When the website has a newer version of this program, it gets it, checks that it works, and goes on with that one. The addon in your game is always kept up to date."
Set-Tip $w.Share "Who's getting rich?" 'On: everyone who opens the website sees the name you picked, your characters, and how their gold and things grow. Off: that is deleted from the website.'
Set-Tip $w.CornerOn 'Corner a suffix' "An experiment with 10g of its own. It picks one suffix, you buy every cheap green of it and put them all up for double: on a tab of its own in the game, one click each. It tells you when cheaper ones come in. Your buy list and your prices stay as they are."
Set-Tip $w.ListAuto 'Automatic again' 'Back to the list made anew every hour: things that sell fast, a little of each.'

$Hints = @(
  "Click any line on the Sell tab to start there. Then just press on: the page stays with you.",
  "An X waits for a better price. Half of them can go up again within a day.",
  "Empty your mailbox before you sell: your gold is in it, and what came back.",
  "Nobody else sells one? Then it's scarce: a green goes up for about double, or half more over level 40.",
  "Give the big button a key: Options, Keybindings, AddOns, Itemdex.",
  "Another price? Under the Sell list: 1c under the lowest, the average, 10% more, or type your own.",
  "Back from the mailbox? What you took out is on top of the Sell list, marked new.",
  "Where is it in your bags? Point at its line on the Sell tab, and it lights up.",
  "Click a thing in your bags with the Sell tab open, and the list goes to its line.",
  "Tidy sorts your bags: what's ready to sell first, or by suffix and then type.",
  "No room for your mail? Open your bank: one click there puts away what you're not selling now.",
  "The green number on the Bank tab: so many things in your bank would sell now. Go and get them.",
  "Something you never want to sell? Right-click its line, and Itemdex leaves it alone.",
  "Undercut? The Auctions tab shows it in red. Leave it up: 4 in 10 of those still sell.",
  "Sold a day: click that column's name on the Sell tab, and what sells fastest is on top.",
  "Lost track of what you have? The Unsold tab shows it all, the oldest first.",
  "Going past a vendor? Open them: Itemdex says in chat what to sell there.",
  "Potions, elixirs, flasks and food bring more in the evening. The rest sells at any time.",
  "Twice a day is enough: auctions stay up for 24 hours.",
  "One press sells one thing. The game allows no more, so never let anything press for you."
)

function Show-Page([string]$Page) {
  foreach ($p in 'Home', 'Options', 'Diary', 'Journey') { Set-Seen $w[$p] ($p -eq $Page) }
}

# Joining in on Who's getting rich?: a page of its own, that says what others see before anything is sent
function Show-Join {
  $w.JoinName.Text = if ($Shared.set.shareName) { $Shared.set.shareName } elseif ($Shared.worth) { $Shared.worth.name } else { '' }
  Set-JoinLabel
  foreach ($tab in $w.TabHome, $w.TabOptions, $w.TabDiary) { $tab.IsChecked = $false }
  Show-Page 'Journey'
}
function Set-JoinLabel([bool]$Wrong) {
  $w.JoinLabel.Text = if ($Wrong) { 'Use letters and digits, so that others can read it' } else { 'The name others see' }
  $w.JoinLabel.Foreground = if ($Wrong) { New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromRgb(163, 20, 8)) } else { $window.FindResource('Ink') }
}

function Show-Window([bool]$Front = $true) {
  $window.ShowActivated = $Front
  $window.Show()
  if ($window.WindowState -eq 'Minimized') { $window.WindowState = 'Normal' }
  if ($Front) { [void]$window.Activate() }
}

function Hide-Window {
  $set = $Shared.set
  if ($window.IsVisible -and $window.WindowState -eq 'Normal' -and ($set.left -ne $window.Left -or $set.top -ne $window.Top)) {
    $set.left, $set.top = $window.Left, $window.Top  # it comes back where you left it
    Save-Choices
  }
  $window.Hide()
}

# "Start with Windows" is a shortcut in your Startup folder.
$shortcut = Join-Path ([Environment]::GetFolderPath('Startup')) 'Itemdex Sync.lnk'
function Set-Startup([bool]$On) {
  if (-not $On) {
    if (Test-Path -LiteralPath $shortcut) { Remove-Item -LiteralPath $shortcut }
    return
  }
  $link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
  $link.TargetPath = $Shell
  $link.Arguments = "$Start -Tray"
  $link.WorkingDirectory = $Here
  $link.WindowStyle = 7
  $link.Description = 'Keeps the Itemdex addon up to date'
  $link.Save()
}

# The auction houses, as banners: to pick yours the first time, and under Options
function Set-Houses {
  $w.Sides.Children.Clear()
  $w.Houses.Children.Clear()
  foreach ($h in @($Shared.info.houses)) {
    $colors = $window.TryFindResource("Side_$($h.faction)")
    if (-not $colors) { $colors = $window.FindResource('Side_other') }
    $short = ("$($h.name)" -split [char]0xB7)[-1].Trim()  # "PvP . Alliance": the side says it
    foreach ($kind in 'Button', 'RadioButton') {
      $part = New-Object "Windows.Controls.$kind"
      $part.Style = $window.FindResource($(if ($kind -eq 'Button') { 'SideButton' } else { 'SidePick' }))
      $part.Background, $part.Content, $part.Tag, $part.Uid = $colors, $short, $short.Substring(0, 1), "$($h.id)"
      $part.Add_Click({ Set-House ([int]$this.Uid) })
      $why = if ($h.faction -eq 'blackwater') { 'The neutral one, in Booty Bay, Gadgetzan and Everlook. Pick it only while you sell there: it takes a bigger cut.' }
        else { "$($h.name). Pick the side your character is on: Alliance and Horde never share an auction house." }
      Set-Tip $part $short $why
      if ($kind -eq 'Button') { if ($h.faction -ne 'blackwater') { [void]$w.Sides.Children.Add($part) } }
      else { [void]$w.Houses.Children.Add($part) }
    }
  }
}

function Set-House([int]$Id) {
  if ($Shared.set.house -eq $Id) { return }
  $Shared.set.house = $Id
  Save-Choices
  $Shared.kick = 'changed'
}

function Set-Options {
  $set = $Shared.set
  foreach ($part in $w.Houses.Children) { $part.IsChecked = $part.Uid -eq "$($set.house)" }
  Set-Text $w.Folder $(if ($set.game) { $set.game } else { 'Not found yet' })
  Set-Tip $w.Folder 'Your game folder' $(if ($set.game) { $set.game } else { 'Click Change to show me where it is.' })
  $w.Tell.IsChecked, $w.Self.IsChecked, $w.Boot.IsChecked = [bool]$set.tell, [bool]$set.update, (Test-Path -LiteralPath $shortcut)
  $w.Share.IsChecked, $w.CornerOn.IsChecked = [bool]$set.share, [bool]$set.corner
  $w.Share.Content = "Show my journey on the website$(if ($set.share) { ", as $($set.shareName)" })"
  # another list than the automatic one, picked on the website: that shows, with the way back
  Set-Seen $w.Listed ($set.basket -ne 'auto')
  Set-Seen $w.About ($set.basket -eq 'auto')
  $list = @($Shared.info.baskets | Where-Object { $_.key -eq $set.basket })
  Set-Text $w.ListName $(if (-not $set.basket) { 'It only sells: you turned buying off.' }
    elseif ($set.basket -eq 'own') { "It buys from your own list, sent from the website: $(@($set.list.items).Count) things." }
    elseif ($list.Count) { "It buys from the list you picked on the website: $($list[0].name)." } else { 'It buys from a list you picked on the website.' })
  Set-Text $w.About "Itemdex Sync $Version. It puts files in your game's folder and reads the one the addon saves. It never presses anything for you."
}

function Set-Step($Part, [bool]$Done, [string]$Text, [string]$Tip) {
  if ($Part.IsEnabled -ne $Done) { $Part.IsEnabled = $Done }
  if ("$($Part.Content)" -cne $Text) { $Part.Content = $Text }
  Set-Tip $Part $Part.Tag $Tip
}

function Format-Day($Unix) {  # a time today, or a day and a time
  $at = [DateTimeOffset]::FromUnixTimeSeconds([long]$Unix).LocalDateTime
  if ($at.Date -eq (Get-Date).Date) { $at.ToString('t') } else { "$($at.ToString('m')), $($at.ToString('t'))" }
}

# How things are, in words: called twice a second, it changes only what's different
function Show-State {
  $set, $got, $info, $time = $Shared.set, $Shared.got, $Shared.info, (Get-Unix)
  $house = if ($info) { $info.houses | Where-Object { $_.id -eq $set.house } | Select-Object -First 1 }
  $mark, $head, $words, $ask = 'MarkWait', 'One moment...', 'Getting the newest prices.', ''
  switch ($Shared.state) {
    'game' {
      $mark, $ask, $head = 'MarkGo', 'game', "Where's your game?"
      $words = 'Show me your World of Warcraft folder, once. In the Battle.net app: the gear next to Play, then Show in Explorer.'
    }
    'house' { $mark, $ask, $head, $words = 'MarkGo', 'house', 'Which side are you on?', 'Each side has its own auction house, with its own prices.' }
    'empty' { $head, $words = 'No prices yet', "The website hasn't seen your auction house so far. This asks again by itself." }
    'problem' {
      $head = 'Trying again soon'
      $words = if ($Shared.problem -like "couldn't reach the website*") { "It couldn't reach the website." } else { "It didn't work: $($Shared.problem)." }
      if ($got) { $words += ' The prices you have still work.' }
    }
    'ok' {
      if ($Shared.newcomer) { $mark, $head, $words = 'MarkGo', 'Restart the game once', 'It only finds a new addon when it starts. You never have to do this again.' }
      elseif (-not $Shared.playing) { $mark, $head, $words = 'MarkOk', "You're ready to play", 'Start the game and open the auction house. The newest prices load by themselves.' }
      elseif (Test-Loaded) { $mark, $head, $words = 'MarkOk', "You're all set", 'At the auction house, press the big button, again and again.' }
      else { $mark, $head, $words = 'MarkGo', 'New prices are in!', 'In the game, click Refresh in the Itemdex window.' }
    }
  }
  foreach ($m in $ui.marks) { $to = if ($m.Name -eq $mark) { 'Visible' } else { 'Hidden' }; if ("$($m.Visibility)" -ne $to) { $m.Visibility = $to } }
  Set-Text $w.Head $head
  Set-Text $w.Words $words
  Set-Tip $w.Plaque $(if ($mark -eq 'MarkGo') { 'Something for you to do' } elseif ($mark -eq 'MarkOk') { 'All good' } else { 'It works on it' }) $(
    if ($Shared.problem) { "What went wrong: $($Shared.problem). It keeps trying." } elseif ($mark -eq 'MarkGo') { "Like in the game: a golden ! is for you." }
    elseif ($mark -eq 'MarkOk') { 'Nothing to do here. A golden ! shows when there is.' } else { 'Nothing to do for you.' })
  Set-Seen $w.Steps (-not $ask)
  Set-Seen $w.Find ($ask -eq 'game')
  Set-Seen $w.Sides ($ask -eq 'house')

  Set-Step $w.StepGame ([bool]$set.game) $(if ($set.game) { 'Found' } else { 'Not found yet' }) $(if ($set.game) { $set.game } else { "It hasn't found your game's folder." })
  $have = [string]$Shared.addon
  Set-Step $w.StepAddon ([bool]$have) $(if ($have) { "In your game, version $have" } else { 'Comes with the prices' }) 'The part of Itemdex in your game. New versions go in by themselves: type /reload in the game, and you have them.'
  Set-Step $w.StepHouse ([bool]$house) $(if ($house) { $house.name } else { 'Not known yet' }) "The one your character sells at. It follows your characters' side. You can change it under Options."
  $count = if ($got) { [int]$got.lots } else { 0 }
  $things = if (-not $got -or -not $got.basket) { '' } elseif ($count) { ", $count $(if ($count -eq 1) { 'thing' } else { 'things' }) to buy" } else { ', nothing to buy' }
  Set-Step $w.StepPrices ([bool]$got) $(if ($got) { "From $(Format-Day $got.taken)$things" } else { 'On their way' }) 'What everything sells for, and what is cheap enough to buy and sell again. Made anew every hour.'

  # the corner, with that experiment switched on
  Set-Seen $w.StepCorner ([bool]$set.corner)
  if ($set.corner) {
    $mine, $name = $Shared.corner, (([string]$set.cornerName) -split ', levels')[0]
    $on = [bool]($mine -and $mine.at -eq $set.cornerAt -and $mine.how -ne 'over')
    $text = if ($set.cornerKey -and -not $name) { 'One moment...' }
      elseif ($on) { "${name}: $($mine.sold) of $($mine.bought) sold" }
      elseif ($set.cornerKey) { "${name}: ready to buy" }
      elseif ($got.corner.none) { 'Nothing worth it right now' } else { 'Looking for the best one...' }
    Set-Step $w.StepCorner ([bool]$set.cornerKey) $text $(
      if ($on) { "$($set.cornerName). $($mine.bought) bought for $(Format-Gold $mine.spent), $($mine.sold) sold for $(Format-Gold $mine.back), when the game last saved. The Corner tab in the game says what's next." }
      elseif ($set.cornerKey) { "$($set.cornerName). Your first buy starts it: in the game, on the Corner tab of the Itemdex window. If you don't begin it within half a day, it picks a fresh one." }
      else { 'The website looks through every suffix, once an hour, for one that 10g can buy up and that people want.' })
  }

  # the bar to the next prices
  $due = if ($info -and $info.due) { [long]$info.due - $Shared.skew + 180 } else { 0 }
  $left = $due - $time
  $next = if ($Shared.busy) { 'Looking for new prices...' } elseif (-not $due) { '' } elseif ($left -gt 90) { "New prices in $([Math]::Ceiling($left / 60)) min" }
    elseif ($left -gt 0) { 'New prices in a minute' } else { 'New prices any minute now' }
  Set-Text $w.NextWords $next
  Set-Text $w.NextShade $next
  $wide = [Math]::Round($w.Track.ActualWidth * $(if ($due) { [Math]::Min(1.0, [Math]::Max(0.02, 1.0 - $left / 3780.0)) } else { 0 }))
  if ([Math]::Abs($w.Fill.Width - $wide) -ge 1) { $w.Fill.Width = $wide }

  # what you're worth, once the addon has noted that down; until then your gold
  $worth, $gold = $Shared.worth, $Shared.gold
  Set-Text $w.PurseName $(if ($worth) { "You're worth" } else { 'Your gold' })
  Set-Seen $w.Coins ([bool]($worth -or $gold))
  if ($worth -or $gold) {
    $c = if ($worth) { [long]$worth.gold + [long]$worth.things } else { [long]$gold.copper }
    $g, $s = [long][Math]::Floor($c / 10000), [long][Math]::Floor(($c % 10000) / 100)
    Set-Text $w.Gold $g.ToString('N0')
    Set-Text $w.Silver "$s"
    Set-Text $w.Copper "$($c % 100)"
    Set-Seen $w.Gold ($g -gt 0)
    Set-Seen $w.GoldCoin ($g -gt 0)
    Set-Text $w.GoldWhen $(if ($worth) { "$(Format-Gold $worth.gold) in gold, about $(Format-Gold $worth.things) in things" } else { "when the game last saved, $(Format-Day $gold.at)" })
  } else { Set-Text $w.GoldWhen 'shows after your first Refresh in the game' }
  $saves = 'The game saves that on Refresh, on /reload and when you log out.'
  Set-Tip $w.Purse $w.PurseName.Text $(if ($worth) {
      $whose = if ($worth.count -gt 1) { ", of your $($worth.count) characters together" }
      "Your gold, and about what your things would bring at the auction house$whose, on $(Format-Day $worth.at). $saves My bags draws it over time."
    } elseif ($gold) { "What your character had on $(Format-Day $gold.at). $saves Open your mailbox once in the game: then this shows what your things are worth, too." }
    else { "$saves Then it shows here." })

  # one question, once: join in on Who's getting rich? It takes the place of the hint
  $asks = $null -eq $set.share -and [bool]$worth
  Set-Seen $w.Offer $asks
  Set-Seen $w.Hint (-not $asks)

  $hint = [int][Math]::Floor($time / 1800)
  if ($ui.hint -lt 0) { $ui.hint = $hint % $Hints.Count; $ui.turn = $hint }
  elseif ($ui.turn -ne $hint) { $ui.turn = $hint; $ui.hint = ($ui.hint + 1) % $Hints.Count; $ui.joined = $false }
  Set-Text $w.Hint $(if (-not $ui.joined -or -not $set.share) { $Hints[$ui.hint] }  # just joined in: did it work?
    elseif ($Shared.trouble) { "Your journey isn't on the website yet. It keeps trying." } elseif ($Shared.sending) { 'Your journey is on its way...' }
    elseif ($set.shareSent) { "You're on there now, as $($set.shareName). Click Who's rich? to see it." }
    else { "You're in, as $($set.shareName). Open your mailbox once in the game, then log out: that's where your journey starts." })
  $say = "Itemdex Sync: $head"
  if ($icon.Text -ne $say) { $icon.Text = $say.Substring(0, [Math]::Min(63, $say.Length)) }
}

function Find-Folder {
  $pick = New-Object Windows.Forms.FolderBrowserDialog
  $pick.Description = 'Pick the World of Warcraft folder (or its _forever_ folder). In the Battle.net app: the gear next to Play, Show in Explorer.'
  $pick.ShowNewFolderButton = $false
  if ($Shared.set.game) { $pick.SelectedPath = $Shared.set.game }
  $over = New-Object Windows.Forms.Form -Property @{ TopMost = $true }  # so that it opens in front
  try { if ($pick.ShowDialog($over) -ne 'OK') { return } } finally { $over.Dispose() }
  $game = Resolve-Game $pick.SelectedPath
  if (-not $game) {
    [void][Windows.MessageBox]::Show($window, 'That folder has no _forever_ folder in it. Pick the World of Warcraft folder: in the Battle.net app, the gear next to Play, Show in Explorer.', 'Itemdex Sync')
    return
  }
  $Shared.set.game = $game
  Save-Choices
  $Shared.kick = 'force'
}

$icon = New-Object Windows.Forms.NotifyIcon
$icon.Icon = $coin
$icon.Text = 'Itemdex Sync'

$w.Bar.Add_MouseLeftButtonDown({ try { $window.DragMove() } catch { } })
$w.Close.Add_Click({ $window.Close() })
$w.Down.Add_Click({ $window.WindowState = 'Minimized' })
$w.TabHome.Add_Checked({ Show-Page 'Home' })
$w.TabOptions.Add_Checked({ Show-Page 'Options' })
$w.TabDiary.Add_Checked({ Show-Page 'Diary' })
$w.Now.Add_Click({ $Shared.kick = 'force' })
$w.Bags.Add_Click({ Start-Process "$($Shared.site)/#/bags" })
$w.Rich.Add_Click({ Start-Process "$($Shared.site)/#/rich" })
$w.How.Add_Click({ Start-Process "$($Shared.site)/#/addon" })
$w.Hint.Add_MouseLeftButtonUp({ $ui.joined = $false; $ui.hint = ($ui.hint + 1) % $Hints.Count; Set-Text $w.Hint $Hints[$ui.hint] })
$w.Find.Add_Click({ Find-Folder })
$w.Change.Add_Click({ Find-Folder })
$w.Tell.Add_Click({ $Shared.set.tell = [bool]$w.Tell.IsChecked; Save-Choices })
$w.Self.Add_Click({ $Shared.set.update = [bool]$w.Self.IsChecked; $Shared.tried = ''; Save-Choices })
$w.Boot.Add_Click({
  try { Set-Startup ([bool]$w.Boot.IsChecked) } catch { Say "Couldn't change what starts with Windows: $($_.Exception.Message)" }
})
$w.OfferYes.Add_Click({ Show-Join })
$w.OfferNo.Add_Click({ $Shared.set.share = $false; Save-Choices })
$w.JoinYes.Add_Click({
  try { Join-Journey $w.JoinName.Text; $ui.joined = $true; $w.TabHome.IsChecked = $true } catch { Set-JoinLabel $true }
})
$w.JoinNo.Add_Click({ if ($null -eq $Shared.set.share) { $Shared.set.share = $false; Save-Choices }; $w.TabHome.IsChecked = $true })
$w.JoinName.Add_KeyDown({ if ($_.Key -eq 'Return') { $w.JoinYes.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) } })
$w.Share.Add_Click({
  if ($Shared.set.share) { Exit-Journey } else { $w.Share.IsChecked = $false; Show-Join }  # nothing is sent before you've read what others see
})
$w.CornerOn.Add_Click({ Set-CornerOn ([bool]$w.CornerOn.IsChecked) })
$w.ListAuto.Add_Click({ $Shared.set.basket = 'auto'; Save-Choices; $Shared.kick = 'changed' })
$window.Add_KeyDown({ if ($_.Key -eq 'Escape') { $window.Close() } })
$window.Add_Closing({
  if ($Shared.quit) { return }
  $_.Cancel = $true  # closing the window keeps it running, by the clock
  Hide-Window
  if (-not $ui.hinted) {
    $ui.hinted = $true
    $icon.ShowBalloonTip(6000, 'Itemdex Sync keeps running', 'It stays here by the clock. Right-click it to quit.', 'None')
  }
})

$menu = New-Object Windows.Forms.ContextMenuStrip
foreach ($item in @(@('Open', { Show-Window }), @('My bags', { Start-Process "$($Shared.site)/#/bags" }),
    @("Who's getting rich?", { Start-Process "$($Shared.site)/#/rich" }), @('Quit', { $Shared.quit = $true }))) {
  [void]$menu.Items.Add($item[0], $null, $item[1])
}
$icon.ContextMenuStrip = $menu
$icon.Add_DoubleClick({ Show-Window })
$icon.Add_BalloonTipClicked({ Show-Window })

# It comes back where it was, if that's still on a screen
$left, $top = $Shared.set.left, $Shared.set.top
if ($null -ne $left -and $null -ne $top -and $left -ge [Windows.SystemParameters]::VirtualScreenLeft - 20 -and $top -ge [Windows.SystemParameters]::VirtualScreenTop - 20 -and
    $left -lt [Windows.SystemParameters]::VirtualScreenLeft + [Windows.SystemParameters]::VirtualScreenWidth - 200 -and
    $top -lt [Windows.SystemParameters]::VirtualScreenTop + [Windows.SystemParameters]::VirtualScreenHeight - 200) {
  $window.WindowStartupLocation, $window.Left, $window.Top = 'Manual', $left, $top
} else { $window.WindowStartupLocation = 'CenterScreen' }

if ($Check) {  # every page and every state, laid out but not shown: anything wrong stops it with an error
  $Shared.info = '{"now":1,"due":1,"addon":"1.0","sync":"1.0","baskets":[],"houses":[{"id":1,"name":"Alliance","faction":"alliance","taken":1},{"id":2,"name":"Neutral","faction":"blackwater","taken":1}]}' | ConvertFrom-Json
  $Shared.got = '{"house":"Alliance","taken":1,"basket":"Fast money","lots":2}' | ConvertFrom-Json
  Set-Houses
  Set-Options
  foreach ($page in 'Home', 'Options', 'Diary', 'Journey', 'Home') {
    Show-Page $page
    if ($page -eq 'Options') { $Shared.set.corner = $true; Set-Options }
    if ($page -eq 'Diary') { $Shared.set.cornerKey, $Shared.set.cornerName, $Shared.set.cornerAt = 'of the Owl:1:10', 'of the Owl, cloth, levels 10 to 19', 1 }
    if ($page -eq 'Journey') { $Shared.corner = @{ at = 1; key = 'of the Owl:1:10'; how = 'buying'; since = 1; spent = 64643; lost = 0; back = 17480; bought = 6; sold = 1 } }
    if ($page -eq 'Diary') { $Shared.gold = @{ at = 1; copper = 1234567 } }
    if ($page -eq 'Journey') { $Shared.worth = @{ at = 1; gold = 1234567; things = 765432; count = 2; name = 'Somebody' }; Show-Join }
    foreach ($state in 'start', 'game', 'house', 'empty', 'problem', 'ok') {
      $Shared.state = $state
      Show-State
      $window.Content.Measure((New-Object Windows.Size 500, 700))
      $window.Content.Arrange((New-Object Windows.Rect 0, 0, 500, 700))
      $window.Content.UpdateLayout()
    }
  }
  "Itemdex Sync $Version works here."
  exit 0
}

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(500)
$timer.Add_Tick({
  if ($Shared.quit) { $timer.Stop(); Hide-Window; $window.Dispatcher.InvokeShutdown(); return }
  if ($Shared.show) { $Shared.show = $false; Show-Window }
  $Shared.open = $window.IsVisible
  $ui.turns++
  if (-not $Shared.open -and $ui.turns % 8 -and -not $Shared.tell) { return }  # nobody sees it: every four seconds will do
  if ($Shared.tell) {
    $tell, $Shared.tell = $Shared.tell, ''
    $icon.ShowBalloonTip(8000, $tell.title, $tell.text, 'None')
  }
  if ($Shared.info) {
    $sign = "$(@($Shared.info.houses | ForEach-Object { "$($_.id) $($_.name)" }) -join '|')"
    if ($sign -ne $ui.houses) { $ui.houses = $sign; Set-Houses; $ui.options = '' }
  }
  $set = $Shared.set
  $sign = "$($set.house)|$($set.basket)|$($set.game)|$($set.tell)|$($set.update)|$($set.share)|$($set.shareName)|$($set.corner)|$(if ($set.list) { $set.list.id })"
  if ($sign -ne $ui.options) { $ui.options = $sign; Set-Options }
  Show-State
  if ($ui.logged -ne $Shared.logged) {
    $ui.logged = $Shared.logged
    $lines = @($Shared.log.ToArray())
    [array]::Reverse($lines)
    $w.Lines.Text = $lines -join "`r`n`r`n"
  }
})
# A slip in the window mustn't stop the program: it goes in the diary, once
$window.Dispatcher.Add_UnhandledException({
  $_.Handled = $true
  $what = "$($_.Exception.Message)"
  if ($ui.wrong -ne $what) { $ui.wrong = $what; Say "The window had a problem: $what" }
})

$jobs = foreach ($part in $Worker, $Bridge) {
  $space = [runspacefactory]::CreateRunspace()
  $space.Open()
  $space.SessionStateProxy.SetVariable('Shared', $Shared)
  $job = [powershell]::Create()
  $job.Runspace = $space
  [void]$job.AddScript($Lib.ToString() + "`n" + $part.ToString())
  @{ job = $job; space = $space; run = $job.BeginInvoke() }
}

if (-not $Shared.set.game) { $Shared.state = 'game' }
if ($Next) { Say "Itemdex Sync updated itself to $Version (it was $Next)." }
try { if (Test-Path -LiteralPath $shortcut) { Set-Startup $true } } catch { }  # it starts this copy, wherever the last one was
$icon.Visible = $true
$timer.Start()
if (-not $Tray) { Show-Window (-not $Next) }
[Windows.Threading.Dispatcher]::Run()

# Quit: let the worker finish what it's writing, then go
$icon.Visible = $false
$icon.Dispose()
foreach ($j in $jobs) {
  [void]$j.run.AsyncWaitHandle.WaitOne(5000)
  $j.job.Dispose()
  $j.space.Close()
}
$mutex.ReleaseMutex()
