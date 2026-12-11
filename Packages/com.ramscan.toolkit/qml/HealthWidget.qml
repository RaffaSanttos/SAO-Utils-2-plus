import QtQuick 2.12
import QtQuick.Controls 2.12

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "kit.js" as K
import "scripts.js" as S

// "Saúde do Windows": what usually goes wrong without anyone noticing (a restart that has been
// pending for days, antivirus or firewall off, no updates for months, a PC that never restarts)
// and the programs that start with Windows, which can be turned on and off like in the Task
// Manager. One PowerShell run every 15 min (or when "Verificar agora" is clicked).
T.Widget {
    id: widget

    title: "Saúde do Windows"
    solid: true
    resizable: true

    implicitWidth: 400
    implicitHeight: 470

    readonly property int tab: settings.tab ?? 0
    readonly property bool popupOn: settings.popup ?? true

    property var report: null
    property string buffer: ""
    property int nonce: 0
    property string checkedAt: ""
    property var popupDone: ({})
    property var pending: ({})
    // "Copiar diagnóstico": one PowerShell run per click
    property int diagNonce: 0
    property string diagBuffer: ""
    property bool diagBusy: false
    // "Verificar a saúde do Windows agora" (action "Ações do PC"): check, then a popup with the result
    property real busSeen: Date.now()
    property bool announce: false       // startup item name -> enabled, until the next check confirms it

    readonly property var startup: report && report.startup ? report.startup : []
    readonly property var startupSorted: {
        const a = startup.slice();
        a.sort((x, y) => (isOn(y) - isOn(x)) || String(x.label).localeCompare(String(y.label)));
        return a;
    }
    readonly property int startupOn: {
        let n = 0;
        for (let i = 0; i < startup.length; ++i)
            if (isOn(startup[i]))
                ++n;
        return n;
    }

    function isOn(item) {
        return pending[item.name] !== undefined ? pending[item.name] : !!item.enabled;
    }

    function sourceName(s) {
        return { "reg-user": "registro do usuário", "reg-all": "registro do sistema", "reg-all32": "registro do sistema (32 bits)",
                 "folder-user": "pasta Inicializar do usuário", "folder-all": "pasta Inicializar de todos" }[s] || s;
    }

    function days(n) {
        return n === 1 ? "1 dia" : Math.round(n) + " dias";
    }

    function open(target) {
        NVG.SystemCall.playSound(NVG.SFX.FeedbackClick);
        if (target === "firewall")
            NVG.SystemCall.execute("control", "firewall.cpl");
        else if (target === "taskmgr-startup")
            NVG.SystemCall.execute("taskmgr", "/0 /startup");
        else
            NVG.SystemCall.execute("explorer", target);
    }

    // level: 0 ok, 1 info, 2 warning, 3 problem
    readonly property var checks: {
        const d = report;
        if (!d)
            return [];
        const list = [];

        const reboot = d.reboot || [];
        if (reboot.length)
            list.push({ level: 2, key: "reboot", title: "Reinício pendente",
                        text: "O " + (reboot.indexOf("wu") >= 0 ? "Windows Update" : "Windows") + " instalou algo que só termina depois de reiniciar o PC.",
                        action: "ms-settings:windowsupdate", actionText: "Windows Update" });
        else
            list.push({ level: 0, key: "reboot", title: "Nenhum reinício pendente", text: "" });

        const av = d.av || [];
        const avOn = av.filter(a => a.on);
        if (!avOn.length)
            list.push({ level: 3, key: "av", title: "Nenhum antivírus ligado",
                        text: av.length ? "Instalados mas desligados: " + av.map(a => a.name).join(", ") + "." : "O Windows não encontrou nenhum antivírus.",
                        action: "windowsdefender:", actionText: "Segurança do Windows" });
        else if (avOn.some(a => !a.updated))
            list.push({ level: 2, key: "av", title: "Antivírus desatualizado",
                        text: avOn.filter(a => !a.updated).map(a => a.name).join(", ") + " está com as definições de vírus antigas.",
                        action: "windowsdefender:", actionText: "Segurança do Windows" });
        else
            list.push({ level: 0, key: "av", title: "Antivírus ligado", text: avOn.map(a => a.name).join(", ") });

        const def = d.defender;
        if (def && def.on && avOn.some(a => /defender/i.test(a.name))) {
            if (!def.rtp)
                list.push({ level: 3, key: "rtp", title: "Proteção em tempo real desligada",
                            text: "O Defender está ligado, mas não verifica os arquivos quando são abertos.",
                            action: "windowsdefender://threat", actionText: "Ligar" });
            if (def.quickAge > 14 && def.quickAge < 100000)
                list.push({ level: 1, key: "scan", title: "Última verificação há " + days(def.quickAge),
                            text: "O Defender costuma fazer uma verificação rápida por semana quando o PC fica parado.",
                            action: "windowsdefender://threat", actionText: "Verificar" });
        }

        const fw = d.firewall || [];
        const fwOff = fw.filter(f => !f.on);
        if (fwOff.length)
            list.push({ level: 3, key: "fw", title: "Firewall desligado",
                        text: "Perfis sem firewall: " + fwOff.map(f => ({ Domain: "domínio", Private: "rede privada", Public: "rede pública" }[f.name] || f.name)).join(", ") + ".",
                        action: "firewall", actionText: "Firewall" });
        else if (fw.length)
            list.push({ level: 0, key: "fw", title: "Firewall ligado", text: "" });

        if (d.updateDays > 60)
            list.push({ level: 2, key: "update", title: "Sem atualizações há " + days(d.updateDays),
                        text: "A última instalada foi a " + d.updateId + ". Veja se o Windows Update está travado ou pausado.",
                        action: "ms-settings:windowsupdate", actionText: "Windows Update" });
        else if (d.updateDays > 35)
            list.push({ level: 1, key: "update", title: "Última atualização há " + days(d.updateDays),
                        text: "O Windows recebe atualizações todo mês.", action: "ms-settings:windowsupdate", actionText: "Windows Update" });
        else if (d.updateDays >= 0)
            list.push({ level: 0, key: "update", title: "Atualizado há " + days(d.updateDays), text: d.updateId || "" });

        const up = K.num(d.uptimeHours);
        if (up > 7 * 24)
            list.push({ level: 1, key: "uptime", title: "Ligado há " + days(Math.floor(up / 24)) + " sem reiniciar",
                        text: "Reiniciar de vez em quando libera memória presa e termina atualizações." });
        else
            list.push({ level: 0, key: "uptime", title: "Ligado há " + (up < 24 ? Math.round(up) + " h" : days(Math.floor(up / 24))), text: "" });

        if (startupOn > 12)
            list.push({ level: 1, key: "startup", title: startupOn + " programas iniciam com o Windows",
                        text: "Cada um atrasa a entrada no Windows e ocupa memória. Veja a aba Inicialização." });

        list.sort((a, b) => b.level - a.level);
        return list;
    }

    readonly property int problems: checks.filter(c => c.level >= 2).length

    onChecksChanged: {
        if (!popupOn)
            return;
        for (let i = 0; i < checks.length; ++i) {
            const c = checks[i];
            if (c.level < 3 || popupDone[c.key])
                continue;
            popupDone[c.key] = true;
            NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
            NVG.SystemCall.messageBox({ title: c.title, text: c.text, modal: false });
        }
    }

    function refresh() {
        buffer = "";
        nonce = nonce + 1;
    }

    function toggle(item) {
        const wasOn = isOn(item);
        const name = item.label;
        try {
            const r = NVG.SystemCall.messageBox({
                title: (wasOn ? "Desligar " : "Ligar ") + name + "?",
                text: wasOn ? "Ele deixa de abrir junto com o Windows (no próximo login). Dá para ligar de novo aqui ou no Gerenciador de Tarefas."
                         : "Ele volta a abrir junto com o Windows no próximo login.",
                modal: true });
            if (r && typeof r.then === "function")
                r.then(function () {
                    NVG.SystemCall.execute("powershell.exe", "-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand " +
                                           K.encodePs(S.startupToggle(item, !wasOn)));
                    const p = Object.assign({}, widget.pending);
                    p[item.name] = !wasOn;
                    widget.pending = p;
                    confirmTimer.restart();
                }, function () {});
        } catch (e) {
            console.warn("messageBox indisponível:", e);
        }
    }

    Timer {
        id: confirmTimer
        interval: 4000
        onTriggered: widget.refresh()
    }

    // ---------- diagnostic text ----------

    function runDiagnostic() {
        if (diagBusy)
            return;
        diagBusy = true;
        diagBuffer = "";
        diagNonce = diagNonce + 1;
        NVG.SystemCall.playSound(NVG.SFX.FeedbackClick);
    }

    NVG.DataSource {
        id: dsDiag
        configuration: widget.diagNonce ? K.powershell(S.DIAGNOSTIC, 24 * 3600 * 1000, widget.diagNonce) : null
    }
    NVG.DataSourceRawOutput {
        source: dsDiag
        onResultChanged: {
            if (!widget.diagBusy)
                return;
            const r = K.takeFramed(widget.diagBuffer, result);
            widget.diagBuffer = r.buffer;
            if (r.payload === null)
                return;
            widget.diagBusy = false;
            const a = K.parse(r.payload);
            if (a && a.length)
                widget.copyDiagnostic(widget.diagnosticText(a[0]));
        }
    }

    function diagnosticText(d) {
        const now = new Date();
        const L = [];
        const list = (a) => a && a.length !== undefined ? a : (a ? [a] : []);
        L.push("== Diagnóstico do PC (RAMScan, " + K.pad(now.getDate()) + "/" + K.pad(now.getMonth() + 1) + "/" + now.getFullYear() +
               " " + K.pad(now.getHours()) + ":" + K.pad(now.getMinutes()) + ") ==");
        L.push("Sistema: " + d.os + " " + d.release + " (build " + d.build + "), ligado há " + K.comma(d.bootHours) + " h");
        L.push("PC: " + d.maker + " · placa-mãe " + d.board + " · BIOS " + d.bios);
        L.push("CPU: " + d.cpu + " (" + d.cores + " núcleos / " + d.threads + " threads, " + K.comma((d.mhz / 1000).toFixed(2)) + " GHz)");
        const mods = list(d.modules);
        const speed = mods.length && mods[0].speed ? " a " + mods[0].speed + " MHz" : "";
        L.push("RAM: " + K.fmt(d.ram) + " (" + K.fmt(d.ramFree) + " livres agora)" +
               (mods.length ? " · módulos: " + mods.map(m => K.fmt(m.size)).join(" + ") + speed : ""));
        const seen = {};
        list(d.gpus).forEach(function (g) {
            if (!(g.vram > 0) || seen[g.name])
                return;
            seen[g.name] = true;
            L.push("GPU: " + g.name + " (" + K.fmt(g.vram) + ", driver " + g.driver + " de " + g.date + ")");
        });
        const media = { 3: "HDD", 4: "SSD", 5: "SCM" };
        const health = ["saúde OK", "ATENÇÃO", "COM DEFEITO"];
        list(d.disks).forEach(function (k) {
            L.push("Disco: " + k.name + " (" + (k.bus === 17 ? "NVMe" : media[k.media] || "disco") + ", " + K.fmt(k.size) + ", " +
                   (health[k.health] || "saúde desconhecida") + ")");
        });
        const vols = list(d.volumes).map(v => v.letter + " " + K.fmt(v.free) + " livres de " + K.fmt(v.size) +
                                              (v.size > 0 && v.free / v.size < 0.1 ? " (QUASE CHEIO)" : ""));
        if (vols.length)
            L.push("Volumes: " + vols.join(" · "));
        list(d.nets).forEach(n => L.push("Rede: " + n.name + " (" + n.speed + ")"));
        if (d.plan)
            L.push("Plano de energia: " + d.plan);
        const procs = list(d.procs).map(p => p.name + " " + K.fmt(p.ws));
        if (procs.length)
            L.push("Mais memória agora: " + procs.join(", "));
        const bad = checks.filter(c => c.level >= 2);
        L.push("Avisos do Windows: " + (bad.length ? "" : (report ? "nenhum" : "não verificado")));
        bad.forEach(c => L.push("  - " + c.title + (c.text ? ": " + c.text : "")));
        if (report)
            L.push("Programas na inicialização: " + startupOn + " ligados de " + startup.length);
        let text = L.join("\r\n");
        if (text.length > 3500)
            text = text.substr(0, 3500) + "…";
        return text;
    }

    // Set-Clipboard in a hidden PowerShell; the text goes as base64 (UTF-16) so accents survive
    function copyDiagnostic(text) {
        const ps = "Set-Clipboard -Value ([Text.Encoding]::Unicode.GetString([Convert]::FromBase64String('" + K.encodePs(text) + "')))";
        NVG.SystemCall.execute("powershell.exe", "-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand " + K.encodePs(ps));
        NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
        NVG.SystemCall.messageBox({ title: "Diagnóstico copiado",
                                    text: "Cole com Ctrl+V no fórum ou na conversa de ajuda.\n" +
                                          "Tem sistema, peças, discos, rede, quem usa mais memória e os avisos do Windows.\n" +
                                          "Nada é enviado: o texto só vai para a área de transferência.",
                                    modal: false });
    }

    Timer {
        interval: 2000
        running: true
        repeat: true
        onTriggered: {
            if (K.bus.healthRequest > widget.busSeen) {
                widget.busSeen = K.bus.healthRequest;
                widget.announce = true;
                widget.refresh();
            }
        }
    }
    Component.onCompleted: K.bus.healthWidgets = K.bus.healthWidgets + 1
    Component.onDestruction: K.bus.healthWidgets = Math.max(0, K.bus.healthWidgets - 1)

    function announceResult() {
        announce = false;
        const bad = checks.filter(c => c.level >= 2);
        NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
        NVG.SystemCall.messageBox({ title: bad.length ? "Saúde do Windows: " + bad.length + (bad.length === 1 ? " aviso" : " avisos") : "Saúde do Windows: tudo certo",
                                    text: bad.length ? bad.slice(0, 3).map(c => "• " + c.title).join("\n") : "Nenhum problema encontrado agora.",
                                    modal: false });
    }

    NVG.DataSource {
        id: dsHealth
        configuration: K.powershell(S.SYSTEM_HEALTH, 15 * 60 * 1000, widget.nonce)
    }
    NVG.DataSourceRawOutput {
        source: dsHealth
        onResultChanged: {
            const r = K.takeFramed(widget.buffer, result);
            widget.buffer = r.buffer;
            if (r.payload === null)
                return;
            const a = K.parse(r.payload);
            if (!a || !a.length)
                return;
            widget.pending = {};
            widget.report = a[0];
            const d = new Date();
            widget.checkedAt = K.pad(d.getHours()) + ":" + K.pad(d.getMinutes());
            if (widget.announce)
                widget.announceResult();
        }
    }

    menu: Menu {
        MenuItem { text: "Verificar agora"; onTriggered: widget.refresh() }
        MenuItem { text: "Copiar diagnóstico do PC"; onTriggered: widget.runDiagnostic() }
        MenuItem {
            text: (widget.popupOn ? "☑ " : "☐ ") + "Popup quando houver um problema grave"
            onTriggered: widget.settings.popup = !widget.popupOn
        }
        MenuSeparator {}
        MenuItem { text: "Abrir Windows Update"; onTriggered: widget.open("ms-settings:windowsupdate") }
        MenuItem { text: "Abrir Segurança do Windows"; onTriggered: widget.open("windowsdefender:") }
        MenuItem { text: "Abrir Inicialização (Gerenciador de Tarefas)"; onTriggered: widget.open("taskmgr-startup") }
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
                text: "WINDOWS"
                color: K.C.text
                font.pixelSize: 18
                font.bold: true
                font.letterSpacing: 2
            }
            Text {
                y: 22
                width: parent.width - 110
                elide: Text.ElideRight
                text: widget.report ? widget.report.os.replace("Microsoft ", "") + " " + (widget.report.release || "") + " (" + widget.report.build + ")  ·  " + widget.checkedAt
                                  : "verificando…"
                color: K.C.faint
                font.pixelSize: 10
            }
            Text {
                anchors.right: parent.right
                text: !widget.report ? "…" : widget.problems ? widget.problems + (widget.problems === 1 ? " AVISO" : " AVISOS") : "TUDO OK"
                color: !widget.report ? K.C.dim : widget.checks.some(c => c.level >= 3) ? K.C.bad : widget.problems ? K.C.warn : K.C.ok
                font.pixelSize: 16
                font.bold: true
            }
        }

        Row {
            width: parent.width
            spacing: 2

            Repeater {
                model: 2
                delegate: Rectangle {
                    readonly property bool current: widget.tab === index
                    width: (header.width - 2) / 2
                    height: 24
                    radius: 2
                    color: current ? "#334FC3F7" : (tabMouse.containsMouse ? "#14FFFFFF" : "#0AFFFFFF")
                    border.color: current ? K.C.accent : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: index === 0 ? "Avisos" : "Inicialização (" + widget.startupOn + " ligados)"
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
        contentHeight: widget.tab === 0 ? checksColumn.height : startupColumn.height
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: scroller.contentHeight > scroller.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }

        // ===== Avisos =====
        Column {
            id: checksColumn
            width: scroller.width - 10
            spacing: 4
            visible: widget.tab === 0

            Text {
                visible: !widget.report
                text: "Verificando o Windows (leva alguns segundos)…"
                color: K.C.dim
                font.pixelSize: 11
            }

            Repeater {
                model: widget.checks.length
                delegate: Rectangle {
                    readonly property var c: widget.checks[index] || ({ level: 0, title: "", text: "" })
                    readonly property color tone: [K.C.ok, K.C.accent, K.C.warn, K.C.bad][c.level]
                    width: checksColumn.width
                    height: Math.max(28, body.implicitHeight + 10)
                    radius: 3
                    color: c.level >= 2 ? Qt.rgba(tone.r, tone.g, tone.b, 0.12) : K.C.panel
                    border.color: c.level >= 2 ? tone : "transparent"

                    Text {
                        x: 8
                        y: 5
                        text: c.level === 0 ? "✓" : c.level === 1 ? "i" : "⚠"
                        color: parent.tone
                        font.pixelSize: 13
                        font.bold: true
                    }

                    Column {
                        id: body
                        x: 28
                        y: 5
                        width: parent.width - 28 - (actionButton.visible ? actionButton.width + 14 : 8)
                        spacing: 2

                        Text {
                            width: parent.width
                            text: c.title
                            color: K.C.text
                            font.pixelSize: 12
                            font.bold: c.level >= 2
                            wrapMode: Text.WordWrap
                        }
                        Text {
                            width: parent.width
                            visible: !!c.text
                            text: c.text || ""
                            color: K.C.dim
                            font.pixelSize: 10
                            wrapMode: Text.WordWrap
                        }
                    }

                    Rectangle {
                        id: actionButton
                        visible: !!c.action
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: actionLabel.implicitWidth + 16
                        height: 22
                        radius: 3
                        color: actionMouse.containsMouse ? "#334FC3F7" : "transparent"
                        border.color: K.C.accent

                        Text {
                            id: actionLabel
                            anchors.centerIn: parent
                            text: c.actionText || ""
                            color: K.C.accent
                            font.pixelSize: 10
                        }
                        MouseArea {
                            id: actionMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: widget.open(c.action)
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 28
                radius: 3
                color: diagMouse.containsMouse ? "#224FC3F7" : "#0AFFFFFF"
                border.color: K.C.line

                Text {
                    anchors.centerIn: parent
                    text: widget.diagBusy ? "Juntando as informações…" : "Copiar diagnóstico do PC (para pedir ajuda)"
                    color: K.C.accent
                    font.pixelSize: 11
                }
                MouseArea {
                    id: diagMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: widget.runDiagnostic()
                }
            }
        }

        // ===== Inicialização =====
        Column {
            id: startupColumn
            width: scroller.width - 10
            spacing: 2
            visible: widget.tab === 1

            Text {
                width: parent.width
                text: "Programas que abrem sozinhos quando você entra no Windows. Os do seu usuário podem ser ligados e desligados aqui; " +
                      "os do sistema precisam de administrador (o botão abre o Gerenciador de Tarefas)."
                color: K.C.faint
                font.pixelSize: 9
                wrapMode: Text.WordWrap
                bottomPadding: 4
            }

            Repeater {
                model: widget.startupSorted.length
                delegate: Rectangle {
                    readonly property var item: widget.startupSorted[index] || ({ name: "", label: "", command: "", source: "", user: false, enabled: false })
                    readonly property bool lit: widget.isOn(item)
                    width: startupColumn.width
                    height: 36
                    radius: 2
                    color: rowMouse.containsMouse ? "#14FFFFFF" : (index % 2 ? "transparent" : "#08FFFFFF")

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                    }

                    Text {
                        x: 6
                        y: 4
                        width: parent.width - 80
                        elide: Text.ElideRight
                        text: item.label
                        color: lit ? K.C.text : K.C.faint
                        font.pixelSize: 11
                        font.bold: lit
                    }
                    Text {
                        x: 6
                        y: 19
                        width: parent.width - 80
                        elide: Text.ElideMiddle
                        text: widget.sourceName(item.source) + "  ·  " + item.command
                        color: K.C.faint
                        font.pixelSize: 9
                    }

                    // switch (user items) or "admin" button (system items)
                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        width: item.user ? 38 : 58
                        height: 18
                        radius: 9
                        color: item.user ? (lit ? "#664FC3F7" : K.C.track) : (adminMouse.containsMouse ? "#334FC3F7" : "transparent")
                        border.color: item.user ? (lit ? K.C.accent : K.C.faint) : K.C.line

                        Rectangle {
                            visible: item.user
                            x: lit ? parent.width - width - 3 : 3
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12
                            height: 12
                            radius: 6
                            color: lit ? K.C.accent : K.C.dim
                            Behavior on x { NumberAnimation { duration: 150 } }
                        }
                        Text {
                            visible: !item.user
                            anchors.centerIn: parent
                            text: (lit ? "ligado" : "desligado")
                            color: lit ? K.C.dim : K.C.faint
                            font.pixelSize: 9
                        }
                        MouseArea {
                            id: adminMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: item.user ? widget.toggle(item) : widget.open("taskmgr-startup")
                        }
                    }
                }
            }

            Text {
                visible: widget.report && !widget.startup.length
                text: "Nenhum programa na inicialização."
                color: K.C.dim
                font.pixelSize: 11
            }
        }
    }
}
