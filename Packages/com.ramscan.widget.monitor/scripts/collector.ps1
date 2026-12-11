# RAMScan shared collector: CPU, GPU, processes and sensors, one frame every $Interval ms.
#
# Started (and kept running) by the "Sensores RAMScan" data source (qml/MonitorData.qml) through
# the custom-command data source in persistent mode; the CPU, GPU and RAM monitors read its frames.
# Frames on stdout:
#   @@BEGIN {"tick","info","cpu","gpu","sensors"} @@END            every tick
#   @@BEGIN P[ Win32_Process-like list ] @@END                       every 3rd tick
# Per-process numbers come from NtQuerySystemInformation(5) and the counters from PDH (English
# names, so the Windows language does not matter): no WMI query per tick. Temperatures come from
# LibreHardwareMonitor / OpenHardwareMonitor when one of them is running.
# The loop ends when SAO Utils (the parent process) is gone or stdout is closed.
# Keep this file ASCII only (Windows PowerShell 5.1 reads BOM-less files in the ANSI code page).
#
# Test in a terminal:  powershell -NoProfile -ExecutionPolicy Bypass -File collector.ps1 2000
param([int]$Interval = 2000)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
public static class RsMon {
  [DllImport("ntdll.dll")] static extern int NtQuerySystemInformation(int c, IntPtr b, int l, out int r);
  [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(int a, bool i, int pid);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h, int f, StringBuilder s, ref int n);
  [DllImport("pdh.dll", CharSet = CharSet.Unicode)] static extern int PdhOpenQuery(string src, IntPtr user, out IntPtr q);
  [DllImport("pdh.dll", CharSet = CharSet.Unicode)] static extern int PdhAddEnglishCounter(IntPtr q, string path, IntPtr user, out IntPtr c);
  [DllImport("pdh.dll")] static extern int PdhCollectQueryData(IntPtr q);
  [DllImport("pdh.dll", CharSet = CharSet.Unicode)] static extern int PdhGetFormattedCounterArray(IntPtr c, int fmt, ref int size, out int count, IntPtr buf);

  public class P { public int Id, Parent, Threads, Handles; public string Name; public long Cpu, Created, Ws, Priv; }
  static IntPtr buf = IntPtr.Zero; static int size = 0;
  static CultureInfo inv = CultureInfo.InvariantCulture;
  // last numbers, for the game session summary
  public static double LastCpu, LastCoreMax, LastGpu, LastDed;

  // ----- Steam game running: HKCU\Software\Valve\Steam\Apps\<id>\Running = 1 -----
  // 877280 / 786520 = SAO Utils itself, 431960 = Wallpaper Engine, 228980 = Steamworks redistributables
  static string[] notGames = { "877280", "786520", "431960", "228980" };
  public static string Game() {
    using (var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey("Software\\Valve\\Steam\\Apps")) {
      if (k == null) return "";
      foreach (var id in k.GetSubKeyNames()) {
        if (Array.IndexOf(notGames, id) >= 0) continue;
        using (var a = k.OpenSubKey(id)) {
          if (a == null) continue;
          object r = a.GetValue("Running");
          if (r is int && (int)r == 1) return id + "|" + (a.GetValue("Name") as string ?? "");
        }
      }
    }
    return "";
  }

