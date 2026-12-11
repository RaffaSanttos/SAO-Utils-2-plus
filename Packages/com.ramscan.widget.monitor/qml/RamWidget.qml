import QtQuick 2.12
import QtQuick.Controls 2.12

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "util.js" as U

T.Widget {
    id: widget

    title: "Monitor de RAM"
    solid: true
    resizable: true

    implicitWidth: 480
    implicitHeight: 600

    // ---------- settings ----------
    readonly property string sortKey: settings.sortKey ?? "private"
    readonly property bool grouped: settings.grouped ?? true
    readonly property int rowLimit: settings.rowLimit ?? 30
    readonly property int tab: settings.tab ?? 0
    readonly property bool showDiagnostics: settings.showDiagnostics ?? false
    // collection modes: "shared" = process list from the shared collector (scripts/collector.ps1,
    // outside SAO Utils, no WMI), "all" = WMI inside SAO Utils, "ps" = one PowerShell per query,
    // "noproc" = no process queries, "none" = no WMI at all
    readonly property string collect: settings.collect ?? "shared"
    readonly property int procInterval: settings.procInterval ?? 5000
    readonly property bool wantMemory: collect !== "none"
    readonly property bool sharedProcesses: collect === "shared"
    // when the shared collector stays silent, fall back to one PowerShell per query
    property bool sharedSilent: false
    property real sharedProcsAt: 0
    property real sharedTakenAt: 0
    readonly property bool psProcesses: collect === "ps" || (sharedProcesses && sharedSilent)
    readonly property bool wmiProcesses: collect === "all"
    readonly property bool wantProcesses: wmiProcesses || psProcesses || sharedProcesses
    readonly property bool normalMode: collect === "all" || collect === "ps" || collect === "shared"
    readonly property bool sound: settings.sound ?? true
    property string psBuffer: ""
    // The process query is what makes SAO Utils grow (~0.5 MB per query, measured 06/12),
    // so it only runs fast while the Processes tab is on screen; otherwise once a minute
    // (enough for the growth alerts, which are time-based).
    readonly property bool procVisible: tab === 1 && !compact
    readonly property int backgroundInterval: 60000
    readonly property int activeProcInterval: procVisible ? procInterval : backgroundInterval
    readonly property bool notifyOn: settings.notify ?? true
    readonly property bool compact: settings.compact ?? false

    property var notifiedAt: ({})

    // ---------- notification history ("Avisos" tab) ----------
    readonly property int noticesMax: 30
    readonly property int noticesTab: 4
    property var notices: []            // newest first: { id, when, title, details: [..], target: {pid,name,path} }
    property int unread: settings.noticeUnread ?? 0
    property string openNoticeId: ""
    property string lastNoticeId: ""

    Component.onCompleted: {
        const saved = U.parse(settings.noticeLog || "");
        if (saved && saved.length)
            notices = saved;
    }

    NVG.Notification {
        id: notifier
        // whichever button is clicked, open the notice in a SAO window (it also stays in the Avisos tab)
        onAccepted: { active = false; widget.showNoticeWindow(widget.lastNoticeId); }
        onRejected: { active = false; widget.showNoticeWindow(widget.lastNoticeId); }
    }

    property var noticeWindow: null

    Component {
        id: cNoticeWindow
        NoticeWindow { onClosing: { widget.noticeWindow = null; destroy(); } }
    }

    function findNotice(id) {
        for (let i = 0; i < notices.length; ++i)
            if (notices[i].id === id)
                return notices[i];
        return null;
    }

    // 3 short lines for the official popup: two key numbers + the biggest process
    function noticeSummary(n) {
        const out = [];
        let top = "";
        const details = n.details || [];
        for (let i = 0; i < details.length; ++i) {
            const s = String(details[i]);
            if (s.indexOf("   ") === 0) {
                if (!top) {
                    const name = s.trim().split(" — ")[0];
                    const commit = (s.split("commit ")[1] || "").split(" ·")[0];
                    top = "Maior: " + name + (commit ? " (" + commit + ")" : "");
                }
            } else if (s.trim().length && s.slice(-1) !== ":" && out.length < 1) {
                out.push(s.replace(/^Processo: /, ""));
            }
        }
        if (top)
            out.push(top);
        else if (details.length > 2 && String(details[2]).trim().length)
            out.push(String(details[2]));
        out.push("OK → aba Avisos  ·  " + String(n.when).split(" ").pop());
        return out.join("\n");
    }

    function showNoticeWindow(id) {
        const n = findNotice(id) || notices[0];
        if (!n)
            return;
        openNoticeId = n.id;   // also expanded in the Avisos tab

        // The official SAO Utils message popup (same call the system "notify" action makes).
        // That popup only fits ~3 short lines, so it gets a summary; the full snapshot is in the Avisos tab.
        try {
            const id = n.id;
            const r = NVG.SystemCall.messageBox({ title: n.title, text: noticeSummary(n), modal: true });
            // modal = the system's confirm style (used by "confirm before action"): OK takes you to the Avisos tab
            if (r && typeof r.then === "function")
                r.then(function () { widget.openNotice(id); }, function () {});
            return;
        } catch (e) {
            console.warn("messageBox indisponível, usando janela própria:", e);
        }

        if (noticeWindow) {
            noticeWindow.notice = n;
            noticeWindow.requestActivate();
        } else {
            noticeWindow = cNoticeWindow.createObject(widget, { notice: n, monitor: widget });
        }
    }

    // Records a notice (with a snapshot of the moment) and shows a SAO Utils notification,
    // at most once per cooldownMs for the same key.
    function notify(key, title, cooldownMs, details, target) {
        if (!notifyOn)
            return;
        const now = Date.now();
        if (notifiedAt[key] && now - notifiedAt[key] < cooldownMs)
            return;
        notifiedAt[key] = now;

        const d = new Date(now);
        const entry = { id: String(now), when: U.pad(d.getDate()) + "/" + U.pad(d.getMonth() + 1) + " " + U.clock(d),
                        title: title, details: details || [], target: target || null };
        const list = [entry].concat(notices).slice(0, noticesMax);
        notices = list;
        settings.noticeLog = JSON.stringify(list);
        if (tab !== noticesTab) {
            unread = unread + 1;
            settings.noticeUnread = unread;
        }
        lastNoticeId = entry.id;

        notifier.title = title + "  (clique para ver detalhes)";
        notifier.active = true;
        if (sound)
            NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
    }

    function openNotice(id) {
        openNoticeId = id || "";
        setTab(noticesTab);
    }

    function clearNotices() {
        notices = [];
        settings.noticeLog = "[]";
        unread = 0;
        settings.noticeUnread = 0;
        openNoticeId = "";
    }

    // "name ×count — commit X · RAM Y" for the top n process groups by `key`
    function topLines(key, n) {
        const groups = {}, all = [];
        for (let i = 0; i < processes.length; ++i) {
            const p = processes[i], k = p.name.toLowerCase();
            let g = groups[k];
            if (!g) { g = groups[k] = { name: p.name, count: 0, priv: 0, ws: 0 }; all.push(g); }
            g.count += 1; g.priv += p.priv; g.ws += p.ws;
        }
        all.sort((x, y) => y[key] - x[key]);
        return all.slice(0, n).map(g => "   " + g.name + (g.count > 1 ? " ×" + g.count : "") +
                                         " — commit " + U.fmt(g.priv) + " · RAM " + U.fmt(g.ws));
    }

    function commitDetails() {
        if (!mem)
            return ["Sem dados de memória no momento."];
        return ["Commit: " + U.fmt(mem.committed) + " de " + U.fmt(mem.limit) + " (" + U.pct(mem.committed / mem.limit) + ")",
                "Livre para comprometer: " + U.fmt(Math.max(0, mem.limit - mem.committed)),
                "RAM disponível: " + U.fmt(mem.avail) + (totalPhys > 0 ? " de " + U.fmt(totalPhys) : ""),
                "",
                "Quem mais reservava memória (commit):"].concat(topLines("priv", 6));
    }

    function ramDetails() {
        if (!mem)
            return ["Sem dados de memória no momento."];
        return ["RAM disponível: " + U.fmt(mem.avail) + (totalPhys > 0 ? " de " + U.fmt(totalPhys) : ""),
                "Standby (cache): " + U.fmt(mem.standby) + "  ·  Comprimida: " + U.fmt(stats.compressed),
                "Commit: " + U.fmt(mem.committed) + " de " + U.fmt(mem.limit),
                "",
                "Quem mais usava RAM física:"].concat(topLines("ws", 6));
    }

    function growthDetails(p) {
        return ["Processo: " + p.name + "  (PID " + p.pid + ")",
                "Cresceu: " + U.growth(p.growth) + " em " + U.minutes(p.span),
                "Agora: commit " + U.fmt(p.priv) + " · RAM " + U.fmt(p.ws),
                "Threads " + U.thousands(p.threads) + " · Handles " + U.thousands(p.handles),
                "Aberto em: " + U.wmiDate(p.created),
                "Caminho: " + (paths[p.pid] || "desconhecido")];
    }

    function showProcess(target) {
        if (!target)
            return;
        expandedKey = grouped ? "n:" + String(target.name).toLowerCase() : "p:" + target.pid;
        setTab(1);
    }

    function isRunning(pid) {
        for (let i = 0; i < processes.length; ++i)
            if (processes[i].pid === pid)
                return true;
        return false;
    }

    readonly property var tabNames: ["Resumo", "Processos", "Histórico", "Hardware", "Avisos"]

    property string diagnostics: ""

    Timer {
        interval: 2000
        running: widget.dataError || widget.showDiagnostics
        repeat: true
        triggeredOnStart: true
        onTriggered: widget.diagnostics = [
            U.describe("Memória", dsMemory, outMemory),
            U.describe("Processos", dsProcesses, outProcesses),
            U.describe("Sistema", dsSystem, outSystem),
            U.describe("Paginação", dsPagefile, outPagefile),
            U.describe("Pentes", dsModules, outModules)
        ].join("\n")
    }

    // ---------- state ----------
    readonly property int windowMs: 5 * 60 * 1000   // growth window
    readonly property int historyLength: 300         // samples (x 2 s = 10 min)

    property var mem: null
    property real totalPhys: 0
    property real installed: 0
    property var pagefiles: []
    property var modules: []
    property var processes: []
    property var paths: ({})
    property string alertsKey: ""
    property var rows: []
    property int totalRows: 0
    property var stats: ({ count: 0, threads: 0, handles: 0, compressed: 0, compressedPriv: 0 })
    property var history: []
    property var peak: ({ ram: 0, commit: 0 })
    property var alerts: []
    property string expandedKey: ""
    property string updatedAt: "--:--:--"
    property bool dataError: false

    property var track: ({})
    property real trackStart: Date.now()

    onSortKeyChanged: rebuildRows()
    onGroupedChanged: rebuildRows()
    onRowLimitChanged: rebuildRows()
    onTabChanged: {
        rebuildRows();
        if (tab === noticesTab && unread) {
            unread = 0;
            settings.noticeUnread = 0;
        }
    }

    // Ask the JS engine to free garbage regularly so the heap does not keep growing.
    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: gc()
    }

    function setTab(i) {
        settings.tab = i;
        scroller.contentY = 0;
    }

    menu: Menu {
        Menu {
            title: "Ir para a aba"
            MenuItem { text: (widget.tab === 0 ? "● " : "○ ") + "Resumo"; onTriggered: widget.setTab(0) }
            MenuItem { text: (widget.tab === 1 ? "● " : "○ ") + "Processos"; onTriggered: widget.setTab(1) }
            MenuItem { text: (widget.tab === 2 ? "● " : "○ ") + "Histórico"; onTriggered: widget.setTab(2) }
            MenuItem { text: (widget.tab === 3 ? "● " : "○ ") + "Hardware"; onTriggered: widget.setTab(3) }
            MenuItem { text: (widget.tab === 4 ? "● " : "○ ") + "Avisos"; onTriggered: widget.setTab(4) }
        }
        MenuSeparator {}
        MenuItem {
            text: (widget.grouped ? "☑ " : "☐ ") + "Agrupar processos pelo nome"
            onTriggered: widget.settings.grouped = !widget.grouped
        }
        Menu {
            title: "Ordenar processos por"
            MenuItem { text: (widget.sortKey === "private" ? "● " : "○ ") + "Memória comprometida (commit)"; onTriggered: widget.settings.sortKey = "private" }
            MenuItem { text: (widget.sortKey === "ws" ? "● " : "○ ") + "RAM física (working set)"; onTriggered: widget.settings.sortKey = "ws" }
            MenuItem { text: (widget.sortKey === "growth" ? "● " : "○ ") + "Crescimento em 5 min"; onTriggered: widget.settings.sortKey = "growth" }
            MenuItem { text: (widget.sortKey === "handles" ? "● " : "○ ") + "Handles"; onTriggered: widget.settings.sortKey = "handles" }
        }
        Menu {
            title: "Quantidade de processos"
            MenuItem { text: (widget.rowLimit === 15 ? "● " : "○ ") + "15"; onTriggered: widget.settings.rowLimit = 15 }
            MenuItem { text: (widget.rowLimit === 30 ? "● " : "○ ") + "30"; onTriggered: widget.settings.rowLimit = 30 }
            MenuItem { text: (widget.rowLimit === 60 ? "● " : "○ ") + "60"; onTriggered: widget.settings.rowLimit = 60 }
            MenuItem { text: (widget.rowLimit === 999 ? "● " : "○ ") + "Todos"; onTriggered: widget.settings.rowLimit = 999 }
        }
        MenuItem {
            text: (widget.compact ? "☑ " : "☐ ") + "Modo compacto"
            onTriggered: widget.settings.compact = !widget.compact
        }
        MenuItem {
            text: (widget.notifyOn ? "☑ " : "☐ ") + "Notificações (commit alto, processo crescendo)"
            onTriggered: widget.settings.notify = !widget.notifyOn
        }
        Menu {
            title: "Atualizar processos (aba aberta)"
            MenuItem { text: (widget.procInterval === 3000 ? "● " : "○ ") + "3 s"; onTriggered: widget.settings.procInterval = 3000 }
            MenuItem { text: (widget.procInterval === 5000 ? "● " : "○ ") + "5 s"; onTriggered: widget.settings.procInterval = 5000 }
            MenuItem { text: (widget.procInterval === 10000 ? "● " : "○ ") + "10 s"; onTriggered: widget.settings.procInterval = 10000 }
            MenuItem { text: (widget.procInterval === 30000 ? "● " : "○ ") + "30 s"; onTriggered: widget.settings.procInterval = 30000 }
        }
        MenuSeparator {}
        Menu {
            title: "Teste de memória (coleta)"
            MenuItem { text: (widget.collect === "shared" ? "● " : "○ ") + "Coletor compartilhado (recomendado)"; onTriggered: widget.settings.collect = "shared" }
            MenuItem { text: (widget.collect === "all" ? "● " : "○ ") + "WMI dentro do SAO Utils (antigo)"; onTriggered: widget.settings.collect = "all" }
            MenuItem { text: (widget.collect === "ps" ? "● " : "○ ") + "Processos via PowerShell (fora do SAO Utils)"; onTriggered: widget.settings.collect = "ps" }
            MenuItem { text: (widget.collect === "noproc" ? "● " : "○ ") + "Sem lista de processos"; onTriggered: widget.settings.collect = "noproc" }
            MenuItem { text: (widget.collect === "none" ? "● " : "○ ") + "Tudo pausado"; onTriggered: widget.settings.collect = "none" }
        }
        MenuItem {
            text: (widget.sound ? "☑ " : "☐ ") + "Som SAO nos avisos"
            onTriggered: widget.settings.sound = !widget.sound
        }
        MenuItem {
            text: (widget.showDiagnostics ? "☑ " : "☐ ") + "Mostrar diagnóstico"
            onTriggered: widget.settings.showDiagnostics = !widget.showDiagnostics
        }
        MenuItem {
            text: "Enviar aviso de teste"
            onTriggered: widget.notify("test:" + Date.now(), "Aviso de teste do Monitor de RAM", 0, widget.commitDetails())
        }
        MenuItem {
            text: "Zerar medição de crescimento"
            onTriggered: {
                widget.track = {};
                widget.trackStart = Date.now();
                widget.rebuildRows();
            }
        }
    }

    // ---------- data sources (WMI Data Extension) ----------

    NVG.DataSource {
        id: dsMemory
        configuration: U.wmi("SELECT AvailableBytes, CommittedBytes, CommitLimit, CacheBytes, " +
                             "PoolPagedBytes, PoolNonpagedBytes, ModifiedPageListBytes, " +
                             "StandbyCacheCoreBytes, StandbyCacheNormalPriorityBytes, StandbyCacheReserveBytes, " +
                             "FreeAndZeroPageListBytes, PagesPersec, PageFaultsPersec, PageReadsPersec " +
                             "FROM Win32_PerfFormattedData_PerfOS_Memory", 2000, widget.wantMemory)
    }
    NVG.DataSourceRawOutput {
        id: outMemory
        source: dsMemory
        onResultChanged: widget.onMemory(result)
    }

    NVG.DataSource {
        id: dsProcesses
        configuration: U.wmi("SELECT ProcessId, ParentProcessId, Name, WorkingSetSize, PrivatePageCount, " +
                             "ThreadCount, HandleCount, CreationDate FROM Win32_Process", widget.activeProcInterval, widget.wmiProcesses)
    }
    NVG.DataSourceRawOutput {
        id: outProcesses
        source: dsProcesses
        onResultChanged: widget.onProcesses(result)
    }

    NVG.DataSource {
        id: dsPaths
        configuration: U.wmi("SELECT ProcessId, ExecutablePath FROM Win32_Process", widget.procVisible ? 60000 : 300000, widget.wmiProcesses)
    }
    NVG.DataSourceRawOutput {
        id: outPaths
        source: dsPaths
        onResultChanged: {
            const a = U.parse(result) || [];
            const map = {};
            for (let i = 0; i < a.length; ++i) {
                if (a[i].ExecutablePath)
                    map[U.num(a[i].ProcessId)] = String(a[i].ExecutablePath);
            }
            widget.paths = map;
        }
    }

    // Same list from the collector hub (util.js): read from native APIs by the one PowerShell that
    // also serves the CPU and GPU monitors, every 6 s. Taken at the chosen interval while the
    // Processes tab is open, otherwise once a minute.
    Loader {
        active: widget.sharedProcesses
        sourceComponent: Component {
            CollectorClient {
                onProcsArrived: widget.onSharedProcesses(text)
            }
        }
    }
    function onSharedProcesses(text) {
        if (!widget.sharedProcesses || text.charAt(0) !== "[")
            return;
        const t = Date.now();
        widget.sharedProcsAt = t;
        widget.sharedSilent = false;
        if (widget.sharedTakenAt && t - widget.sharedTakenAt < widget.activeProcInterval - 500)
            return;
        widget.sharedTakenAt = t;
        const a = U.parse(text) || [];
        const map = {};
        for (let i = 0; i < a.length; ++i) {
            if (a[i].ExecutablePath)
                map[U.num(a[i].ProcessId)] = String(a[i].ExecutablePath);
        }
        widget.paths = map;
        widget.onProcesses(text);
    }
    Timer {
        interval: 10000
        running: widget.sharedProcesses
        repeat: true
        onTriggered: {
            const since = widget.sharedProcsAt || widget.startedAtMs;
            widget.sharedSilent = Date.now() - since > 70000;
        }
    }
    readonly property real startedAtMs: Date.now()

    // Same list through PowerShell (Get-CimInstance in its own process): the WMI leak stays in a
    // process that ends after each query. Costs about 1.5 s of CPU per run, so at least 15 s apart.
    NVG.DataSource {
        id: dsPsProcesses
        configuration: widget.psProcesses ?
                           U.powershell(U.PROCESSES, widget.procVisible ? Math.max(widget.procInterval, 15000) : widget.backgroundInterval) : null
    }
    NVG.DataSourceRawOutput {
        source: dsPsProcesses
        onResultChanged: {
            const r = U.takeFramed(widget.psBuffer, result);
            widget.psBuffer = r.buffer;
            if (r.payload === null)
                return;
            const a = U.parse(r.payload) || [];
            const map = {};
            for (let i = 0; i < a.length; ++i) {
                if (a[i].ExecutablePath)
                    map[U.num(a[i].ProcessId)] = String(a[i].ExecutablePath);
            }
            widget.paths = map;
            widget.onProcesses(r.payload);
        }
    }

    NVG.DataSource {
        id: dsSystem
        configuration: U.wmi("SELECT TotalVisibleMemorySize FROM Win32_OperatingSystem", 30000, widget.wantMemory)
    }
    NVG.DataSourceRawOutput {
        id: outSystem
        source: dsSystem
        onResultChanged: {
            const a = U.parse(result);
            if (a && a.length)
                widget.totalPhys = U.num(a[0].TotalVisibleMemorySize) * 1024;
        }
    }

    NVG.DataSource {
        id: dsPagefile
        configuration: U.wmi("SELECT Name, AllocatedBaseSize, CurrentUsage, PeakUsage FROM Win32_PageFileUsage", 5000, widget.wantMemory)
    }
    NVG.DataSourceRawOutput {
        id: outPagefile
        source: dsPagefile
        onResultChanged: widget.pagefiles = U.parse(result) || []
    }

    NVG.DataSource {
        id: dsModules
        configuration: U.wmi("SELECT Capacity, Speed, ConfiguredClockSpeed, Manufacturer, PartNumber, " +
                             "DeviceLocator, SMBIOSMemoryType FROM Win32_PhysicalMemory", 120000, widget.wantMemory)
    }
    NVG.DataSourceRawOutput {
        id: outModules
        source: dsModules
        onResultChanged: {
            const a = U.parse(result) || [];
            let sum = 0;
            for (let i = 0; i < a.length; ++i)
                sum += U.num(a[i].Capacity);
            widget.modules = a;
            widget.installed = sum;
        }
    }

    // ---------- logic ----------

    function onMemory(text) {
        const a = U.parse(text);
        if (!a || !a.length) {
            dataError = widget.wantMemory;
            return;
        }
        dataError = false;

        const m = a[0];
        const n = (k) => U.num(m[k]);
        mem = {
            avail: n("AvailableBytes"),
            committed: n("CommittedBytes"),
            limit: n("CommitLimit"),
            cache: n("CacheBytes"),
            paged: n("PoolPagedBytes"),
            nonpaged: n("PoolNonpagedBytes"),
            modified: n("ModifiedPageListBytes"),
            standby: n("StandbyCacheCoreBytes") + n("StandbyCacheNormalPriorityBytes") + n("StandbyCacheReserveBytes"),
            free: n("FreeAndZeroPageListBytes"),
            pages: n("PagesPersec"),
            faults: n("PageFaultsPersec"),
            reads: n("PageReadsPersec")
        };

        if (totalPhys > 0 && mem.limit > 0) {
            const sample = { ram: 1 - mem.avail / totalPhys, commit: mem.committed / mem.limit };
            const h = history.slice();
            h.push(sample);
            while (h.length > historyLength)
                h.shift();
            history = h;
            peak = { ram: Math.max(peak.ram, sample.ram), commit: Math.max(peak.commit, sample.commit) };
            if (chart.visible)
                chart.requestPaint();
        }

        updatedAt = U.clock(new Date());
        updateAlerts();
    }

    function onProcesses(text) {
        const a = U.parse(text);
        if (!a)
            return;

        const now = Date.now();
        const seen = {};
        const list = [];
        let threads = 0, handles = 0, compressed = 0, compressedPriv = 0;

        for (let i = 0; i < a.length; ++i) {
            const o = a[i];
            const p = {
                pid: U.num(o.ProcessId),
                ppid: U.num(o.ParentProcessId),
                name: String(o.Name || "?"),
                ws: U.num(o.WorkingSetSize),
                priv: U.num(o.PrivatePageCount),
                threads: U.num(o.ThreadCount),
                handles: U.num(o.HandleCount),
                created: o.CreationDate || "",
                growth: 0,
                span: 0
            };
            if (p.pid === 0)
                continue; // System Idle Process

            threads += p.threads;
            handles += p.handles;
            if (p.name === "Memory Compression") {
                compressed = p.ws;
                compressedPriv = p.priv;
            }

            // growth tracking (private commit over the last 5 minutes)
            let t = track[p.pid];
            if (!t || t.name !== p.name || t.created !== p.created) {
                t = { name: p.name, created: p.created, samples: [] };
                track[p.pid] = t;
            }
            t.samples.push([now, p.priv]);
            while (t.samples.length > 2 && now - t.samples[1][0] >= windowMs)
                t.samples.shift();
            const first = t.samples[0];
            p.growth = p.priv - first[1];
            p.span = now - first[0];

            seen[p.pid] = true;
            list.push(p);
        }

        for (const pid in track) {
            if (!seen[pid])
                delete track[pid];
        }

        processes = list;
        stats = { count: list.length, threads: threads, handles: handles,
                  compressed: compressed, compressedPriv: compressedPriv };
        rebuildRows();
        updateAlerts();
    }

    function rebuildRows() {
        if (tab !== 1)
            return;

        let all = [];

        if (grouped) {
            const groups = {};
            for (let i = 0; i < processes.length; ++i) {
                const p = processes[i];
                const k = p.name.toLowerCase();
                let g = groups[k];
                if (!g) {
                    g = { key: "n:" + k, name: p.name, count: 0, ws: 0, priv: 0,
                          threads: 0, handles: 0, growth: 0, items: [] };
                    groups[k] = g;
                    all.push(g);
                }
                g.count += 1;
                g.ws += p.ws;
                g.priv += p.priv;
                g.threads += p.threads;
                g.handles += p.handles;
                g.growth += p.growth;
                g.items.push(p);
            }
            for (let i = 0; i < all.length; ++i)
                all[i].items.sort((x, y) => y.priv - x.priv);
        } else {
            for (let i = 0; i < processes.length; ++i) {
                const p = processes[i];
                all.push({ key: "p:" + p.pid, name: p.name + "  (" + p.pid + ")", count: 1,
                           ws: p.ws, priv: p.priv, threads: p.threads, handles: p.handles,
                           growth: p.growth, items: [p] });
            }
        }

        const key = sortKey === "ws" ? "ws" :
                    sortKey === "growth" ? "growth" :
                    sortKey === "handles" ? "handles" : "priv";
        all.sort((x, y) => y[key] - x[key]);
        totalRows = all.length;
        rows = all.slice(0, rowLimit);
    }

    function updateAlerts() {
        const list = [];

        if (mem && mem.limit > 0) {
            const c = mem.committed / mem.limit;
            if (c >= 0.9)
                list.push({ level: 2, text: "Memória comprometida em " + U.pct(c) + " do limite. O Windows pode fechar programas por falta de memória." });
            else if (c >= 0.8)
                list.push({ level: 1, text: "Memória comprometida em " + U.pct(c) + " do limite (" + U.fmt(mem.limit - mem.committed) + " livres)." });

            if (totalPhys > 0 && mem.avail / totalPhys < 0.1)
                list.push({ level: 2, text: "RAM física quase cheia: só " + U.fmt(mem.avail) + " disponíveis." });

            if (c >= 0.85)
                notify("commit", "Memória comprometida em " + U.pct(c) + ": risco de programas fecharem", 10 * 60000, commitDetails());
            if (totalPhys > 0 && mem.avail / totalPhys < 0.08)
                notify("ram", "RAM quase cheia: só " + U.fmt(mem.avail) + " disponíveis", 10 * 60000, ramDetails());

            if (mem.nonpaged >= 750 * U.MB)
                list.push({ level: 1, text: "Pool não paginado alto (" + U.fmt(mem.nonpaged) + "). O normal é 200–500 MB; costuma indicar driver vazando memória." });

            if (mem.pages >= 1000)
                list.push({ level: 1, text: "Paginação intensa: " + U.thousands(mem.pages) + " páginas/s indo e vindo do disco." });
        }

        // processes that grew a lot
        const growing = processes.filter(p => p.growth >= 200 * U.MB && p.span >= 60000)
                                 .sort((x, y) => y.growth - x.growth);
        for (let i = 0; i < Math.min(3, growing.length); ++i) {
            const p = growing[i];
            list.push({ level: 1, text: p.name + " (PID " + p.pid + ") cresceu " + U.growth(p.growth) + " em " + U.minutes(p.span) + "." });
            if (p.growth >= 500 * U.MB)
                notify("grow:" + p.pid, p.name + " cresceu " + U.growth(p.growth) + " em " + U.minutes(p.span), 15 * 60000, growthDetails(p), { pid: p.pid, name: p.name, path: paths[p.pid] || "" });
        }

        // processes holding a lot of commit that is not in RAM
        const hoarding = processes.filter(p => p.priv >= 1.5 * U.GB && p.ws < p.priv * 0.1 &&
                                               p.name !== "Memory Compression")
                                  .sort((x, y) => y.priv - x.priv);
        for (let i = 0; i < Math.min(3, hoarding.length); ++i) {
            const p = hoarding[i];
            list.push({ level: 1, text: p.name + " reserva " + U.fmt(p.priv) + " mas usa só " + U.fmt(p.ws) + " de RAM. Possível vazamento." });
        }

        const key = JSON.stringify(list);
        if (key !== alertsKey) {
            alertsKey = key;
            alerts = list;
        }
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
                    text: "MEMÓRIA"
                    color: U.C.text
                    font.pixelSize: 20
                    font.bold: true
                    font.letterSpacing: 3
                }

                Text {
                    y: 25
                    width: parent.width - 110
                    elide: Text.ElideRight
                    text: !widget.normalMode ? "MODO DE TESTE: " + (widget.collect === "none" ? "coleta pausada" : "sem lista de processos") : widget.dataError ? "Sem dados: confira se a extensão “WMI Data” está ativa."
                                           : (widget.stats.count + " processos  ·  " +
                                              U.thousands(widget.stats.threads) + " threads  ·  " +
                                              U.thousands(widget.stats.handles) + " handles  ·  " +
                                              widget.updatedAt)
                    color: (widget.dataError || !widget.normalMode) ? U.C.warn : U.C.dim
                    font.pixelSize: 10
                }

                Column {
                    anchors.right: parent.right

                    Text {
                        anchors.right: parent.right
                        readonly property real ratio: (widget.mem && widget.totalPhys > 0) ?
                                                          1 - widget.mem.avail / widget.totalPhys : 0
                        text: U.pct(ratio)
                        color: U.levelColor(ratio, 0.8, 0.9)
                        font.pixelSize: 26
                        font.bold: true
                    }
                    Text {
                        anchors.right: parent.right
                        text: "RAM EM USO"
                        color: U.C.dim
                        font.pixelSize: 9
                        font.letterSpacing: 1
                    }
                }
            }

            // compact always-visible gauges
            Row {
                width: parent.width
                spacing: 10

                Repeater {
                    model: 2
                    delegate: Item {
                        readonly property var modelData: index === 0 ?
                            { label: "RAM", ratio: (widget.mem && widget.totalPhys > 0) ? 1 - widget.mem.avail / widget.totalPhys : 0 } :
                            { label: "COMMIT", ratio: (widget.mem && widget.mem.limit > 0) ? widget.mem.committed / widget.mem.limit : 0 }
                        width: (header.width - 10) / 2
                        height: 16

                        Text {
                            y: 1
                            text: modelData.label
                            color: U.C.dim
                            font.pixelSize: 9
                            font.bold: true
                        }
                        StackBar {
                            x: 46
                            y: 4
                            width: parent.width - 46 - 36
                            height: 8
                            total: 1
                            segments: [ { value: modelData.ratio, color: U.levelColor(modelData.ratio, 0.8, 0.9) } ]
                        }
                        Text {
                            anchors.right: parent.right
                            y: 1
                            text: U.pct(modelData.ratio)
                            color: U.C.text
                            font.pixelSize: 10
                            font.bold: true
                        }
                    }
                }
            }

            // diagnostics
            Text {
                width: parent.width
                visible: (widget.dataError || widget.showDiagnostics) && widget.diagnostics.length > 0
                text: widget.diagnostics
                color: U.C.warn
                font.pixelSize: 9
                font.family: "Consolas"
                wrapMode: Text.WrapAnywhere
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
                    model: widget.tabNames
                    delegate: Rectangle {
                        readonly property bool current: widget.tab === index
                        width: (header.width - 8) / 5
                        height: 24
                        radius: 2
                        color: current ? "#334FC3F7" : (tabMouse.containsMouse ? "#14FFFFFF" : "#0AFFFFFF")
                        border.color: current ? U.C.accent : "transparent"
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: modelData + (index === 0 && widget.alerts.length ? " ⚠" + widget.alerts.length : "") + (index === 4 && widget.unread ? " ●" + widget.unread : "")
                            color: parent.current ? U.C.accent :
                                   ((index === 0 && widget.alerts.length) || (index === 4 && widget.unread) ? U.C.warn : U.C.dim)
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
                height: [pageSummary, pageProcesses, pageHistory, pageHardware, pageNotices][Math.min(widget.tab, 4)].implicitHeight + 4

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
                                readonly property var modelData: widget.alerts[index] || ({ level: 0, text: "" })
                                width: parent.width
                                height: alertText.implicitHeight + 8
                                radius: 2
                                color: modelData.level >= 2 ? "#33FF5252" : "#26FFB300"
                                border.color: modelData.level >= 2 ? U.C.bad : U.C.warn
                                border.width: 1

                                Text {
                                    id: alertText
                                    x: 8
                                    y: 4
                                    width: parent.width - 16
                                    text: (modelData.level >= 2 ? "⚠ " : "• ") + modelData.text
                                    color: U.C.text
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }

                    // physical RAM
                    Column {
                        width: parent.width
                        spacing: 4

                        readonly property real total: widget.totalPhys
                        readonly property real modified: widget.mem ? widget.mem.modified : 0
                        readonly property real standby: widget.mem ? widget.mem.standby : 0
                        readonly property real free: widget.mem ? widget.mem.free : 0
                        readonly property real inUse: widget.mem ? Math.max(0, total - widget.mem.avail - modified) : 0

                        SectionTitle {
                            text: "RAM física"
                            detail: widget.mem ? U.fmt(parent.inUse + parent.modified) + " de " + U.fmt(parent.total) : ""
                        }

                        StackBar {
                            width: parent.width
                            height: 14
                            total: parent.total
                            segments: [
                                { value: parent.inUse, color: U.C.accent },
                                { value: parent.modified, color: U.C.modified },
                                { value: parent.standby, color: U.C.standby },
                                { value: parent.free, color: U.C.free }
                            ]
                        }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; dot: U.C.accent; label: "Em uso"; value: U.fmt(parent.parent.inUse) }
                            Stat { width: (parent.width - 16) / 2; dot: U.C.modified; label: "Modificada (a gravar)"; value: U.fmt(parent.parent.modified) }
                            Stat { width: (parent.width - 16) / 2; dot: U.C.standby; label: "Standby (cache)"; value: U.fmt(parent.parent.standby) }
                            Stat { width: (parent.width - 16) / 2; dot: "#607D8B"; label: "Livre"; value: U.fmt(parent.parent.free) }
                            Stat { width: (parent.width - 16) / 2; label: "Disponível"; value: widget.mem ? U.fmt(widget.mem.avail) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Comprimida"; value: U.fmt(widget.stats.compressed) }
                        }
                    }

                    // commit
                    Column {
                        width: parent.width
                        spacing: 4

                        readonly property real committed: widget.mem ? widget.mem.committed : 0
                        readonly property real limit: widget.mem ? widget.mem.limit : 0
                        readonly property real ratio: limit > 0 ? committed / limit : 0
                        readonly property var pf: widget.pagefiles.length ? widget.pagefiles[0] : null

                        SectionTitle {
                            text: "Memória comprometida"
                            detail: widget.mem ? U.fmt(parent.committed) + " de " + U.fmt(parent.limit) + "  (" + U.pct(parent.ratio) + ")" : ""
                        }

                        StackBar {
                            width: parent.width
                            height: 14
                            total: parent.limit
                            segments: [ { value: parent.committed, color: U.levelColor(parent.ratio, 0.8, 0.9) } ]

                            // where physical RAM ends inside the commit limit
                            Rectangle {
                                x: parent.total > 0 ? parent.width * Math.min(1, widget.totalPhys / parent.total) : 0
                                width: 2
                                height: parent.height
                                color: U.C.text
                                opacity: 0.7
                                visible: widget.totalPhys > 0
                            }
                        }

                        Text {
                            width: parent.width
                            text: "A linha branca marca onde a RAM física acaba; o resto do limite é o arquivo de paginação."
                            color: U.C.faint
                            font.pixelSize: 9
                            wrapMode: Text.WordWrap
                        }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; label: "Livre para comprometer"; value: U.fmt(Math.max(0, parent.parent.limit - parent.parent.committed)) }
                            Stat { width: (parent.width - 16) / 2; label: "Arquivo de paginação"
                                   value: parent.parent.pf ? U.thousands(U.num(parent.parent.pf.CurrentUsage)) + " / " + U.thousands(U.num(parent.parent.pf.AllocatedBaseSize)) + " MB" : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Pico da paginação"
                                   value: parent.parent.pf ? U.thousands(U.num(parent.parent.pf.PeakUsage)) + " MB" : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Commit da compressão"; value: U.fmt(widget.stats.compressedPriv) }
                        }
                    }

                    // kernel & cache
                    Column {
                        width: parent.width
                        spacing: 4

                        SectionTitle { text: "Kernel e cache" }

                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: 16

                            Stat { width: (parent.width - 16) / 2; label: "Pool paginado"; value: widget.mem ? U.fmt(widget.mem.paged) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Pool não paginado"
                                   value: widget.mem ? U.fmt(widget.mem.nonpaged) : "—"
                                   valueColor: widget.mem && widget.mem.nonpaged >= 750 * U.MB ? U.C.warn : U.C.text }
                            Stat { width: (parent.width - 16) / 2; label: "Cache do sistema"; value: widget.mem ? U.fmt(widget.mem.cache) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Páginas/s (disco)"
                                   value: widget.mem ? U.thousands(widget.mem.pages) : "—"
                                   valueColor: widget.mem && widget.mem.pages >= 1000 ? U.C.warn : U.C.text }
                            Stat { width: (parent.width - 16) / 2; label: "Falhas de página/s"; value: widget.mem ? U.thousands(widget.mem.faults) : "—" }
                            Stat { width: (parent.width - 16) / 2; label: "Leituras do disco/s"; value: widget.mem ? U.thousands(widget.mem.reads) : "—" }
                        }
                    }
                }

                // ======================= PROCESSOS =======================
                Column {
                    id: pageProcesses
                    width: parent.width
                    spacing: 2
                    visible: widget.tab === 1

                    SectionTitle {
                        text: "Processos"
                        // stats changes every refresh, so this binding re-evaluates with a fresh Date.now()
                        detail: (widget.grouped ? "agrupados" : "individuais") + "  ·  " + widget.rows.length + " de " +
                                widget.totalRows + "  ·  crescimento em " +
                                U.minutes(widget.stats.count >= 0 ? Math.min(widget.windowMs, Date.now() - widget.trackStart) : 0)
                    }

                    // header / sort chips (right-aligned columns, same widths as ProcRow)
                    Item {
                        width: parent.width
                        height: 18

                        Text {
                            x: 4
                            text: "NOME  (clique para detalhes)"
                            color: U.C.faint
                            font.pixelSize: 9
                        }

                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: 4

                            Repeater {
                                model: [
                                    { key: "private", label: "COMMIT", w: U.COL.priv },
                                    { key: "ws", label: "RAM", w: U.COL.ws },
                                    { key: "growth", label: "5 MIN", w: U.COL.growth }
                                ]
                                delegate: Text {
                                    width: modelData.w
                                    horizontalAlignment: Text.AlignRight
                                    text: (widget.sortKey === modelData.key ? "▼ " : "") + modelData.label
                                    color: widget.sortKey === modelData.key ? U.C.accent : U.C.faint
                                    font.pixelSize: 9
                                    font.bold: widget.sortKey === modelData.key

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: widget.settings.sortKey = modelData.key
                                    }
                                }
                            }
                        }
                    }

                    Repeater {
                        model: widget.rows.length
                        delegate: ProcRow {
                            width: parent.width
                            info: widget.rows[index] || ({})
                            paths: widget.paths
                            total: widget.mem ? widget.mem.committed : 1
                            expanded: widget.expandedKey === (info.key || "")
                            onToggled: widget.expandedKey = expanded ? "" : (info.key || "")
                        }
                    }

                    Text {
                        width: parent.width
                        topPadding: 6
                        text: "Commit = memória reservada pelo processo (conta para o limite).  RAM = quanto dele está na RAM física agora.  " +
                              "Botão direito no widget: agrupar, ordenar e quantidade."
                        color: U.C.faint
                        font.pixelSize: 9
                        wrapMode: Text.WordWrap
                    }
                }

                // ======================= HISTÓRICO =======================
                Column {
                    id: pageHistory
                    width: parent.width
                    spacing: 6
                    visible: widget.tab === 2

                    SectionTitle {
                        text: "Histórico"
                        detail: "últimos " + U.minutes(widget.history.length * 2000) + " (máx. 10 min)"
                    }

                    Canvas {
                        id: chart
                        width: parent.width
                        height: 170
                        visible: widget.tab === 2
                        onVisibleChanged: if (visible) requestPaint()
                        onWidthChanged: requestPaint()

                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.reset();

                            ctx.strokeStyle = "#22FFFFFF";
                            ctx.fillStyle = "#546E7A";
                            ctx.font = "9px sans-serif";
                            ctx.lineWidth = 1;
                            [0.5, 0.75, 0.9].forEach(function (g) {
                                const y = Math.round(height * (1 - g)) + 0.5;
                                ctx.beginPath();
                                ctx.moveTo(0, y);
                                ctx.lineTo(width, y);
                                ctx.stroke();
                                ctx.fillText(Math.round(g * 100) + "%", 2, y - 2);
                            });

                            const h = widget.history;
                            if (h.length < 2)
                                return;

                            const step = width / (widget.historyLength - 1);
                            const x0 = width - (h.length - 1) * step;

                            function line(key, color) {
                                ctx.strokeStyle = color;
                                ctx.lineWidth = 1.5;
                                ctx.beginPath();
                                for (let i = 0; i < h.length; ++i) {
                                    const x = x0 + i * step;
                                    const y = height * (1 - Math.min(1, h[i][key]));
                                    if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
                                }
                                ctx.stroke();
                            }

                            line("commit", U.C.warn);
                            line("ram", U.C.accent);
                        }
                    }

                    Grid {
                        width: parent.width
                        columns: 2
                        columnSpacing: 16

                        Stat { width: (parent.width - 16) / 2; dot: U.C.accent; label: "RAM física agora"
                               value: widget.history.length ? U.pct(widget.history[widget.history.length - 1].ram) : "—" }
                        Stat { width: (parent.width - 16) / 2; dot: U.C.warn; label: "Comprometida agora"
                               value: widget.history.length ? U.pct(widget.history[widget.history.length - 1].commit) : "—" }
                        Stat { width: (parent.width - 16) / 2; label: "Pico de RAM (sessão)"; value: U.pct(widget.peak.ram) }
                        Stat { width: (parent.width - 16) / 2; label: "Pico de commit (sessão)"; value: U.pct(widget.peak.commit) }
                    }
                }

                // ======================= HARDWARE =======================
                Column {
                    id: pageHardware
                    width: parent.width
                    spacing: 4
                    visible: widget.tab === 3

                    SectionTitle {
                        text: "Pentes de memória"
                        detail: widget.installed > 0 ? U.fmt(widget.installed) + " instalados" : ""
                    }

                    Repeater {
                        model: widget.modules
                        delegate: Column {
                            width: pageHardware.width
                            spacing: 1

                            Text {
                                text: (modelData.DeviceLocator || "Slot") + "  —  " + U.fmt(U.num(modelData.Capacity)) + "  " +
                                      U.ddrName(U.num(modelData.SMBIOSMemoryType))
                                color: U.C.text
                                font.pixelSize: 12
                                font.bold: true
                            }
                            Text {
                                width: parent.width
                                text: "Velocidade " + (U.num(modelData.ConfiguredClockSpeed) || U.num(modelData.Speed)) + " MHz" +
                                      (U.num(modelData.Speed) && U.num(modelData.ConfiguredClockSpeed) &&
                                       U.num(modelData.ConfiguredClockSpeed) < U.num(modelData.Speed) ?
                                           " (o pente suporta " + U.num(modelData.Speed) + ")" : "") +
                                      "  ·  " + (String(modelData.Manufacturer || "").trim() || "fabricante ?") +
                                      (String(modelData.PartNumber || "").trim() ? "  " + String(modelData.PartNumber).trim() : "")
                                color: U.C.dim
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                                bottomPadding: 6
                            }
                        }
                    }

                    Grid {
                        width: parent.width
                        columns: 2
                        columnSpacing: 16

                        Stat { width: (parent.width - 16) / 2; label: "Instalado"; value: widget.installed > 0 ? U.fmt(widget.installed) : "—" }
                        Stat { width: (parent.width - 16) / 2; label: "Visível ao Windows"; value: widget.totalPhys > 0 ? U.fmt(widget.totalPhys) : "—" }
                        Stat { width: (parent.width - 16) / 2; label: "Reservado pelo hardware"
                               value: widget.installed > widget.totalPhys && widget.totalPhys > 0 ? U.fmt(widget.installed - widget.totalPhys) : "—" }
                        Stat { width: (parent.width - 16) / 2; label: "Pentes"; value: String(widget.modules.length) }
                    }

                    Text {
                        width: parent.width
                        topPadding: 6
                        text: "“Reservado pelo hardware” é a parte da RAM que a placa de vídeo integrada e a BIOS separam antes do Windows."
                        color: U.C.faint
                        font.pixelSize: 9
                        wrapMode: Text.WordWrap
                    }
                }

                // ======================= AVISOS =======================
                Column {
                    id: pageNotices
                    width: parent.width
                    spacing: 4
                    visible: widget.tab === 4

                    SectionTitle {
                        text: "Avisos"
                        detail: widget.notices.length ? widget.notices.length + " guardados (máx. " + widget.noticesMax + ")" : ""
                    }

                    Item {
                        width: parent.width
                        height: 18
                        visible: widget.notices.length > 0

                        Text {
                            y: 2
                            text: "Clique num aviso para ver como estava o PC naquele momento."
                            color: U.C.faint
                            font.pixelSize: 9
                        }
                        LinkButton {
                            anchors.right: parent.right
                            text: "Limpar avisos"
                            tint: U.C.dim
                            onClicked: widget.clearNotices()
                        }
                    }

                    Text {
                        width: parent.width
                        visible: widget.notices.length === 0
                        topPadding: 8
                        text: "Nenhum aviso ainda. Quando o widget mandar uma notificação, ela fica guardada aqui, " +
                              "mesmo se você fechar a notificação sem querer.\n\n" +
                              "Para ver como funciona: botão direito no widget → “Enviar aviso de teste”."
                        color: U.C.dim
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                    }

                    Repeater {
                        model: widget.notices.length
                        delegate: Rectangle {
                            id: notice

                            readonly property var n: widget.notices[index] || ({ id: "", when: "", title: "", details: [] })
                            readonly property bool open: widget.openNoticeId === n.id
                            readonly property var details: n.details || []
                            readonly property bool running: !!n.target && widget.isRunning(n.target.pid)

                            width: pageNotices.width
                            height: noticeBody.implicitHeight + 10
                            radius: 2
                            color: open ? "#224FC3F7" : (noticeMouse.containsMouse ? "#14FFFFFF" : "#0AFFFFFF")
                            border.color: open ? U.C.accent : "#22FFFFFF"
                            border.width: 1

                            Column {
                                id: noticeBody
                                x: 8
                                y: 5
                                width: parent.width - 16
                                spacing: 3

                                Item {
                                    width: parent.width
                                    height: titleText.implicitHeight

                                    Text {
                                        id: titleText
                                        width: parent.width - whenText.implicitWidth - 8
                                        text: (notice.open ? "▾ " : "▸ ") + notice.n.title
                                        color: U.C.text
                                        font.pixelSize: 11
                                        font.bold: notice.open
                                        wrapMode: Text.WordWrap
                                    }
                                    Text {
                                        id: whenText
                                        anchors.right: parent.right
                                        y: 1
                                        text: notice.n.when
                                        color: U.C.faint
                                        font.pixelSize: 9
                                    }
                                    MouseArea {
                                        id: noticeMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: widget.openNoticeId = notice.open ? "" : notice.n.id
                                    }
                                }

                                Repeater {
                                    model: notice.open ? notice.details.length : 0
                                    delegate: Text {
                                        width: noticeBody.width
                                        text: notice.details[index] || " "
                                        color: String(notice.details[index] || "").indexOf("   ") === 0 ? U.C.dim : U.C.text
                                        font.pixelSize: 10
                                        wrapMode: Text.WrapAnywhere
                                    }
                                }

                                Row {
                                    spacing: 4
                                    topPadding: 2
                                    visible: notice.open

                                    LinkButton {
                                        text: "Abrir popup"
                                        onClicked: widget.showNoticeWindow(notice.n.id)
                                    }
                                    LinkButton {
                                        visible: !!notice.n.target
                                        text: notice.running ? "Ver na lista de processos" : "Processo já fechou"
                                        tint: notice.running ? U.C.accent : U.C.faint
                                        onClicked: if (notice.running) widget.showProcess(notice.n.target)
                                    }
                                    LinkButton {
                                        text: "Abrir local"
                                        visible: !!(notice.n.target && notice.n.target.path)
                                        onClicked: U.openLocation(NVG.SystemCall, notice.n.target.path)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
