import QtQuick 2.12
import QtQuick.Controls 2.12

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "kit.js" as K

// "Foco (Pomodoro)": focus / short break / long break cycles with the SAO popup and sound
// at the end of each phase. The end time is saved, so a restart of SAO Utils keeps counting.
T.Widget {
    id: widget

    title: "Foco (Pomodoro)"
    solid: true
    resizable: false

    implicitWidth: 220
    implicitHeight: 250

    readonly property int focusMin: settings.focusMin ?? 25
    readonly property int shortMin: settings.shortMin ?? 5
    readonly property int longMin: settings.longMin ?? 15
    readonly property bool sound: settings.sound ?? true

    // phase: 0 = foco, 1 = pausa curta, 2 = pausa longa
    readonly property int phase: settings.phase ?? 0
    readonly property real endsAt: settings.endsAt ?? 0        // ms timestamp while running
    readonly property real pausedLeft: settings.pausedLeft ?? 0 // ms left while paused
    readonly property int done: settings.doneDay === today() ? (settings.done ?? 0) : 0

    readonly property bool running: endsAt > 0
    readonly property var names: [ "FOCO", "PAUSA", "PAUSA LONGA" ]
    readonly property var colors: [ K.C.bad, K.C.ok, K.C.accent ]

    property real now: Date.now()

    readonly property real total: phaseLength(phase)
    readonly property real remainingMs: running ? Math.max(0, endsAt - now) : (pausedLeft > 0 ? pausedLeft : total)

    menu: Menu {
        Menu {
            title: "Tempo de foco"
            MenuItem { text: (widget.focusMin === 15 ? "● " : "○ ") + "15 min"; onTriggered: widget.setFocusMinutes(15) }
            MenuItem { text: (widget.focusMin === 25 ? "● " : "○ ") + "25 min"; onTriggered: widget.setFocusMinutes(25) }
            MenuItem { text: (widget.focusMin === 45 ? "● " : "○ ") + "45 min"; onTriggered: widget.setFocusMinutes(45) }
            MenuItem { text: (widget.focusMin === 50 ? "● " : "○ ") + "50 min"; onTriggered: widget.setFocusMinutes(50) }
        }
        Menu {
            title: "Pausa curta"
            MenuItem { text: (widget.shortMin === 5 ? "● " : "○ ") + "5 min"; onTriggered: widget.settings.shortMin = 5 }
            MenuItem { text: (widget.shortMin === 10 ? "● " : "○ ") + "10 min"; onTriggered: widget.settings.shortMin = 10 }
            MenuItem { text: (widget.shortMin === 15 ? "● " : "○ ") + "15 min"; onTriggered: widget.settings.shortMin = 15 }
        }
        MenuItem {
            text: (widget.sound ? "☑ " : "☐ ") + "Som ao terminar"
            onTriggered: widget.settings.sound = !widget.sound
        }
        MenuItem { text: "Pular para a próxima fase"; onTriggered: widget.finish(false) }
        MenuItem { text: "Zerar contagem de hoje"; onTriggered: { widget.settings.done = 0; widget.settings.doneDay = widget.today(); } }
    }

    function today() {
        const d = new Date();
        return d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate();
    }

    function setFocusMinutes(m) {
        settings.focusMin = m;
        if (!running && phase === 0)
            settings.pausedLeft = 0;
    }

    function phaseLength(p) {
        return (p === 0 ? focusMin : p === 1 ? shortMin : longMin) * 60000;
    }

    function toggle() {
        NVG.SystemCall.playSound(NVG.SFX.FeedbackClick);
        if (running) {
            settings.pausedLeft = Math.max(1, endsAt - Date.now());
            settings.endsAt = 0;
        } else {
            settings.endsAt = Date.now() + remainingMs;
            settings.pausedLeft = 0;
        }
        now = Date.now();
    }

    function reset() {
        settings.endsAt = 0;
        settings.pausedLeft = 0;
        now = Date.now();
    }

    // natural = the time ran out (counts a pomodoro and shows the popup); false = skipped
    function finish(natural) {
        const prev = phase;
        let count = done;
        let next = 0;
        if (prev === 0) {
            if (natural) {
                count = done + 1;
                settings.done = count;
                settings.doneDay = today();
            }
            next = natural && count % 4 === 0 ? 2 : 1;
        }
        settings.phase = next;
        settings.pausedLeft = 0;
        // breaks start by themselves; a new focus block waits for the click
        settings.endsAt = (natural && next !== 0) ? Date.now() + phaseLength(next) : 0;
        now = Date.now();

        if (natural) {
            if (sound)
                NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
            NVG.SystemCall.messageBox({
                title: prev === 0 ? "Pausa!" : "Hora de focar",
                text: next === 0 ? "Pausa terminada. Clique no relógio para começar o próximo foco."
                                 : "Foco concluído (" + count + " hoje). Pausa de " + Math.round(phaseLength(next) / 60000) + " min começando.",
                modal: false
            });
        }
    }

    Timer {
        interval: 500
        repeat: true
        running: widget.running
        onTriggered: {
            widget.now = Date.now();
            if (widget.endsAt > 0 && widget.now >= widget.endsAt)
                widget.finish(true);
        }
    }

    onRemainingMsChanged: ring.requestPaint()
    onPhaseChanged: ring.requestPaint()

    // ---------- view ----------

    Rectangle {
        anchors.fill: parent
        color: K.C.bg
        border.color: K.C.line
        radius: 4
    }

    Text {
        x: 14; y: 10
        text: widget.names[widget.phase]
        color: widget.colors[widget.phase]
        font.pixelSize: 14
        font.bold: true
        font.letterSpacing: 2
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 14
        y: 14
        spacing: 4
        Repeater {
            model: 4
            delegate: Rectangle {
                width: 8; height: 8; radius: 4
                color: index < widget.done % 4 || (widget.done > 0 && widget.done % 4 === 0) ? K.C.bad : K.C.track
            }
        }
    }

    Canvas {
        id: ring
        width: 150
        height: 150
        anchors.horizontalCenter: parent.horizontalCenter
        y: 38
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const cx = width / 2, cy = height / 2, r = width / 2 - 8;
            ctx.lineWidth = 8;
            ctx.strokeStyle = K.C.track;
            ctx.beginPath();
            ctx.arc(cx, cy, r, 0, Math.PI * 2);
            ctx.stroke();
            const frac = widget.total > 0 ? widget.remainingMs / widget.total : 0;
            ctx.strokeStyle = widget.colors[widget.phase];
            ctx.beginPath();
            ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * frac);
            ctx.stroke();
        }

        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -6
            text: K.mmss(widget.remainingMs / 1000)
            color: K.C.text
            font.pixelSize: 32
            font.bold: true
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.verticalCenter
            anchors.topMargin: 16
            text: widget.running ? "clique para pausar" : (widget.pausedLeft > 0 ? "pausado · clique" : "clique para começar")
            color: K.C.dim
            font.pixelSize: 10
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: widget.toggle()
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        text: widget.done + (widget.done === 1 ? " foco concluído hoje" : " focos concluídos hoje") +
              (widget.running || widget.pausedLeft > 0 ? "   ·   ↺ zerar" : "")
        color: K.C.faint
        font.pixelSize: 11

        MouseArea {
            anchors.fill: parent
            enabled: widget.running || widget.pausedLeft > 0
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: widget.reset()
        }
    }
}