  // ----- processes -----
  public static List<P> Snap() {
    var list = new List<P>(); int need;
    for (int tries = 0; ; tries++) {
      if (size == 0) { size = 1 << 20; buf = Marshal.AllocHGlobal(size); }
      if (NtQuerySystemInformation(5, buf, size, out need) == 0) break;
      if (tries == 4) return list;
      Marshal.FreeHGlobal(buf); size = Math.Max(size * 2, need + 65536); buf = Marshal.AllocHGlobal(size);
    }
    long off = 0;
    while (true) {
      IntPtr e = new IntPtr(buf.ToInt64() + off);
      int next = Marshal.ReadInt32(e, 0);
      var p = new P();
      p.Threads = Marshal.ReadInt32(e, 4);
      p.Created = Marshal.ReadInt64(e, 32);
      p.Cpu = Marshal.ReadInt64(e, 40) + Marshal.ReadInt64(e, 48);
      int len = Marshal.ReadInt16(e, 56) & 0xFFFF;
      IntPtr s = Marshal.ReadIntPtr(e, 64);
      p.Id = (int)Marshal.ReadIntPtr(e, 80).ToInt64();
      p.Name = (len > 0 && s != IntPtr.Zero) ? Marshal.PtrToStringUni(s, len / 2) : (p.Id == 0 ? "System Idle Process" : "?");
      p.Parent = (int)Marshal.ReadIntPtr(e, 88).ToInt64();
      p.Handles = Marshal.ReadInt32(e, 96);
      p.Ws = Marshal.ReadInt64(e, 144);
      p.Priv = Marshal.ReadInt64(e, 200);
      list.Add(p);
      if (next == 0) break;
      off += next;
    }
    return list;
  }

  static Dictionary<string, string> paths = new Dictionary<string, string>();
  static string PathOf(P p) {
    string key = p.Id + ":" + p.Created, v;
    if (paths.TryGetValue(key, out v)) return v;
    v = "";
    if (p.Id > 4) {
      IntPtr h = OpenProcess(0x1000, false, p.Id);
      if (h != IntPtr.Zero) {
        var sb = new StringBuilder(1024); int n = sb.Capacity;
        if (QueryFullProcessImageName(h, 0, sb, ref n)) v = sb.ToString();
        CloseHandle(h);
      }
    }
    paths[key] = v;
    return v;
  }

  // ----- JSON (ASCII only, everything else escaped) -----
  static void Str(StringBuilder b, string s) {
    b.Append((char)34);
    foreach (char ch in s ?? "") {
      if (ch == (char)34 || ch == (char)92) { b.Append((char)92); b.Append(ch); }
      else if (ch < 32 || ch > 126) { b.Append((char)92); b.Append('u'); b.Append(((int)ch).ToString("x4")); }
      else b.Append(ch);
    }
    b.Append((char)34);
  }
  static string D(double v, int digits) { return Math.Round(v, digits).ToString(inv); }
  static string Base(string name) { return name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ? name.Substring(0, name.Length - 4) : name; }

  // Same fields as Win32_Process (what the RAM Monitor already reads).
  public static string ProcessJson(List<P> list) {
    var b = new StringBuilder(list.Count * 240);
    var keep = new Dictionary<string, string>();
    b.Append('[');
    for (int i = 0; i < list.Count; i++) {
      P p = list[i];
      string path = PathOf(p);
      keep[p.Id + ":" + p.Created] = path;
      if (i > 0) b.Append(',');
      b.Append("{\"ProcessId\":").Append(p.Id.ToString(inv)).Append(",\"ParentProcessId\":").Append(p.Parent.ToString(inv));
      b.Append(",\"Name\":"); Str(b, p.Name);
      b.Append(",\"WorkingSetSize\":").Append(p.Ws.ToString(inv)).Append(",\"PrivatePageCount\":").Append(p.Priv.ToString(inv));
      b.Append(",\"ThreadCount\":").Append(p.Threads.ToString(inv)).Append(",\"HandleCount\":").Append(p.Handles.ToString(inv));
      b.Append(",\"ExecutablePath\":"); Str(b, path);
      b.Append(",\"CreationDate\":"); Str(b, p.Created > 0 ? DateTime.FromFileTime(p.Created).ToString("yyyyMMddHHmmss", inv) : "");
      b.Append('}');
    }
    b.Append(']');
    paths = keep;
    return b.ToString();
  }

