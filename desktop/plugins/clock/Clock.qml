// The CLOCK cell: big bold HH:mm:ss, ticking seconds — the HUD's
// heartbeat. Stacked HH/mm on a vertical rail. Click opens the calendar.
import QtQuick
import Quickshell
import qs.Bar.widgets
import qs.Services
import qs.Vogix

FrameCell {
    id: root

    property BarAxis axis: null
    readonly property bool vertical: axis?.vertical ?? false

    // The time shown: the host's time source (Vogix.Time) over this cell's
    // own clock.
    readonly property date shownDate: Time.shown(clock.date)

    title: "CLOCK"
    padH: 12
    padV: 2

    SystemClock {
        id: clock
        // Ticks only while this bar is on screen.
        enabled: root.axis?.live ?? false
        precision: root.vertical ? SystemClock.Minutes : SystemClock.Seconds
    }

    BarText {
        text: root.vertical
            ? Qt.formatDateTime(root.shownDate, "HH\nmm")
            : Qt.formatDateTime(root.shownDate, "HH:mm:ss")
        font.pixelSize: Metrics.title
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
        color: Theme.semantic.foreground_bright ?? Tokens.color("bar", "foreground")
    }

    interactive: true
    onClicked: root.axis?.togglePanel("calendar", root) ?? Panels.toggle("calendar")
}
