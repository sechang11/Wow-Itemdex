# Itemdex Sync: keeps the Itemdex addon up to date by itself, for World of Warcraft: Forever.
#
# After every hourly auction house snapshot it puts fresh prices and a fresh shopping list (Data.lua)
# in the addon's folder, and the addon itself when there's a newer one. In game, the Refresh button of
# the Itemdex window (or /reload) loads them. The game saves the addon's file then too: your bags and
# your auctions, which the website's Your bags page can show by itself while this runs.
#
# It only reads and writes files. It never touches the game: no clicks, no keys, nothing in its memory.
#   writes  <game>\Interface\AddOns\Itemdex\               the addon and its Data.lua
#   reads   <game>\WTF\Account\*\SavedVariables\Itemdex.lua   your bags and auctions, for your browser
#   asks    the website in site.txt for the files. It tells it which auction house, list, budget and bag
#           space you picked: never your bags, your auctions, your characters or your name.
# Your browser reaches it on this PC only (127.0.0.1), and only from that website's pages.
param(
  [string]$Site,           # the website's address (default: the one in site.txt)
  [string]$SettingsFile,   # where your choices are kept (default: %APPDATA%\Itemdex Sync\settings.json)
  [string]$Game,           # the game's folder, when it isn't found by itself
  [int]$Port = 47815,      # where the website's pages find this program, on this PC only
  [switch]$Tray,           # start without the window (what "Start with Windows" does)
  [switch]$Once            # no window: get the files once, say what happened, and stop
)

$Version = '1.1.0'
$ErrorActionPreference = 'Stop'
$Script = $MyInvocation.MyCommand.Path
$Here = Split-Path -Parent $Script

if (-not $Site) {
  $file = Join-Path $Here 'site.txt'
  if (Test-Path -LiteralPath $file) { $Site = (Get-Content -LiteralPath $file -TotalCount 1).Trim() }
}
if (-not $Site) { $Site = 'https://masters-itemdex.up.railway.app' }
if (-not $SettingsFile) { $SettingsFile = Join-Path $env:APPDATA 'Itemdex Sync\settings.json' }