  // ----- PDH counters -----
  static IntPtr query = IntPtr.Zero;
  static Dictionary<string, IntPtr> counters = new Dictionary<string, IntPtr>();
  public static bool Add(string key, string path) {
    if (query == IntPtr.Zero && PdhOpenQuery(null, IntPtr.Zero, out query) != 0) return false;
    IntPtr c;
    if (PdhAddEnglishCounter(query, path, IntPtr.Zero, out c) != 0) return false;
    counters[key] = c;
    return true;
  }
  public static void Collect() { if (query != IntPtr.Zero) PdhCollectQueryData(query); }
  static Dictionary<string, double> Read(string key) {
    var r = new Dictionary<string, double>();
    IntPtr c;
    if (!counters.TryGetValue(key, out c)) return r;
    int sz = 0, count;
    PdhGetFormattedCounterArray(c, 0x8200, ref sz, out count, IntPtr.Zero);
    if (sz <= 0) return r;
    IntPtr b = Marshal.AllocHGlobal(sz);
    try {
      if (PdhGetFormattedCounterArray(c, 0x8200, ref sz, out count, b) != 0) return r;
      int item = IntPtr.Size == 8 ? 24 : 20;
      for (int i = 0; i < count; i++) {
        IntPtr e = new IntPtr(b.ToInt64() + (long)i * item);
        int st = Marshal.ReadInt32(e, IntPtr.Size);
        if (st != 0 && st != 1) continue;
        string name = Marshal.PtrToStringUni(Marshal.ReadIntPtr(e, 0)) ?? "";
        r[name] = BitConverter.Int64BitsToDouble(Marshal.ReadInt64(e, IntPtr.Size + 8));
      }
    } finally { Marshal.FreeHGlobal(b); }
    return r;
  }
  static double One(string key) { foreach (var v in Read(key).Values) return v; return 0; }

  public static void Init() {
    string pi = "\\Processor Information(*)\\";
    Add("pt", pi + "% Processor Time"); Add("pu", pi + "% User Time"); Add("pk", pi + "% Privileged Time");
    Add("pi", pi + "% Interrupt Time"); Add("pd", pi + "% DPC Time"); Add("pf", pi + "Processor Frequency");
    Add("pp", pi + "% Processor Performance");
    Add("sq", "\\System\\Processor Queue Length"); Add("sc", "\\System\\Context Switches/sec");
    Add("ss", "\\System\\System Calls/sec"); Add("sp", "\\System\\Processes");
    Add("sth", "\\System\\Threads"); Add("su", "\\System\\System Up Time");
    Add("eng", "\\GPU Engine(*)\\Utilization Percentage");
    Add("ded", "\\GPU Adapter Memory(*)\\Dedicated Usage"); Add("shr", "\\GPU Adapter Memory(*)\\Shared Usage");
    Add("pded", "\\GPU Process Memory(*)\\Dedicated Usage");
    Collect();
  }

