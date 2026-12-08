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
