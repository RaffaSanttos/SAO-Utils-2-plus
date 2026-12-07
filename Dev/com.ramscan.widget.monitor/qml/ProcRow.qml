import QtQuick 2.12
import NERvGear 1.0 as NVG
import "util.js" as U

// One process (or group of processes with the same name). Click to expand.
// Numeric columns are right-aligned so the row adapts to the widget width.
Item {
    id: row

    property var info: ({})
    property real total: 1
    property bool expanded: false
    property int maxDetails: 15
    property var paths: ({})   // pid -> executable path (refreshed slowly)
    property int confirmPid: -1 // PID waiting for "end process" confirmation

    onExpandedChanged: if (!expanded) confirmPid = -1

    signal toggled()

    implicitHeight: main.height + (expanded ? details.implicitHeight + 6 : 0)

    readonly property var items: info.items || []

    Rectangle {
        anchors.fill: parent
        radius: 2
        color: row.expanded ? "#224FC3F7" : (mouse.containsMouse ? "#14FFFFFF" : "transparent")
    }

    // share of total commit used by this row
    Rectangle {
        x: 2
        y: main.height - 2
        height: 2
        width: (parent.width - 4) * Math.min(1, row.total > 0 ? (row.info.priv || 0) / row.total : 0)
        color: U.C.accent
        opacity: 0.45
    }

    Item {
        id: main
        width: parent.width
        height: 21

        Row {
            id: numbers
            anchors.right: parent.right
            anchors.rightMargin: 4
            y: 3

            Text {
                width: U.COL.count
                horizontalAlignment: Text.AlignRight
                text: (row.info.count || 1) > 1 ? "×" + row.info.count : ""
                color: U.C.faint
                font.pixelSize: 10
            }
            Text {
                width: U.COL.priv
                horizontalAlignment: Text.AlignRight
                text: U.fmt(row.info.priv || 0)
                color: U.C.text
                font.pixelSize: 11
                font.bold: true
            }
            Text {
                width: U.COL.ws
                horizontalAlignment: Text.AlignRight
                text: U.fmt(row.info.ws || 0)
                color: U.C.dim
                font.pixelSize: 11
            }
            Text {
                width: U.COL.growth
                horizontalAlignment: Text.AlignRight
                text: U.growth(row.info.growth || 0)
                color: U.growthColor(row.info.growth || 0)
                font.pixelSize: 11
            }
        }

        Text {
            x: 4
            y: 3
            width: numbers.x - 8
            text: (row.expanded ? "▾ " : "▸ ") + (row.info.name || "?")
            color: U.C.text
            font.pixelSize: 11
            elide: Text.ElideRight
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.toggled()
        }
    }

    Column {
        id: details
        x: 14
        y: main.height + 2
        width: parent.width - 20
        spacing: 2
        visible: row.expanded

        Text {
            width: parent.width
            text: "Threads " + U.thousands(row.info.threads || 0) +
                  "   ·   Handles " + U.thousands(row.info.handles || 0) +
                  "   ·   Fora da RAM ≈ " + U.fmt(Math.max(0, (row.info.priv || 0) - (row.info.ws || 0)))
            color: U.C.dim
            font.pixelSize: 10
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: row.expanded ? Math.min(row.items.length, row.maxDetails) : 0

            delegate: Column {
                readonly property var modelData: row.items[index] || ({})
                width: details.width

                Text {
                    width: parent.width
                    text: "PID " + modelData.pid +
                          "  ·  commit " + U.fmt(modelData.priv) +
                          "  ·  RAM " + U.fmt(modelData.ws) +
                          "  ·  " + U.growth(modelData.growth) +
                          "  ·  aberto " + U.wmiDate(modelData.created)
                    color: U.C.text
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    visible: pidActions.path.length > 0
                    text: pidActions.path
                    color: U.C.faint
                    font.pixelSize: 9
                    elide: Text.ElideMiddle
                }

                // actions for this PID
                Row {
                    id: pidActions

                    readonly property string path: row.paths[modelData.pid] || ""
                    readonly property bool asking: row.confirmPid === modelData.pid
                    readonly property bool isProtected: U.isProtected(modelData.name)

                    spacing: 4
                    topPadding: 2
                    bottomPadding: 4

                    LinkButton {
                        text: "Abrir local"
                        visible: pidActions.path.length > 0 && !pidActions.asking
                        onClicked: U.openLocation(NVG.SystemCall, pidActions.path)
                    }

                    LinkButton {
                        text: pidActions.isProtected ? "Protegido (sistema)" : "Encerrar"
                        tint: pidActions.isProtected ? U.C.faint : U.C.warn
                        visible: !pidActions.asking
                        onClicked: if (!pidActions.isProtected) row.confirmPid = modelData.pid
                    }

                    Text {
                        visible: pidActions.asking
                        y: 2
                        text: "Encerrar " + modelData.name + " (PID " + modelData.pid + ")? Trabalho não salvo será perdido."
                        color: U.C.warn
                        font.pixelSize: 9
                    }

                    LinkButton {
                        text: "Sim, encerrar"
                        tint: U.C.bad
                        visible: pidActions.asking
                        onClicked: {
                            U.endProcess(NVG.SystemCall, modelData.pid, false);
                            row.confirmPid = -1;
                        }
                    }

                    LinkButton {
                        text: "Forçar"
                        tint: U.C.bad
                        visible: pidActions.asking
                        onClicked: {
                            U.endProcess(NVG.SystemCall, modelData.pid, true);
                            row.confirmPid = -1;
                        }
                    }

                    LinkButton {
                        text: "Não"
                        tint: U.C.dim
                        visible: pidActions.asking
                        onClicked: row.confirmPid = -1
                    }
                }
            }
        }

        Text {
            visible: row.items.length > row.maxDetails
            text: "+ " + (row.items.length - row.maxDetails) + " processos"
            color: U.C.faint
            font.pixelSize: 10
        }
    }
}
