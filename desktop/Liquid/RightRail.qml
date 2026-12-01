// The right rail (the machine) of the Liquid frame: plain rows for CPU, GPU,
// MEM, DISK and UPTIME, each a large value with a small unit, its
// temperature and history where the host has them, and one plugin slot at
// the foot. A reading the host lacks draws no row (no GPU).
import QtQuick
import qs.Bar.widgets
import qs.Services
import qs.Liquid.right
import "right/lib/right.js" as Right

Item {
    id: root

    readonly property real diskFree: Right.free(SysStat.mount("/")?.used ?? NaN)

    Column {
        x: FrameGeometry.padding
        width: FrameGeometry.railInnerWidth
        anchors.top: parent.top
        anchors.topMargin: FrameGeometry.padding
        spacing: 2 * FrameGeometry.padding

        StatRow {
            width: parent.width
            label: "CPU"
            values: [Right.percent(SysStat.cpu)]
            units: ["%"]
            temperature: SysStat.hasTemp ? Right.celsius(SysStat.cpuTempC) : ""
            history: SysStat.cpuHistory
        }

        StatRow {
            visible: SysStat.hasGpu
            width: parent.width
            label: "GPU"
            values: [Right.percent(SysStat.gpuBusy)]
            units: ["%"]
            history: SysStat.gpuHistory
        }

        StatRow {
            width: parent.width
            label: "MEM"
            values: [Right.percent(SysStat.memory)]
            units: ["%"]
            history: SysStat.memoryHistory
        }

        StatRow {
            visible: !Number.isNaN(root.diskFree)
            width: parent.width
            label: "DISK"
            values: [Right.percent(root.diskFree)]
            units: ["% free"]
            fill: root.diskFree
        }

        StatRow {
            width: parent.width
            label: "UPTIME"
            values: Right.uptime(SysStat.uptimeSec).values
            units: Right.uptime(SysStat.uptimeSec).units
        }
    }

    PluginSlot {
        section: PluginSlot.RightFoot
        width: FrameGeometry.railInnerWidth
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: FrameGeometry.padding
    }

    // The samplers run only while the rail is on screen and viewable: never
    // while the screen is locked, in the screensaver or switched off.
    Lease {
        active: root.visible && BarState.viewable
        onAcquire: SysStat.acquire(["cpu", "memory", "gpu", "uptime", "temp", "mounts"])
        onRelease: SysStat.release(["cpu", "memory", "gpu", "uptime", "temp", "mounts"])
    }
}
