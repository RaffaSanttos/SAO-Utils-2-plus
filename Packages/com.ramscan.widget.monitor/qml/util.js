.pragma library

var C = {
    bg:      "#E8101419",
    line:    "#334FC3F7",
    text:    "#ECEFF1",
    dim:     "#90A4AE",
    faint:   "#546E7A",
    accent:  "#4FC3F7",
    warn:    "#FFB300",
    bad:     "#FF5252",
    ok:      "#66BB6A",
    standby: "#5C6BC0",
    modified:"#FF8A65",
    free:    "#263238"
};

var GB = 1024 * 1024 * 1024;
var MB = 1024 * 1024;

// Copies every property of every WMI object into plain JS and returns JSON text.
var DUMP_SCRIPT =
    "const r = [];\n" +
    "for (let i = 0; i < objects.length; i++) {\n" +
    "    const o = objects[i], x = {};\n" +
    "    for (const k in o) x[k] = o[k];\n" +
    "    r.push(x);\n" +
    "}\n" +
    "this.current = JSON.stringify(r);";

// Data source configuration for the WMI Data Extension (com.gpbeta.data.wmi).
// enabled === false returns null, which stops the data source.
function wmi(query, interval, enabled) {
    if (enabled === false)
        return null;
    return {
        mode: 0,
        unit: "",
        interval: interval,
        process: [],
        source: "nvg://wmi.data.gpbeta.com/data",
        value: "query",
        update: { source: "ROOT\\CIMV2", query: query, script: DUMP_SCRIPT }
    };
}

var STATUS = ["nulo", "pronto", "carregando", "ERRO"];

// One diagnostic line for a data source + its raw output.
function describe(label, source, output) {
    var v = source ? source.value : null;
    var st = v ? (STATUS[v.status] || String(v.status)) : "sem valor";
    var r = output ? output.result : undefined;
    var kind = typeof r;
    var snippet = kind === "string" ? r.substr(0, 60) : String(r);
    return label + ": " + st + " · " + kind + (kind === "string" ? " (" + r.length + ")" : "") + " · " + snippet;
}

function parse(text) {
    if (typeof text !== "string" || !text.length)
        return null;
    try {
        return JSON.parse(text);
    } catch (e) {
        return null;
    }
}

function num(v) {
    var n = Number(v);
    return isFinite(n) ? n : 0;
}

function comma(s) {
    return String(s).replace(".", ",");
}

function fmt(bytes) {
    var b = Math.abs(bytes);
    var sign = bytes < 0 ? "−" : "";
    if (b >= 100 * GB) return sign + Math.round(b / GB) + " GB";
    if (b >= GB) return sign + comma((b / GB).toFixed(2)) + " GB";
    if (b >= MB) return sign + Math.round(b / MB) + " MB";
    if (b >= 1024) return sign + Math.round(b / 1024) + " KB";
    return sign + Math.round(b) + " B";
}

function growth(bytes) {
    if (Math.abs(bytes) < MB)
        return "—";
    return (bytes > 0 ? "+" : "") + fmt(bytes);
}

function growthColor(bytes) {
    if (bytes >= 200 * MB) return C.bad;
    if (bytes >= 50 * MB) return C.warn;
    if (bytes <= -50 * MB) return C.ok;
    return C.faint;
}

function pct(ratio) {
    return Math.round(ratio * 100) + "%";
}

function levelColor(ratio, warnAt, badAt) {
    if (ratio >= badAt) return C.bad;
    if (ratio >= warnAt) return C.warn;
    return C.accent;
}

// Column widths shared by the process list header and rows (right-aligned).
var COL = { count: 30, priv: 74, ws: 66, growth: 70 };

// 1234567 -> "1.234.567" (no regex: lookaheads misbehave in this QML engine)
function thousands(n) {
    var neg = n < 0;
    var s = String(Math.round(Math.abs(n)));
    var out = "";
    while (s.length > 3) {
        out = "." + s.slice(-3) + out;
        s = s.slice(0, -3);
    }
    return (neg ? "-" : "") + s + out;
}

function pad(n) {
    return n < 10 ? "0" + n : String(n);
}

// "20261205102652.123456-180" -> "05/12 10:26"
function wmiDate(s) {
    if (!s || String(s).length < 12)
        return "?";
    s = String(s);
    return s.substr(6, 2) + "/" + s.substr(4, 2) + " " + s.substr(8, 2) + ":" + s.substr(10, 2);
}