  // ----- CPU -----
  static Dictionary<int, long> prevCpu = null;
  static Stopwatch clock = Stopwatch.StartNew();
  static long lastTick = 0;
  static int CoreKey(string n, int part) { var a = n.Split(','); int v; return a.Length > part && int.TryParse(a[part], out v) ? v : 0; }
  static double Get(Dictionary<string, double> d, string k) { double v; return d.TryGetValue(k, out v) ? v : 0; }
  static void Cpu(StringBuilder b, string name, Dictionary<string, double>[] c) {
    b.Append("{\"n\":"); Str(b, name);
    b.Append(",\"t\":").Append(D(Math.Min(100, Get(c[0], name)), 0));
    b.Append(",\"u\":").Append(D(Math.Min(100, Get(c[1], name)), 0));
    b.Append(",\"k\":").Append(D(Math.Min(100, Get(c[2], name)), 0));
    b.Append(",\"i\":").Append(D(Get(c[3], name), 1));
    b.Append(",\"d\":").Append(D(Get(c[4], name), 1));
    b.Append(",\"f\":").Append(D(Get(c[5], name), 0));
    b.Append(",\"perf\":").Append(D(Get(c[6], name), 0)).Append('}');
  }
  public static string CpuJson(List<P> list, int self) {
    long now = clock.ElapsedMilliseconds; double dt = Math.Max(1, now - lastTick); lastTick = now;
    int n = Environment.ProcessorCount;
    bool first = prevCpu == null;
    var cur = new Dictionary<int, long>();
    var agg = new Dictionary<string, double[]>();
    double selfMs = 0;
    foreach (var p in list) {
      cur[p.Id] = p.Cpu;
      long pv;
      if (p.Id == 0 || first || !prevCpu.TryGetValue(p.Id, out pv)) continue;
      double d = (p.Cpu - pv) / 10000.0;
      if (p.Id == self) selfMs = d;
      if (d <= 0) continue;
      string k = Base(p.Name); double[] a;
      if (!agg.TryGetValue(k, out a)) { a = new double[5]; agg[k] = a; }
      a[0] += d; a[1] += 1; a[4] += p.Threads;
      if (d > a[3]) { a[3] = d; a[2] = p.Id; }
    }
    prevCpu = cur;
    var c = new Dictionary<string, double>[] { Read("pt"), Read("pu"), Read("pk"), Read("pi"), Read("pd"), Read("pf"), Read("pp") };
    var names = new List<string>();
    foreach (var k in c[0].Keys) if (k.IndexOf("_Total") < 0) names.Add(k);
    names.Sort((x, y) => { int s = CoreKey(x, 0).CompareTo(CoreKey(y, 0)); return s != 0 ? s : CoreKey(x, 1).CompareTo(CoreKey(y, 1)); });
    LastCpu = Math.Min(100, Get(c[0], "_Total")); LastCoreMax = 0;
    foreach (var nm in names) LastCoreMax = Math.Max(LastCoreMax, Math.Min(100, Get(c[0], nm)));
    var b = new StringBuilder(4096);
    b.Append("{\"total\":"); Cpu(b, "_Total", c);
    b.Append(",\"cores\":[");
    for (int i = 0; i < names.Count; i++) { if (i > 0) b.Append(','); Cpu(b, names[i], c); }
    b.Append("],\"top\":[");
    var keys = new List<string>(agg.Keys);
    keys.Sort((x, y) => agg[y][0].CompareTo(agg[x][0]));
    for (int i = 0; i < keys.Count && i < 12; i++) {
      double[] a = agg[keys[i]];
      if (i > 0) b.Append(',');
      b.Append("{\"name\":"); Str(b, keys[i]);
      b.Append(",\"pid\":").Append(D(a[2], 0)).Append(",\"count\":").Append(D(a[1], 0));
      b.Append(",\"threads\":").Append(D(a[4], 0)).Append(",\"cpu\":").Append(D(100 * a[0] / (dt * n), 1)).Append('}');
    }
    b.Append("],\"first\":").Append(first ? "true" : "false");
    b.Append(",\"self\":").Append(D(100 * selfMs / (dt * n), 2)).Append(",\"interval\":").Append(D(dt, 0));
    b.Append(",\"sys\":{\"queue\":").Append(D(One("sq"), 0)).Append(",\"ctx\":").Append(D(One("sc"), 0));
    b.Append(",\"calls\":").Append(D(One("ss"), 0)).Append(",\"procs\":").Append(D(One("sp"), 0));
    b.Append(",\"threads\":").Append(D(One("sth"), 0)).Append(",\"uptime\":").Append(D(One("su"), 0)).Append("}}");
    return b.ToString();
  }

