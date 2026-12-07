import QtQuick 2.12
import "util.js" as U

// Horizontal bar made of segments: [{ value, color }], scaled to `total`.
// The Repeater uses a count model so delegates are reused, not recreated, on every update.
Rectangle {
    id: bar

    property var segments: []
    property real total: 1

    implicitHeight: 12
    color: U.C.free
    radius: 2
    clip: true

    Row {
        anchors.fill: parent

        Repeater {
            model: bar.segments.length
            delegate: Rectangle {
                readonly property var seg: bar.segments[index] || { value: 0, color: "transparent" }
                height: bar.height
                width: bar.total > 0 ? Math.max(0, bar.width * seg.value / bar.total) : 0
                color: seg.color

                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            }
        }
    }
}
