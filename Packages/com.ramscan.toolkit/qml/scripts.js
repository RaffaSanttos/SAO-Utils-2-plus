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

// "Saude do Windows": pending restart, antivirus, Defender scans, firewall, uptime, last update
// and every program that starts with Windows (with the on/off state the Task Manager shows,
// kept in Explorer\StartupApproved: first byte odd = disabled).
var SYSTEM_HEALTH = [
    "$ErrorActionPreference = 'SilentlyContinue'",
    ASCII_JSON,
    "$sa = 'Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\'",
    "function Test-Approved($key, $name) {",
    "  $v = (Get-ItemProperty -Path $key -Name $name).$name",
    "  if ($v -is [byte[]] -and $v.Length -gt 0) { return (($v[0] -band 1) -eq 0) }",
    "  return $true",
    "}",
    "$skip = 'PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider'",
    "$items = @()",
    "$runs = @(",
    "  @('HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run', ('HKCU:\\' + $sa + 'Run'), 'reg-user', $true),",
    "  @('HKLM:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run', ('HKLM:\\' + $sa + 'Run'), 'reg-all', $false),",
    "  @('HKLM:\\Software\\WOW6432Node\\Microsoft\\Windows\\CurrentVersion\\Run', ('HKLM:\\' + $sa + 'Run32'), 'reg-all32', $false))",
    "foreach ($r in $runs) {",
    "  $p = Get-ItemProperty $r[0]",
    "  if (-not $p) { continue }",
    "  foreach ($prop in $p.PSObject.Properties) {",
    "    if ($skip -contains $prop.Name) { continue }",
    "    $items += [pscustomobject]@{ name = $prop.Name; label = $prop.Name; command = [string]$prop.Value; source = $r[2];",
    "      approved = $r[1]; enabled = (Test-Approved $r[1] $prop.Name); user = $r[3] }",
    "  }",
    "}",
    "$shell = New-Object -ComObject WScript.Shell",
    "$folders = @(",
    "  @([Environment]::GetFolderPath('Startup'), ('HKCU:\\' + $sa + 'StartupFolder'), 'folder-user', $true),",
    "  @([Environment]::GetFolderPath('CommonStartup'), ('HKLM:\\' + $sa + 'StartupFolder'), 'folder-all', $false))",
    "foreach ($f in $folders) {",
    "  if (-not $f[0]) { continue }",
    "  foreach ($file in Get-ChildItem $f[0] -File) {",
    "    if ($file.Name -eq 'desktop.ini') { continue }",
    "    $target = ''",
    "    if ($file.Extension -eq '.lnk') { $target = $shell.CreateShortcut($file.FullName).TargetPath }",
    "    $items += [pscustomobject]@{ name = $file.Name; label = $file.BaseName; command = $(if ($target) { $target } else { $file.FullName });",
    "      source = $f[2]; approved = $f[1]; enabled = (Test-Approved $f[1] $file.Name); user = $f[3] }",
    "  }",
    "}",
    "$reboot = @()",
    "if (Test-Path 'HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\WindowsUpdate\\Auto Update\\RebootRequired') { $reboot += 'wu' }",
    "if (Test-Path 'HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Component Based Servicing\\RebootPending') { $reboot += 'cbs' }",
    "$av = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct | ForEach-Object {",
    "  $s = [int]$_.productState",
    "  [pscustomobject]@{ name = [string]$_.displayName; on = (@(0x10, 0x11) -contains (($s -shr 8) -band 0xFF)); updated = (($s -band 0xFF) -eq 0) } })",
    "$mp = Get-MpComputerStatus",
    "$def = $null",
    "if ($mp) { $def = [pscustomobject]@{ on = [bool]$mp.AntivirusEnabled; rtp = [bool]$mp.RealTimeProtectionEnabled;",
    "  sigAge = [double]$mp.AntivirusSignatureAge; quickAge = [double]$mp.QuickScanAge; fullAge = [double]$mp.FullScanAge } }",
    "$fw = @(Get-NetFirewallProfile | ForEach-Object { [pscustomobject]@{ name = [string]$_.Name; on = ([string]$_.Enabled -eq 'True') } })",
    "$os = Get-CimInstance Win32_OperatingSystem",
    "$cv = Get-ItemProperty 'HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion'",
    "$hf = Get-HotFix | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1",
    "Out-Framed ([pscustomobject]@{",
    "  reboot = $reboot; av = $av; defender = $def; firewall = $fw; startup = $items;",
    "  os = ([string]$os.Caption).Trim(); build = ([string]$cv.CurrentBuild + '.' + [string]$cv.UBR); release = [string]$cv.DisplayVersion;",
    "  uptimeHours = [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalHours, 1);",
    "  updateDays = $(if ($hf) { [math]::Floor(((Get-Date) - $hf.InstalledOn).TotalDays) } else { -1 });",
    "  updateId = $(if ($hf) { [string]$hf.HotFixID } else { '' }) })"
].join("\n");