  // ----- GPU (the same numbers as the Task Manager) -----
  static int PidOf(string n) {
    int a = n.IndexOf("pid_"), l = n.IndexOf("_luid"); int v;
    return a >= 0 && l > a && int.TryParse(n.Substring(a + 4, l - a - 4), out v) ? v : -1;
  }
  static string Kind(string t) {
    if (t.IndexOf("Compute", StringComparison.OrdinalIgnoreCase) >= 0 || t.IndexOf("Cuda", StringComparison.OrdinalIgnoreCase) >= 0) return "Compute";
    if (t.StartsWith("Graphics", StringComparison.OrdinalIgnoreCase)) return "3D";
    string k = t.TrimEnd('0', '1', '2', '3', '4', '5', '6', '7', '8', '9', ' ', '_');
    return k == "Timer" || k == "Security" || k == "" ? "" : k;
  }
  public static string GpuJson(List<P> list) {
    var names = new Dictionary<int, string>();
    foreach (var p in list) names[p.Id] = Base(p.Name);
    var engTotal = new Dictionary<string, double>(); var engKind = new Dictionary<string, string>();
    var pidUtil = new Dictionary<int, double>();
    foreach (var kv in Read("eng")) {
      string n = kv.Key; int l = n.IndexOf("luid_"), t = n.IndexOf("engtype_");
      if (l < 0 || t < 0) continue;
      string ek = n.Substring(l); double v = kv.Value, cur;
      engTotal.TryGetValue(ek, out cur); engTotal[ek] = cur + v; engKind[ek] = Kind(n.Substring(t + 8));
      int pid = PidOf(n);
      if (pid > 0 && (!pidUtil.TryGetValue(pid, out cur) || v > cur)) pidUtil[pid] = v;
    }
    var kinds = new Dictionary<string, double>(); double util = 0;
    foreach (var kv in engTotal) {
      string k = engKind[kv.Key]; if (k == "") continue;
      double v = Math.Min(100, kv.Value), cur;
      if (!kinds.TryGetValue(k, out cur) || v > cur) kinds[k] = v;
      if (v > util) util = v;
    }
    var ded = Read("ded"); var shr = Read("shr");
    string best = null; double bestDed = -1, bestShr = 0;
    foreach (var kv in ded) if (kv.Value > bestDed) { bestDed = kv.Value; best = kv.Key; }
    if (best != null) shr.TryGetValue(best, out bestShr);
    var pidVram = new Dictionary<int, double>();
    foreach (var kv in Read("pded")) {
      int pid = PidOf(kv.Key); double cur;
      if (pid <= 0) continue;
      pidVram.TryGetValue(pid, out cur); pidVram[pid] = cur + kv.Value;
    }
    // group by name: [util, vram, count, top pid, top util]
    var agg = new Dictionary<string, double[]>();
    var pids = new HashSet<int>(pidUtil.Keys); pids.UnionWith(pidVram.Keys);
    foreach (int pid in pids) {
      string nm; if (!names.TryGetValue(pid, out nm)) continue;
      double u, m; pidUtil.TryGetValue(pid, out u); pidVram.TryGetValue(pid, out m);
      if (u <= 0 && m < 1048576) continue;
      double[] a; if (!agg.TryGetValue(nm, out a)) { a = new double[5]; a[3] = pid; a[4] = -1; agg[nm] = a; }
      a[0] += u; a[1] += m; a[2] += 1;
      if (u > a[4]) { a[4] = u; a[3] = pid; }
    }
    var keys = new List<string>(agg.Keys);
    keys.Sort((x, y) => { int s = agg[y][0].CompareTo(agg[x][0]); return s != 0 ? s : agg[y][1].CompareTo(agg[x][1]); });
    var b = new StringBuilder(2048);
    LastGpu = util; LastDed = Math.Max(0, bestDed);
    b.Append("{\"util\":").Append(D(util, 1)).Append(",\"engines\":{");
    bool firstKind = true;
    foreach (var kv in kinds) { if (!firstKind) b.Append(','); firstKind = false; Str(b, kv.Key); b.Append(':').Append(D(kv.Value, 1)); }
    b.Append("},\"ded\":").Append(D(Math.Max(0, bestDed), 0)).Append(",\"shr\":").Append(D(bestShr, 0));
    b.Append(",\"adapters\":").Append(ded.Count.ToString(inv)).Append(",\"procs\":[");
    for (int i = 0; i < keys.Count && i < 12; i++) {
      double[] a = agg[keys[i]];
      if (i > 0) b.Append(',');
      b.Append("{\"name\":"); Str(b, keys[i]);
      b.Append(",\"pid\":").Append(D(a[3], 0)).Append(",\"count\":").Append(D(a[2], 0));
      b.Append(",\"util\":").Append(D(Math.Min(100, a[0]), 1)).Append(",\"vram\":").Append(D(a[1], 0)).Append('}');
    }
    b.Append("]}");
    return b.ToString();
  }
}
'@
$wait = [math]::Max(1000, $Interval)
$cim = New-CimSession
function ConvertTo-Ascii($obj) {
  $j = ConvertTo-Json -InputObject $obj -Compress -Depth 4
  [regex]::Replace($j, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
}
function Send-Frame($text) {
  try {
    [Console]::Out.Write('@@BEGIN' + [char]10 + $text + [char]10 + '@@END' + [char]10)
    [Console]::Out.Flush()
  } catch { exit }
}
$parent = (Get-CimInstance Win32_Process -Filter ('ProcessId=' + $PID)).ParentProcessId
$cpus = @(Get-CimInstance Win32_Processor)
$c = $cpus[0]
$cpuInfo = [pscustomobject]@{ name = ([string]$c.Name).Trim(); vendor = $c.Manufacturer; sockets = $cpus.Count;
  cores = [int]($cpus | Measure-Object NumberOfCores -Sum).Sum; threads = [int]($cpus | Measure-Object NumberOfLogicalProcessors -Sum).Sum;
  maxMHz = $c.MaxClockSpeed; l2 = $c.L2CacheSize; l3 = $c.L3CacheSize; virt = $c.VirtualizationFirmwareEnabled; self = $PID }
$gpus = @()
foreach ($k in Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}') {
  $p = Get-ItemProperty $k.PSPath
  $mem = $p.'HardwareInformation.qwMemorySize'
  if (-not $mem) { $mem = $p.'HardwareInformation.MemorySize' }
  if ($mem -is [byte[]]) { $mem = [BitConverter]::ToUInt32($mem, 0) }
  if (-not $p.DriverDesc -or -not ($mem -as [double])) { continue }
  $gpus += [pscustomobject]@{ name = [string]$p.DriverDesc; vram = [double]$mem; driver = [string]$p.DriverVersion; date = [string]$p.DriverDate }
}
$gpus = @($gpus | Sort-Object vram -Descending)
$info = ConvertTo-Ascii ([pscustomobject]@{ cpu = $cpuInfo; gpus = $gpus })
[RsMon]::Init()
function Find-Sensors {
  foreach ($n in 'LibreHardwareMonitor', 'OpenHardwareMonitor') {
    if (Get-CimInstance -CimSession $cim -Namespace root -ClassName __NAMESPACE -Filter ("Name='" + $n + "'")) { return 'root/' + $n }
  }
  return ''
}
function Pick($list, $type, $pattern, $names) {
  $c = @($list | Where-Object { $_.SensorType -eq $type -and $_.Identifier -match $pattern -and $_.Value -ne $null })
  foreach ($n in $names) { $m = @($c | Where-Object { $_.Name -eq $n }); if ($m.Count) { return [math]::Round([double]$m[0].Value, 1) } }
  if ($c.Count) { return [math]::Round([double](($c | Measure-Object Value -Maximum).Maximum), 1) }
  return $null
}
function Read-Sensors($ns) {
  $s = @(Get-CimInstance -CimSession $cim -Namespace $ns -Query "SELECT Identifier, Name, SensorType, Value FROM Sensor WHERE SensorType='Temperature' OR SensorType='Clock' OR SensorType='Fan' OR SensorType='Power'")
  if (-not $s.Count) { $script:cpuTemp = 0; $script:gpuTemp = 0; return 'null' }
  $cpu = '^/(intel|amd)cpu'; $gpu = '^/gpu'
  $o = [pscustomobject]@{ src = $ns.Substring(5);
    cpu = (Pick $s 'Temperature' $cpu @('CPU Package', 'Core (Tctl/Tdie)', 'Core (Tdie)', 'Core (Tctl)', 'Core Max', 'Core Average'));
    cpuPower = (Pick $s 'Power' $cpu @('CPU Package', 'Package'));
    gpu = (Pick $s 'Temperature' $gpu @('GPU Core', 'GPU Temperature'));
    gpuHot = (Pick $s 'Temperature' $gpu @('GPU Hot Spot'));
    gpuClock = (Pick $s 'Clock' $gpu @('GPU Core'));
    gpuMemClock = (Pick $s 'Clock' $gpu @('GPU Memory'));
    gpuFan = (Pick $s 'Fan' $gpu @('GPU Fan', 'GPU Fan 1'));
    gpuPower = (Pick $s 'Power' $gpu @('GPU Package', 'GPU Power', 'GPU Total', 'GPU Core')) }
  $script:cpuTemp = [double]$o.cpu; $script:gpuTemp = [double]$o.gpu
  ConvertTo-Ascii $o
}

