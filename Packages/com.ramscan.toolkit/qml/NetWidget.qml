import QtQuick 2.12
import QtQuick.Controls 2.12

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "kit.js" as K

// "Rede e Disco": latency (one "ping -t" kept running), packet loss, download/upload and the
// free space of every local drive, with a popup when a drive gets almost full.
T.Widget {
    id: widget

    title: "Rede e Disco"
    solid: true
    resizable: true

    implicitWidth: 300
    implicitHeight: 330

    readonly property string host: settings.host ?? "google.com"
    readonly property bool alerts: settings.alerts ?? true
    readonly property int historyLength: 60

    property var pings: []          // last 60 results: ms, or -1 for a lost packet
    property real lastPing: -1
    property real down: 0
    property real up: 0
    property var disks: []
    property var warnedDisks: ({})

    readonly property real loss: {
        if (!pings.length)
            return 0;
        let lost = 0;
        for (let i = 0; i < pings.length; ++i)
            if (pings[i] < 0)
                ++lost;
        return lost / pings.length;
    }
    readonly property real average: {
        let sum = 0, n = 0;
        for (let i = 0; i < pings.length; ++i)
            if (pings[i] >= 0) { sum += pings[i]; ++n; }
        return n ? sum / n : -1;
    }

    menu: Menu {
        Menu {
            title: "Medir latência até"
            MenuItem { text: (widget.host === "google.com" ? "● " : "○ ") + "google.com"; onTriggered: widget.setHost("google.com") }
            MenuItem { text: (widget.host === "1.1.1.1" ? "● " : "○ ") + "1.1.1.1 (Cloudflare)"; onTriggered: widget.setHost("1.1.1.1") }
            MenuItem { text: (widget.host === "8.8.8.8" ? "● " : "○ ") + "8.8.8.8 (Google DNS)"; onTriggered: widget.setHost("8.8.8.8") }
            MenuItem { text: (widget.host === "192.168.0.1" ? "● " : "○ ") + "192.168.0.1 (roteador)"; onTriggered: widget.setHost("192.168.0.1") }
            MenuItem { text: (widget.host === "192.168.1.1" ? "● " : "○ ") + "192.168.1.1 (roteador)"; onTriggered: widget.setHost("192.168.1.1") }
        }
        MenuItem {
            text: (widget.alerts ? "☑ " : "☐ ") + "Avisar quando um disco estiver quase cheio"
            onTriggered: widget.settings.alerts = !widget.alerts
        }
        MenuItem { text: "Abrir Limpeza de Disco"; onTriggered: NVG.SystemCall.execute("cleanmgr", "") }
    }

    function setHost(h) {
        settings.host = h;
        pings = [];
        lastPing = -1;
    }

    function pushPing(ms) {
        const a = pings.slice();
        a.push(ms);
        while (a.length > historyLength)
            a.shift();
        pings = a;
        lastPing = ms;
        chart.requestPaint();
    }

    // Works with the Portuguese ("tempo=12ms", "tempo<1ms") and English ("time=12ms") output.
    function onPingOutput(text) {
        const lines = String(text).split(/\r?\n/);
        for (let i = 1; i < lines.length; ++i) {   // line 0 is the time stamp
            const line = lines[i].trim();
            if (!line || line.slice(-1) === ":")
                continue;
            if (/TTL=/i.test(line)) {
                const m = line.match(/[=<](\d+)\s*ms/i);
                pushPing(m ? Number(m[1]) : 0);
            } else if (line.indexOf("=") < 0) {
                pushPing(-1);                          // timeout / unreachable
            }
        }
    }

    function checkDisks() {
        if (!alerts)
            return;
        for (let i = 0; i < disks.length; ++i) {
            const d = disks[i];
            const free = d.size > 0 ? d.free / d.size : 1;
            if (free < 0.1 && !warnedDisks[d.id]) {
                warnedDisks[d.id] = true;
                NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
                NVG.SystemCall.messageBox({ title: "Disco " + d.id + " quase cheio",
                                            text: "Livre: " + K.fmt(d.free) + " de " + K.fmt(d.size) + " (" + K.pct(free) + ").\n" +
                                                  "Botão direito no widget → Abrir Limpeza de Disco.",
                                            modal: false });
            }
        }
    }

    NVG.DataSource {
        id: dsPing
        configuration: K.command("ping.exe", widget.host + " -t", 1000, null, true)
    }
    NVG.DataSourceRawOutput {
        source: dsPing
        onResultChanged: widget.onPingOutput(result)
    }

    NVG.DataSource {
        id: dsNet
        configuration: K.wmi("SELECT Name, BytesReceivedPersec, BytesSentPersec FROM Win32_PerfFormattedData_Tcpip_NetworkInterface", 2000)
    }
    NVG.DataSourceRawOutput {
        source: dsNet
        onResultChanged: {
            const a = K.parse(result) || [];
            let d = 0, u = 0;
            for (let i = 0; i < a.length; ++i) {
                if (/isatap|loopback|teredo/i.test(String(a[i].Name)))
                    continue;
                d += K.num(a[i].BytesReceivedPersec);
                u += K.num(a[i].BytesSentPersec);
            }
            widget.down = d;
            widget.up = u;
        }
    }

    NVG.DataSource {
        id: dsDisks
        configuration: K.wmi("SELECT DeviceID, VolumeName, Size, FreeSpace FROM Win32_LogicalDisk WHERE DriveType = 3", 60000)
    }
    NVG.DataSourceRawOutput {
        source: dsDisks
        onResultChanged: {
            const a = K.parse(result) || [];
            widget.disks = a.map(o => ({ id: String(o.DeviceID), label: String(o.VolumeName || ""),
                                         size: K.num(o.Size), free: K.num(o.FreeSpace) }))
                            .sort((x, y) => x.id.localeCompare(y.id));
            widget.checkDisks();
        }
    }

    // ---------- view ----------

    Rectangle {
        anchors.fill: parent
        color: K.C.bg
        border.color: K.C.line
        radius: 4
    }

    Flickable {
        id: scroller
        anchors.fill: parent
        anchors.margins: 14
        clip: true
        contentWidth: width
        contentHeight: body.height
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: body
            width: scroller.width
            spacing: 8

            Item {
                width: parent.width
                height: 34

                Text {
                    text: "REDE"
                    color: K.C.text
                    font.pixelSize: 18
                    font.bold: true
                    font.letterSpacing: 2
                }
                Text {
                    y: 22
                    text: "latência até " + widget.host
                    color: K.C.faint
                    font.pixelSize: 10
                }
                Text {
                    anchors.right: parent.right
                    text: widget.lastPing < 0 ? (widget.pings.length ? "sem resposta" : "…") : widget.lastPing + " ms"
                    color: widget.lastPing < 0 ? K.C.bad : widget.lastPing >= 150 ? K.C.warn : K.C.ok
                    font.pixelSize: 22
                    font.bold: true
                }
            }

            Canvas {
                id: chart
                width: parent.width
                height: 46
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    ctx.fillStyle = K.C.panel;
                    ctx.fillRect(0, 0, width, height);
                    const p = widget.pings;
                    if (!p.length)
                        return;
                    let max = 50;
                    for (let i = 0; i < p.length; ++i)
                        max = Math.max(max, p[i]);
                    const step = width / (widget.historyLength - 1);
                    const x0 = width - (p.length - 1) * step;
                    ctx.strokeStyle = K.C.accent;
                    ctx.lineWidth = 1.5;
                    ctx.beginPath();
                    let open = false;
                    for (let i = 0; i < p.length; ++i) {
                        const x = x0 + i * step;
                        if (p[i] < 0) {
                            ctx.fillStyle = K.C.bad;
                            ctx.fillRect(x - 1, 0, 2, height);
                            open = false;
                            continue;
                        }
                        const y = height - 3 - (p[i] / max) * (height - 6);
                        if (open) ctx.lineTo(x, y); else ctx.moveTo(x, y);
                        open = true;
                    }
                    ctx.stroke();
                }
            }

            Text {
                width: parent.width
                text: "média " + (widget.average < 0 ? "—" : Math.round(widget.average) + " ms") +
                      "   ·   perda " + K.pct(widget.loss) + " (últimos " + widget.pings.length + " s)"
                color: widget.loss > 0.05 ? K.C.warn : K.C.dim
                font.pixelSize: 11
            }

            Row {
                width: parent.width
                spacing: 10
                Repeater {
                    model: 2
                    delegate: Rectangle {
                        width: (body.width - 10) / 2
                        height: 42
                        color: K.C.panel
                        radius: 3
                        Text {
                            x: 8; y: 5
                            text: index === 0 ? "▼ DOWNLOAD" : "▲ UPLOAD"
                            color: K.C.faint
                            font.pixelSize: 9
                            font.bold: true
                        }
                        Text {
                            x: 8; y: 19
                            text: K.rate(index === 0 ? widget.down : widget.up)
                            color: K.C.text
                            font.pixelSize: 15
                            font.bold: true
                        }
                    }
                }
            }

            Item { width: 1; height: 4 }

            Text {
                text: "DISCOS"
                color: K.C.text
                font.pixelSize: 18
                font.bold: true
                font.letterSpacing: 2
            }

            Repeater {
                model: widget.disks.length
                delegate: Column {
                    readonly property var d: widget.disks[index] || ({ id: "", label: "", size: 0, free: 0 })
                    readonly property real used: d.size > 0 ? 1 - d.free / d.size : 0
                    width: body.width
                    spacing: 3

                    Item {
                        width: parent.width
                        height: 15
                        Text {
                            text: d.id + (d.label ? "  " + d.label : "")
                            color: K.C.text
                            font.pixelSize: 12
                            font.bold: true
                        }
                        Text {
                            anchors.right: parent.right
                            text: K.fmt(d.free) + " livres de " + K.fmt(d.size)
                            color: used >= 0.9 ? K.C.bad : K.C.dim
                            font.pixelSize: 11
                        }
                    }
                    Rectangle {
                        width: parent.width
                        height: 6
                        radius: 3
                        color: K.C.track
                        Rectangle {
                            width: parent.width * used
                            height: parent.height
                            radius: 3
                            color: K.severity(used, 0.8, 0.9)
                        }
                    }
                }
            }
        }
    }
}