// Turns one startup item on or off the way the Task Manager does (a StartupApproved value).
// Only the current user's items can be changed without administrator rights.
function startupToggle(item, enable) {
    var q = function (s) { return "'" + String(s).split("'").join("''") + "'"; };
    return [
        "$k = " + q(item.approved),
        "if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }",
        enable ? "$b = [byte[]](2,0,0,0,0,0,0,0,0,0,0,0)"
               : "$b = [byte[]](3,0,0,0) + [BitConverter]::GetBytes([DateTime]::Now.ToFileTime())",
        "Set-ItemProperty -Path $k -Name " + q(item.name) + " -Value $b -Type Binary"
    ].join("\n");
}

// "Discos": physical disk health (what Windows knows without administrator rights), disk and
// file system errors in the System log of the last 7 days, and LibreHardwareMonitor temperature
// and wear when it is running.
var DISK_HEALTH = [
    "$ErrorActionPreference = 'SilentlyContinue'",
    ASCII_JSON,
    "$letters = @{}",
    "foreach ($p in Get-CimInstance -Namespace root/Microsoft/Windows/Storage -ClassName MSFT_Partition) {",
    "  $l = [string]$p.DriveLetter",
    "  if ($l -match '^[A-Za-z]$') { $letters[[string]$p.DiskNumber] = (@($letters[[string]$p.DiskNumber]) + ($l + ':')) | Where-Object { $_ } }",
    "}",
    "$disks = @(foreach ($d in Get-CimInstance -Namespace root/Microsoft/Windows/Storage -ClassName MSFT_PhysicalDisk) {",
    "  [pscustomobject]@{ id = [string]$d.DeviceId; name = ([string]$d.FriendlyName).Trim(); media = [int]$d.MediaType; bus = [int]$d.BusType;",
    "    size = [double]$d.Size; health = [int]$d.HealthStatus; op = (@($d.OperationalStatus) -join ',');",
    "    letters = (@($letters[[string]$d.DeviceId]) -join ' ') }",
    "})",
    "$since = (Get-Date).AddDays(-7)",
    "$ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'disk', 'Ntfs', 'storahci', 'stornvme', 'iaStorA', 'iaStorAC', 'volmgr'; Level = 1, 2, 3; StartTime = $since })",
    "$events = @($ev | Group-Object ProviderName | ForEach-Object {",
    "  $last = $_.Group | Sort-Object TimeCreated -Descending | Select-Object -First 1",
    "  $msg = ([string]$last.Message -replace '\\s+', ' ')",
    "  [pscustomobject]@{ provider = $_.Name; count = $_.Count; last = $last.TimeCreated.ToString('dd/MM HH:mm'); id = $last.Id;",
    "    text = $(if ($msg.Length -gt 180) { $msg.Substring(0, 180) + '...' } else { $msg }) } })",
    "$lhm = @()",
    "foreach ($n in 'LibreHardwareMonitor', 'OpenHardwareMonitor') {",
    "  $hw = @(Get-CimInstance -Namespace ('root/' + $n) -ClassName Hardware | Where-Object { $_.Identifier -match '^/(hdd|nvme|ssd|ata)' })",
    "  if (-not $hw.Count) { continue }",
    "  $s = @(Get-CimInstance -Namespace ('root/' + $n) -ClassName Sensor | Where-Object { $_.Identifier -match '^/(hdd|nvme|ssd|ata)' })",
    "  foreach ($h in $hw) {",
    "    $mine = @($s | Where-Object { $_.Parent -eq $h.Identifier })",
    "    $t = @($mine | Where-Object { $_.SensorType -eq 'Temperature' } | Select-Object -First 1)",
    "    $life = @($mine | Where-Object { $_.SensorType -eq 'Level' -and $_.Name -match 'Life|Used' } | Select-Object -First 1)",
    "    $lhm += [pscustomobject]@{ name = [string]$h.Name; temp = $(if ($t.Count) { [math]::Round([double]$t[0].Value) } else { $null });",
    "      level = $(if ($life.Count) { [math]::Round([double]$life[0].Value) } else { $null }); levelName = $(if ($life.Count) { [string]$life[0].Name } else { '' }) }",
    "  }",
    "  break",
    "}",
    "Out-Framed ([pscustomobject]@{ disks = $disks; events = $events; sensors = $lhm })"
].join("\n");