# ----- game sessions -----
# While a Steam game runs, every tick adds to the session numbers (and pings 1.1.1.1); when it
# closes, a summary goes to %LOCALAPPDATA%\RAMScan\sessions.json (the last 20 only) and out as a
# "S{...}" frame. Only one collector records sessions (named mutex), in case two are running.
$recorder = $false
try {
  $mutex = New-Object Threading.Mutex($false, 'Local\RAMScanSessions')
  try { $recorder = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $recorder = $true }
} catch { $recorder = $true }
$dataDir = Join-Path $env:LOCALAPPDATA 'RAMScan'
$sessionsFile = Join-Path $dataDir 'sessions.json'
$sessions = @()
if (Test-Path $sessionsFile) { $sessions = @(Get-Content $sessionsFile -Raw | ConvertFrom-Json | ForEach-Object { $_ }) }
$sessionsJson = ConvertTo-Ascii @($sessions)
$pinger = New-Object Net.NetworkInformation.Ping
$game = $null; $gameJson = 'null'; $cpuTemp = 0; $gpuTemp = 0

function New-Session($id, $name) {
  [pscustomobject]@{ id = $id; name = $name; start = [DateTimeOffset]::Now.ToUnixTimeMilliseconds(); n = 0;
    cpu = 0.0; cpuMax = 0.0; core = 0.0; gpu = 0.0; gpuMax = 0.0; vramMax = 0.0; cpuTemp = 0.0; gpuTemp = 0.0;
    pingSum = 0.0; pingOk = 0; pingLost = 0; gpuBound = 0; cpuBound = 0; vramFull = 0; capped = 0 }
}

