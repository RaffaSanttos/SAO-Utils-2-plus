import QtQuick 2.12
import "util.js" as U

// Small clickable text button.
Rectangle {
    id: btn

    property string text
    property color tint: U.C.accent

    signal clicked()

    implicitWidth: label.implicitWidth + 12
    implicitHeight: 16
    radius: 2
    color: mouse.containsMouse ? Qt.rgba(tint.r, tint.g, tint.b, 0.25) : Qt.rgba(tint.r, tint.g, tint.b, 0.10)
    border.color: Qt.rgba(tint.r, tint.g, tint.b, 0.6)
    border.width: 1

    Text {
        id: label
        anchors.centerIn: parent
        text: btn.text
        color: btn.tint
        font.pixelSize: 9
        font.bold: true
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.clicked()
    }
}
