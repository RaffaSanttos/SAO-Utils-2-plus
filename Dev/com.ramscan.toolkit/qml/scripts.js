.pragma library

// PowerShell scripts run through the "custom-command" data source (see kit.js powershell()).
// Keep them ASCII only: they travel as -EncodedCommand. Output is framed by @@BEGIN / @@END
// and non-ASCII characters are escaped as \uXXXX so the console code page does not matter.

var ASCII_JSON = [
    "$ProgressPreference = 'SilentlyContinue'",
    "function Out-Framed($obj) {",
    "  $j = ConvertTo-Json -InputObject @($obj) -Compress -Depth 3",
    "  $j = [regex]::Replace($j, '[^\\x00-\\x7F]', { param($m) '\\u{0:x4}' -f [int][char]$m.Value })",
    "  '@@BEGIN'; $j; '@@END'",
    "}"
].join("\n");

// Every installed Steam game: id, name, last played, size, install folder and cover image.
var STEAM_GAMES = [
    "$ErrorActionPreference = 'SilentlyContinue'",
    ASCII_JSON,
    "$steam = (Get-ItemProperty 'HKCU:\\Software\\Valve\\Steam').SteamPath",
    "if (-not $steam) { $steam = (Get-ItemProperty 'HKLM:\\SOFTWARE\\WOW6432Node\\Valve\\Steam').InstallPath }",
    "if (-not $steam) { Out-Framed @(); return }",
    "$steam = $steam -replace '/', '\\'",
    "$libs = @($steam)",
    "$vdf = Join-Path $steam 'steamapps\\libraryfolders.vdf'",
    "if (Test-Path $vdf) {",
    "  foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '\"path\"\\s+\"([^\"]+)\"')) { $libs += ($m.Groups[1].Value -replace '\\\\\\\\', '\\') }",
    "}",
    "$cache = Join-Path $steam 'appcache\\librarycache'",
    "Add-Type -AssemblyName System.Drawing",
    "function Find-Cover($id) {",
    "  $d = Join-Path $cache $id",
    "  if (Test-Path (Join-Path $d 'header.jpg')) { return (Join-Path $d 'header.jpg') }",
    "  $old = Join-Path $cache ($id + '_header.jpg')",
    "  if (Test-Path $old) { return $old }",
    "  if (-not (Test-Path $d)) { return '' }",
    "  $best = ''; $score = 99",
    "  foreach ($f in Get-ChildItem $d -Filter *.jpg) {",
    "    if ($f.Name -like 'library_*') { continue }",
    "    try { $img = [System.Drawing.Image]::FromFile($f.FullName); $r = $img.Width / $img.Height; $img.Dispose() } catch { continue }",
    "    $s = [math]::Abs($r - 2.14)",
    "    if ($s -lt $score) { $score = $s; $best = $f.FullName }",
    "  }",
    "  if (-not $best -and (Test-Path (Join-Path $d 'library_hero.jpg'))) { $best = Join-Path $d 'library_hero.jpg' }",
    "  return $best",
    "}",
    "$seen = @{}",
    "$out = @()",
    "foreach ($lib in ($libs | Sort-Object -Unique)) {",
    "  $apps = Join-Path $lib 'steamapps'",
    "  foreach ($f in Get-ChildItem $apps -Filter 'appmanifest_*.acf') {",
    "    $t = Get-Content $f.FullName -Raw -Encoding UTF8",
    "    $g = @{}",
    "    foreach ($k in 'appid', 'name', 'LastPlayed', 'SizeOnDisk', 'StateFlags', 'installdir') {",
    "      $g[$k] = [regex]::Match($t, '\"' + $k + '\"\\s+\"([^\"]*)\"').Groups[1].Value",
    "    }",
    "    if (-not $g.appid -or $seen[$g.appid]) { continue }",
    "    $seen[$g.appid] = 1",
    "    $out += [pscustomobject]@{ id = $g.appid; name = $g.name; played = [double]$g.LastPlayed; size = [double]$g.SizeOnDisk;",
    "                              state = [int]$g.StateFlags; dir = (Join-Path (Join-Path $apps 'common') $g.installdir); img = (Find-Cover $g.appid) }",
    "  }",
    "}",
    "Out-Framed $out"
].join("\n");

// The process list for the RAM Monitor, queried in a separate PowerShell process so that
// the WMI leak (about 0.5 MB per query) does not stay inside SAO Utils.
var PROCESSES = [
    "$ErrorActionPreference = 'SilentlyContinue'",
    ASCII_JSON,
    "$q = 'SELECT ProcessId, ParentProcessId, Name, WorkingSetSize, PrivatePageCount, ThreadCount, HandleCount, CreationDate, ExecutablePath FROM Win32_Process'",
    "$out = foreach ($p in Get-CimInstance -Query $q) {",
    "  [pscustomobject]@{ ProcessId = $p.ProcessId; ParentProcessId = $p.ParentProcessId; Name = $p.Name;",
    "    WorkingSetSize = $p.WorkingSetSize; PrivatePageCount = $p.PrivatePageCount; ThreadCount = $p.ThreadCount;",
    "    HandleCount = $p.HandleCount; ExecutablePath = $p.ExecutablePath;",
    "    CreationDate = $(if ($p.CreationDate) { $p.CreationDate.ToString('yyyyMMddHHmmss') } else { '' }) }",
    "}",
    "Out-Framed $out"
].join("\n");
