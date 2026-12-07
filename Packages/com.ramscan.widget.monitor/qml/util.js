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
