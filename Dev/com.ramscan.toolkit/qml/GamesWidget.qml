import QtQuick 2.12
import QtQuick.Controls 2.12

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "kit.js" as K
import "scripts.js" as S

// "Jogos da Steam": every installed game as a cover card; click to play.
// The list comes from one PowerShell run (registry + libraryfolders.vdf + appmanifest_*.acf),
// repeated only every 6 h or when "Atualizar lista" is clicked, so it costs nothing while idle.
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

    property var games: []
    property var shown: []
    property string filter: ""
    property string buffer: ""
    property bool loaded: false
    property int nonce: 0
    property string hoverInfo: ""

    readonly property var toolPattern: /redistributable|steamworks|proton|steam linux runtime|soundtrack|dedicated server|\bsdk\b|wallpaper engine/i

    menu: Menu {
        MenuItem { text: "Atualizar lista"; onTriggered: widget.refresh() }
        Menu {
            title: "Ordenar por"
            MenuItem { text: (widget.sortKey === "played" ? "● " : "○ ") + "Jogados por último"; onTriggered: widget.settings.sortKey = "played" }
            MenuItem { text: (widget.sortKey === "name" ? "● " : "○ ") + "Nome"; onTriggered: widget.settings.sortKey = "name" }
            MenuItem { text: (widget.sortKey === "size" ? "● " : "○ ") + "Tamanho no disco"; onTriggered: widget.settings.sortKey = "size" }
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
                text: !widget.loaded ? "lendo a biblioteca da Steam…" :
                      widget.shown.length + (widget.shown.length === 1 ? " jogo" : " jogos") +
                      (widget.hoverInfo ? "  ·  " + widget.hoverInfo : "")
                color: K.C.dim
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
                        visible: hit.containsMouse || card.busy
                        color: "#CC000000"

                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            verticalAlignment: Text.AlignVCenter
                            text: card.busy ? "▼ atualizando / incompleto" : "▶ JOGAR"
                            color: card.busy ? K.C.warn : K.C.accent
                            font.pixelSize: 11
                            font.bold: true
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        radius: 3
                        border.width: hit.containsMouse ? 2 : 1
                        border.color: hit.containsMouse ? K.C.accent : K.C.line
                    }

                    MouseArea {
                        id: hit
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: widget.hoverInfo = containsMouse ?
                            card.g.name + " — " + K.ago(card.g.played) + " · " + K.fmt(card.g.size) + " · botão do meio abre a pasta" : ""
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