// "Copiar diagnóstico": the hardware and system facts people ask for in a help forum. Runs only
// when the button is clicked (about 2 s); the widget turns it into text and copies it.
var DIAGNOSTIC = [
    "$ErrorActionPreference = 'SilentlyContinue'",
    ASCII_JSON,
    "$os = Get-CimInstance Win32_OperatingSystem",
    "$cs = Get-CimInstance Win32_ComputerSystem",
    "$c = @(Get-CimInstance Win32_Processor)[0]",
    "$board = Get-CimInstance Win32_BaseBoard",
    "$bios = Get-CimInstance Win32_BIOS",
    "$mods = @(Get-CimInstance Win32_PhysicalMemory)",
    "$gpus = @()",
    "foreach ($k in Get-ChildItem 'HKLM:\\SYSTEM\\CurrentControlSet\\Control\\Class\\{4d36e968-e325-11ce-bfc1-08002be10318}') {",
    "  $p = Get-ItemProperty $k.PSPath",
    "  $mem = $p.'HardwareInformation.qwMemorySize'",
    "  if (-not $mem) { $mem = $p.'HardwareInformation.MemorySize' }",
    "  if ($mem -is [byte[]]) { $mem = [BitConverter]::ToUInt32($mem, 0) }",
    "  if (-not $p.DriverDesc) { continue }",
    "  $gpus += [pscustomobject]@{ name = [string]$p.DriverDesc; vram = [double]$mem; driver = [string]$p.DriverVersion; date = [string]$p.DriverDate }",
    "}",
    "$vols = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {",
    "  [pscustomobject]@{ letter = [string]$_.DeviceID; size = [double]$_.Size; free = [double]$_.FreeSpace; fs = [string]$_.FileSystem } })",
    "$phys = @(Get-CimInstance -Namespace root/Microsoft/Windows/Storage -ClassName MSFT_PhysicalDisk | ForEach-Object {",
    "  [pscustomobject]@{ name = ([string]$_.FriendlyName).Trim(); media = [int]$_.MediaType; bus = [int]$_.BusType; size = [double]$_.Size; health = [int]$_.HealthStatus } })",
    "$procs = @(Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 8 | ForEach-Object {",
    "  [pscustomobject]@{ name = [string]$_.ProcessName; ws = [double]$_.WorkingSet64 } })",
    "$nets = @(Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' } | ForEach-Object {",
    "  [pscustomobject]@{ name = [string]$_.InterfaceDescription; speed = [string]$_.LinkSpeed } })",
    "$plan = ((powercfg /getactivescheme) -join ' ') -replace '^.*\\(', '' -replace '\\).*$', ''",
    "$rel = Get-ItemProperty 'HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion'",
    "Out-Framed ([pscustomobject]@{",
    "  os = [string]$os.Caption; release = [string]$rel.DisplayVersion; build = ([string]$os.BuildNumber + '.' + [string]$rel.UBR);",
    "  bootHours = [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalHours, 1);",
    "  maker = ([string]$cs.Manufacturer + ' ' + [string]$cs.Model).Trim(); board = ([string]$board.Manufacturer + ' ' + [string]$board.Product).Trim();",
    "  bios = [string]$bios.SMBIOSBIOSVersion;",
    "  cpu = ([string]$c.Name).Trim(); cores = [int]$c.NumberOfCores; threads = [int]$c.NumberOfLogicalProcessors; mhz = [int]$c.MaxClockSpeed;",
    "  ram = [double]$cs.TotalPhysicalMemory; ramFree = [double]$os.FreePhysicalMemory * 1024;",
    "  modules = @($mods | ForEach-Object { [pscustomobject]@{ size = [double]$_.Capacity; speed = [int]$_.ConfiguredClockSpeed; slot = [string]$_.DeviceLocator } });",
    "  gpus = $gpus; volumes = $vols; disks = $phys; procs = $procs; nets = $nets; plan = $plan })"
].join("\n");

