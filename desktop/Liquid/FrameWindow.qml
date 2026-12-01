pragma ComponentBehavior: Bound
// The Liquid frame on one screen (VDL2): one top-layer surface drawing the
// joined, rounded ring of glass, with no drawn boundaries, over the
// wallpaper. Its input region is the ring only, so the window area clicks
// through. The four surfaces load into their places on the ring.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.Vogix
import "lib/frame.js" as Frame

PanelWindow {
    id: root

    function sides(): var {
        return { top: FrameGeometry.top, bottom: FrameGeometry.bottom, left: FrameGeometry.left, right: FrameGeometry.right };
    }
    readonly property rect area: {
        const r = Frame.inner(root.width, root.height, FrameGeometry.outerMargin, root.sides());
        return Qt.rect(r.x, r.y, r.width, r.height);
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "vogix-liquid-frame"
    color: "transparent"

    mask: Region {
        item: ring
        Region {
            item: hole
            intersection: Intersection.Subtract
        }
    }

    Item {
        id: ring
        anchors.fill: parent
        anchors.margins: FrameGeometry.outerMargin
    }

    Item {
        id: hole
        x: root.area.x
        y: root.area.y
        width: root.area.width
        height: root.area.height
    }

    // No rim on the frame, a shadow only (new-desktop-gap.md, the designer's
    // answer): the ring lifts off the wallpaper without a drawn edge.
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowBlur: 0.8
            shadowColor: Qt.alpha(Tokens.level("background", -2), 0.7)
        }

        ShapePath {
            fillRule: ShapePath.OddEvenFill
            fillColor: Qt.alpha(Tokens.level("background", 0), 0.55)
            strokeWidth: 0
            PathSvg {
                path: Frame.ringPath(root.width, root.height, FrameGeometry.outerMargin, root.sides(), FrameGeometry.radius)
            }
        }
    }

    TopBar {
        x: root.area.x
        y: FrameGeometry.outerMargin
        width: root.area.width
        height: FrameGeometry.top
    }

    LeftRail {
        x: FrameGeometry.outerMargin
        y: root.area.y
        width: FrameGeometry.left
        height: root.area.height
    }

    RightRail {
        x: root.area.x + root.area.width
        y: root.area.y
        width: FrameGeometry.right
        height: root.area.height
    }

    Deck {
        x: root.area.x
        y: root.area.y + root.area.height
        width: root.area.width
        height: FrameGeometry.bottom
    }
}
