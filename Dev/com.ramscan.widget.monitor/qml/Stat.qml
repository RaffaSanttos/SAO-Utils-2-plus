import QtQuick 2.12
import "util.js" as U

// Small "label: value" cell, with an optional colored dot.
Item {
    id: thiz

    property string label
    property string value
    property color dot: "transparent"
    property color valueColor: U.C.text

    implicitHeight: 18

    Rectangle {
        y: 5
        width: 8
        height: 8
        radius: 1
        color: thiz.dot
        visible: thiz.dot.a > 0
    }

    Text {
        x: thiz.dot.a > 0 ? 13 : 0
        width: parent.width - x - valueText.implicitWidth - 6
        text: thiz.label
        color: U.C.dim
        font.pixelSize: 11
        elide: Text.ElideRight
    }

    Text {
        id: valueText
        anchors.right: parent.right
        text: thiz.value
        color: thiz.valueColor
        font.pixelSize: 11
        font.bold: true
    }
}
