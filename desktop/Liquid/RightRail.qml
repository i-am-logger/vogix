// The right rail (the machine) of the Liquid frame: plain rows for CPU, GPU,
// MEM, DISK and UPTIME, each a large value with a small unit, its
// temperature and history where the host has them, and one plugin slot at
// the foot. A reading the host lacks draws nothing; a row hides only when
// all its readings are absent.
import QtQuick
import qs.Bar.widgets
import qs.Services
import qs.Liquid.right
import "right/lib/right.js" as Right
import "../Services/lib/power.js" as Power

Item {
    id: root

    readonly property real diskUsed: SysStat.mount("/")?.used ?? NaN
    readonly property real diskFreeBytes: SysStat.mount("/")?.freeBytes ?? NaN
    readonly property real diskTotalBytes: SysStat.mount("/")?.totalBytes ?? NaN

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
            visible: Right.shown(SysStat.hasGpu, SysStat.gpuTemperature.state)
            width: parent.width
            label: "GPU"
            values: [SysStat.hasGpu ? Right.percent(SysStat.gpuBusy) : ""]
            units: [SysStat.hasGpu ? "%" : ""]
            temperature: Right.temperature(SysStat.gpuTemperature.state, SysStat.gpuTemperature.celsius)
            history: SysStat.hasGpu ? SysStat.gpuHistory : []
        }

        StatRow {
            width: parent.width
            label: "MEM"
            values: [Right.percent(SysStat.memory)]
            units: ["%"]
            temperature: Right.temperature(SysStat.memoryTemperature.state, SysStat.memoryTemperature.celsius)
            history: SysStat.memoryHistory
        }

        StatRow {
            visible: SysStat.powerSupply.state !== Power.State.Absent
            width: parent.width
            label: "PSU"
            values: [Right.watts(SysStat.powerSupply.state, SysStat.powerSupply.watts)]
            units: [SysStat.powerSupply.state === Power.State.Value ? Right.WattsUnit : ""]
            temperature: Right.temperature(SysStat.powerSupply.state, SysStat.powerSupply.celsius)
            history: Right.toPeak(SysStat.powerSupply.wattsHistory)
        }

        StatRow {
            visible: !Number.isNaN(root.diskFreeBytes)
            width: parent.width
            label: "DISK FREE"
            values: [Right.bytes(root.diskFreeBytes).value]
            units: [Right.bytes(root.diskFreeBytes).unit]
            temperature: Right.ofTotal(root.diskTotalBytes)
            fill: root.diskUsed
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
        onAcquire: SysStat.acquire(Right.Readings)
        onRelease: SysStat.release(Right.Readings)
    }
}
