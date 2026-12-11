import QtQml 2.3

import NERvGear 1.0 as NVG
import NERvGear.Templates 1.0 as T

import "util.js" as U

// Data source "Sensores RAMScan": the numbers of the collector hub (util.js, ONE PowerShell outside
// SAO Utils shared with the CPU, GPU and RAM monitors) for any widget that takes a data source
// (HP-Bar, HUD Custom…): "nvg://monitor.widget.ramscan.com/data", values cpu, gpu, vram,
// cpu-temp, gpu-temp. SAO Utils makes one copy of this source per reader; they all join the hub,
// so they still share one collector.
T.Data {
    id: root

    title: "Sensores RAMScan"
    description: "CPU, GPU, VRAM e temperaturas (com LibreHardwareMonitor aberto), lidos por um único PowerShell fora do SAO Utils"

    property var frame: null
    property real frameAt: 0

    readonly property CollectorClient client: CollectorClient {
        onFrameArrived: {
            root.frame = f;
            root.frameAt = Date.now();
        }
    }

    function fresh() {
        return frameAt > 0 && Date.now() - frameAt < 15000;
    }

    function publish(value, ready, current) {
        if (ready) {
            value.current = current;
            value.status = T.Value.Ready;
        } else {
            value.status = T.Value.Loading;
        }
    }

    function sensor(key) {
        const s = frame ? frame.sensors : null;
        return s && s[key] > 0 ? Number(s[key]) : 0;
    }

    T.Value {
        id: vCpu
        name: "cpu"
        title: "CPU em uso"
        minimum: 0
        maximum: 100
        unit: "%"
        units: [ "%" ]
        interval: 2000

        update.execute: function () {
            const ok = root.fresh();
            root.publish(vCpu, ok, ok ? Math.min(100, U.num(root.frame.cpu.total.t)) : 0);
        }
    }

    T.Value {
        id: vGpu
        name: "gpu"
        title: "GPU em uso"
        minimum: 0
        maximum: 100
        unit: "%"
        units: [ "%" ]
        interval: 2000

        update.execute: function () {
            const ok = root.fresh();
            root.publish(vGpu, ok, ok ? Math.min(100, U.num(root.frame.gpu.util)) : 0);
        }
    }

    T.Value {
        id: vVram
        name: "vram"
        title: "Memória de vídeo (VRAM) em uso"
        minimum: 0
        maximum: 100
        unit: "%"
        units: [ "%" ]
        interval: 2000

        update.execute: function () {
            const f = root.frame;
            const total = f && f.info && f.info.gpus && f.info.gpus.length ? U.num(f.info.gpus[0].vram) : 0;
            const ok = root.fresh() && total > 0;
            root.publish(vVram, ok, ok ? Math.round(U.num(f.gpu.ded) / total * 1000) / 10 : 0);
        }
    }

    T.Value {
        id: vCpuTemp
        name: "cpu-temp"
        title: "Temperatura da CPU (LibreHardwareMonitor)"
        minimum: 0
        maximum: 100
        unit: "°C"
        units: [ "°C" ]
        interval: 5000

        update.execute: function () {
            const t = root.sensor("cpu");
            root.publish(vCpuTemp, root.fresh() && t > 0, t);
        }
    }

    T.Value {
        id: vGpuTemp
        name: "gpu-temp"
        title: "Temperatura da GPU (LibreHardwareMonitor)"
        minimum: 0
        maximum: 100
        unit: "°C"
        units: [ "°C" ]
        interval: 5000

        update.execute: function () {
            const t = root.sensor("gpu");
            root.publish(vGpuTemp, root.fresh() && t > 0, t);
        }
    }
}