# What the window, the worker and the website's connection share. Each runs on its own.
$Shared = [hashtable]::Synchronized(@{
  version = $Version; site = $Site.TrimEnd('/'); file = $SettingsFile; port = $Port
  log = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); logged = 0
  set = $null           # your choices: game, house, basket, budget (gold a day), slots, tell; back and gain, the
                        # least a unit (%) and a lot (silver) must make, and list, your own: from the website
  info = $null          # what the website last said: the houses and their snapshots, the lists to pick from
  got = $null           # what's in the Data.lua last written, and when (written)
  have = ''             # what it was made for: another one is fetched when that changes
  state = 'start'; problem = ''; busy = $false; skew = 0
  saved = $null; stamp = ''; nearly = ''; gold = $null
  kick = ''; show = $false; tell = ''; quit = $false; bridge = ''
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
  function Format-Clock($Unix) { [DateTimeOffset]::FromUnixTimeSeconds([long]$Unix).LocalDateTime.ToString('t') }

  function Format-Gold($Copper) {
    $c = [long][Math]::Round([double]$Copper)
    $gold, $silver, $rest = [long][Math]::Floor($c / 10000), [long][Math]::Floor(($c % 10000) / 100), ($c % 100)
    if ($gold -ge 100) { return "${gold}g" }
    $parts = @()
    if ($gold) { $parts += "${gold}g" }
    if ($silver) { $parts += "${silver}s" }
    if ($rest -and -not $gold) { $parts += "${rest}c" }
    if ($parts.Count) { $parts -join ' ' } else { '0g' }
  }

  # Your choices --------------------------------------------------------------------------------
  function Read-Choices {
    $c = @{ game = ''; house = 0; basket = 'auto'; budget = 10; slots = 20; back = $null; gain = $null; tell = $true; list = $null
      made = 0 }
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
    foreach ($k in 'game', 'house', 'basket', 'budget', 'slots', 'back', 'gain', 'tell', 'list', 'made') { $c[$k] = $Shared.set[$k] }
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Shared.file))
    [IO.File]::WriteAllText($Shared.file, ($c | ConvertTo-Json -Depth 6), $Utf8)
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

  # The addon itself, when the website has a newer one. Only its own files, only into its own folder;
  # your Data.lua stays, as the zip's is empty.
  function Update-Addon($Info) {
    $have = Get-AddonVersion
    if ($have -and -not (Test-Newer $Info.addon $have)) { return }
    Add-Type -AssemblyName System.IO.Compression
    $memory = New-Object IO.MemoryStream (, (Invoke-Site '/downloads/Itemdex.zip').bytes)
    $zip = New-Object IO.Compression.ZipArchive ($memory, [IO.Compression.ZipArchiveMode]::Read)
    try {
      foreach ($entry in $zip.Entries) {
        if ($entry.FullName -notmatch '^Itemdex/([A-Za-z0-9_-]+\.(?:lua|toc|txt|xml))$') { continue }
        $path = Join-Path (Get-AddonDir) $Matches[1]
        if ($Matches[1] -eq 'Data.lua' -and (Test-Path -LiteralPath $path)) { continue }
        $stream = $entry.Open()
        try {
          $file = New-Object IO.MemoryStream
          $stream.CopyTo($file)
        } finally { $stream.Close() }
        Set-WholeFile $path $file.ToArray()
      }
    } finally { $zip.Dispose() }
    if ($have) { Say "Updated the addon to $($Info.addon) (it was $have)." }
    else { Say "Installed the addon, $($Info.addon). If the game is running, restart it once: /reload doesn't find a new addon." }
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
    $text = $Utf8.GetString($bytes)
    $best = $null
    foreach ($m in [regex]::Matches($text, '\["t"\] = (?<t>\d+),\s*\["c"\] = (?<c>\d+)|\["c"\] = (?<c>\d+),\s*\["t"\] = (?<t>\d+)')) {
      $at = [long]$m.Groups['t'].Value
      if (-not $best -or $at -ge $best.at) { $best = @{ at = $at; copper = [long]$m.Groups['c'].Value } }
    }
    $best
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

  function Get-GameProcess {  # (wowreg32 is a part of Windows)
    Get-Process -Name 'Wow*', 'World of Warcraft*' -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -ne 'wowreg32' }
  }
  function Test-GameRunning { [bool]@(Get-GameProcess).Count }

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
      Say "Your auction house is $($house.name), by your characters' faction."
    }
    Update-Addon $info
    if (-not $house.taken) { $Shared.state = 'empty'; return }  # the website has no snapshot of it yet
    $own = [bool]$set.list  # your own list from the website comes too, whichever list you buy from
    $want = ($house.id, $house.taken, $set.basket, $set.budget, $set.slots, $set.back, $set.gain,
      $(if ($own) { $set.list.id })) -join '|'
    $path = Join-Path (Get-AddonDir) 'Data.lua'
    if (-not $Force -and $want -eq $Shared.have -and (Test-Path -LiteralPath $path)) { $Shared.state = 'ok'; return }
    if ($own) {  # yours, sent from the website, with this snapshot's prices, and every ready-made list to switch to
      $order = @{ source = $house.id; budget = [long]$set.list.budget; items = @($set.list.items); list = [long]$set.list.id
        baskets = @{ pick = [string]$set.basket; budget = $set.budget; slots = $set.slots; back = $set.back; gain = $set.gain } }
      $targets = @($set.list.targets | Where-Object { $_ })  # a plan that says where to post, too
      if ($targets.Count) { $order.targets = $targets }
      $answer = Invoke-Site '/api/addon/data' ($order | ConvertTo-Json -Depth 5 -Compress)
    } else {
      $basket = if ($set.basket -eq 'own') { '' } else { [string]$set.basket }
      $ask = '/api/addon/sync?v=2&source={0}&basket={1}&budget={2}&slots={3}' -f $house.id, [Uri]::EscapeDataString($basket),
        (Format-Number $set.budget), [int]$set.slots
      if ($null -ne $set.back) { $ask += "&back=$(Format-Number $set.back)" }
      if ($null -ne $set.gain) { $ask += "&gain=$(Format-Number $set.gain)" }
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
    $Shared.written = Get-Unix
    $Shared.have = $want
    $Shared.state = 'ok'
    $list = if (-not $got.basket) { 'prices for selling' }
      elseif (-not $got.lots) { "prices, and nothing worth buying right now ($($got.basket))" }
      elseif ($set.basket -eq 'auto') { "prices and $($got.lots) $(if ($got.lots -eq 1) { 'thing' } else { 'things' }) worth buying" }
      else { "prices and $($got.lots) $(if ($got.lots -eq 1) { 'thing' } else { 'things' }) to buy ($($got.basket)" +
        $(if ($null -ne $got.cost) { ", $(Format-Gold $got.cost), should make $(Format-Gold $got.profit)" }) + ')' }
    Say "$(Format-Clock $got.taken) snapshot of $($got.house): $list."
    if ($new -and $set.tell -and (Test-GameRunning)) {
      $Shared.tell = "The $(Format-Clock $got.taken) prices are in the addon's folder" +
        $(if ($got.lots) { ", with $($got.lots) to buy" }) + '. In game, click Refresh in the Itemdex window, or type /reload.'
    }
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
    $Shared.saved = @{ at = [DateTimeOffset]::new($file.LastWriteTimeUtc).ToUnixTimeSeconds(); size = $file.Length }
    try { $Shared.gold = Read-Gold } catch { $Shared.gold = $null }
    if (-not $first) { Say 'The game saved your bags and auctions. The website shows them on Your bags.' }
  }
}

