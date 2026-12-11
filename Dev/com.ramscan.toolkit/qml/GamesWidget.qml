import QtQuick 2.12
import QtQuick.Controls 2.12

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "kit.js" as K
import "scripts.js" as S

// "Jogos da Steam": every installed game as a cover card; click to play.
// The list comes from one PowerShell run (registry + libraryfolders.vdf + appmanifest_*.acf),
// repeated only every 6 h or when "Atualizar lista" is clicked, so it costs nothing while idle.
// Session time: every 10 s "reg query" (a few ms) reads which Steam app is running
// (HKCU\Software\Valve\Steam\Apps\<id>\Running = 1); only the time of each session is kept
// (total, count, last and longest per game, in the widget settings).
T.Widget {
    id: widget

    title: "Jogos da Steam"
    solid: true
    resizable: true

    implicitWidth: 560
    implicitHeight: 380

    readonly property string sortKey: settings.sortKey ?? "played"
    readonly property int cardWidth: settings.cardWidth ?? 176
    readonly property bool showTools: settings.showTools ?? false
    // break reminder: popup + sound every N minutes of the same session (0 = off)
    readonly property int breakEvery: settings.breakEvery ?? 120

    property var games: []
    property var shown: []
    property string filter: ""
    property string buffer: ""
    property bool loaded: false
    property int nonce: 0
    property string hoverInfo: ""

    // ---------- session time ----------
    // sessions: { "<appid>": { total, count, last, best (seconds), end (unix seconds) } }
    property var sessions: K.parse(settings.sessions || "") || ({})
    // current: { id, start, seen } (ms); kept in settings so a SAO Utils restart does not cut it
    property var current: K.parse(settings.currentSession || "")
    property real now: Date.now()
    property real savedAt: 0
    // SAO Utils itself (and its beta) are Steam apps too
    readonly property var notGames: ["877280", "786520", "431960"]
    readonly property var playing: current ? gameById(current.id) : null
    readonly property real playingFor: current ? Math.max(0, now - current.start) / 1000 : 0

    readonly property var toolPattern: /redistributable|steamworks|proton|steam linux runtime|soundtrack|dedicated server|\bsdk\b|wallpaper engine/i

    menu: Menu {
        MenuItem { text: "Atualizar lista"; onTriggered: widget.refresh() }
        MenuItem { text: "Zerar tempos de sessão"; onTriggered: widget.askResetSessions() }
        Menu {
            title: "Ordenar por"
            MenuItem { text: (widget.sortKey === "played" ? "● " : "○ ") + "Jogados por último"; onTriggered: widget.settings.sortKey = "played" }
            MenuItem { text: (widget.sortKey === "name" ? "● " : "○ ") + "Nome"; onTriggered: widget.settings.sortKey = "name" }
            MenuItem { text: (widget.sortKey === "size" ? "● " : "○ ") + "Tamanho no disco"; onTriggered: widget.settings.sortKey = "size" }
            MenuItem { text: (widget.sortKey === "time" ? "● " : "○ ") + "Tempo de sessão registrado"; onTriggered: widget.settings.sortKey = "time" }
        }
        Menu {
            title: "Tamanho dos cards"
            MenuItem { text: (widget.cardWidth === 140 ? "● " : "○ ") + "Pequeno"; onTriggered: widget.settings.cardWidth = 140 }
            MenuItem { text: (widget.cardWidth === 176 ? "● " : "○ ") + "Médio"; onTriggered: widget.settings.cardWidth = 176 }
            MenuItem { text: (widget.cardWidth === 230 ? "● " : "○ ") + "Grande"; onTriggered: widget.settings.cardWidth = 230 }
        }
        MenuItem {
            text: (widget.showTools ? "☑ " : "☐ ") + "Mostrar ferramentas e redistribuíveis"
            onTriggered: widget.settings.showTools = !widget.showTools
        }
        Menu {
            title: "Lembrete de pausa"
            MenuItem { text: (widget.breakEvery === 0 ? "● " : "○ ") + "Desligado"; onTriggered: widget.settings.breakEvery = 0 }
            MenuItem { text: (widget.breakEvery === 60 ? "● " : "○ ") + "A cada 1 h"; onTriggered: widget.settings.breakEvery = 60 }
            MenuItem { text: (widget.breakEvery === 90 ? "● " : "○ ") + "A cada 1 h 30"; onTriggered: widget.settings.breakEvery = 90 }
            MenuItem { text: (widget.breakEvery === 120 ? "● " : "○ ") + "A cada 2 h"; onTriggered: widget.settings.breakEvery = 120 }
            MenuItem { text: (widget.breakEvery === 180 ? "● " : "○ ") + "A cada 3 h"; onTriggered: widget.settings.breakEvery = 180 }
        }
        MenuItem { text: "Abrir a Biblioteca da Steam"; onTriggered: NVG.SystemCall.execute("explorer", "steam://nav/games") }
    }

    onSortKeyChanged: rebuild()
    onShowToolsChanged: rebuild()
    onFilterChanged: rebuild()

    function refresh() {
        loaded = false;
        buffer = "";
        nonce = nonce + 1;
    }

    function rebuild() {
        const f = filter.trim().toLowerCase();
        const list = games.filter(g => (showTools || !toolPattern.test(g.name)) &&
                                       (!f || String(g.name).toLowerCase().indexOf(f) >= 0));
        if (sortKey === "name")
            list.sort((a, b) => String(a.name).localeCompare(String(b.name)));
        else if (sortKey === "size")
            list.sort((a, b) => b.size - a.size);
        else if (sortKey === "time")
            list.sort((a, b) => totalOf(b.id) - totalOf(a.id) || b.played - a.played);
        else
            list.sort((a, b) => b.played - a.played);
        shown = list;
    }

    function play(g) {
        NVG.SystemCall.playSound(NVG.SFX.FeedbackClick);
        NVG.SystemCall.execute("explorer", "steam://rungameid/" + g.id);
    }

    function openFolder(g) {
        if (g.dir)
            NVG.SystemCall.execute("explorer", "\"" + g.dir + "\"");
    }

    function gameById(id) {
        for (let i = 0; i < games.length; ++i)
            if (String(games[i].id) === String(id))
                return games[i];
        return { id: String(id), name: "App " + id };
    }

    function totalOf(id) {
        const s = sessions[String(id)];
        return s ? s.total : 0;
    }

    // 4000 s -> "1 h 06 min"
    function hm(seconds) {
        const m = Math.floor(seconds / 60);
        if (m < 1)
            return "<1 min";
        return m < 60 ? m + " min" : Math.floor(m / 60) + " h " + K.pad(m % 60) + " min";
    }

    function sessionInfo(id) {
        const s = sessions[String(id)];
        if (!s || !s.count)
            return "";
        return "última sessão " + hm(s.last) + " · total registrado " + hm(s.total) +
               " (" + s.count + (s.count === 1 ? " sessão" : " sessões") + ")";
    }

    function saveCurrent() {
        settings.currentSession = current ? JSON.stringify(current) : "";
        savedAt = Date.now();
    }

    // closes the open session at the last moment the game was seen running
    function endSession() {
        if (!current)
            return;
        const seconds = Math.round((current.seen - current.start) / 1000);
        if (seconds >= 60) {
            const all = Object.assign({}, sessions);
            const id = String(current.id);
            const s = Object.assign({ total: 0, count: 0, last: 0, best: 0, end: 0 }, all[id] || {});
            s.total += seconds;
            s.count += 1;
            s.last = seconds;
            s.best = Math.max(s.best, seconds);
            s.end = Math.round(current.seen / 1000);
            all[id] = s;
            sessions = all;
            settings.sessions = JSON.stringify(all);
            if (sortKey === "time")
                rebuild();
        }
        current = null;
        saveCurrent();
    }

    // `reg query … /s /v Running`: a key line ("HKEY_CURRENT_USER\…\Apps\<id>") followed by
    // "Running    REG_DWORD    0x1" when that app is running
    function onRunning(text) {
        const lines = String(text).split(/\r?\n/);
        let key = "", running = "";
        for (let i = 1; i < lines.length; ++i) {
            const line = lines[i].trim();
            if (line.indexOf("HKEY_") === 0) {
                key = line.substr(line.lastIndexOf("\\") + 1);
            } else if (/^Running\s+REG_DWORD\s+0x0*1$/i.test(line) && key && notGames.indexOf(key) < 0) {
                const g = gameById(key);
                if (!loaded || showTools || !toolPattern.test(g.name)) {
                    running = key;
                    break;
                }
            }
        }
        const t = Date.now();
        now = t;
        if (current && String(current.id) !== running)
            endSession();
        if (running) {
            if (!current)
                current = { id: running, start: t, seen: t };
            else
                current = { id: current.id, start: current.start, seen: t, reminded: current.reminded || 0 };
            if (t - savedAt > 60000)
                saveCurrent();
            checkBreak();
        }
    }

    // One reminder per block of breakEvery minutes; "reminded" (blocks already announced) lives in
    // the saved session, so a SAO Utils restart does not repeat it.
    function checkBreak() {
        if (!current || breakEvery <= 0)
            return;
        const blocks = Math.floor((current.seen - current.start) / 60000 / breakEvery);
        if (blocks < 1 || (current.reminded || 0) >= blocks)
            return;
        current = { id: current.id, start: current.start, seen: current.seen, reminded: blocks };
        saveCurrent();
        const name = playing && playing.name ? playing.name : "o jogo";
        try {
            NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
            NVG.SystemCall.messageBox({ title: "Hora de uma pausa",
                                        text: "Você está jogando " + name + " há " + hm((current.seen - current.start) / 1000) + ".\n" +
                                              "Levante, beba água e descanse os olhos por 5 minutos.\n" +
                                              "(Clique com o botão direito no widget Jogos da Steam para mudar o intervalo.)",
                                        modal: false });
        } catch (e) {
            console.warn("lembrete de pausa:", e);
        }
    }

    function askResetSessions() {
        try {
            const r = NVG.SystemCall.messageBox({ title: "Zerar tempos de sessão?",
                                                  text: "Apaga o tempo registrado de todos os jogos. Não dá para desfazer.", modal: true });
            if (r && typeof r.then === "function")
                r.then(function () {
                    widget.sessions = {};
                    widget.settings.sessions = "";
                    widget.rebuild();
                }, function () {});
        } catch (e) {
            console.warn("messageBox indisponível:", e);
        }
    }

    Component.onCompleted: {
        // SAO Utils was closed for more than 5 min during a session: close it where it was last seen
        if (current && (!current.seen || Date.now() - current.seen > 5 * 60000))
            endSession();
    }

    NVG.DataSource {
        id: dsRunning
        configuration: K.command("reg.exe", "query HKCU\\Software\\Valve\\Steam\\Apps /s /v Running", 10000)
    }
    NVG.DataSourceRawOutput {
        source: dsRunning
        onResultChanged: widget.onRunning(result)
    }

    NVG.DataSource {
        id: dsGames
        configuration: K.powershell(S.STEAM_GAMES, 6 * 3600 * 1000, widget.nonce)
    }
    NVG.DataSourceRawOutput {
        source: dsGames
        onResultChanged: {
            const r = K.takeFramed(widget.buffer, result);
            widget.buffer = r.buffer;
            if (r.payload === null)
                return;
            const a = K.parse(r.payload) || [];
            widget.games = a.filter(g => g && g.id);
            widget.loaded = true;
            widget.rebuild();
        }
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
        spacing: 6

        Item {
            width: parent.width
            height: 28

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "JOGOS"
                color: K.C.text
                font.pixelSize: 18
                font.bold: true
                font.letterSpacing: 2
            }

            Text {
                x: 84
                anchors.verticalCenter: parent.verticalCenter
                text: widget.hoverInfo ? widget.hoverInfo :
                      widget.playing ? "▶ jogando " + widget.playing.name + " há " + widget.hm(widget.playingFor) :
                      !widget.loaded ? "lendo a biblioteca da Steam…" :
                      widget.shown.length + (widget.shown.length === 1 ? " jogo" : " jogos")
                color: widget.playing && !widget.hoverInfo ? K.C.accent : K.C.dim
                font.pixelSize: 11
                elide: Text.ElideRight
                width: parent.width - x - search.width - 10
            }

            Rectangle {
                id: search
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(170, parent.width / 3)
                height: 24
                radius: 3
                color: K.C.panel
                border.color: searchInput.activeFocus ? K.C.accent : K.C.line

                TextInput {
                    id: searchInput
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    verticalAlignment: TextInput.AlignVCenter
                    color: K.C.text
                    font.pixelSize: 12
                    clip: true
                    selectByMouse: true
                    onTextChanged: widget.filter = text
                    Keys.onEscapePressed: text = ""
                }

                Text {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    verticalAlignment: Text.AlignVCenter
                    visible: !searchInput.text && !searchInput.activeFocus
                    text: "buscar…"
                    color: K.C.faint
                    font.pixelSize: 12
                }
            }
        }

        Rectangle { width: parent.width; height: 1; color: K.C.line }
    }

    Flickable {
        id: scroller
        x: 10
        anchors.top: header.bottom
        anchors.topMargin: 8
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        width: parent.width - 20
        clip: true
        contentWidth: width
        contentHeight: grid.height
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: scroller.contentHeight > scroller.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }

        Flow {
            id: grid
            width: scroller.width - 10
            spacing: 8

            readonly property int columns: Math.max(1, Math.floor((width + spacing) / (widget.cardWidth + spacing)))
            readonly property real cardW: (width - (columns - 1) * spacing) / columns

            Repeater {
                model: widget.shown.length

                delegate: Item {
                    id: card
                    readonly property var g: widget.shown[index] || ({})
                    readonly property bool busy: g.state !== undefined && g.state !== 4
                    readonly property bool running: !!widget.current && String(widget.current.id) === String(g.id)
                    width: grid.cardW
                    height: Math.round(width * 215 / 460)

                    Rectangle {
                        anchors.fill: parent
                        color: K.C.panel
                        radius: 3
                    }

                    Image {
                        id: cover
                        anchors.fill: parent
                        source: K.fileUrl(card.g.img)
                        sourceSize.width: 460
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        opacity: hit.containsMouse ? 1 : 0.86
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                    }

                    // no cover: the name in big letters instead
                    Text {
                        anchors.fill: parent
                        anchors.margins: 8
                        visible: cover.status !== Image.Ready
                        text: card.g.name || ""
                        color: K.C.text
                        font.pixelSize: 14
                        font.bold: true
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 20
                        visible: hit.containsMouse || card.busy || card.running
                        color: "#CC000000"

                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            verticalAlignment: Text.AlignVCenter
                            text: card.running ? "● EM JOGO · " + widget.hm(widget.playingFor) :
                                  card.busy ? "▼ atualizando / incompleto" : "▶ JOGAR"
                            color: card.running ? K.C.ok : card.busy ? K.C.warn : K.C.accent
                            font.pixelSize: 11
                            font.bold: true
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        radius: 3
                        border.width: hit.containsMouse || card.running ? 2 : 1
                        border.color: card.running ? K.C.ok : hit.containsMouse ? K.C.accent : K.C.line
                    }

                    MouseArea {
                        id: hit
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: widget.hoverInfo = containsMouse ?
                            card.g.name + " — " + (widget.sessionInfo(card.g.id) || K.ago(card.g.played)) + " · " + K.fmt(card.g.size) : ""
                        onClicked: mouse.button === Qt.MiddleButton ? widget.openFolder(card.g) : widget.play(card.g)
                    }
                }
            }
        }
    }

    Text {
        anchors.centerIn: scroller
        visible: widget.loaded && !widget.shown.length
        text: widget.games.length ? "Nenhum jogo com esse nome." : "Nenhum jogo encontrado.\nA Steam está instalada?"
        horizontalAlignment: Text.AlignHCenter
        color: K.C.dim
        font.pixelSize: 13
    }
}