// "Limpeza rápida" (Discos tab): what can be cleaned without administrator (user temporary
// files, crash dumps, the Recycle Bin) and, for information, what needs the Disk Cleanup tool.
var CLEAN_SIZES = [
    "$ErrorActionPreference = 'SilentlyContinue'",
    ASCII_JSON,
    "function Measure-Dir($path, $hours) {",
    "  $s = 0.0; $n = 0; $limit = (Get-Date).AddHours(-$hours)",
    "  foreach ($f in Get-ChildItem -LiteralPath $path -Recurse -Force -File) { if ($f.LastWriteTime -lt $limit) { $s += $f.Length; $n++ } }",
    "  [pscustomobject]@{ size = $s; files = $n }",
    "}",
    "$rb = 0.0; $rn = 0",
    "try { $sh = New-Object -ComObject Shell.Application; foreach ($i in $sh.Namespace(10).Items()) { $rb += [double]$i.Size; $rn++ } } catch { }",
    "Out-Framed ([pscustomobject]@{",
    "  temp = (Measure-Dir $env:TEMP 24); dumps = (Measure-Dir (Join-Path $env:LOCALAPPDATA 'CrashDumps') 0);",
    "  recycle = [pscustomobject]@{ size = $rb; files = $rn };",
    "  winTemp = (Measure-Dir (Join-Path $env:windir 'Temp') 0); update = (Measure-Dir (Join-Path $env:windir 'SoftwareDistribution\\Download') 0) })"
].join("\n");