function Add-Sample($g) {
  $g.n++
  $c = [RsMon]::LastCpu; $k = [RsMon]::LastCoreMax; $u = [RsMon]::LastGpu; $m = [RsMon]::LastDed
  $g.cpu += $c; $g.core += $k; $g.gpu += $u
  if ($c -gt $g.cpuMax) { $g.cpuMax = $c }
  if ($u -gt $g.gpuMax) { $g.gpuMax = $u }
  if ($m -gt $g.vramMax) { $g.vramMax = $m }
  if ($cpuTemp -gt $g.cpuTemp) { $g.cpuTemp = $cpuTemp }
  if ($gpuTemp -gt $g.gpuTemp) { $g.gpuTemp = $gpuTemp }
  if ($u -ge 92) { $g.gpuBound++ }
  elseif ($u -lt 75 -and $k -ge 90) { $g.cpuBound++ }
  elseif ($u -lt 60 -and $c -lt 60 -and $k -lt 85) { $g.capped++ }
  if ($vramTotal -gt 0 -and $m / $vramTotal -ge 0.95) { $g.vramFull++ }
  try {
    $r = $pinger.Send('1.1.1.1', 800)
    if ($r.Status -eq 'Success') { $g.pingSum += $r.RoundtripTime; $g.pingOk++ } else { $g.pingLost++ }
  } catch { $g.pingLost++ }
}

