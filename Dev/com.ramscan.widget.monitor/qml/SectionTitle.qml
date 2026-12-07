import QtQuick 2.12
import "util.js" as U

Item {
    id: thiz

    property string text
    property string detail

    width: parent ? parent.width : 0
    implicitHeight: 22

    Rectangle {
        y: 4
        width: 3
        height: 12
        color: U.C.accent
    }

    Text {
        x: 10
        y: 2
        text: thiz.text.toUpperCase()
        color: U.C.accent
        font.pixelSize: 11
        font.bold: true
        font.letterSpacing: 1.2
    }

    Text {
        anchors.right: parent.right
        y: 3
        text: thiz.detail
        color: U.C.dim
        font.pixelSize: 10
    }
}
