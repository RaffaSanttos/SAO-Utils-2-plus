import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12

import NERvGear 1.0 as NVG
import NERvGear.Controls 1.0

import "util.js" as U

// SAO Utils window with the full content of one notice (opened by clicking the notification).
NVG.Window {
    id: win

    property var notice: ({ id: "", when: "", title: "", details: [] })
    property var monitor: null           // the RamWidget, for "show in process list"

    readonly property var details: notice.details || []
    readonly property var target: notice.target || null
    readonly property bool running: !!target && !!monitor && monitor.isRunning(target.pid)

    title: "Monitor de RAM — Aviso"
    visible: true
    width: 480
    height: 420
    minimumWidth: 360
    minimumHeight: 240

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 8

        Label {
            Layout.fillWidth: true
            text: win.notice.title || "Aviso"
            font.pixelSize: 16
            font.bold: true
            wrapMode: Text.WordWrap
        }

        Label {
            Layout.fillWidth: true
            text: "Registrado em " + (win.notice.when || "?") + " — os números abaixo são de quando o aviso foi gerado."
            opacity: 0.65
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }

        ScrollView {
            id: scroller
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Column {
                width: scroller.availableWidth
                spacing: 2

                Repeater {
                    model: win.details.length
                    delegate: Label {
                        width: parent.width
                        readonly property string line: String(win.details[index] || "")
                        text: line.length ? line : " "
                        opacity: line.indexOf("   ") === 0 ? 0.75 : 1
                        font.pixelSize: 12
                        wrapMode: Text.WrapAnywhere
                    }
                }

                Label {
                    visible: win.details.length === 0
                    text: "Este aviso não guardou detalhes."
                    opacity: 0.65
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Button {
                visible: !!win.target
                enabled: win.running
                text: win.running ? "Ver na lista de processos" : "Processo já fechou"
                onClicked: {
                    win.monitor.showProcess(win.target);
                    win.close();
                }
            }
            Button {
                visible: !!(win.target && win.target.path)
                text: "Abrir local"
                onClicked: U.openLocation(NVG.SystemCall, win.target.path)
            }
            Item { Layout.fillWidth: true }
            Button {
                text: "Ver todos os avisos"
                onClicked: {
                    win.monitor.openNotice(win.notice.id);
                    win.close();
                }
            }
            Button {
                text: "Fechar"
                onClicked: win.close()
            }
        }
    }
}