# The worker: a round when a snapshot is due, when you ask, or when you change a choice.
$Worker = {
  $next = 0
  $wait = 60
  while (-not $Shared.quit) {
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
        $next = if ($due -gt $now + 60) { [Math]::Min($due, $now + 900) } else { $now + 60 }
      } catch {
        $Shared.problem = $_.Exception.Message
        $Shared.state = 'problem'
        Say "It didn't work: $($_.Exception.Message). Trying again in $([Math]::Round($wait / 60)) min."
        $next = (Get-Unix) + $wait
        $wait = [Math]::Min($wait * 2, 600)
      }
      $Shared.busy = $false
    }
    try { Watch-Saved } catch { }
    Start-Sleep -Milliseconds 700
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
       addon = $(if ($set.game) { Get-AddonVersion } else { '' }) }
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
        $set.list = @{ id = (Get-Unix) + $Shared.skew; budget = [Math]::Max(0, [long]$in.budget); items = $items; targets = $targets }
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
    Start-Sleep -Milliseconds 25
  }
  $listener.Stop()
}

. $Lib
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
    'house' { 'Pick your auction house first: open Itemdex Sync without -Once.' ; $ok = $false }
    'empty' { 'The website has no snapshot of that auction house yet.' ; $ok = $false }
  }
  exit $(if ($ok) { 0 } else { 1 })
}

# One of these at a time: a second one shows the first one's window and stops.
$mutex = New-Object Threading.Mutex ($false, "Local\ItemdexSync-$Port")
$mine = try { $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $true }
if (-not $mine) {
  try {
    $ask = [Net.WebRequest]::Create("http://127.0.0.1:$Port/show")
    $ask.Headers['X-Itemdex-Sync'] = 'show'
    $ask.Timeout = 3000
    $ask.GetResponse().Close()
  } catch { }
  exit
}

# The window -------------------------------------------------------------------------------------
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$font = New-Object Drawing.Font ('Segoe UI', 9)
$bold = New-Object Drawing.Font ('Segoe UI', 11, [Drawing.FontStyle]::Bold)
$grey = [Drawing.Color]::FromArgb(96, 96, 96)

