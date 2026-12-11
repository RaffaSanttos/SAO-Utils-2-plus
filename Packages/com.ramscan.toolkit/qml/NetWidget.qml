import QtQuick 2.12
import QtQuick.Controls 2.12

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "kit.js" as K
import "scripts.js" as S

// "Rede e Disco", three tabs:
//   Rede      latency (one "ping -t" kept running), packet loss, download/upload;
//   Latência  the last 5 minutes of ping in detail: min/avg/max, p95, jitter, spikes, loss,
//             a histogram and a verdict for online games; the host can be typed in;
//   Discos    free space of every drive (popup when almost full) and the health of the physical
//             disks (Windows status, disk errors in the System log, LibreHardwareMonitor
//             temperature and wear), checked by one PowerShell run every 30 min.
T.Widget {
    id: widget

    title: "Rede e Disco"
    solid: true
    resizable: true

    implicitWidth: 320
    implicitHeight: 380

    readonly property int tab: settings.tab ?? 0
    readonly property string host: settings.host ?? "google.com"
    readonly property bool alerts: settings.alerts ?? true
    readonly property int shortLength: 60      // the small chart on the "Rede" tab
    readonly property int historyLength: 300   // 5 minutes for the "Latência" tab

    property var pings: []          // last 300 results: ms, or -1 for a lost packet
    property var pingTimes: []      // Date.now() of each result (for "último pico às …")
    property real lastPing: -1
    property real down: 0
    property real up: 0
    property var disks: []
    property var warnedDisks: ({})
    property var health: null       // { disks, events, sensors }
    property string healthBuffer: ""
    property int healthNonce: 0
    property string healthAt: ""
    property var warnedHealth: ({})
    // quick cleanup (Discos tab): measured only on demand (~20 s for a big TEMP folder)
    property var clean: null        // { temp, dumps, recycle, winTemp, update: { size, files } }
    property string cleanBuffer: ""
    property int cleanNonce: 0
    property bool cleanBusy: false
    property string cleanAt: ""
    readonly property var cleanItems: [
        { key: "temp", label: "Arquivos temporários (mais de 24 h)", hint: "pasta TEMP do seu usuário; arquivos em uso ficam" },
        { key: "dumps", label: "Relatórios de travamento", hint: "CrashDumps: cópias da memória de programas que fecharam com erro" },
        { key: "recycle", label: "Lixeira", hint: "esvazia a lixeira de todos os discos" }
    ]

    // ---------- latency statistics (all from `pings`) ----------
    readonly property var recent: pings.slice(-shortLength)
    readonly property var stats: {
        const p = pings;
        const ok = [];
        let lost = 0, jitterSum = 0, jitterN = 0, prev = -1;
        for (let i = 0; i < p.length; ++i) {
            if (p[i] < 0) {
                ++lost;
                prev = -1;
                continue;
            }
            ok.push(p[i]);
            if (prev >= 0) {
                jitterSum += Math.abs(p[i] - prev);
                ++jitterN;
            }
            prev = p[i];
        }
        const sorted = ok.slice().sort((a, b) => a - b);
        const n = sorted.length;
        let sum = 0;
        for (let i = 0; i < n; ++i)
            sum += sorted[i];
        const median = n ? sorted[Math.floor(n / 2)] : 0;
        const spikeAt = median * 2 + 30;
        let spikes = 0, lastSpike = -1;
        for (let i = 0; i < p.length; ++i)
            if (p[i] >= 0 && p[i] > spikeAt) { ++spikes; lastSpike = i; }
        const buckets = [0, 0, 0, 0, 0, lost];   // <20, 20-50, 50-100, 100-150, >150, lost
        for (let i = 0; i < n; ++i) {
            const v = sorted[i];
            buckets[v < 20 ? 0 : v < 50 ? 1 : v < 100 ? 2 : v < 150 ? 3 : 4]++;
        }
        return {
            count: p.length, ok: n, lost: lost, loss: p.length ? lost / p.length : 0,
            min: n ? sorted[0] : -1, max: n ? sorted[n - 1] : -1, avg: n ? sum / n : -1, median: n ? median : -1,
            p95: n ? sorted[Math.min(n - 1, Math.floor(n * 0.95))] : -1,
            jitter: jitterN ? jitterSum / jitterN : -1,
            spikes: spikes, spikeAt: spikeAt,
            lastSpike: lastSpike >= 0 && pingTimes[lastSpike] ? new Date(pingTimes[lastSpike]) : null,
            buckets: buckets
        };
    }
    readonly property real loss: {
        const r = recent;
        let lost = 0;
        for (let i = 0; i < r.length; ++i)
            if (r[i] < 0)
                ++lost;
        return r.length ? lost / r.length : 0;
    }
    readonly property real average: {
        const r = recent;
        let sum = 0, n = 0;
        for (let i = 0; i < r.length; ++i)
            if (r[i] >= 0) { sum += r[i]; ++n; }
        return n ? sum / n : -1;
    }

    // verdict for online games: { text, color, detail }
    readonly property var verdict: {
        const s = stats;
        if (s.count < 20)
            return { text: "MEDINDO", color: K.C.dim, detail: "Precisa de uns 20 segundos de medição." };
        if (s.loss >= 0.05 || s.avg > 150 || s.jitter > 40)
            return { text: "RUIM", color: K.C.bad,
                     detail: s.loss >= 0.05 ? "Perda de pacotes alta: no jogo isso vira teleporte e tiro que não conta." :
                             s.avg > 150 ? "Latência alta: ações chegam atrasadas ao servidor." :
                                           "A latência varia muito (jitter alto): o jogo fica imprevisível." };
        if (s.loss > 0 || s.avg > 80 || s.jitter > 15 || s.spikes > s.count * 0.03)
            return { text: "INSTÁVEL", color: K.C.warn,
                     detail: s.loss > 0 ? "Alguns pacotes se perderam nos últimos minutos." :
                             s.jitter > 15 ? "A latência oscila: Wi-Fi, download em segundo plano ou rede cheia." :
                             s.spikes > s.count * 0.03 ? "Picos frequentes: algo usa a rede de vez em quando (atualizações, nuvem)." :
                                                         "Latência um pouco alta para jogos competitivos." };
        if (s.avg > 40)
            return { text: "BOA", color: K.C.ok, detail: "Boa para a maioria dos jogos online." };
        return { text: "ÓTIMA", color: K.C.ok, detail: "Baixa e estável: ótima para jogos competitivos." };
    }

    readonly property color verdictColor: verdict.color

    menu: Menu {
        Menu {
            title: "Medir latência até"
            MenuItem { text: (widget.host === "google.com" ? "● " : "○ ") + "google.com"; onTriggered: widget.setHost("google.com") }
            MenuItem { text: (widget.host === "1.1.1.1" ? "● " : "○ ") + "1.1.1.1 (Cloudflare)"; onTriggered: widget.setHost("1.1.1.1") }
            MenuItem { text: (widget.host === "8.8.8.8" ? "● " : "○ ") + "8.8.8.8 (Google DNS)"; onTriggered: widget.setHost("8.8.8.8") }
            MenuItem { text: (widget.host === "192.168.0.1" ? "● " : "○ ") + "192.168.0.1 (roteador)"; onTriggered: widget.setHost("192.168.0.1") }
            MenuItem { text: (widget.host === "192.168.1.1" ? "● " : "○ ") + "192.168.1.1 (roteador)"; onTriggered: widget.setHost("192.168.1.1") }
            MenuItem { text: "Outro endereço… (aba Latência)"; onTriggered: widget.settings.tab = 1 }
        }
        MenuItem {
            text: (widget.alerts ? "☑ " : "☐ ") + "Avisar quando um disco estiver quase cheio ou com problema"
            onTriggered: widget.settings.alerts = !widget.alerts
        }
        MenuItem { text: "Verificar a saúde dos discos agora"; onTriggered: widget.checkHealth() }
        MenuSeparator {}
        MenuItem { text: "Abrir Limpeza de Disco"; onTriggered: NVG.SystemCall.execute("cleanmgr", "") }
        MenuItem { text: "Abrir Gerenciamento de Disco"; onTriggered: NVG.SystemCall.execute("mmc", "diskmgmt.msc") }
    }

    function setHost(h) {
        h = String(h || "").trim();
        // a host name or address only: no spaces or switches reach the ping command line
        if (!/^[A-Za-z0-9.:\-]+$/.test(h) || h.charAt(0) === "-")
            return false;
        settings.host = h;
        pings = [];
        pingTimes = [];
        lastPing = -1;
        chart.requestPaint();
        bigChart.requestPaint();
        return true;
    }

    function pushPing(ms) {
        const a = pings.slice(), t = pingTimes.slice();
        a.push(ms);
        t.push(Date.now());
        while (a.length > historyLength) {
            a.shift();
            t.shift();
        }
        pings = a;
        pingTimes = t;
        lastPing = ms;
        if (tab === 0)
            chart.requestPaint();
        else if (tab === 1)
            bigChart.requestPaint();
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

    function checkHealth() {
        healthBuffer = "";
        healthNonce = healthNonce + 1;
    }

    // ---------- disk health helpers ----------
    function mediaName(m) {
        return { 3: "HD", 4: "SSD", 5: "SCM" }[m] || "disco";
    }
    function busName(b) {
        return { 1: "SCSI", 3: "ATA", 6: "Fibre", 7: "USB", 8: "RAID", 9: "iSCSI", 10: "SAS", 11: "SATA", 12: "SD", 13: "MMC",
                 17: "NVMe" }[b] || "";
    }
    // HealthStatus: 0 healthy, 1 warning, 2 unhealthy, 5 unknown
    function diskState(d) {
        if (d.health === 2)
            return { text: "COM DEFEITO", color: K.C.bad, level: 3 };
        if (d.health === 1)
            return { text: "ATENÇÃO", color: K.C.warn, level: 2 };
        if (String(d.op) !== "2" && String(d.op) !== "")
            return { text: "ESTADO " + d.op, color: K.C.warn, level: 2 };
        if (d.health === 0)
            return { text: "SAUDÁVEL", color: K.C.ok, level: 0 };
        return { text: "DESCONHECIDO", color: K.C.dim, level: 1 };
    }
    // LibreHardwareMonitor entry whose name looks like this disk ("ATA KINGSTON SA400S3" ~ "KINGSTON SA400S3…")
    function sensorFor(d) {
        const list = health && health.sensors ? health.sensors : [];
        const key = String(d.name).replace(/^ATA\s+/i, "").toLowerCase().substr(0, 12);
        for (let i = 0; i < list.length; ++i)
            if (String(list[i].name).toLowerCase().indexOf(key) >= 0)
                return list[i];
        return null;
    }
    readonly property int diskEvents: {
        const e = health && health.events ? health.events : [];
        let n = 0;
        for (let i = 0; i < e.length; ++i)
            n += e[i].count;
        return n;
    }

    function warnHealth() {
        if (!alerts || !health)
            return;
        const list = health.disks || [];
        for (let i = 0; i < list.length; ++i) {
            const st = diskState(list[i]);
            if (st.level >= 2 && !warnedHealth[list[i].id]) {
                warnedHealth[list[i].id] = true;
                NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
                NVG.SystemCall.messageBox({ title: "Disco " + list[i].name + ": " + st.text.toLowerCase(),
                                            text: "O Windows marcou este disco como " + st.text.toLowerCase() + ". Faça backup do que importa nele.",
                                            modal: false });
            }
        }
    }

    // ---------- data ----------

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

    NVG.DataSource {
        id: dsHealth
        configuration: K.powershell(S.DISK_HEALTH, 30 * 60 * 1000, widget.healthNonce)
    }
    NVG.DataSourceRawOutput {
        source: dsHealth
        onResultChanged: {
            const r = K.takeFramed(widget.healthBuffer, result);
            widget.healthBuffer = r.buffer;
            if (r.payload === null)
                return;
            const a = K.parse(r.payload);
            if (!a || !a.length)
                return;
            widget.health = a[0];
            const d = new Date();
            widget.healthAt = K.pad(d.getHours()) + ":" + K.pad(d.getMinutes());
            widget.warnHealth();
        }
    }

    function measureClean() {
        if (cleanBusy)
            return;
        cleanBusy = true;
        cleanBuffer = "";
        cleanNonce = cleanNonce + 1;
    }

    function cleanSize(key) {
        return clean && clean[key] ? K.num(clean[key].size) : 0;
    }

    function askClean(item) {
        const size = cleanSize(item.key);
        try {
            const r = NVG.SystemCall.messageBox({
                title: "Limpar " + item.label.toLowerCase() + "?",
                text: "Libera cerca de " + K.fmt(size) + ". Não dá para desfazer.\n" + item.hint + ".",
                modal: true });
            if (r && typeof r.then === "function")
                r.then(function () {
                    NVG.SystemCall.execute("powershell.exe", "-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand " +
                                           K.encodePs(S.CLEAN[item.key]));
                    widget.cleanBusy = false;
                    remeasure.restart();
                }, function () {});
        } catch (e) {
            console.warn("messageBox indisponível:", e);
        }
    }

    Timer {
        id: remeasure
        interval: 8000
        onTriggered: widget.measureClean()
    }

    NVG.DataSource {
        id: dsClean
        configuration: widget.cleanNonce ? K.powershell(S.CLEAN_SIZES, 24 * 3600 * 1000, widget.cleanNonce) : null
    }
    NVG.DataSourceRawOutput {
        source: dsClean
        onResultChanged: {
            const r = K.takeFramed(widget.cleanBuffer, result);
            widget.cleanBuffer = r.buffer;
            if (r.payload === null)
                return;
            const a = K.parse(r.payload);
            widget.cleanBusy = false;
            if (!a || !a.length)
                return;
            widget.clean = a[0];
            const d = new Date();
            widget.cleanAt = K.pad(d.getHours()) + ":" + K.pad(d.getMinutes());
        }
    }

    onTabChanged: {
        if (tab === 0)
            chart.requestPaint();
        else if (tab === 1)
            bigChart.requestPaint();
    }

    // ---------- view ----------

    Rectangle {
        anchors.fill: parent
        color: K.C.bg
        border.color: K.C.line
        radius: 4
    }

    Column {
        id: header
        x: 14
        y: 10
        width: parent.width - 28
        spacing: 8

        Item {
            width: parent.width
            height: 34

            Text {
                text: ["REDE", "LATÊNCIA", "DISCOS"][Math.min(2, widget.tab)]
                color: K.C.text
                font.pixelSize: 18
                font.bold: true
                font.letterSpacing: 2
            }
            Text {
                y: 22
                width: parent.width - 100
                elide: Text.ElideRight
                text: widget.tab === 2 ? (widget.healthAt ? "saúde verificada às " + widget.healthAt : "verificando a saúde dos discos…")
                                       : "até " + widget.host
                color: K.C.faint
                font.pixelSize: 10
            }
            Text {
                anchors.right: parent.right
                visible: widget.tab !== 2
                text: widget.lastPing < 0 ? (widget.pings.length ? "sem resposta" : "…") : widget.lastPing + " ms"
                color: widget.lastPing < 0 ? K.C.bad : widget.lastPing >= 150 ? K.C.warn : K.C.ok
                font.pixelSize: 22
                font.bold: true
            }
        }

        Row {
            width: parent.width
            spacing: 2

            Repeater {
                model: 3
                delegate: Rectangle {
                    readonly property bool current: widget.tab === index
                    width: (header.width - 4) / 3
                    height: 22
                    radius: 2
                    color: current ? "#334FC3F7" : (tabMouse.containsMouse ? "#14FFFFFF" : "#0AFFFFFF")
                    border.color: current ? K.C.accent : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: ["Rede", "Latência", "Discos"][index]
                        color: parent.current ? K.C.accent : K.C.dim
                        font.pixelSize: 11
                        font.bold: parent.current
                    }
                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: widget.settings.tab = index
                    }
                }
            }
        }
    }

    Flickable {
        id: scroller
        x: 14
        anchors.top: header.bottom
        anchors.topMargin: 8
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        width: parent.width - 28
        clip: true
        contentWidth: width
        contentHeight: [pageNet, pageLatency, pageDisks][Math.min(2, widget.tab)].height
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: scroller.contentHeight > scroller.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }

        // ======================= REDE =======================
        Column {
            id: pageNet
            width: scroller.width - 8
            spacing: 8
            visible: widget.tab === 0

            Canvas {
                id: chart
                width: parent.width
                height: 46
                onWidthChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    ctx.fillStyle = K.C.panel;
                    ctx.fillRect(0, 0, width, height);
                    const p = widget.recent;
                    if (!p.length)
                        return;
                    let max = 50;
                    for (let i = 0; i < p.length; ++i)
                        max = Math.max(max, p[i]);
                    const step = width / (widget.shortLength - 1);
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
                      "   ·   perda " + K.pct(widget.loss) + " (últimos " + widget.recent.length + " s)"
                color: widget.loss > 0.05 ? K.C.warn : K.C.dim
                font.pixelSize: 11
            }

            Row {
                width: parent.width
                spacing: 10
                Repeater {
                    model: 2
                    delegate: Rectangle {
                        width: (pageNet.width - 10) / 2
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

            // short summary of the latency tab
            Rectangle {
                width: parent.width
                height: 30
                radius: 3
                color: K.C.panel

                Text {
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Para jogos: "
                    color: K.C.dim
                    font.pixelSize: 11
                }
                Text {
                    x: 74
                    anchors.verticalCenter: parent.verticalCenter
                    text: widget.verdict.text
                    color: widget.verdict.color
                    font.pixelSize: 12
                    font.bold: true
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: "detalhes ›"
                    color: K.C.accent
                    font.pixelSize: 10
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: widget.settings.tab = 1
                }
            }
        }

        // ======================= LATÊNCIA =======================
        Column {
            id: pageLatency
            width: scroller.width - 8
            spacing: 8
            visible: widget.tab === 1

            // host input
            Row {
                width: parent.width
                spacing: 6

                Rectangle {
                    width: parent.width - 66
                    height: 24
                    radius: 3
                    color: K.C.panel
                    border.color: hostInput.activeFocus ? K.C.accent : K.C.line

                    TextInput {
                        id: hostInput
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        color: K.C.text
                        font.pixelSize: 12
                        clip: true
                        selectByMouse: true
                        text: widget.host
                        onAccepted: {
                            if (!widget.setHost(text))
                                text = widget.host;
                            focus = false;
                        }
                        Keys.onEscapePressed: { text = widget.host; focus = false; }
                    }
                }
                Rectangle {
                    width: 60
                    height: 24
                    radius: 3
                    color: goMouse.containsMouse ? "#334FC3F7" : "transparent"
                    border.color: K.C.accent
                    Text {
                        anchors.centerIn: parent
                        text: "Medir"
                        color: K.C.accent
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: goMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!widget.setHost(hostInput.text))
                                hostInput.text = widget.host;
                        }
                    }
                }
            }

            Text {
                width: parent.width
                text: "Endereço ou IP (o do servidor do seu jogo, o roteador, 1.1.1.1…). Enter para medir."
                color: K.C.faint
                font.pixelSize: 9
                wrapMode: Text.WordWrap
            }

            Rectangle {
                width: parent.width
                height: verdictText.implicitHeight + 30
                radius: 3
                color: Qt.rgba(widget.verdictColor.r, widget.verdictColor.g, widget.verdictColor.b, 0.12)
                border.color: widget.verdict.color

                Text {
                    x: 10
                    y: 6
                    text: "PARA JOGOS ONLINE: " + widget.verdict.text
                    color: widget.verdict.color
                    font.pixelSize: 12
                    font.bold: true
                }
                Text {
                    id: verdictText
                    x: 10
                    y: 23
                    width: parent.width - 20
                    text: widget.verdict.detail
                    color: K.C.text
                    font.pixelSize: 10
                    wrapMode: Text.WordWrap
                }
            }

            // 5-minute chart, with the spike threshold
            Canvas {
                id: bigChart
                width: parent.width
                height: 80
                onWidthChanged: requestPaint()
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
                    const yOf = v => height - 3 - (v / max) * (height - 6);
                    const s = widget.stats;
                    if (s.ok > 10 && s.spikeAt < max) {
                        ctx.strokeStyle = "#55FFB300";
                        ctx.lineWidth = 1;
                        ctx.beginPath();
                        ctx.moveTo(0, Math.round(yOf(s.spikeAt)) + 0.5);
                        ctx.lineTo(width, Math.round(yOf(s.spikeAt)) + 0.5);
                        ctx.stroke();
                    }
                    const step = width / (widget.historyLength - 1);
                    const x0 = width - (p.length - 1) * step;
                    ctx.strokeStyle = K.C.accent;
                    ctx.lineWidth = 1;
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
                        const y = yOf(p[i]);
                        if (open) ctx.lineTo(x, y); else ctx.moveTo(x, y);
                        open = true;
                    }
                    ctx.stroke();
                    ctx.fillStyle = K.C.faint;
                    ctx.font = "9px sans-serif";
                    ctx.fillText(Math.round(max) + " ms", 4, 10);
                }
            }

            Text {
                width: parent.width
                text: "Últimos " + K.comma((widget.pings.length / 60).toFixed(1)) + " min · vermelho = pacote perdido · linha amarela = limite de pico"
                color: K.C.faint
                font.pixelSize: 9
                wrapMode: Text.WordWrap
            }

            Grid {
                width: parent.width
                columns: 3
                rowSpacing: 6

                Repeater {
                    model: 6
                    delegate: Column {
                        readonly property var s: widget.stats
                        readonly property var cell: [
                            { label: "MÍNIMA", value: s.min < 0 ? "—" : s.min + " ms" },
                            { label: "MÉDIA", value: s.avg < 0 ? "—" : Math.round(s.avg) + " ms" },
                            { label: "MÁXIMA", value: s.max < 0 ? "—" : s.max + " ms" },
                            { label: "95% ABAIXO DE", value: s.p95 < 0 ? "—" : s.p95 + " ms" },
                            { label: "JITTER", value: s.jitter < 0 ? "—" : K.comma(s.jitter.toFixed(1)) + " ms",
                              color: s.jitter > 40 ? K.C.bad : s.jitter > 15 ? K.C.warn : K.C.text },
                            { label: "PERDA", value: K.pct(s.loss) + " (" + s.lost + ")",
                              color: s.loss >= 0.05 ? K.C.bad : s.lost > 0 ? K.C.warn : K.C.text }
                        ][index]
                        width: pageLatency.width / 3
                        spacing: 1

                        Text {
                            text: cell.label
                            color: K.C.faint
                            font.pixelSize: 9
                            font.bold: true
                        }
                        Text {
                            text: cell.value
                            color: cell.color || K.C.text
                            font.pixelSize: 14
                            font.bold: true
                        }
                    }
                }
            }

            Text {
                width: parent.width
                text: widget.stats.spikes ?
                          widget.stats.spikes + (widget.stats.spikes === 1 ? " pico" : " picos") + " acima de " + Math.round(widget.stats.spikeAt) + " ms" +
                          (widget.stats.lastSpike ? " · último às " + K.pad(widget.stats.lastSpike.getHours()) + ":" +
                                                    K.pad(widget.stats.lastSpike.getMinutes()) + ":" + K.pad(widget.stats.lastSpike.getSeconds()) : "")
                        : "Nenhum pico (acima de 2× a mediana + 30 ms) nos últimos minutos."
                color: widget.stats.spikes ? K.C.warn : K.C.dim
                font.pixelSize: 10
                wrapMode: Text.WordWrap
            }

            // histogram
            Column {
                width: parent.width
                spacing: 3

                Text {
                    text: "DISTRIBUIÇÃO"
                    color: K.C.accent
                    font.pixelSize: 10
                    font.bold: true
                    font.letterSpacing: 1
                }

                Repeater {
                    model: 6
                    delegate: Item {
                        readonly property var b: widget.stats.buckets
                        readonly property int total: Math.max(1, widget.stats.count)
                        width: pageLatency.width
                        height: 14

                        Text {
                            width: 70
                            text: ["< 20 ms", "20–50 ms", "50–100 ms", "100–150 ms", "> 150 ms", "perdidos"][index]
                            color: K.C.dim
                            font.pixelSize: 9
                        }
                        Rectangle {
                            x: 74
                            y: 3
                            width: parent.width - 74 - 40
                            height: 7
                            radius: 3
                            color: K.C.track
                            Rectangle {
                                width: parent.width * (b[index] || 0) / total
                                height: parent.height
                                radius: 3
                                color: [K.C.ok, K.C.ok, K.C.accent, K.C.warn, K.C.bad, K.C.bad][index]
                            }
                        }
                        Text {
                            anchors.right: parent.right
                            text: K.pct((b[index] || 0) / total)
                            color: K.C.text
                            font.pixelSize: 9
                        }
                    }
                }
            }

            Text {
                width: parent.width
                text: "Jitter = quanto a latência muda de um pacote para o outro. Para jogos, estabilidade importa tanto quanto o número: " +
                      "40 ms estáveis jogam melhor que 20 ms com picos de 200."
                color: K.C.faint
                font.pixelSize: 9
                wrapMode: Text.WordWrap
            }
        }

        // ======================= DISCOS =======================
        Column {
            id: pageDisks
            width: scroller.width - 8
            spacing: 8
            visible: widget.tab === 2

            Repeater {
                model: widget.disks.length
                delegate: Column {
                    readonly property var d: widget.disks[index] || ({ id: "", label: "", size: 0, free: 0 })
                    readonly property real used: d.size > 0 ? 1 - d.free / d.size : 0
                    width: pageDisks.width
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

            Item { width: 1; height: 2 }

            Text {
                text: "SAÚDE DOS DISCOS FÍSICOS"
                color: K.C.accent
                font.pixelSize: 10
                font.bold: true
                font.letterSpacing: 1
            }

            Text {
                visible: !widget.health
                text: "Verificando…"
                color: K.C.dim
                font.pixelSize: 11
            }

            Repeater {
                model: widget.health && widget.health.disks ? widget.health.disks.length : 0
                delegate: Rectangle {
                    readonly property var d: widget.health.disks[index] || ({ name: "", media: 0, bus: 0, size: 0, health: 5, op: "", letters: "" })
                    readonly property var st: widget.diskState(d)
                    readonly property var sensor: widget.sensorFor(d)
                    width: pageDisks.width
                    height: diskBody.implicitHeight + 12
                    radius: 3
                    color: K.C.panel
                    border.color: st.level >= 2 ? st.color : "transparent"

                    Column {
                        id: diskBody
                        x: 8
                        y: 6
                        width: parent.width - 16
                        spacing: 2

                        Item {
                            width: parent.width
                            height: 15
                            Text {
                                width: parent.width - 100
                                elide: Text.ElideRight
                                text: d.name
                                color: K.C.text
                                font.pixelSize: 11
                                font.bold: true
                            }
                            Text {
                                anchors.right: parent.right
                                text: st.text
                                color: st.color
                                font.pixelSize: 10
                                font.bold: true
                            }
                        }
                        Text {
                            width: parent.width
                            text: [widget.mediaName(d.media), widget.busName(d.bus), K.fmt(d.size), d.letters ? "unidades " + d.letters : ""]
                                      .filter(x => !!x).join("  ·  ") +
                                  (sensor && sensor.temp ? "  ·  " + sensor.temp + " °C" : "") +
                                  (sensor && sensor.level !== null && sensor.level !== undefined ?
                                       "  ·  " + (/used/i.test(sensor.levelName) ? "desgaste " + sensor.level + "%" : "vida restante " + sensor.level + "%") : "")
                            color: sensor && sensor.temp >= 55 ? K.C.warn : K.C.dim
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }

            // disk / file system errors in the System log
            Rectangle {
                visible: !!widget.health
                width: pageDisks.width
                height: eventsBody.implicitHeight + 12
                radius: 3
                color: widget.diskEvents ? "#26FFB300" : K.C.panel
                border.color: widget.diskEvents ? K.C.warn : "transparent"

                Column {
                    id: eventsBody
                    x: 8
                    y: 6
                    width: parent.width - 16
                    spacing: 3

                    Text {
                        width: parent.width
                        text: widget.diskEvents ? "⚠ " + widget.diskEvents + " erros/avisos de disco no log do sistema (7 dias)"
                                                : "✓ Nenhum erro de disco no log do sistema nos últimos 7 dias"
                        color: widget.diskEvents ? K.C.warn : K.C.ok
                        font.pixelSize: 11
                        font.bold: widget.diskEvents > 0
                        wrapMode: Text.WordWrap
                    }

                    Repeater {
                        model: widget.health && widget.health.events ? widget.health.events.length : 0
                        delegate: Text {
                            readonly property var e: widget.health.events[index] || ({ provider: "", count: 0, last: "", id: 0, text: "" })
                            width: eventsBody.width
                            text: e.provider + " (evento " + e.id + ") ×" + e.count + ", último em " + e.last + ": " + e.text
                            color: K.C.dim
                            font.pixelSize: 9
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }

            // quick cleanup
            Rectangle {
                width: pageDisks.width
                height: cleanBody.implicitHeight + 12
                radius: 3
                color: K.C.panel

                Column {
                    id: cleanBody
                    x: 8
                    y: 6
                    width: parent.width - 16
                    spacing: 4

                    Item {
                        width: parent.width
                        height: 16

                        Text {
                            text: "Limpeza rápida"
                            color: K.C.accent
                            font.pixelSize: 11
                            font.bold: true
                        }
                        Text {
                            anchors.right: parent.right
                            text: widget.cleanBusy ? "medindo…" : widget.clean ? "medido às " + widget.cleanAt + " · medir de novo" : "medir (leva até 30 s)"
                            color: measureMouse.containsMouse ? K.C.text : K.C.accent
                            font.pixelSize: 10
                            font.underline: measureMouse.containsMouse
                            MouseArea {
                                id: measureMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: widget.measureClean()
                            }
                        }
                    }

                    Repeater {
                        model: widget.clean ? widget.cleanItems.length : 0
                        delegate: Item {
                            readonly property var item: widget.cleanItems[index]
                            readonly property real size: widget.cleanSize(item.key)
                            width: cleanBody.width
                            height: 22

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 150
                                text: item.label
                                color: K.C.text
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: cleanButton.left
                                anchors.rightMargin: 8
                                text: K.fmt(size)
                                color: size >= 1024 * 1024 * 1024 ? K.C.warn : K.C.dim
                                font.pixelSize: 10
                                font.bold: size >= 1024 * 1024 * 1024
                            }
                            Rectangle {
                                id: cleanButton
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 56
                                height: 18
                                radius: 2
                                opacity: size > 0 ? 1 : 0.35
                                color: cleanMouse.containsMouse && size > 0 ? "#334FC3F7" : "transparent"
                                border.color: K.C.accent
                                Text {
                                    anchors.centerIn: parent
                                    text: "Limpar"
                                    color: K.C.accent
                                    font.pixelSize: 10
                                }
                                MouseArea {
                                    id: cleanMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: size > 0
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: widget.askClean(item)
                                }
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        visible: !!widget.clean
                        text: "Cache do Windows Update: " + K.fmt(widget.cleanSize("update")) +
                              (widget.cleanSize("winTemp") > 0 ? " · temporários do Windows: " + K.fmt(widget.cleanSize("winTemp")) : "") +
                              ". Esses precisam de administrador: use a Limpeza de Disco ▸ “Limpar arquivos do sistema”."
                        color: K.C.dim
                        font.pixelSize: 9
                        wrapMode: Text.WordWrap
                    }

                    Text {
                        text: "Abrir Limpeza de Disco"
                        visible: !!widget.clean
                        color: cleanmgrMouse.containsMouse ? K.C.text : K.C.accent
                        font.pixelSize: 10
                        font.underline: cleanmgrMouse.containsMouse
                        MouseArea {
                            id: cleanmgrMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: NVG.SystemCall.execute("cleanmgr", "")
                        }
                    }

                    Text {
                        width: parent.width
                        visible: !widget.clean && !widget.cleanBusy
                        text: "Mede a pasta de temporários, os relatórios de travamento e a lixeira. Nada é apagado sem você confirmar."
                        color: K.C.faint
                        font.pixelSize: 9
                        wrapMode: Text.WordWrap
                    }
                }
            }

            Text {
                width: parent.width
                text: "O estado vem do próprio Windows (sem precisar de administrador). Erros de disco repetidos no log costumam aparecer antes do disco falhar: " +
                      "faça backup. Temperatura e desgaste aparecem com o LibreHardwareMonitor aberto."
                color: K.C.faint
                font.pixelSize: 9
                wrapMode: Text.WordWrap
            }
        }
    }
}