// Action "Abrir LibreHardwareMonitor": looks in the usual places (installers, winget, Downloads,
// Desktop); asks for administrator by itself (its manifest). Not found: opens the download page.
function openLhm(path) {
    var given = String(path || "").replace(/'/g, "");
    return [
        "$ErrorActionPreference = 'SilentlyContinue'",
        "if (Get-Process LibreHardwareMonitor) { exit }",
        "$exe = '" + given + "'",
        "if (-not $exe -or -not (Test-Path -LiteralPath $exe)) {",
        "  $exe = ''",
        "  foreach ($d in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'),",
        "                   (Join-Path $env:LOCALAPPDATA 'Microsoft\\WinGet\\Packages'), (Join-Path $env:USERPROFILE 'Downloads'),",
        "                   (Join-Path $env:USERPROFILE 'Desktop'), 'C:\\Tools')) {",
        "    if (-not $d -or -not (Test-Path -LiteralPath $d)) { continue }",
        "    $f = Get-ChildItem -LiteralPath $d -Filter 'LibreHardwareMonitor.exe' -Recurse -Depth 3 | Select-Object -First 1",
        "    if ($f) { $exe = $f.FullName; break }",
        "  }",
        "}",
        "if ($exe) { Start-Process -FilePath $exe } else { Start-Process 'https://github.com/LibreHardwareMonitor/LibreHardwareMonitor/releases' }"
    ].join("\n");
}

// Action "Liberar memória em espera": empties the standby list (the file cache Windows keeps in
// RAM), the same as RAMMap's "Empty Standby List". Needs administrator, so it runs in an elevated
// PowerShell (UAC prompt) and shows the result in a small window that closes by itself.
var PURGE_STANDBY = [
    "Add-Type -TypeDefinition @'",
    "using System; using System.Runtime.InteropServices;",
    "public static class RsPurge {",
    "  [StructLayout(LayoutKind.Sequential, Pack = 4)] struct TP { public int Count; public long Luid; public int Attr; }",
    "  [DllImport(\"advapi32.dll\")] static extern bool OpenProcessToken(IntPtr h, int acc, out IntPtr tok);",
    "  [DllImport(\"advapi32.dll\")] static extern bool LookupPrivilegeValue(string sys, string name, out long luid);",
    "  [DllImport(\"advapi32.dll\")] static extern bool AdjustTokenPrivileges(IntPtr tok, bool all, ref TP n, int len, IntPtr p, IntPtr r);",
    "  [DllImport(\"kernel32.dll\")] static extern IntPtr GetCurrentProcess();",
    "  [DllImport(\"ntdll.dll\")] static extern int NtSetSystemInformation(int cls, ref int info, int len);",
    "  public static int Run() {",
    "    IntPtr tok; OpenProcessToken(GetCurrentProcess(), 0x28, out tok);",
    "    TP tp = new TP(); tp.Count = 1; tp.Attr = 2;",
    "    LookupPrivilegeValue(null, \"SeProfileSingleProcessPrivilege\", out tp.Luid);",
    "    AdjustTokenPrivileges(tok, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero);",
    "    int cmd = 4;",
    "    return NtSetSystemInformation(80, ref cmd, 4);",
    "  }",
    "}",
    "'@",
    "$before = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)",
    "$status = [RsPurge]::Run()",
    "Start-Sleep -Milliseconds 500",
    "$after = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)",
    "$msg = $(if ($status -eq 0) { 'Memoria livre: ' + $before + ' MB -> ' + $after + ' MB' } else { 'O Windows recusou (codigo 0x' + $status.ToString('X8') + ').' })",
    "[void](New-Object -ComObject WScript.Shell).Popup($msg, 6, 'RAMScan: memoria em espera', 64)"
].join("\n");

// runs a script in a new PowerShell that asks for administrator (UAC)
function elevated(script) {
    return "Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList '-NoProfile','-NonInteractive','-EncodedCommand','" +
           encodeUtf16(script) + "'";
}

// same as kit.js encodePs (this library cannot import kit.js)
function encodeUtf16(text) {
    var B = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    var bytes = [];
    for (var i = 0; i < text.length; ++i) {
        var c = text.charCodeAt(i);
        bytes.push(c & 255, (c >> 8) & 255);
    }
    var out = "";
    for (var j = 0; j < bytes.length; j += 3) {
        var n = (bytes[j] << 16) | ((bytes[j + 1] || 0) << 8) | (bytes[j + 2] || 0);
        out += B.charAt((n >> 18) & 63) + B.charAt((n >> 12) & 63) +
               (j + 1 < bytes.length ? B.charAt((n >> 6) & 63) : "=") +
               (j + 2 < bytes.length ? B.charAt(n & 63) : "=");
    }
    return out;
}

// one cleanup, run with execute after the user confirms; files in use are skipped
var CLEAN = {
    temp: "$limit = (Get-Date).AddHours(-24); Get-ChildItem -LiteralPath $env:TEMP -Recurse -Force -File -ErrorAction SilentlyContinue | " +
          "Where-Object { $_.LastWriteTime -lt $limit } | Remove-Item -Force -ErrorAction SilentlyContinue",
    dumps: "Remove-Item -Path (Join-Path $env:LOCALAPPDATA 'CrashDumps\\*') -Recurse -Force -ErrorAction SilentlyContinue",
    recycle: "Clear-RecycleBin -Force -ErrorAction SilentlyContinue"
};
