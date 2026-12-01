// The deck's live scope (VDL11): the sink monitor's waveform
// (qs.Services.Waveform), unboxed, its trace in foreground-bright while
// something plays and the flat line at rest in the foreground colour. It
// redraws on each new waveform; it holds the sample tap only while it is on
// screen and viewable, and the tap captures only while something plays.
import QtQuick
import QtQuick.Shapes
import qs.Bar.widgets
import qs.Services
import qs.Vogix
import "deck.js" as DeckLogic

Shape {
    id: root

    // The scope is this many times as wide as it is tall, as in the still.
    readonly property real aspect: 6
    readonly property bool live: DeckLogic.live(Waveform.waveform)

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeWidth: 1.5
        strokeColor: root.live ? Tokens.level("foreground", Theme.levels.steps) : Tokens.level("foreground", 0)
        fillColor: "transparent"
        joinStyle: ShapePath.RoundJoin
        capStyle: ShapePath.RoundCap

        PathPolyline {
            path: DeckLogic.trace(Waveform.waveform, root.width, root.height).map(point => Qt.point(point.x, point.y))
        }
    }

    // Held only while on screen and viewable: a locked session samples nothing.
    Lease {
        active: DeckLogic.samples(root.visible, BarState.viewable)
        onAcquire: Waveform.acquire()
        onRelease: Waveform.release()
    }
}
