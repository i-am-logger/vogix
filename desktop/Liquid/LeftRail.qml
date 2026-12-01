// The left rail (the room) of the Liquid frame: OUT as a stereo meter and
// MIC beneath it, each centred with its level in dB, and one plugin slot at
// the foot. Device names and pickers live in the control panel, not here.
import QtQuick
import qs.Bar.widgets
import qs.Services
import qs.Liquid.left

Item {
    id: root

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: FrameGeometry.padding
        spacing: 2 * FrameGeometry.padding

        RoomMeter {
            label: "OUT"
            levels: [Peaks.outL, Peaks.outR]
            peaks: [Peaks.outCapL, Peaks.outCapR]
            db: Peaks.outActive ? Peaks.dbOf(Peaks.outLevel) : NaN
            floorDb: Peaks.floorDb
            cell: FrameGeometry.railInnerWidth
            anchors.horizontalCenter: parent.horizontalCenter
        }

        RoomMeter {
            label: "MIC"
            levels: [Peaks.micLevel]
            peaks: [Peaks.micCap]
            db: Peaks.micActive ? Peaks.dbOf(Peaks.micLevel) : NaN
            floorDb: Peaks.floorDb
            cell: FrameGeometry.railInnerWidth
            anchors.horizontalCenter: parent.horizontalCenter
        }
    }

    PluginSlot {
        section: PluginSlot.LeftFoot
        width: FrameGeometry.railInnerWidth
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: FrameGeometry.padding
    }

    // The monitors capture only while the rail is on screen and viewable:
    // never while the screen is locked, in the screensaver or switched off
    // (BarState.viewable), so a locked session samples nothing.
    Lease {
        active: root.visible && BarState.viewable
        onAcquire: {
            Peaks.acquire("out");
            Peaks.acquire("mic");
        }
        onRelease: {
            Peaks.release("out");
            Peaks.release("mic");
        }
    }
}
