.pragma library

// Shared helpers for the RAMScan toolkit (same palette as the RAM Monitor).

var C = {
    bg:      "#E8101419",
    panel:   "#1A222A",
    line:    "#334FC3F7",
    text:    "#ECEFF1",
    dim:     "#90A4AE",
    faint:   "#546E7A",
    accent:  "#4FC3F7",
    warn:    "#FFB300",
    bad:     "#FF5252",
    ok:      "#66BB6A",
    track:   "#263238"
};

// Messages between the "Ações do PC" action and the widgets (a .pragma library is shared by
// everything in the QML engine). healthRequest: Date.now() of the last "Verificar saúde agora".
var bus = { healthRequest: 0, healthWidgets: 0 };

var GB = 1024 * 1024 * 1024;
var MB = 1024 * 1024;

var DUMP_SCRIPT =
    "const r = [];\n" +
    "for (let i = 0; i < objects.length; i++) {\n" +
    "    const o = objects[i], x = {};\n" +
    "    for (const k in o) x[k] = o[k];\n" +
    "    r.push(x);\n" +
    "}\n" +
    "this.current = JSON.stringify(r);";

// Data source configuration for the WMI Data Extension (com.gpbeta.data.wmi).
// Small queries only: big ones (Win32_Process) leak inside the extension (see notes/descobertas.md).
function wmi(query, interval, enabled) {
    if (enabled === false)
        return null;
    return {
        mode: 0, unit: "", interval: interval, process: [],
        source: "nvg://wmi.data.gpbeta.com/data", value: "query",
        update: { source: "ROOT\\CIMV2", query: query, script: DUMP_SCRIPT }
    };
}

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

function pad(n) {
    return n < 10 ? "0" + n : String(n);
}

function comma(s) {
    return String(s).replace(".", ",");
}

function fmt(bytes) {
    var b = Math.abs(bytes);
    if (b >= 1000 * GB)
        return comma((bytes / (1024 * GB)).toFixed(2)) + " TB";
    if (b >= GB)
        return comma((bytes / GB).toFixed(b >= 100 * GB ? 0 : 1)) + " GB";
    if (b >= MB)
        return Math.round(bytes / MB) + " MB";
    return Math.round(bytes / 1024) + " KB";
}

// bytes per second -> "12,3 Mbit/s" style (network people think in bits)
function rate(bytesPerSec) {
    var bits = bytesPerSec * 8;
    if (bits >= 1e9)
        return comma((bits / 1e9).toFixed(2)) + " Gbit/s";
    if (bits >= 1e6)
        return comma((bits / 1e6).toFixed(1)) + " Mbit/s";
    if (bits >= 1e3)
        return Math.round(bits / 1e3) + " kbit/s";
    return Math.round(bits) + " bit/s";
}

function pct(r) {
    return Math.round(r * 100) + "%";
}

// "há 3 dias" from a unix time in seconds
function ago(unixSeconds) {
    if (!(unixSeconds > 0))
        return "nunca jogado";
    var s = Date.now() / 1000 - unixSeconds;
    if (s < 3600)
        return "jogado agora há pouco";
    if (s < 86400)
        return "jogado há " + Math.round(s / 3600) + " h";
    var d = Math.round(s / 86400);
    if (d < 60)
        return "jogado há " + d + (d === 1 ? " dia" : " dias");
    var m = Math.round(d / 30);
    if (m < 24)
        return "jogado há " + m + (m === 1 ? " mês" : " meses");
    return "jogado há " + Math.round(m / 12) + " anos";
}

function mmss(totalSeconds) {
    var s = Math.max(0, Math.round(totalSeconds));
    return pad(Math.floor(s / 60)) + ":" + pad(s % 60);
}

function fileUrl(path) {
    if (!path)
        return "";
    return "file:///" + String(path).replace(/\\/g, "/");
}

function severity(ratio, warnAt, badAt) {
    return ratio >= badAt ? C.bad : ratio >= warnAt ? C.warn : C.accent;
}