function clock(d) {
    return pad(d.getHours()) + ":" + pad(d.getMinutes()) + ":" + pad(d.getSeconds());
}

function minutes(ms) {
    var m = Math.round(ms / 60000);
    return m < 1 ? "<1 min" : m + " min";
}

// ---------- process actions ----------

// Ending any of these can crash or log off Windows (or close this widget).
var PROTECTED = ["system", "registry", "smss.exe", "csrss.exe", "wininit.exe", "winlogon.exe",
                 "services.exe", "lsass.exe", "lsaiso.exe", "svchost.exe", "dwm.exe",
                 "fontdrvhost.exe", "memory compression", "secure system", "sao utils.exe"];

function isProtected(name) {
    return PROTECTED.indexOf(String(name || "").toLowerCase()) >= 0;
}

// `sys` is NVG.SystemCall (passed in because a .pragma library cannot import NERvGear).
function openLocation(sys, path) {
    if (path)
        sys.execute("explorer", "/select,\"" + path + "\"");
}

// force = false asks the program to close (like clicking X); true kills it immediately.
function endProcess(sys, pid, force) {
    pid = Math.round(Number(pid));
    if (!(pid > 4))
        return;
    sys.execute("taskkill", "/PID " + pid + (force ? " /F" : ""));
}

var DDR = { 20: "DDR", 21: "DDR2", 24: "DDR3", 26: "DDR4", 34: "DDR5", 35: "LPDDR5" };

function ddrName(code) {
    return DDR[code] || "";
}

// ---------- process list through PowerShell (same code as the toolkit's kit.js / scripts.js) ----------

// Prefixes a time stamp so the output always changes (otherwise two identical outputs in a
// row would not fire resultChanged). Readers skip everything before their own markers.
var STAMPED_READ = "this.current = Date.now() + '\\n' + process.readAll();";

// Data source configuration for the system "custom-command" value: runs a program and
// hands its output to `execute`. persistent = keep the process running (like "ping -t").
function command(program, args, interval, execute, persistent, nonce) {
    return {
        mode: 0, unit: "", interval: interval, process: [], nonce: nonce || 0,
        source: "nvg://system/data#misc", value: "custom-command",
        update: { program: program, arguments: args, directory: "", channel: 0,
                  mode: persistent ? 1 : 0,
                  execute: execute || STAMPED_READ }
    };
}

// Runs a PowerShell script (ASCII only) in its own hidden process. The script should print
// "@@BEGIN", the payload and "@@END"; read it back with takeFramed().
function powershell(script, interval, nonce) {
    return command("powershell.exe",
                   "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand " + encodePs(script),
                   interval, null, false, nonce);
}

// The output may arrive whole or in pieces: keep a buffer and return the payload between
// the markers once it is complete. Returns { buffer, payload } (payload null while incomplete).
function takeFramed(buffer, chunk) {
    var b = String(buffer || "") + String(chunk || "");
    var s = b.lastIndexOf("@@BEGIN");
    if (s > 0)
        b = b.substr(s);
    var e = b.indexOf("@@END");
    if (b.indexOf("@@BEGIN") === 0 && e > 0)
        return { buffer: "", payload: b.substring(7, e).trim() };
    if (b.length > 4 * MB)
        b = "";
    return { buffer: b, payload: null };
}

var B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

// powershell -EncodedCommand wants base64 of UTF-16LE.
function encodePs(text) {
    var bytes = [];
    for (var i = 0; i < text.length; ++i) {
        var c = text.charCodeAt(i);
        bytes.push(c & 255, (c >> 8) & 255);
    }
    var out = "";
    for (var j = 0; j < bytes.length; j += 3) {
        var n = (bytes[j] << 16) | ((bytes[j + 1] || 0) << 8) | (bytes[j + 2] || 0);
        out += B64.charAt((n >> 18) & 63) + B64.charAt((n >> 12) & 63) +
               (j + 1 < bytes.length ? B64.charAt((n >> 6) & 63) : "=") +
               (j + 2 < bytes.length ? B64.charAt(n & 63) : "=");
    }
    return out;
}

