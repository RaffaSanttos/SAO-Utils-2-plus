import QtQuick 2.12
import QtQuick.Controls 2.12

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "util.js" as U

// "Monitor de CPU": the same idea as the RAM Monitor, for the processor. The shared collector
// (scripts/collector.ps1, shared by every monitor through the hub in util.js) sends a
// frame every 2 s with the load of every logical processor, the user/kernel/interrupt/DPC split,
// the clock, the scheduler counters and the processes that used the most CPU since the previous
// frame.
T.Widget {
    id: widget

    title: "Monitor de CPU"
    solid: true
    resizable: true

    implicitWidth: 460
    implicitHeight: 600

    // ---------- settings ----------
    readonly property int tab: settings.tab ?? 0
    readonly property int refreshMs: U.COLLECTOR_MS
    readonly property bool compact: settings.compact ?? false
    readonly property bool popupOn: settings.popup ?? false
    readonly property bool sound: settings.sound ?? true
    readonly property var tabNames: ["Resumo", "Processos", "Sistema"]
    readonly property int historyLength: 150

    // ---------- state ----------
    property var info: null         // name, vendor, sockets, cores, threads, maxMHz, l2, l3, virt, self
    property var total: null        // t (load), u (user), k (kernel), i (interrupt), d (DPC), f (MHz), perf (% of base)
    property var cores: []          // same fields, one per logical processor
    property var topProcs: []            // { name, pid, count, threads, cpu }
    property var sys: null          // queue, ctx, calls, procs, threads, uptime
    property real selfCost: 0
    property var history: []        // { t, k }
    property real sysTemp: 0        // system data source (needs a readable sensor)
    property var sensors: null      // LibreHardwareMonitor / OpenHardwareMonitor, through the collector
    readonly property real temperature: sensors && sensors.cpu > 0 ? Number(sensors.cpu) : sysTemp
    readonly property string tempSource: sensors && sensors.cpu > 0 ? String(sensors.src) : sysTemp > 0 ? "sensor do Windows" : ""
    property string updatedAt: ""
    property real lastFrame: 0
    property real startedAt: Date.now()
    property real now: Date.now()

    property var alerts: []
    property var since: ({})
    property string hogName: ""
    property real hogSince: 0
    property var popupAt: ({})

    readonly property real load: total ? Math.min(100, total.t) / 100 : 0
    readonly property int threadCount: info ? info.threads : cores.length
    readonly property bool smt: !!info && info.cores > 0 && info.threads === 2 * info.cores
    readonly property real clockMHz: (total && info) ? info.maxMHz * total.perf / 100 : 0
    readonly property bool waiting: lastFrame === 0
    readonly property bool noData: (waiting && now - startedAt > 30000) || (!waiting && now - lastFrame > Math.max(15000, refreshMs * 6))

    readonly property real average: {
        if (!history.length)
            return 0;
        let s = 0;
        for (let i = 0; i < history.length; ++i)
            s += history[i].t;
        return s / history.length;
    }
    readonly property real peak: {
        let m = 0;
        for (let i = 0; i < history.length; ++i)
            m = Math.max(m, history[i].t);
        return m;
    }
    readonly property int busiest: {
        let b = -1, v = -1;
        for (let i = 0; i < cores.length; ++i)
            if (cores[i].t > v) { v = cores[i].t; b = i; }
        return b;
    }

    function setTab(i) {
        settings.tab = i;
    }

    function ghz(mhz) {
        return U.comma((mhz / 1000).toFixed(2)) + " GHz";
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

    function uptime(seconds) {
        const m = Math.floor(seconds / 60), h = Math.floor(m / 60), d = Math.floor(h / 24);
        return d > 0 ? d + " d " + (h % 24) + " h" : h > 0 ? h + " h " + (m % 60) + " min" : m + " min";
    }

    function shortName(name) {
        return String(name || "").replace(/\((R|r|TM|tm)\)/g, "").replace(/ CPU /, " ")
                                 .replace(/@.*$/, "").replace(/ Processor/, "")
                                 .replace(/\s+/g, " ").trim();
    }

    function isSelf(p) {
        return !!info && p.pid === info.self;
    }

    function canClose(p) {
        const n = String(p.name).toLowerCase();
        return p.pid > 4 && !isSelf(p) && !U.isProtected(n) && !U.isProtected(n + ".exe");
    }

    function askClose(p) {
        const pid = p.pid, name = p.name;
        try {
            const r = NVG.SystemCall.messageBox({
                title: "Fechar " + name + "?",
                text: "Pede para o processo " + name + " (PID " + pid + ") fechar, como clicar no X.\n" +
                      "Trabalho não salvo nele pode ser perdido.",
                modal: true });
            if (r && typeof r.then === "function")
                r.then(function () { U.endProcess(NVG.SystemCall, pid, false); }, function () {});
        } catch (e) {
            console.warn("messageBox indisponível:", e);
        }
    }

    // ---------- data ----------

    // the collector hub (util.js): one PowerShell for every monitor widget
    CollectorClient {
        id: collector
        onFrameArrived: widget.onFrame(f)
    }

    // the temperature only exists when the system data source can read it (often needs a sensor driver)
    NVG.DataSource {
        id: dsTemp
        configuration: ({ mode: 0, unit: "", interval: 3000, process: [],
                          source: "nvg://system/data#cpu", value: "temperature" })
    }
    NVG.DataSourceRawOutput {
        source: dsTemp
        onResultChanged: {
            const v = Number(result);
            widget.sysTemp = isFinite(v) && v > 0 && v < 150 ? v : 0;
        }
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: {
            widget.now = Date.now();
        }
    }

    // o = { info: { cpu, gpus }, cpu: { total, cores, top, first, self, interval, sys }, sensors }
    function onFrame(f) {
        const o = f.cpu;
        if (!o.total)
            return;
        info = (f.info && f.info.cpu) || info;
        sensors = f.sensors || null;
        total = o.total;
        cores = o.cores || [];
        sys = o.sys || null;
        if (!o.first) {
            topProcs = o.top || [];
            selfCost = U.num(o.self);
        }
        const h = history.slice();
        h.push({ t: Math.min(100, U.num(o.total.t)), k: Math.min(100, U.num(o.total.k)) });
        while (h.length > historyLength)
            h.shift();
        history = h;
        lastFrame = Date.now();
        now = lastFrame;
        updatedAt = U.clock(new Date());
        chart.requestPaint();
        updateAlerts();
    }

    // how long `cond` has been true (0 when false)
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
        const load = U.num(total.t), hog = topProcs.length ? topProcs[0] : null;

        const high = held("high", load >= 90, t);
        if (high >= 30000)
            list.push({ level: 2, key: "high",
                        text: "CPU acima de 90% há " + duration(high) +
                              (hog ? ". Quem mais usa: " + hog.name + " (" + pc(hog.cpu) + ")." : ".") });

        if (hog && hog.cpu >= 40 && !isSelf(hog)) {
            if (hogName !== hog.name) {
                hogName = hog.name;
                hogSince = t;
            }
            if (t - hogSince >= 30000)
                list.push({ level: 1, key: "hog",
                            text: hog.name + (hog.count > 1 ? " (" + hog.count + " processos)" : "") +
                                  " usa " + pc(hog.cpu) + " da CPU há " + duration(t - hogSince) + "." });
        } else {
            hogName = "";
        }

        if (sys && held("queue", sys.queue > 2 * Math.max(1, threadCount), t) >= 10000)
            list.push({ level: 1, key: "queue",
                        text: "Fila do processador: " + sys.queue + " threads esperando vez (mais de 2 por thread lógico = CPU saturada)." });

        const irq = U.num(total.i) + U.num(total.d);
        if (held("irq", irq >= 10, t) >= 10000)
            list.push({ level: 1, key: "irq",
                        text: "Interrupções + DPC em " + pc(irq) + ": costuma ser driver com problema (rede, áudio, USB, GPU)." });

        if (held("slow", total.perf > 0 && total.perf < 70 && load >= 50, t) >= 15000)
            list.push({ level: 1, key: "slow",
                        text: "Com carga, a CPU está a " + pc(total.perf) + " do clock base (" + ghz(clockMHz) +
                              "): plano de energia em economia ou CPU esquentando." });

        if (temperature >= 90)
            list.push({ level: 2, key: "temp", text: "Temperatura da CPU em " + Math.round(temperature) + " °C." });
        else if (temperature >= 80)
            list.push({ level: 1, key: "temp", text: "Temperatura da CPU em " + Math.round(temperature) + " °C." });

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
            NVG.SystemCall.messageBox({ title: "Monitor de CPU", text: a.text, modal: false });
        }
    }

    // ---------- menu ----------

    menu: Menu {
        Menu {
            title: "Ir para a aba"
            MenuItem { text: (widget.tab === 0 ? "● " : "○ ") + "Resumo"; onTriggered: widget.setTab(0) }
            MenuItem { text: (widget.tab === 1 ? "● " : "○ ") + "Processos"; onTriggered: widget.setTab(1) }
            MenuItem { text: (widget.tab === 2 ? "● " : "○ ") + "Sistema"; onTriggered: widget.setTab(2) }
        }
        MenuItem {
            text: (widget.compact ? "☑ " : "☐ ") + "Modo compacto"
            onTriggered: widget.settings.compact = !widget.compact
        }
        MenuItem {
            text: (widget.popupOn ? "☑ " : "☐ ") + "Popup quando a CPU travar (90% por 30 s)"
            onTriggered: widget.settings.popup = !widget.popupOn
        }
        MenuItem {
            text: (widget.sound ? "☑ " : "☐ ") + "Som SAO nos avisos"
            onTriggered: widget.settings.sound = !widget.sound
        }
        MenuSeparator {}
        Menu {
            title: "Plano de energia"
            MenuItem { text: "Alto desempenho"; onTriggered: NVG.SystemCall.execute("powercfg", "/setactive SCHEME_MIN") }
            MenuItem { text: "Equilibrado"; onTriggered: NVG.SystemCall.execute("powercfg", "/setactive SCHEME_BALANCED") }
        }
        MenuItem { text: "Abrir Gerenciador de Tarefas"; onTriggered: NVG.SystemCall.execute("taskmgr", "") }
        MenuItem { text: "Abrir Monitor de Recursos"; onTriggered: NVG.SystemCall.execute("resmon", "") }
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
                    text: "PROCESSADOR"
                    color: U.C.text
                    font.pixelSize: 20
                    font.bold: true
                    font.letterSpacing: 3
                }

                Text {
                    y: 25
                    width: parent.width - 110
                    elide: Text.ElideRight
                    text: widget.noData ? "Sem dados: o PowerShell do monitor não respondeu."
                        : widget.waiting ? "Iniciando a coleta (o primeiro quadro leva alguns segundos)…"
                        : (widget.info ? widget.shortName(widget.info.name) + "  ·  " +
                                         widget.info.cores + " núcleos / " + widget.info.threads + " threads  ·  " : "") +
                          widget.updatedAt
                    color: widget.noData ? U.C.warn : U.C.dim
                    font.pixelSize: 10
                }

                Column {
                    anchors.right: parent.right

                    Text {
                        anchors.right: parent.right
                        text: widget.waiting ? "—" : U.pct(widget.load)
                        color: U.levelColor(widget.load, 0.8, 0.95)
                        font.pixelSize: 26
                        font.bold: true
                    }
                    Text {
                        anchors.right: parent.right
                        text: "CPU EM USO"
                        color: U.C.dim
                        font.pixelSize: 9
                        font.letterSpacing: 1
                    }
                }
            }

            // compact always-visible gauges: load, and temperature (or clock when there is no sensor)
            Row {
                width: parent.width
                spacing: 10

                Repeater {
                    model: 2
                    delegate: Item {
                        readonly property bool hasTemp: widget.temperature > 0
                        readonly property var g: index === 0 ?
                            { label: "CPU", ratio: widget.load, text: U.pct(widget.load), color: U.levelColor(widget.load, 0.8, 0.95) } :
                            hasTemp ?
                            { label: "TEMP", ratio: widget.temperature / 100, text: Math.round(widget.temperature) + " °C",
                              color: U.levelColor(widget.temperature / 100, 0.8, 0.9) } :
                            { label: "CLOCK", ratio: widget.total ? Math.min(1, widget.total.perf / 100) : 0,
                              text: widget.clockMHz > 0 ? widget.ghz(widget.clockMHz) : "—",
                              color: widget.total && widget.total.perf < 70 ? U.C.warn : U.C.accent }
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

            // compact mode: short alert lines instead of tabs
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

            // tab bar
            Row {
                width: parent.width
                spacing: 2
                visible: !widget.compact

                Repeater {
                    model: 3
                    delegate: Rectangle {
                        readonly property bool current: widget.tab === index
                        width: (header.width - 4) / 3
                        height: 24
                        radius: 2
                        color: current ? "#334FC3F7" : (tabMouse.containsMouse ? "#14FFFFFF" : "#0AFFFFFF")
                        border.color: current ? U.C.accent : "transparent"
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: widget.tabNames[index] + (index === 0 && widget.alerts.length ? " ⚠" + widget.alerts.length : "")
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
                height: [pageSummary, pageProcesses, pageSystem][Math.min(widget.tab, 2)].implicitHeight + 4

                // ======================= RESUMO =======================
                Column {
                    id: pageSummary
                    width: parent.width
                    spacing: 10
                    visible: widget.tab === 0

                    // alerts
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
                                        "últimos " + widget.duration(widget.history.length * widget.refreshMs) +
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
                                // total load: filled area
                                ctx.beginPath();
                                ctx.moveTo(x0, height);
                                for (let i = 0; i < h.length; ++i)
                                    ctx.lineTo(x0 + i * step, yOf(h[i].t));
                                ctx.lineTo(x0 + (h.length - 1) * step, height);
                                ctx.closePath();
                                ctx.fillStyle = "#554FC3F7";
                                ctx.fill();
                                ctx.beginPath();
                                for (let i = 0; i < h.length; ++i) {
                                    const x = x0 + i * step, y = yOf(h[i].t);
                                    if (i) ctx.lineTo(x, y); else ctx.moveTo(x, y);
                                }
                                ctx.strokeStyle = U.C.accent;
                                ctx.lineWidth = 1.5;
                                ctx.stroke();
                                // kernel time: line
                                ctx.beginPath();
                                for (let i = 0; i < h.length; ++i) {
                                    const x = x0 + i * step, y = yOf(h[i].k);
                                    if (i) ctx.lineTo(x, y); else ctx.moveTo(x, y);
                                }
                                ctx.strokeStyle = U.C.modified;
                                ctx.lineWidth = 1;
                                ctx.stroke();
                            }
                        }

                        Row {
                            spacing: 14
                            Stat { width: 120; dot: U.C.accent; label: "Uso total"; value: "" }
                            Stat { width: 160; dot: U.C.modified; label: "Kernel (Windows e drivers)"; value: "" }
                        }
                    }

                    // logical processors
                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle {
                            text: "Threads lógicos"
                            detail: widget.busiest >= 0 && widget.cores.length ?
                                        widget.cores.length + " threads  ·  mais carregado: #" + widget.busiest +
                                        " (" + widget.cores[widget.busiest].t + "%)" : ""
                        }

                        Item {
                            id: coreGrid
                            width: parent.width
                            height: 84

                            readonly property int n: Math.max(1, widget.cores.length)
                            readonly property int gap: 3
                            readonly property int pairGap: widget.smt ? 6 : 0
                            readonly property real bw: Math.max(3, (width - (n - 1) * gap - (widget.smt ? (n / 2 - 1) * pairGap : 0)) / n)

                            Repeater {
                                model: widget.cores.length
                                delegate: Item {
                                    readonly property var c: widget.cores[index] || ({ t: 0, k: 0 })
                                    readonly property real barH: coreGrid.height - 30
                                    x: index * (coreGrid.bw + coreGrid.gap) + (widget.smt ? Math.floor(index / 2) * coreGrid.pairGap : 0)
                                    width: coreGrid.bw
                                    height: coreGrid.height

                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: Math.round(c.t)
                                        color: c.t >= 95 ? U.C.bad : c.t >= 80 ? U.C.warn : U.C.dim
                                        font.pixelSize: coreGrid.bw >= 18 ? 10 : 8
                                        visible: coreGrid.bw >= 12
                                    }
                                    Rectangle {
                                        y: 14
                                        width: parent.width
                                        height: barH
                                        radius: 2
                                        color: U.C.free

                                        Rectangle {
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            height: parent.height * Math.min(100, c.t) / 100
                                            radius: 2
                                            color: U.levelColor(c.t / 100, 0.8, 0.95)
                                            Behavior on height { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                                        }
                                        Rectangle {
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            height: parent.height * Math.min(c.t, c.k) / 100
                                            radius: 2
                                            color: U.C.modified
                                            opacity: 0.85
                                            Behavior on height { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                                        }
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: 14 + barH + 2
                                        text: index
                                        color: U.C.faint
                                        font.pixelSize: 9
                                        visible: coreGrid.bw >= 9
                                    }
                                }
                            }

                            // one line under each physical core (its two logical processors)
                            Repeater {
                                model: widget.smt ? widget.cores.length / 2 : 0
                                delegate: Rectangle {
                                    x: 2 * index * (coreGrid.bw + coreGrid.gap) + index * coreGrid.pairGap
                                    y: coreGrid.height - 3
                                    width: 2 * coreGrid.bw + coreGrid.gap
                                    height: 2
                                    color: U.C.line
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: widget.smt ? "Cada par sublinhado é um núcleo físico com Hyper-Threading (2 threads). Laranja = tempo em kernel."
                                             : "Laranja = tempo em kernel (Windows e drivers)."
                            color: U.C.faint
                            font.pixelSize: 9
                            wrapMode: Text.WordWrap
                        }
                    }

                    // load split
                    Column {
                        width: parent.width
                        spacing: 4

                        readonly property real u: widget.total ? U.num(widget.total.u) : 0
                        readonly property real irq: widget.total ? U.num(widget.total.i) : 0
                        readonly property real dpc: widget.total ? U.num(widget.total.d) : 0
                        readonly property real kern: widget.total ? Math.max(0, U.num(widget.total.k) - irq - dpc) : 0
                        readonly property real idle: Math.max(0, 100 - u - kern - irq - dpc)

                        SectionTitle {
                            text: "Divisão da carga"
                            detail: widget.total ? "programas " + Math.round(parent.u) + "%  ·  sistema " + Math.round(widget.total.k) + "%" : ""
                        }

                        StackBar {
                            width: parent.width
                            height: 14
                            total: 100
                            segments: [
                                { value: parent.u, color: U.C.accent },
                                { value: parent.kern, color: U.C.modified },
                                { value: parent.irq, color: U.C.bad },
                                { value: parent.dpc, color: U.C.warn }
                            ]
                        }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; dot: U.C.accent; label: "Usuário (programas)"; value: Math.round(parent.parent.u) + "%" }
                            Stat { width: (parent.width - 16) / 2; dot: U.C.modified; label: "Kernel (Windows)"; value: Math.round(parent.parent.kern) + "%" }
                            Stat { width: (parent.width - 16) / 2; dot: U.C.bad; label: "Interrupções (hardware)"; value: Math.round(parent.parent.irq) + "%" }
                            Stat { width: (parent.width - 16) / 2; dot: U.C.warn; label: "DPC (drivers)"; value: Math.round(parent.parent.dpc) + "%" }
                            Stat { width: (parent.width - 16) / 2; dot: "#607D8B"; label: "Ociosa"; value: Math.round(parent.parent.idle) + "%" }
                            Stat { width: (parent.width - 16) / 2; label: "Fila do processador"; value: widget.sys ? String(widget.sys.queue) : "—"
                                   valueColor: widget.sys && widget.sys.queue > 2 * widget.threadCount ? U.C.warn : U.C.text }
                        }
                    }

                    // clock
                    Column {
                        width: parent.width
                        spacing: 4

                        readonly property real perf: widget.total ? U.num(widget.total.perf) : 0

                        SectionTitle {
                            text: "Frequência"
                            detail: widget.clockMHz > 0 ? widget.ghz(widget.clockMHz) + "  (" + Math.round(parent.perf) + "% do base" +
                                                          (parent.perf > 100 ? ", turbo" : "") + ")" : ""
                        }

                        StackBar {
                            width: parent.width
                            height: 10
                            total: 150
                            segments: [ { value: Math.min(150, parent.perf), color: parent.perf < 70 ? U.C.warn : parent.perf > 100 ? U.C.ok : U.C.accent } ]

                            // where the base clock is
                            Rectangle {
                                x: parent.width * 100 / 150
                                width: 2
                                height: parent.height
                                color: U.C.text
                                opacity: 0.7
                            }
                        }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; label: "Clock atual (estimado)"; value: widget.clockMHz > 0 ? widget.ghz(widget.clockMHz) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Clock base"; value: widget.info ? widget.ghz(widget.info.maxMHz) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Temperatura"; value: widget.temperature > 0 ? Math.round(widget.temperature) + " °C" : "sem sensor (veja Sistema)"
                                   valueColor: widget.temperature >= 80 ? U.C.warn : widget.temperature > 0 ? U.C.text : U.C.faint }
                            Stat { width: (parent.width - 16) / 2; label: "Custo do coletor"; value: widget.waiting ? "—" : U.comma(widget.selfCost.toFixed(1)) + "%" }
                        }

                        Text {
                            width: parent.width
                            text: "A linha branca marca o clock base; passar dela é turbo. Abaixo de 70% com carga: economia de energia ou calor."
                            color: U.C.faint
                            font.pixelSize: 9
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

                    readonly property real maxCpu: {
                        let m = 1;
                        for (let i = 0; i < widget.topProcs.length; ++i)
                            m = Math.max(m, widget.topProcs[i].cpu);
                        return m;
                    }

                    SectionTitle {
                        text: "Quem está usando a CPU"
                        detail: widget.topProcs.length ? "últimos " + widget.duration(widget.refreshMs) : ""
                    }

                    Text {
                        width: parent.width
                        visible: !widget.topProcs.length
                        text: widget.waiting || widget.history.length < 2 ? "Medindo… (precisa de dois quadros)" : "Nenhum processo usou CPU no último intervalo."
                        color: U.C.dim
                        font.pixelSize: 11
                    }

                    Repeater {
                        model: widget.topProcs.length
                        delegate: Rectangle {
                            readonly property var p: widget.topProcs[index] || ({ name: "", pid: 0, count: 0, threads: 0, cpu: 0 })
                            width: pageProcesses.width
                            height: 30
                            radius: 2
                            color: rowMouse.containsMouse ? "#14FFFFFF" : (index % 2 ? "transparent" : "#08FFFFFF")

                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                            }

                            Text {
                                x: 6
                                y: 3
                                width: parent.width - 150
                                elide: Text.ElideRight
                                text: p.name + (p.count > 1 ? "  ×" + p.count : "") + (widget.isSelf(p) ? "  (coletor RAMScan)" : "")
                                color: U.C.text
                                font.pixelSize: 11
                                font.bold: index === 0
                            }
                            Text {
                                x: 6
                                y: 17
                                text: "PID " + p.pid + "  ·  " + p.threads + " threads"
                                color: U.C.faint
                                font.pixelSize: 9
                            }
                            Rectangle {
                                x: parent.width - 140
                                y: 12
                                width: 70
                                height: 6
                                radius: 3
                                color: U.C.free
                                Rectangle {
                                    width: parent.width * Math.min(1, p.cpu / pageProcesses.maxCpu)
                                    height: parent.height
                                    radius: 3
                                    color: U.levelColor(p.cpu / 100, 0.25, 0.5)
                                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                                }
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 28
                                y: 8
                                text: widget.pc(p.cpu)
                                color: p.cpu >= 50 ? U.C.bad : p.cpu >= 25 ? U.C.warn : U.C.text
                                font.pixelSize: 12
                                font.bold: true
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                y: 6
                                text: "✕"
                                visible: rowMouse.containsMouse || closeMouse.containsMouse
                                opacity: widget.canClose(p) ? 1 : 0.25
                                color: closeMouse.containsMouse && widget.canClose(p) ? U.C.bad : U.C.dim
                                font.pixelSize: 14

                                MouseArea {
                                    id: closeMouse
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    enabled: widget.canClose(p)
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: widget.askClose(p)
                                }
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        topPadding: 6
                        text: "Porcentagem de toda a CPU (100% = os " + widget.threadCount + " threads juntos), como no Gerenciador de Tarefas. " +
                              "Processos com o mesmo nome são somados. O ✕ pede para o programa fechar (processos do Windows ficam bloqueados)."
                        color: U.C.faint
                        font.pixelSize: 9
                        wrapMode: Text.WordWrap
                    }
                }

                // ======================= SISTEMA =======================
                Column {
                    id: pageSystem
                    width: parent.width
                    spacing: 10
                    visible: widget.tab === 2

                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle { text: "Processador"; detail: widget.info ? String(widget.info.vendor || "") : "" }

                        Text {
                            width: parent.width
                            text: widget.info ? String(widget.info.name) : "—"
                            color: U.C.text
                            font.pixelSize: 12
                            font.bold: true
                            wrapMode: Text.WordWrap
                        }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; label: "Núcleos físicos"; value: widget.info ? String(widget.info.cores) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Threads lógicos"; value: widget.info ? String(widget.info.threads) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Clock base"; value: widget.info ? widget.ghz(widget.info.maxMHz) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Soquetes"; value: widget.info ? String(widget.info.sockets) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Cache L2"; value: widget.info && widget.info.l2 ? U.fmt(widget.info.l2 * 1024) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Cache L3"; value: widget.info && widget.info.l3 ? U.fmt(widget.info.l3 * 1024) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Hyper-Threading"; value: widget.smt ? "ligado" : widget.info ? "não" : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Virtualização (BIOS)"; value: widget.info ? (widget.info.virt ? "ligada" : "desligada") : "—" }
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle { text: "Agendador do Windows"; detail: widget.sys ? "ligado há " + widget.uptime(widget.sys.uptime) : "" }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; label: "Processos"; value: widget.sys ? U.thousands(widget.sys.procs) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Threads"; value: widget.sys ? U.thousands(widget.sys.threads) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Trocas de contexto/s"; value: widget.sys ? U.thousands(widget.sys.ctx) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Chamadas de sistema/s"; value: widget.sys ? U.thousands(widget.sys.calls) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Fila do processador"; value: widget.sys ? String(widget.sys.queue) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Ligado há"; value: widget.sys ? widget.uptime(widget.sys.uptime) : "—" }
                        }

                        Text {
                            width: parent.width
                            text: "Fila = threads prontos esperando um processador livre. Mais de 2 por thread lógico por muito tempo indica CPU saturada. " +
                                  "Muitas trocas de contexto com pouca carga costumam ser programas acordando à toa (timers, polling)."
                            color: U.C.faint
                            font.pixelSize: 9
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

                            Stat { width: (parent.width - 16) / 2; label: "Intervalo"; value: widget.duration(widget.refreshMs) }
                            Stat { width: (parent.width - 16) / 2; label: "Custo do coletor"; value: widget.waiting ? "—" : U.comma(widget.selfCost.toFixed(1)) + "% da CPU" }
                            Stat { width: (parent.width - 16) / 2; label: "Fonte"; value: collector.owner ? "este widget roda o coletor" : "compartilhada"
                                   valueColor: U.C.text }
                            Stat { width: (parent.width - 16) / 2; label: "Temperatura"; value: widget.tempSource || "sem sensor"
                                   valueColor: widget.tempSource ? U.C.text : U.C.faint }
                        }

                        Text {
                            width: parent.width
                            text: "Um único PowerShell (o coletor) roda fora do SAO Utils e serve os monitores de CPU, GPU e RAM; ele fecha sozinho quando o SAO Utils fecha. " +
                                  "Widgets ligados ao coletor agora: " + collector.members + ". " +
                                  (widget.tempSource ? "" : "Para ver a temperatura, deixe o LibreHardwareMonitor aberto (como administrador): o coletor lê os sensores dele sozinho.")
                            color: U.C.faint
                            font.pixelSize: 9
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }
        }
    }
}