# The icon: the website's gold coin
$bitmap = New-Object Drawing.Bitmap 32, 32
$draw = [Drawing.Graphics]::FromImage($bitmap)
$draw.SmoothingMode = 'AntiAlias'
$draw.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(168, 123, 18))), 1, 1, 30, 30)
$draw.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(240, 197, 82))), 3, 3, 26, 26)
$draw.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, 233, 166))), 8, 6, 9, 9)
$draw.Dispose()
$coin = [Drawing.Icon]::FromHandle($bitmap.GetHicon())

$form = New-Object Windows.Forms.Form
$form.Text = 'Itemdex Sync'
$form.Icon = $coin
$form.Font = $font
$form.BackColor = [Drawing.Color]::White
$form.ClientSize = New-Object Drawing.Size 560, 520
$form.MinimumSize = New-Object Drawing.Size 520, 500
$form.StartPosition = 'CenterScreen'

function New-Part([string]$Type, [int]$X, [int]$Y, [int]$W, [int]$H, [string]$Text = '', [string]$Anchor = 'Top, Left') {
  $part = New-Object "Windows.Forms.$Type"
  $part.SetBounds($X, $Y, $W, $H)
  $part.Text = $Text
  $part.Anchor = $Anchor
  $form.Controls.Add($part)
  $part
}

$now = New-Part Label 16 14 528 24 'Starting...' 'Top, Left, Right'
$now.Font = $bold
$then = New-Part Label 16 40 528 36 '' 'Top, Left, Right'
$then.ForeColor = $grey

[void](New-Part Label 16 82 528 50 ("There's nothing to choose. Every hour this puts the newest prices, and what's worth buying, in the game. " +
  "At the auction house, one button then does it all: it sells what's in your bags, and buys with the gold you have.") 'Top, Left, Right')

[void](New-Part Label 16 145 130 20 'Game folder')
$folder = New-Part TextBox 150 142 290 24 '' 'Top, Left, Right'
$folder.ReadOnly = $true
$folder.BackColor = [Drawing.Color]::White
$change = New-Part Button 450 141 94 26 'Change...' 'Top, Right'

[void](New-Part Label 16 179 130 20 'Your auction house')
$houses = New-Part ComboBox 150 176 394 24 '' 'Top, Left, Right'
$houses.DropDownStyle = 'DropDownList'

# Under "More options": buying from another list than the automatic one
$listsText = New-Part Label 16 311 130 20 'What to buy'
$lists = New-Part ComboBox 150 308 394 24 '' 'Top, Left, Right'
$lists.DropDownStyle = 'DropDownList'
$about = New-Part Label 150 335 394 34 '' 'Top, Left, Right'
$about.ForeColor = $grey
$tips = New-Object Windows.Forms.ToolTip
$tips.SetToolTip($lists, 'The list the addon buys from. Every list goes to the game too: switch there with the button at the top of the Buy tab.')

$spendText = New-Part Label 16 378 130 20 'Spend at most'
$budget = New-Part NumericUpDown 150 375 80 24
$budget.Maximum = 100000
$budget.Minimum = 1
$budgetText = New-Part Label 236 378 90 20 'gold a day'
$slotsText = New-Part Label 340 378 110 20 'Free bag slots'
$slots = New-Part NumericUpDown 450 375 94 24
$slots.Maximum = 1000
$slots.Minimum = 1

$tell = New-Part CheckBox 150 208 394 22 'Tell me when newer prices are in (while the game runs)'
$start = New-Part CheckBox 150 232 394 22 'Start with Windows'

$refresh = New-Part Button 16 264 120 30 'Refresh now'
$bags = New-Part Button 144 264 130 30 'Your bags online'
$addon = New-Part Button 282 264 120 30 'Addon page'
$more = New-Part Button 410 264 134 30 'More options'

$log = New-Part TextBox 16 308 528 198 '' 'Top, Bottom, Left, Right'
$log.Multiline = $true
$log.ReadOnly = $true
$log.ScrollBars = 'Vertical'
$log.BackColor = [Drawing.Color]::FromArgb(248, 248, 248)
$folder.TabStop = $false
$log.TabStop = $false
$form.ActiveControl = $refresh

