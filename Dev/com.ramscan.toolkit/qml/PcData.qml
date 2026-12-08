import QtQml 2.3

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "kit.js" as K

// Data source "Status do PC": memory numbers that the built-in system data does not have
// (commit charge, page file). Any widget that takes a data source can use it, for example
// the HP-Bar ("nvg://toolkit.ramscan.com/data", value "commit") or the HUD Custom widget.
T.Data {
    id: root

    title: "Status do PC (RAMScan)"
    description: "Commit (memória reservada), RAM em uso e arquivo de paginação, via WMI"

    property var mem: null          // { avail, committed, limit }
    property real totalPhys: 0
    property var page: null         // { used, size } in MB

    readonly property NVG.DataSource dsMemory: NVG.DataSource {
        configuration: K.wmi("SELECT AvailableBytes, CommittedBytes, CommitLimit FROM Win32_PerfFormattedData_PerfOS_Memory", 2000)
    }
    readonly property NVG.DataSourceRawOutput outMemory: NVG.DataSourceRawOutput {
        source: root.dsMemory
        onResultChanged: {
            const a = K.parse(result);
            if (a && a.length)
                root.mem = { avail: K.num(a[0].AvailableBytes), committed: K.num(a[0].CommittedBytes), limit: K.num(a[0].CommitLimit) };
        }
    }

    readonly property NVG.DataSource dsSystem: NVG.DataSource {
        configuration: K.wmi("SELECT TotalVisibleMemorySize FROM Win32_OperatingSystem", 60000)
    }
    readonly property NVG.DataSourceRawOutput outSystem: NVG.DataSourceRawOutput {
        source: root.dsSystem
        onResultChanged: {
            const a = K.parse(result);
            if (a && a.length)
                root.totalPhys = K.num(a[0].TotalVisibleMemorySize) * 1024;
        }
    }

    readonly property NVG.DataSource dsPage: NVG.DataSource {
        configuration: K.wmi("SELECT AllocatedBaseSize, CurrentUsage FROM Win32_PageFileUsage", 10000)
    }
    readonly property NVG.DataSourceRawOutput outPage: NVG.DataSourceRawOutput {
        source: root.dsPage
        onResultChanged: {
            const a = K.parse(result) || [];
            let used = 0, size = 0;
            for (let i = 0; i < a.length; ++i) {
                used += K.num(a[i].CurrentUsage);
                size += K.num(a[i].AllocatedBaseSize);
            }
            root.page = { used: used, size: size };
        }
    }

    function publish(value, ready, current) {
        if (ready) {
            value.current = current;
            value.status = T.Value.Ready;
        } else {
            value.status = T.Value.Loading;
        }
    }

    T.Value {
        id: vCommit
        name: "commit"
        title: "Commit em uso"
        minimum: 0
        maximum: 100
        unit: "%"
        units: [ "%" ]
        interval: 2000

        update.execute: function () {
            const m = root.mem;
            root.publish(vCommit, m && m.limit > 0, m ? Math.round(m.committed / m.limit * 1000) / 10 : 0);
        }
    }

    T.Value {
        id: vRam
        name: "ram"
        title: "RAM em uso"
        minimum: 0
        maximum: 100
        unit: "%"
        units: [ "%" ]
        interval: 2000

        update.execute: function () {
            const m = root.mem;
            const ok = m && root.totalPhys > 0;
            root.publish(vRam, ok, ok ? Math.round((1 - m.avail / root.totalPhys) * 1000) / 10 : 0);
        }
    }

    T.Value {
        id: vPage
        name: "pagefile"
        title: "Arquivo de paginação"
        minimum: 0
        maximum: 100
        unit: "%"
        units: [ "%" ]
        interval: 10000

        update.execute: function () {
            const p = root.page;
            root.publish(vPage, p && p.size > 0, p && p.size > 0 ? Math.round(p.used / p.size * 1000) / 10 : 0);
        }
    }

    T.Value {
        id: vCommitFree
        name: "commit-free"
        title: "Commit livre (GB)"
        minimum: 0
        maximum: root.mem ? Math.round(root.mem.limit / K.GB) : 64
        unit: "GB"
        units: [ "GB" ]
        interval: 2000

        update.execute: function () {
            const m = root.mem;
            root.publish(vCommitFree, m && m.limit > 0, m ? Math.round((m.limit - m.committed) / K.GB * 10) / 10 : 0);
        }
    }
}