var ASCII_JSON = [
    "$ProgressPreference = 'SilentlyContinue'",
    "function Out-Framed($obj) {",
    "  $j = ConvertTo-Json -InputObject @($obj) -Compress -Depth 3",
    "  $j = [regex]::Replace($j, '[^\\x00-\\x7F]', { param($m) '\\u{0:x4}' -f [int][char]$m.Value })",
    "  '@@BEGIN'; $j; '@@END'",
    "}"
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

// CPU Monitor: ONE PowerShell process that stays running (custom-command mode 1) and prints a
// frame every `ms` milliseconds: per-core load, user/kernel/interrupt/DPC split, clock, system
// counters and the processes that used the most CPU since the previous frame. All of it runs
// outside SAO Utils, so the WMI leak does not apply. The loop ends on its own when its parent
// (SAO Utils) is gone.
// Per-process CPU time comes from one NtQuerySystemInformation call (~7 ms): reading
// Get-Process TotalProcessorTime costs ~2 s of CPU per pass (one exception per protected process).
var RS_PROC = [
    "Add-Type -TypeDefinition @'",
    "using System;",
    "using System.Collections.Generic;",
    "using System.Runtime.InteropServices;",
    "public static class RsProc {",
    "  [DllImport(\"ntdll.dll\")] static extern int NtQuerySystemInformation(int c, IntPtr b, int l, out int r);",
    "  static IntPtr buf = IntPtr.Zero; static int size = 0;",
    "  public class P { public int Id; public string Name; public long Cpu; public int Threads; }",
    "  public static List<P> Snap() {",
    "    var list = new List<P>();",
    "    int need;",
    "    for (int tries = 0; ; tries++) {",
    "      if (size == 0) { size = 1 << 20; buf = Marshal.AllocHGlobal(size); }",
    "      if (NtQuerySystemInformation(5, buf, size, out need) == 0) break;",
    "      if (tries == 4) return list;",
    "      Marshal.FreeHGlobal(buf); size = Math.Max(size * 2, need + 65536); buf = Marshal.AllocHGlobal(size);",
    "    }",
    "    long off = 0;",
    "    while (true) {",
    "      IntPtr e = new IntPtr(buf.ToInt64() + off);",
    "      int next = Marshal.ReadInt32(e, 0);",
    "      var p = new P();",
    "      p.Threads = Marshal.ReadInt32(e, 4);",
    "      p.Cpu = Marshal.ReadInt64(e, 40) + Marshal.ReadInt64(e, 48);",
    "      int len = Marshal.ReadInt16(e, 56) & 0xFFFF;",
    "      IntPtr s = Marshal.ReadIntPtr(e, 64);",
    "      p.Name = (len > 0 && s != IntPtr.Zero) ? Marshal.PtrToStringUni(s, len / 2) : \"Idle\";",
    "      p.Id = (int)Marshal.ReadIntPtr(e, 80).ToInt64();",
    "      list.Add(p);",
    "      if (next == 0) break;",
    "      off += next;",
    "    }",
    "    return list;",
    "  }",
    "}",
    "'@"
].join("\n");

function cpuLoop(ms) {
    return [
        "$ErrorActionPreference = 'SilentlyContinue'",
        "$ProgressPreference = 'SilentlyContinue'",
        RS_PROC,
        "$wait = " + Math.max(1000, Math.round(ms)),
        "$cim = New-CimSession",
        "function Send-Frame($obj) {",
        "  $j = ConvertTo-Json -InputObject $obj -Compress -Depth 4",
        "  $j = [regex]::Replace($j, '[^\\x00-\\x7F]', { param($m) '\\u{0:x4}' -f [int][char]$m.Value })",
        "  try {",
        "    [Console]::Out.Write('@@BEGIN' + [char]10 + $j + [char]10 + '@@END' + [char]10)",
        "    [Console]::Out.Flush()",
        "  } catch { exit }",
        "}",
        "$parent = (Get-CimInstance Win32_Process -Filter ('ProcessId=' + $PID)).ParentProcessId",
        "$cpus = @(Get-CimInstance Win32_Processor)",
        "$c = $cpus[0]",
        "$info = [pscustomobject]@{ name = ([string]$c.Name).Trim(); vendor = $c.Manufacturer; sockets = $cpus.Count;",
        "  cores = [int]($cpus | Measure-Object NumberOfCores -Sum).Sum; threads = [int]($cpus | Measure-Object NumberOfLogicalProcessors -Sum).Sum;",
        "  maxMHz = $c.MaxClockSpeed; l2 = $c.L2CacheSize; l3 = $c.L3CacheSize; virt = $c.VirtualizationFirmwareEnabled; self = $PID }",
        "$n = [Environment]::ProcessorCount",
        "$qCores = 'SELECT Name, PercentProcessorTime, PercentUserTime, PercentPrivilegedTime, PercentInterruptTime, PercentDPCTime, ProcessorFrequency, PercentProcessorPerformance FROM Win32_PerfFormattedData_Counters_ProcessorInformation'",
        "$qSys = 'SELECT ProcessorQueueLength, ContextSwitchesPersec, SystemCallsPersec, Processes, Threads, SystemUpTime FROM Win32_PerfFormattedData_PerfOS_System'",
        "$prev = @{}",
        "$sw = [Diagnostics.Stopwatch]::StartNew()",
        "$last = 0",
        "while ($true) {",
        "  $t0 = $sw.ElapsedMilliseconds",
        "  if ($parent -and -not (Get-Process -Id $parent)) { break }",
        "  $cores = @(); $total = $null",
        "  foreach ($p in Get-CimInstance -CimSession $cim -Query $qCores) {",
        "    $o = [pscustomobject]@{ n = [string]$p.Name; t = [int]$p.PercentProcessorTime; u = [int]$p.PercentUserTime; k = [int]$p.PercentPrivilegedTime;",
        "      i = [int]$p.PercentInterruptTime; d = [int]$p.PercentDPCTime; f = [int]$p.ProcessorFrequency; perf = [int]$p.PercentProcessorPerformance }",
        "    if ($p.Name -eq '_Total') { $total = $o } elseif ($p.Name -notlike '*_Total') { $cores += $o }",
        "  }",
        "  $cores = @($cores | Sort-Object { [int]($_.n.Split(',')[0]) }, { [int]($_.n.Split(',')[1]) })",
        "  $s = Get-CimInstance -CimSession $cim -Query $qSys | Select-Object -First 1",
        "  $now = $sw.ElapsedMilliseconds; $dt = [math]::Max(1, $now - $last); $last = $now",
        "  $cur = @{}; $agg = @{}; $selfMs = 0",
        "  foreach ($p in [RsProc]::Snap()) {",
        "    $cur[$p.Id] = $p.Cpu",
        "    if ($p.Id -eq 0 -or -not $prev.ContainsKey($p.Id)) { continue }",
        "    $d = ($p.Cpu - $prev[$p.Id]) / 10000",
        "    if ($p.Id -eq $PID) { $selfMs = $d }",
        "    if ($d -le 0) { continue }",
        "    $k = $p.Name -replace '[.]exe$', ''",
        "    $a = $agg[$k]",
        "    if (-not $a) { $a = [pscustomobject]@{ name = $k; ms = 0.0; count = 0; pid = $p.Id; top = 0.0; threads = 0 }; $agg[$k] = $a }",
        "    $a.ms += $d; $a.count++; $a.threads += $p.Threads",
        "    if ($d -gt $a.top) { $a.top = $d; $a.pid = $p.Id }",
        "  }",
        "  $first = $prev.Count -eq 0",
        "  $prev = $cur",
        "  $top = @($agg.Values | Sort-Object ms -Descending | Select-Object -First 12 | ForEach-Object {",
        "    [pscustomobject]@{ name = $_.name; pid = $_.pid; count = $_.count; threads = $_.threads; cpu = [math]::Round(100 * $_.ms / ($dt * $n), 1) } })",
        "  Send-Frame ([pscustomobject]@{ info = $info; total = $total; cores = $cores; top = $top; first = $first;",
        "    self = [math]::Round(100 * $selfMs / ($dt * $n), 2); interval = $dt;",
        "    sys = [pscustomobject]@{ queue = [int]$s.ProcessorQueueLength; ctx = [double]$s.ContextSwitchesPersec; calls = [double]$s.SystemCallsPersec;",
        "      procs = [int]$s.Processes; threads = [int]$s.Threads; uptime = [double]$s.SystemUpTime } })",
        "  $rest = $wait - ($sw.ElapsedMilliseconds - $t0)",
        "  if ($rest -gt 50) { Start-Sleep -Milliseconds $rest }",
        "}"
    ].join("\n");
}