function Close-Session($g) {
  $seconds = [math]::Round(([DateTimeOffset]::Now.ToUnixTimeMilliseconds() - $g.start) / 1000)
  if ($g.n -lt 5 -or $seconds -lt 120) { return }
  $n = [double]$g.n
  $verdict = 'mixed'; $best = 0.4
  foreach ($v in @(@('vram', $g.vramFull), @('gpu', $g.gpuBound), @('cpu', $g.cpuBound), @('capped', $g.capped))) {
    if ($v[1] / $n -ge $best) { $verdict = $v[0]; $best = $v[1] / $n }
  }
  $pings = $g.pingOk + $g.pingLost
  $sum = [pscustomobject]@{ id = $g.id; name = $g.name; start = $g.start; seconds = $seconds;
    cpuAvg = [math]::Round($g.cpu / $n); cpuMax = [math]::Round($g.cpuMax); coreAvg = [math]::Round($g.core / $n);
    gpuAvg = [math]::Round($g.gpu / $n); gpuMax = [math]::Round($g.gpuMax); vramMax = $g.vramMax; vramTotal = $vramTotal;
    cpuTemp = [math]::Round($g.cpuTemp); gpuTemp = [math]::Round($g.gpuTemp);
    pingAvg = $(if ($g.pingOk) { [math]::Round($g.pingSum / $g.pingOk) } else { -1 });
    pingLoss = $(if ($pings) { [math]::Round(100 * $g.pingLost / $pings, 1) } else { 0 });
    verdict = $verdict; shares = [pscustomobject]@{ gpu = [math]::Round(100 * $g.gpuBound / $n); cpu = [math]::Round(100 * $g.cpuBound / $n);
      vram = [math]::Round(100 * $g.vramFull / $n); capped = [math]::Round(100 * $g.capped / $n) } }
  $script:sessions = @(@($sum) + @($script:sessions) | Select-Object -First 20)
  try {
    if (-not (Test-Path $dataDir)) { New-Item -ItemType Directory -Path $dataDir -Force | Out-Null }
    Set-Content -Path $sessionsFile -Value (ConvertTo-Json -InputObject @($script:sessions) -Depth 4) -Encoding UTF8
  } catch { }
  $script:sessionsJson = ConvertTo-Ascii @($script:sessions)
  Send-Frame ('S' + (ConvertTo-Ascii $sum))
}

$vramTotal = $(if ($gpus.Count) { [double]$gpus[0].vram } else { 0 })
$ns = ''; $sensors = 'null'
$sw = [Diagnostics.Stopwatch]::StartNew()
$tick = 0
while ($true) {
  $t0 = $sw.ElapsedMilliseconds
  if ($parent -and -not (Get-Process -Id $parent)) { break }
  [RsMon]::Collect()
  $list = [RsMon]::Snap()
  $cpuJson = [RsMon]::CpuJson($list, $PID)
  $gpuJson = [RsMon]::GpuJson($list)
  # light mode while a game runs: sensors every 20 s instead of 10, process list every 30 s instead of 6
  $light = $game -ne $null
  if ($tick % 30 -eq 0) { $ns = Find-Sensors }
  if (-not $ns) { $sensors = 'null'; $cpuTemp = 0; $gpuTemp = 0 } elseif ($tick % $(if ($light) { 10 } else { 5 }) -eq 0) { $sensors = Read-Sensors $ns }
  if ($tick % 5 -eq 0) {
    $g = [RsMon]::Game()
    $gid = $(if ($g) { $g.Split('|')[0] } else { '' })
    if ($game -and $game.id -ne $gid) {
      if ($recorder) { Close-Session $game }
      $game = $null
    }
    if ($gid -and -not $game) { $game = New-Session $gid ($g.Substring($gid.Length + 1)) }
  }
  if ($game) {
    if ($recorder) { Add-Sample $game }
    $gameJson = ConvertTo-Ascii ([pscustomobject]@{ id = $game.id; name = $game.name; start = $game.start; recorder = $recorder })
  } else {
    $gameJson = 'null'
  }
  Send-Frame ('{"tick":' + $tick + ',"info":' + $info + ',"cpu":' + $cpuJson + ',"gpu":' + $gpuJson + ',"sensors":' + $sensors +
              ',"game":' + $gameJson + $(if ($tick % 5 -eq 0) { ',"sessions":' + $sessionsJson } else { '' }) + '}')
  if ($tick % $(if ($light) { 15 } else { 3 }) -eq 0) { Send-Frame ('P' + [RsMon]::ProcessJson($list)) }
  $tick++
  $rest = $wait - ($sw.ElapsedMilliseconds - $t0)
  if ($rest -gt 50) { Start-Sleep -Milliseconds $rest }
}
