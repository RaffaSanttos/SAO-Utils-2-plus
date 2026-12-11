import QtQuick 2.12
import QtQuick.Controls 2.12

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "util.js" as U

// "Monitor de GPU": the same idea as the RAM and CPU monitors, for the graphics card. The numbers
// are the ones of the Task Manager (PDH counters "GPU Engine", "GPU Adapter Memory" and
// "GPU Process Memory"), read by the shared collector (scripts/collector.ps1) and taken from the
// "Sensores RAMScan" data source of this package. Temperature, clock, fan and power only exist
// when LibreHardwareMonitor (or OpenHardwareMonitor) is running.
T.Widget {
    id: widget

    title: "Monitor de GPU"
    solid: true
    resizable: true

    implicitWidth: 440
    implicitHeight: 560

    // ---------- settings ----------
    readonly property int tab: settings.tab ?? 0
    readonly property bool compact: settings.compact ?? false
    readonly property bool popupOn: settings.popup ?? false
    readonly property bool sound: settings.sound ?? true
    readonly property var tabNames: ["Resumo", "Processos", "Placa", "Jogos"]
    readonly property bool sessionPopup: settings.sessionPopup ?? true
    onSessionPopupChanged: U.hub.sessionPopup = sessionPopup
    Component.onCompleted: U.hub.sessionPopup = sessionPopup
    readonly property int historyLength: 150

    // ---------- state ----------
    property var gpu: null          // util, engines { 3D, Copy, VideoDecode, … }, ded, shr, adapters, procs
    property var gpus: []           // { name, vram, driver, date }, biggest memory first
    property var sensors: null      // src, gpu, gpuHot, gpuClock, gpuMemClock, gpuFan, gpuPower, cpu, cpuPower
    property var history: []        // { u: util %, m: VRAM % }
    property real selfCost: 0
    property string updatedAt: ""
    property real lastFrame: 0
    property real startedAt: Date.now()
    property real now: Date.now()

    property var alerts: []
    property var game: null         // { id, name, start } while a Steam game runs
    property var sessions: []       // last game sessions (newest first), kept by the collector
    property var recent: []         // last 15 frames while a game runs: { u, k, c, m }
    property var since: ({})
    property var popupAt: ({})

    readonly property var card: gpus.length ? gpus[0] : null
    readonly property real vramTotal: card ? U.num(card.vram) : 0
    readonly property real vramUsed: gpu ? U.num(gpu.ded) : 0
    readonly property real vramRatio: vramTotal > 0 ? Math.min(1, vramUsed / vramTotal) : 0
    readonly property real load: gpu ? Math.min(100, U.num(gpu.util)) / 100 : 0
    readonly property real temperature: sensors && sensors.gpu > 0 ? Number(sensors.gpu) : 0
    readonly property bool waiting: lastFrame === 0
    readonly property bool noData: (waiting && now - startedAt > 30000) || (!waiting && now - lastFrame > 15000)

    // engine kinds in a fixed order, with Portuguese names
    readonly property var kindOrder: ["3D", "Copy", "VideoDecode", "VideoEncode", "VideoProcessing", "Compute"]
    readonly property var kindNames: ({ "3D": "3D (jogos, interface)", "Copy": "Cópia (transferências)", "VideoDecode": "Decodificar vídeo",
                                        "VideoEncode": "Codificar vídeo (gravação)", "VideoProcessing": "Processar vídeo", "Compute": "Computação" })
    readonly property var engineList: {
        const e = gpu && gpu.engines ? gpu.engines : {};
        const out = [];
        for (let i = 0; i < kindOrder.length; ++i)
            if (e[kindOrder[i]] !== undefined)
                out.push({ key: kindOrder[i], value: U.num(e[kindOrder[i]]) });
        for (const k in e)
            if (kindOrder.indexOf(k) < 0)
                out.push({ key: k, value: U.num(e[k]) });
        return out;
    }

    readonly property real average: {
        if (!history.length)
            return 0;
        let s = 0;
        for (let i = 0; i < history.length; ++i)
            s += history[i].u;
        return s / history.length;
    }
    readonly property real peak: {
        let m = 0;
        for (let i = 0; i < history.length; ++i)
            m = Math.max(m, history[i].u);
        return m;
    }

    function setTab(i) {
        settings.tab = i;
    }

    function pc(v) {
        return U.comma(Number(v).toFixed(Number(v) < 10 && Number(v) % 1 ? 1 : 0)) + "%";
    }

    function duration(ms) {
        const s = Math.round(ms / 1000);
        if (s < 60)
            return s + " s";
        const m = Math.round(s / 60);
        return m < 60 ? m + " min" : Math.floor(m / 60) + " h " + (m % 60) + " min";
    }

    function sensorText(key, unit, digits) {
        if (!sensors || !(sensors[key] > 0))
            return "—";
        return U.comma(Number(sensors[key]).toFixed(digits || 0)) + " " + unit;
    }

    // "8-2-2022" (month-day-year in the registry) -> "02/08/2022"
    function driverDate(s) {
        const p = String(s || "").split("-");
        return p.length === 3 ? U.pad(Number(p[1])) + "/" + U.pad(Number(p[0])) + "/" + p[2] : String(s || "—");
    }

    // ---------- data ----------

    // the collector hub (util.js): one PowerShell for every monitor widget
    CollectorClient {
        id: collector
        onFrameArrived: widget.onFrame(f)
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: {
            widget.now = Date.now();
        }
    }

    function onFrame(f) {
        gpu = f.gpu;
        game = f.game || null;
        if (f.sessions)
            sessions = f.sessions;
        if (game) {
            let k = 0;
            const cores = f.cpu && f.cpu.cores ? f.cpu.cores : [];
            for (let i = 0; i < cores.length; ++i)
                k = Math.max(k, U.num(cores[i].t));
            const r = recent.slice(-14);
            r.push({ u: U.num(f.gpu.util), k: k, c: f.cpu && f.cpu.total ? U.num(f.cpu.total.t) : 0,
                     m: vramTotal > 0 ? U.num(f.gpu.ded) / vramTotal : 0 });
            recent = r;
        } else if (recent.length) {
            recent = [];
        }
        if (f.info && f.info.gpus)
            gpus = f.info.gpus;
        sensors = f.sensors || null;
        if (f.cpu && !f.cpu.first)
            selfCost = U.num(f.cpu.self);
        const h = history.slice();
        h.push({ u: Math.min(100, U.num(f.gpu.util)), m: vramTotal > 0 ? Math.min(100, 100 * U.num(f.gpu.ded) / vramTotal) : 0 });
        while (h.length > historyLength)
            h.shift();
        history = h;
        lastFrame = Date.now();
        now = lastFrame;
        updatedAt = U.clock(new Date());
        chart.requestPaint();
        updateAlerts();
    }

    readonly property var bottleneck: {
        const r = recent;
        if (r.length < 3)
            return { key: "", text: "medindo…", detail: "" };
        let u = 0, k = 0, c = 0, m = 0;
        for (let i = 0; i < r.length; ++i) {
            u += r[i].u; k += r[i].k; c += r[i].c; m = Math.max(m, r[i].m);
        }
        u /= r.length; k /= r.length; c /= r.length;
        const nums = "GPU " + Math.round(u) + "% · CPU " + Math.round(c) + "% · núcleo mais usado " + Math.round(k) + "%";
        if (m >= 0.95)
            return { key: "vram", text: "Memória de vídeo cheia", detail: nums + ". Baixe a qualidade das texturas: acima do limite o jogo engasga." };
        if (u >= 92)
            return { key: "gpu", text: "GPU no limite", detail: nums + ". A placa segura o FPS: baixar resolução, sombras ou ativar DLSS/FSR ajuda." };
        if (u < 75 && k >= 90)
            return { key: "cpu", text: "CPU limitando", detail: nums + ". Um núcleo está no máximo e a GPU sobra: fechar programas em segundo plano ajuda; gráficos mais altos saem quase de graça." };
        if (u < 60 && c < 60 && k < 85)
            return { key: "capped", text: "Sem limite de hardware", detail: nums + ". O FPS está travado pelo jogo, V-Sync ou limitador (ou o jogo está num menu)." };
        return { key: "mixed", text: "Equilibrado", detail: nums + "." };
    }

    function sessionDate(ms) {
        const d = new Date(Number(ms));
        return U.pad(d.getDate()) + "/" + U.pad(d.getMonth() + 1) + " " + U.clock(d).substr(0, 5);
    }

    function held(key, cond, t) {
        if (!cond) {
            delete since[key];
            return 0;
        }
        if (!since[key])
            since[key] = t;
        return t - since[key];
    }

    function updateAlerts() {
        const t = Date.now(), list = [];
        const util = gpu ? U.num(gpu.util) : 0;
        const top = gpu && gpu.procs && gpu.procs.length ? gpu.procs[0] : null;

        const high = held("high", util >= 95, t);
        if (high >= 30000)
            list.push({ level: 1, key: "high",
                        text: "GPU acima de 95% há " + duration(high) +
                              (top ? ". Quem mais usa: " + top.name + " (" + pc(top.util) + ")." : ".") +
                              " Em jogo isso é normal; fora de jogo, desconfie." });

        if (held("vram", vramRatio >= 0.9, t) >= 10000)
            list.push({ level: vramRatio >= 0.97 ? 2 : 1, key: "vram",
                        text: "Memória de vídeo em " + U.pct(vramRatio) + " (" + U.fmt(vramUsed) + " de " + U.fmt(vramTotal) +
                              "). Acima disso o Windows usa a RAM do sistema (memória compartilhada) e o jogo engasga." });

        if (temperature >= 90)
            list.push({ level: 2, key: "temp", text: "Temperatura da GPU em " + Math.round(temperature) + " °C." });
        else if (temperature >= 83)
            list.push({ level: 1, key: "temp", text: "Temperatura da GPU em " + Math.round(temperature) + " °C." });

        alerts = list;

        if (!popupOn)
            return;
        for (let i = 0; i < list.length; ++i) {
            const a = list[i];
            if (a.level < 2 || (popupAt[a.key] && t - popupAt[a.key] < 15 * 60000))
                continue;
            popupAt[a.key] = t;
            if (sound)
                NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
            NVG.SystemCall.messageBox({ title: "Monitor de GPU", text: a.text, modal: false });
        }
    }

    // ---------- menu ----------

    menu: Menu {
        Menu {
            title: "Ir para a aba"
            MenuItem { text: (widget.tab === 0 ? "● " : "○ ") + "Resumo"; onTriggered: widget.setTab(0) }
            MenuItem { text: (widget.tab === 1 ? "● " : "○ ") + "Processos"; onTriggered: widget.setTab(1) }
            MenuItem { text: (widget.tab === 2 ? "● " : "○ ") + "Placa"; onTriggered: widget.setTab(2) }
            MenuItem { text: (widget.tab === 3 ? "● " : "○ ") + "Jogos"; onTriggered: widget.setTab(3) }
        }
        MenuItem {
            text: (widget.compact ? "☑ " : "☐ ") + "Modo compacto"
            onTriggered: widget.settings.compact = !widget.compact
        }
        MenuItem {
            text: (widget.popupOn ? "☑ " : "☐ ") + "Popup nos avisos graves (VRAM cheia, GPU quente)"
            onTriggered: widget.settings.popup = !widget.popupOn
        }
        MenuItem {
            text: (widget.sound ? "☑ " : "☐ ") + "Som SAO nos avisos"
            onTriggered: widget.settings.sound = !widget.sound
        }
        MenuItem {
            text: (widget.sessionPopup ? "☑ " : "☐ ") + "Resumo da sessão ao fechar um jogo"
            onTriggered: widget.settings.sessionPopup = !widget.sessionPopup
        }
        MenuSeparator {}
        MenuItem { text: "Abrir Gerenciador de Tarefas"; onTriggered: NVG.SystemCall.execute("taskmgr", "") }
        MenuItem { text: "Abrir Configurações de gráficos"; onTriggered: NVG.SystemCall.execute("explorer", "ms-settings:display-advancedgraphics") }
        MenuItem { text: "Abrir Ferramenta de Diagnóstico do DirectX"; onTriggered: NVG.SystemCall.execute("dxdiag", "") }
    }

    // ---------- view ----------

    Rectangle {
        id: panel
        width: parent.width
        height: widget.compact ? header.y + header.height + 10 : parent.height
        color: U.C.bg
        radius: 4
        border.color: U.C.line
        border.width: 1
        clip: true

        // ===== fixed header =====
        Column {
            id: header
            x: 12
            y: 10
            width: parent.width - 24
            spacing: 6

            Item {
                width: parent.width
                height: 40

                Text {
                    text: "PLACA DE VÍDEO"
                    color: U.C.text
                    font.pixelSize: 20
                    font.bold: true
                    font.letterSpacing: 3
                }

                Text {
                    y: 25
                    width: parent.width - 110
                    elide: Text.ElideRight
                    text: widget.noData ? "Sem dados: o coletor não respondeu."
                        : widget.waiting ? "Iniciando a coleta (o primeiro quadro leva alguns segundos)…"
                        : (widget.card ? widget.card.name + "  ·  " + U.fmt(widget.vramTotal) + "  ·  " : "") + widget.updatedAt
                    color: widget.noData ? U.C.warn : U.C.dim
                    font.pixelSize: 10
                }

                Column {
                    anchors.right: parent.right

                    Text {
                        anchors.right: parent.right
                        text: widget.waiting ? "—" : U.pct(widget.load)
                        color: U.levelColor(widget.load, 0.85, 0.97)
                        font.pixelSize: 26
                        font.bold: true
                    }
                    Text {
                        anchors.right: parent.right
                        text: "GPU EM USO"
                        color: U.C.dim
                        font.pixelSize: 9
                        font.letterSpacing: 1
                    }
                }
            }

            // gauges: GPU load and video memory (or temperature when there is a sensor)
            Row {
                width: parent.width
                spacing: 10

                Repeater {
                    model: 2
                    delegate: Item {
                        readonly property var g: index === 0 ?
                            { label: "VRAM", ratio: widget.vramRatio, text: widget.vramTotal > 0 ? U.fmt(widget.vramUsed) : "—",
                              color: U.levelColor(widget.vramRatio, 0.8, 0.9) } :
                            widget.temperature > 0 ?
                            { label: "TEMP", ratio: widget.temperature / 100, text: Math.round(widget.temperature) + " °C",
                              color: U.levelColor(widget.temperature / 100, 0.8, 0.88) } :
                            { label: "3D", ratio: widget.gpu && widget.gpu.engines ? U.num(widget.gpu.engines["3D"]) / 100 : 0,
                              text: widget.gpu && widget.gpu.engines ? widget.pc(U.num(widget.gpu.engines["3D"])) : "—", color: U.C.accent }
                        width: (header.width - 10) / 2
                        height: 16

                        Text {
                            y: 1
                            text: g.label
                            color: U.C.dim
                            font.pixelSize: 9
                            font.bold: true
                        }
                        StackBar {
                            x: 46
                            y: 4
                            width: parent.width - 46 - 62
                            height: 8
                            total: 1
                            segments: [ { value: g.ratio, color: g.color } ]
                        }
                        Text {
                            anchors.right: parent.right
                            y: 1
                            text: g.text
                            color: U.C.text
                            font.pixelSize: 10
                            font.bold: true
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 2
                visible: widget.compact && widget.alerts.length > 0

                Repeater {
                    model: widget.compact ? Math.min(3, widget.alerts.length) : 0
                    delegate: Text {
                        readonly property var a: widget.alerts[index] || ({ level: 0, text: "" })
                        width: parent.width
                        text: (a.level >= 2 ? "⚠ " : "• ") + a.text
                        color: a.level >= 2 ? U.C.bad : U.C.warn
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }
            }

            Row {
                width: parent.width
                spacing: 2
                visible: !widget.compact

                Repeater {
                    model: 4
                    delegate: Rectangle {
                        readonly property bool current: widget.tab === index
                        width: (header.width - 6) / 4
                        height: 24
                        radius: 2
                        color: current ? "#334FC3F7" : (tabMouse.containsMouse ? "#14FFFFFF" : "#0AFFFFFF")
                        border.color: current ? U.C.accent : "transparent"
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: widget.tabNames[index] + (index === 0 && widget.alerts.length ? " ⚠" + widget.alerts.length : "") + (index === 3 && widget.game ? " ●" : "")
                            color: parent.current ? U.C.accent : (index === 0 && widget.alerts.length ? U.C.warn : U.C.dim)
                            font.pixelSize: 11
                            font.bold: parent.current
                        }

                        MouseArea {
                            id: tabMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: widget.setTab(index)
                        }
                    }
                }
            }
        }

        // ===== scrollable tab content =====
        Flickable {
            id: scroller
            visible: !widget.compact
            x: 12
            y: header.y + header.height + 8
            width: parent.width - 24
            height: parent.height - y - 8
            clip: true
            contentWidth: width
            contentHeight: pages.height
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick

            ScrollBar.vertical: ScrollBar {
                policy: scroller.contentHeight > scroller.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                width: 6
                contentItem: Rectangle {
                    implicitWidth: 4
                    radius: 2
                    color: U.C.accent
                    opacity: 0.6
                }
            }

            Item {
                id: pages
                width: scroller.width - 10
                height: [pageSummary, pageProcesses, pageCard][Math.min(widget.tab, 2)].implicitHeight + 4

                // ======================= RESUMO =======================
                Column {
                    id: pageSummary
                    width: parent.width
                    spacing: 10
                    visible: widget.tab === 0

                    Column {
                        width: parent.width
                        spacing: 3
                        visible: widget.alerts.length > 0

                        Repeater {
                            model: widget.alerts.length
                            delegate: Rectangle {
                                readonly property var a: widget.alerts[index] || ({ level: 0, text: "" })
                                width: parent.width
                                height: alertText.implicitHeight + 8
                                radius: 2
                                color: a.level >= 2 ? "#33FF5252" : "#26FFB300"
                                border.color: a.level >= 2 ? U.C.bad : U.C.warn
                                border.width: 1

                                Text {
                                    id: alertText
                                    x: 8
                                    y: 4
                                    width: parent.width - 16
                                    text: (a.level >= 2 ? "⚠ " : "• ") + a.text
                                    color: U.C.text
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }

                    // history chart
                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle {
                            text: "Histórico"
                            detail: widget.history.length ?
                                        "últimos " + widget.duration(widget.history.length * U.COLLECTOR_MS) +
                                        "  ·  média " + Math.round(widget.average) + "%  ·  pico " + Math.round(widget.peak) + "%" : ""
                        }

                        Canvas {
                            id: chart
                            width: parent.width
                            height: 90
                            onWidthChanged: requestPaint()
                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.reset();
                                ctx.fillStyle = "#1A222A";
                                ctx.fillRect(0, 0, width, height);
                                ctx.strokeStyle = "#22FFFFFF";
                                ctx.lineWidth = 1;
                                for (let g = 1; g < 4; ++g) {
                                    const gy = Math.round(height * g / 4) + 0.5;
                                    ctx.beginPath();
                                    ctx.moveTo(0, gy);
                                    ctx.lineTo(width, gy);
                                    ctx.stroke();
                                }
                                const h = widget.history;
                                if (h.length < 2)
                                    return;
                                const step = width / (widget.historyLength - 1);
                                const x0 = width - (h.length - 1) * step;
                                const yOf = v => height - 1 - (v / 100) * (height - 2);
                                ctx.beginPath();
                                ctx.moveTo(x0, height);
                                for (let i = 0; i < h.length; ++i)
                                    ctx.lineTo(x0 + i * step, yOf(h[i].u));
                                ctx.lineTo(x0 + (h.length - 1) * step, height);
                                ctx.closePath();
                                ctx.fillStyle = "#554FC3F7";
                                ctx.fill();
                                ctx.beginPath();
                                for (let i = 0; i < h.length; ++i) {
                                    const x = x0 + i * step, y = yOf(h[i].u);
                                    if (i) ctx.lineTo(x, y); else ctx.moveTo(x, y);
                                }
                                ctx.strokeStyle = U.C.accent;
                                ctx.lineWidth = 1.5;
                                ctx.stroke();
                                ctx.beginPath();
                                for (let i = 0; i < h.length; ++i) {
                                    const x = x0 + i * step, y = yOf(h[i].m);
                                    if (i) ctx.lineTo(x, y); else ctx.moveTo(x, y);
                                }
                                ctx.strokeStyle = U.C.standby;
                                ctx.lineWidth = 1.5;
                                ctx.stroke();
                            }
                        }

                        Row {
                            spacing: 14
                            Stat { width: 120; dot: U.C.accent; label: "Uso da GPU"; value: "" }
                            Stat { width: 160; dot: U.C.standby; label: "VRAM em uso (%)"; value: "" }
                        }
                    }

                    // engines
                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle {
                            text: "Motores"
                            detail: "o uso da GPU é o do motor mais ocupado"
                        }

                        Repeater {
                            model: widget.engineList.length
                            delegate: Item {
                                readonly property var e: widget.engineList[index] || ({ key: "", value: 0 })
                                width: pageSummary.width
                                height: 16

                                Text {
                                    y: 1
                                    width: 150
                                    elide: Text.ElideRight
                                    text: widget.kindNames[e.key] || e.key
                                    color: U.C.dim
                                    font.pixelSize: 10
                                }
                                StackBar {
                                    x: 156
                                    y: 4
                                    width: parent.width - 156 - 46
                                    height: 8
                                    total: 100
                                    segments: [ { value: Math.min(100, e.value), color: U.levelColor(e.value / 100, 0.85, 0.97) } ]
                                }
                                Text {
                                    anchors.right: parent.right
                                    y: 1
                                    text: widget.pc(e.value)
                                    color: U.C.text
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            visible: !widget.engineList.length
                            text: widget.waiting ? "Medindo…" : "O Windows não publica os contadores de motor desta placa (driver antigo ou placa sem WDDM 2)."
                            color: U.C.faint
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }
                    }

                    // video memory
                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle {
                            text: "Memória de vídeo"
                            detail: widget.vramTotal > 0 ? U.fmt(widget.vramUsed) + " de " + U.fmt(widget.vramTotal) + " (" + U.pct(widget.vramRatio) + ")" : ""
                        }

                        StackBar {
                            width: parent.width
                            height: 14
                            total: Math.max(1, widget.vramTotal)
                            segments: [ { value: widget.vramUsed, color: U.levelColor(widget.vramRatio, 0.8, 0.9) } ]
                        }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; label: "Dedicada em uso"; value: widget.gpu ? U.fmt(widget.vramUsed) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Dedicada livre"; value: widget.vramTotal > 0 ? U.fmt(Math.max(0, widget.vramTotal - widget.vramUsed)) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Compartilhada (RAM)"; value: widget.gpu ? U.fmt(U.num(widget.gpu.shr)) : "—"
                                   valueColor: widget.gpu && U.num(widget.gpu.shr) > 512 * U.MB ? U.C.warn : U.C.text }
                            Stat { width: (parent.width - 16) / 2; label: "Total da placa"; value: widget.vramTotal > 0 ? U.fmt(widget.vramTotal) : "—" }
                        }

                        Text {
                            width: parent.width
                            text: "Compartilhada = memória da RAM que a GPU pegou emprestada. Muita memória compartilhada com a dedicada cheia derruba o desempenho em jogo."
                            color: U.C.faint
                            font.pixelSize: 9
                            wrapMode: Text.WordWrap
                        }
                    }

                    // sensors
                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle {
                            text: "Sensores"
                            detail: widget.sensors ? "via " + widget.sensors.src : ""
                        }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16
                            visible: !!widget.sensors

                            Stat { width: (parent.width - 16) / 2; label: "Temperatura"; value: widget.sensorText("gpu", "°C")
                                   valueColor: widget.temperature >= 83 ? U.C.warn : U.C.text }
                            Stat { width: (parent.width - 16) / 2; label: "Ponto mais quente"; value: widget.sensorText("gpuHot", "°C") }
                            Stat { width: (parent.width - 16) / 2; label: "Clock do núcleo"; value: widget.sensorText("gpuClock", "MHz") }
                            Stat { width: (parent.width - 16) / 2; label: "Clock da memória"; value: widget.sensorText("gpuMemClock", "MHz") }
                            Stat { width: (parent.width - 16) / 2; label: "Ventoinha"; value: widget.sensorText("gpuFan", "RPM") }
                            Stat { width: (parent.width - 16) / 2; label: "Consumo"; value: widget.sensorText("gpuPower", "W", 1) }
                        }

                        Text {
                            width: parent.width
                            visible: !widget.sensors
                            text: "Temperatura, clock, ventoinha e consumo precisam do LibreHardwareMonitor aberto (como administrador). " +
                                  "O coletor procura por ele a cada minuto, sem precisar reiniciar o SAO Utils."
                            color: U.C.faint
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                // ======================= PROCESSOS =======================
                Column {
                    id: pageProcesses
                    width: parent.width
                    spacing: 2
                    visible: widget.tab === 1

                    readonly property var procs: widget.gpu && widget.gpu.procs ? widget.gpu.procs : []
                    readonly property real maxUtil: {
                        let m = 1;
                        for (let i = 0; i < procs.length; ++i)
                            m = Math.max(m, procs[i].util);
                        return m;
                    }

                    SectionTitle {
                        text: "Quem está usando a GPU"
                        detail: pageProcesses.procs.length ? "últimos " + widget.duration(U.COLLECTOR_MS) : ""
                    }

                    Text {
                        width: parent.width
                        visible: !pageProcesses.procs.length
                        text: widget.waiting ? "Medindo…" : "Nenhum programa usando a GPU agora."
                        color: U.C.dim
                        font.pixelSize: 11
                    }

                    Repeater {
                        model: pageProcesses.procs.length
                        delegate: Rectangle {
                            readonly property var p: pageProcesses.procs[index] || ({ name: "", pid: 0, count: 0, util: 0, vram: 0 })
                            width: pageProcesses.width
                            height: 30
                            radius: 2
                            color: index % 2 ? "transparent" : "#08FFFFFF"

                            Text {
                                x: 6
                                y: 3
                                width: parent.width - 170
                                elide: Text.ElideRight
                                text: p.name + (p.count > 1 ? "  ×" + p.count : "")
                                color: U.C.text
                                font.pixelSize: 11
                                font.bold: index === 0
                            }
                            Text {
                                x: 6
                                y: 17
                                text: "PID " + p.pid + "  ·  VRAM " + U.fmt(p.vram)
                                color: U.C.faint
                                font.pixelSize: 9
                            }
                            Rectangle {
                                x: parent.width - 150
                                y: 12
                                width: 80
                                height: 6
                                radius: 3
                                color: U.C.free
                                Rectangle {
                                    width: parent.width * Math.min(1, p.util / pageProcesses.maxUtil)
                                    height: parent.height
                                    radius: 3
                                    color: U.levelColor(p.util / 100, 0.5, 0.85)
                                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                                }
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                y: 8
                                text: widget.pc(p.util)
                                color: p.util >= 50 ? U.C.warn : U.C.text
                                font.pixelSize: 12
                                font.bold: true
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        topPadding: 6
                        text: "Uso = o motor mais ocupado por aquele programa (como na coluna GPU do Gerenciador de Tarefas). " +
                              "Programas com o mesmo nome são somados. A lista também mostra quem só ocupa memória de vídeo (a partir de 1 MB)."
                        color: U.C.faint
                        font.pixelSize: 9
                        wrapMode: Text.WordWrap
                    }
                }

                // ======================= PLACA =======================
                Column {
                    id: pageCard
                    width: parent.width
                    spacing: 10
                    visible: widget.tab === 2

                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle { text: "Placa"; detail: widget.gpu && widget.gpu.adapters > 1 ? widget.gpu.adapters + " adaptadores no Windows" : "" }

                        Text {
                            width: parent.width
                            text: widget.card ? widget.card.name : "—"
                            color: U.C.text
                            font.pixelSize: 12
                            font.bold: true
                            wrapMode: Text.WordWrap
                        }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; label: "Memória de vídeo"; value: widget.vramTotal > 0 ? U.fmt(widget.vramTotal) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Versão do driver"; value: widget.card ? widget.card.driver : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Data do driver"; value: widget.card ? widget.driverDate(widget.card.date) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Outras placas"; value: widget.gpus.length > 1 ? String(widget.gpus.length - 1) : "nenhuma" }
                        }

                        Repeater {
                            model: Math.max(0, widget.gpus.length - 1)
                            delegate: Text {
                                readonly property var g: widget.gpus[index + 1] || ({ name: "", vram: 0 })
                                width: pageCard.width
                                text: "• " + g.name + "  (" + U.fmt(U.num(g.vram)) + ")"
                                color: U.C.dim
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            width: parent.width
                            text: "Driver com mais de um ano costuma valer a atualização, principalmente para jogos novos."
                            visible: widget.card && String(widget.card.date).split("-").length === 3 &&
                                     Number(String(widget.card.date).split("-")[2]) < new Date().getFullYear() - 1
                            color: U.C.warn
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle { text: "Coleta" }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; label: "Intervalo"; value: widget.duration(U.COLLECTOR_MS) }
                            Stat { width: (parent.width - 16) / 2; label: "Custo do coletor"; value: widget.waiting ? "—" : U.comma(widget.selfCost.toFixed(1)) + "% da CPU" }
                            Stat { width: (parent.width - 16) / 2; label: "Fonte"; value: collector.owner ? "este widget roda o coletor" : "compartilhada"
                                   valueColor: U.C.text }
                            Stat { width: (parent.width - 16) / 2; label: "Sensores"; value: widget.sensors ? String(widget.sensors.src) : "não encontrados"
                                   valueColor: widget.sensors ? U.C.text : U.C.faint }
                        }

                        Text {
                            width: parent.width
                            text: "Os números são os mesmos do Gerenciador de Tarefas (contadores de desempenho do Windows), lidos pelo coletor compartilhado " +
                                  "que também serve os monitores de CPU e RAM."
                            color: U.C.faint
                            font.pixelSize: 9
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                // ======================= JOGOS =======================
                Column {
                    id: pageGames
                    width: parent.width
                    spacing: 10
                    visible: widget.tab === 3

                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle { text: "Jogo agora"; detail: widget.game ? "há " + U.hm((widget.now - Number(widget.game.start)) / 1000) : "" }

                        Text {
                            width: parent.width
                            visible: !widget.game
                            text: "Nenhum jogo da Steam aberto. Quando um abrir, o coletor mede a sessão sozinho (CPU, GPU, VRAM, " +
                                  "temperaturas e ping) e, ao fechar, mostra um resumo com o gargalo."
                            color: U.C.dim
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }

                        Text {
                            width: parent.width
                            visible: !!widget.game
                            text: widget.game ? widget.game.name || ("AppID " + widget.game.id) : ""
                            color: U.C.text
                            font.pixelSize: 12
                            font.bold: true
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            visible: !!widget.game
                            text: "Gargalo: " + widget.bottleneck.text
                            color: widget.bottleneck.key === "vram" ? U.C.bad
                                 : widget.bottleneck.key === "gpu" || widget.bottleneck.key === "cpu" ? U.C.warn : U.C.accent
                            font.pixelSize: 13
                            font.bold: true
                        }

                        Text {
                            width: parent.width
                            visible: !!widget.game && widget.bottleneck.detail !== ""
                            text: widget.bottleneck.detail
                            color: U.C.dim
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }

                        Text {
                            width: parent.width
                            visible: !!widget.game
                            text: "Durante o jogo o coletor fica mais leve: lista de processos a cada 30 s e widgets redesenhados a cada 4 s."
                            color: U.C.faint
                            font.pixelSize: 9
                            wrapMode: Text.WordWrap
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle { text: "Últimas sessões"; detail: widget.sessions.length ? widget.sessions.length + " guardadas (máx. 20)" : "" }

                        Text {
                            width: parent.width
                            visible: widget.sessions.length === 0
                            text: "Nenhuma sessão ainda. Só sessões de 2 min ou mais entram aqui; o arquivo guarda só as 20 últimas (poucos KB)."
                            color: U.C.faint
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }

                        Repeater {
                            model: Math.min(10, widget.sessions.length)
                            delegate: Column {
                                readonly property var s: widget.sessions[index] || ({})
                                width: pageGames.width
                                spacing: 1

                                Item {
                                    width: parent.width
                                    height: 16

                                    Text {
                                        width: parent.width - 120
                                        text: s.name || ("AppID " + s.id)
                                        color: U.C.text
                                        font.pixelSize: 11
                                        font.bold: true
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        anchors.right: parent.right
                                        text: widget.sessionDate(s.start) + " · " + U.hm(U.num(s.seconds))
                                        color: U.C.dim
                                        font.pixelSize: 10
                                    }
                                }

                                Text {
                                    width: parent.width
                                    text: "CPU " + U.num(s.cpuAvg) + "% (pico " + U.num(s.cpuMax) + "%) · GPU " + U.num(s.gpuAvg) + "% (pico " + U.num(s.gpuMax) + "%)" +
                                          (U.num(s.pingAvg) >= 0 ? " · ping " + U.num(s.pingAvg) + " ms" + (U.num(s.pingLoss) > 0 ? ", perda " + U.comma(s.pingLoss) + "%" : "") : "") +
                                          (U.num(s.gpuTemp) > 0 ? " · GPU máx. " + s.gpuTemp + " °C" : "")
                                    color: U.C.dim
                                    font.pixelSize: 9
                                    wrapMode: Text.WordWrap
                                }

                                Text {
                                    width: parent.width
                                    text: "Gargalo: " + (U.VERDICTS[s.verdict] || "—")
                                    color: s.verdict === "vram" ? U.C.bad : s.verdict === "gpu" || s.verdict === "cpu" ? U.C.warn : U.C.faint
                                    font.pixelSize: 9
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
