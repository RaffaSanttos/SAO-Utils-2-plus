import QtQml 2.3

import NERvGear 1.0 as NVG

import "util.js" as U

// One member of the collector hub (see util.js, "hub"). Every monitor widget and the
// "Sensores RAMScan" data source has one; only the hub's owner runs scripts/collector.ps1, and the
// hub hands every frame to all members through the signals below.
QtObject {
    id: client

    signal frameArrived(var f)          // { tick, info, cpu, gpu, sensors, game, sessions }
    signal procsArrived(string text)    // JSON list of processes (Win32_Process field names)
    signal sessionEnded(var s)          // summary of a game session that just ended (owner only)

    property string key: ""
    property bool owner: false
    property string buffer: ""
    property int members: 0

    function deliver(kind, data) {
        if (kind === "frame")
            frameArrived(data);
        else if (kind === "procs")
            procsArrived(data);
        else if (kind === "session" && owner) {
            showSession(data);
            sessionEnded(data);
        }
    }

    // The session summary goes to the SAO popup once (only the owner gets "session"); the GPU
    // monitor's menu can turn it off ("Resumo da sessão ao fechar um jogo").
    function showSession(s) {
        if (U.hub.sessionPopup === false)
            return;
        try {
            NVG.SystemCall.playSound(NVG.SFX.NotifyMessage);
            NVG.SystemCall.messageBox({ title: (s.name || "Jogo") + ": " + U.hm(U.num(s.seconds)) + " de sessão",
                                        text: U.sessionText(s), modal: false });
        } catch (e) {
            console.warn("resumo da sessão:", e);
        }
    }

    function setOwner(on) {
        buffer = "";
        owner = on;
    }

    readonly property NVG.DataSource ds: NVG.DataSource {
        configuration: client.owner ? U.collectorSource(Qt.resolvedUrl("../scripts/collector.ps1")) : null
    }
    readonly property NVG.DataSourceRawOutput out: NVG.DataSourceRawOutput {
        source: client.ds
        onResultChanged: {
            if (!client.owner)
                return;
            const r = U.takeFrames(client.buffer, U.unstamp(result));
            client.buffer = r.buffer;
            for (let i = 0; i < r.frames.length; ++i)
                U.hubPublish(client.key, r.frames[i]);
        }
    }

    readonly property Timer check: Timer {
        interval: 5000
        running: client.key !== ""
        repeat: true
        onTriggered: {
            U.hubCheck(client.key);
            client.members = U.hubClients();
        }
    }

    Component.onCompleted: {
        key = U.hubJoin(client);
        members = U.hubClients();
    }
    Component.onDestruction: U.hubLeave(key)
}