$icon = New-Object Windows.Forms.NotifyIcon
$icon.Icon = $coin
$icon.Text = 'Itemdex Sync'
$icon.Visible = $true

$ui = @{ filling = $true; logged = -1; info = ''; hinted = $false; more = $null }

function Show-More([bool]$On) {  # the options sit between the buttons and the log, which makes room
  if ($ui.more -eq $On) { return }
  $ui.more = $On
  foreach ($part in $listsText, $lists, $about, $spendText, $budget, $budgetText, $slotsText, $slots) { $part.Visible = $On }
  $more.Text = if ($On) { 'Fewer options' } else { 'More options' }
  $top = if ($On) { 412 } else { 308 }
  $log.SetBounds($log.Left, $top, $log.Width, [Math]::Max(60, $form.ClientSize.Height - $top - 14))
}

function Show-Window {
  $form.Show()
  if ($form.WindowState -eq 'Minimized') { $form.WindowState = 'Normal' }
  $form.Activate()
}

# "Start with Windows" is a shortcut in your Startup folder.
$shortcut = Join-Path ([Environment]::GetFolderPath('Startup')) 'Itemdex Sync.lnk'
function Set-Startup([bool]$On) {
  if (-not $On) {
    if (Test-Path -LiteralPath $shortcut) { Remove-Item -LiteralPath $shortcut }
    return
  }
  $link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
  $link.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $link.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$Script`" -Tray"
  $link.WorkingDirectory = $Here
  $link.WindowStyle = 7
  $link.Description = 'Keeps the Itemdex addon up to date'
  $link.Save()
}

# Your choices, into the window (after the website said what there is to choose from)
function Set-Fields {
  $ui.filling = $true
  $set = $Shared.set
  $folder.Text = $set.game
  $houses.Items.Clear()
  $lists.Items.Clear()
  $ui.houses = @($Shared.info.houses)
  foreach ($h in $ui.houses) { [void]$houses.Items.Add($h.name) }
  for ($n = 0; $n -lt $ui.houses.Count; $n++) { if ($ui.houses[$n].id -eq $set.house) { $houses.SelectedIndex = $n } }
  $auto = $Shared.info.baskets | Where-Object { $_.key -eq 'auto' } | Select-Object -First 1
  $ui.lists = @(@{ key = 'auto'; name = 'Automatic: what sells fast'; text = $(if ($auto) { $auto.text } else { '' }) })
  $ui.lists += @(@{ key = ''; name = 'Nothing: only sell'; text = 'Itemdex sells what is in your bags, and buys nothing.' })
  $ui.lists += @($Shared.info.baskets | Where-Object { $_.key -ne 'auto' } | ForEach-Object { @{ key = $_.key; name = "$($_.name), made anew every hour"; text = $_.text } })
  if ($set.list) { $ui.lists += @{ key = 'own'; name = "Your own list, sent from the website ($(@($set.list.items).Count) items)"
      text = 'What you ticked on the website, once. Only its prices are kept fresh.' } }
  foreach ($l in $ui.lists) { [void]$lists.Items.Add($l.name) }
  for ($n = 0; $n -lt $ui.lists.Count; $n++) { if ($ui.lists[$n].key -eq $set.basket) { $lists.SelectedIndex = $n } }
  $budget.Value = [Math]::Max(1, [Math]::Min(100000, [decimal]$set.budget))
  $slots.Value = [Math]::Max(1, [Math]::Min(1000, [int]$set.slots))
  $tell.Checked = [bool]$set.tell
  $start.Checked = Test-Path -LiteralPath $shortcut
  $ui.filling = $false
  Set-Dimmed
  if ($set.basket -ne 'auto') { Show-More $true }  # you picked another list: that shows
}

function Set-Dimmed {  # the budget and bag space are the hourly lists'
  $at = $lists.SelectedIndex
  $key = if ($at -ge 0) { $ui.lists[$at].key } else { '' }
  $about.Text = if ($at -ge 0) { $ui.lists[$at].text } else { '' }
  $set = $Shared.set
  if ($key -notin 'auto', '', 'own' -and ($null -ne $set.back -or $null -ne $set.gain)) {  # cut-offs you set on the website
    $about.Text = 'Only what should make ' + ((@(if ($null -ne $set.back) { "$($set.back)%" }) + @(if ($null -ne $set.gain) { Format-Gold ($set.gain * 100) })) -join ' and ') +
      ' a lot or more, as you set on the website.'
  }
  foreach ($part in $budget, $slots, $budgetText, $slotsText) { $part.Enabled = $key -notin 'auto', '', 'own' }
}

function Save-Fields {
  if ($ui.filling) { return }
  $set = $Shared.set
  if ($houses.SelectedIndex -ge 0) { $set.house = $ui.houses[$houses.SelectedIndex].id }
  if ($lists.SelectedIndex -ge 0) { $set.basket = $ui.lists[$lists.SelectedIndex].key }
  $set.budget = [double]$budget.Value
  $set.slots = [int]$slots.Value
  $set.tell = $tell.Checked
  Set-Dimmed
  Save-Choices
  $ui.changed = [DateTime]::UtcNow  # fetched once you've stopped changing things (the timer)
}

foreach ($part in $houses, $lists) { $part.Add_SelectedIndexChanged({ Save-Fields }) }
foreach ($part in $budget, $slots) { $part.Add_ValueChanged({ Save-Fields }) }
$tell.Add_CheckedChanged({ if (-not $ui.filling) { $Shared.set.tell = $tell.Checked; Save-Choices } })
$start.Add_CheckedChanged({
  if ($ui.filling) { return }
  try { Set-Startup $start.Checked } catch { Say "Couldn't change what starts with Windows: $($_.Exception.Message)" }
})
$change.Add_Click({
  $pick = New-Object Windows.Forms.FolderBrowserDialog
  $pick.Description = "Pick the World of Warcraft folder (or its _forever_ folder). In the Battle.net app: the gear next to Play, Show in Explorer."
  $pick.ShowNewFolderButton = $false
  if ($Shared.set.game) { $pick.SelectedPath = $Shared.set.game }
  if ($pick.ShowDialog($form) -ne 'OK') { return }
  $game = Resolve-Game $pick.SelectedPath
  if (-not $game) {
    [void][Windows.Forms.MessageBox]::Show($form, "That folder has no _forever_ folder in it. Pick the World of Warcraft folder: in the Battle.net app, the gear next to Play, Show in Explorer.", 'Itemdex Sync', 'OK', 'Information')
    return
  }
  $Shared.set.game = $game
  Save-Choices
  $folder.Text = $game
  $Shared.kick = 'force'
})
$refresh.Add_Click({ $Shared.kick = 'force' })
$more.Add_Click({ Show-More (-not $ui.more) })
Show-More $false
$bags.Add_Click({ Start-Process "$($Shared.site)/#/bags" })
$addon.Add_Click({ Start-Process "$($Shared.site)/#/addon" })
$form.Add_FormClosing({
  param($sender, $e)
  if ($e.CloseReason -ne 'UserClosing' -or $Shared.quit) { return }
  $e.Cancel = $true  # closing the window keeps it running, by the clock
  $form.Hide()
  if (-not $ui.hinted) {
    $ui.hinted = $true
    $icon.ShowBalloonTip(6000, 'Itemdex Sync keeps running', 'It stays here by the clock. Right-click it to quit.', 'None')
  }
})

$menu = New-Object Windows.Forms.ContextMenuStrip
foreach ($item in @(@('Open', { Show-Window }), @('Refresh now', { $Shared.kick = 'force' }),
    @('Your bags online', { Start-Process "$($Shared.site)/#/bags" }), @('Quit', { $Shared.quit = $true; $form.Close() }))) {
  [void]$menu.Items.Add($item[0], $null, $item[1])
}
$icon.ContextMenuStrip = $menu
$icon.Add_DoubleClick({ Show-Window })
$icon.Add_BalloonTipClicked({ Show-Window })

function Get-Words {  # the two lines at the top: how things are, and what's next
  $got = $Shared.got
  $due = if ($Shared.info -and $Shared.info.due) { [long]$Shared.info.due - $Shared.skew + 180 } else { 0 }
  $coming = if ($due -gt (Get-Unix)) { "The next ones come around $(Format-Clock $due)." } else { 'The next ones are due any minute.' }
  switch ($Shared.state) {
    'game' { "Where's the game?"; "Click Change... and pick your World of Warcraft folder. In the Battle.net app: the gear next to Play, Show in Explorer."; return }
    'house' { 'Pick your auction house'; 'Your realm type and your faction: the auctioneers you stand at.'; return }
    'empty' { 'No prices yet'; 'The website has no snapshot of that auction house yet. This keeps asking.'; return }
    'problem' { 'Trying again soon'; $Shared.problem; return }
    'ok' {
      $list = if (-not $got.basket) { '' } elseif ($got.lots) { ", $($got.lots) worth buying" } else { ', nothing worth buying' }
      $have = if ($Shared.gold) { " You had $(Format-Gold $Shared.gold.copper) when the game last saved." } else { '' }
      "Up to date: the $(Format-Clock $got.taken) prices$list"
      "In game, click Refresh in the Itemdex window to load them. $coming$have"
      return
    }
  }
  'Starting...'; ''
}

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 400
$timer.Add_Tick({
  if ($Shared.quit) { $timer.Stop(); $form.Close(); [Windows.Forms.Application]::Exit(); return }
  if ($Shared.show) { $Shared.show = $false; Show-Window }
  if ($ui.changed -and ([DateTime]::UtcNow - $ui.changed).TotalMilliseconds -gt 900) { $ui.changed = $null; $Shared.kick = 'changed' }
  if ($Shared.tell) {
    $text, $Shared.tell = $Shared.tell, ''
    $icon.ShowBalloonTip(8000, 'Newer prices are in', $text, 'None')
  }
  # what there is to choose from changed, or your choices did, on the website: fill the window again
  $set = $Shared.set
  $sign = "$(@($Shared.info.houses).id -join ',')|$($set.house)|$($set.basket)|$($set.budget)|$($set.slots)|$($set.back)|$($set.gain)|$($set.game)|$(if ($set.list) { $set.list.id })"
  if ($Shared.info -and $sign -ne $ui.info -and -not $ui.changed) { Set-Fields; $ui.info = $sign }
  $words = @(Get-Words)
  if ($Shared.busy -and $Shared.state -ne 'ok') { $words[0] = 'Getting the prices...' }
  if ($now.Text -ne $words[0]) { $now.Text = $words[0]; $icon.Text = ("Itemdex Sync: " + $words[0]).Substring(0, [Math]::Min(63, 14 + $words[0].Length)) }
  if ($then.Text -ne $words[1]) { $then.Text = $words[1] }
  $refresh.Enabled = -not $Shared.busy
  if ($ui.logged -ne $Shared.logged) {
    $ui.logged = $Shared.logged
    $lines = @($Shared.log.ToArray())
    [array]::Reverse($lines)  # the newest on top
    $log.Text = $lines -join "`r`n"
  }
  if ($Shared.info -and (Test-Newer $Shared.info.sync $Shared.version) -and -not $ui.newer) {
    $ui.newer = $true
    Say "There's a newer Itemdex Sync ($($Shared.info.sync)): get it from the website's Addon page and replace these files."
  }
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
$timer.Start()
if (-not $Tray) { Show-Window }
[Windows.Forms.Application]::Run()

# Quit: let the worker finish what it's writing, then go
$icon.Visible = $false
$icon.Dispose()
foreach ($j in $jobs) {
  [void]$j.run.AsyncWaitHandle.WaitOne(5000)
  $j.job.Dispose()
  $j.space.Close()
}
$mutex.ReleaseMutex()
