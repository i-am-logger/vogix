pragma ComponentBehavior: Bound
// The Liquid frame on one screen (VDL2): one top-layer surface drawing the
// joined, rounded ring of glass, with no drawn boundaries, over the
// wallpaper. Its input region is the ring only, so the window area clicks
// through. The four surfaces load into their places on the ring.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.AppKind
import qs.Vogix
import "lib/frame.js" as Frame

PanelWindow {
    id: root

    function sides(): var {
        return { top: FrameGeometry.top, bottom: FrameGeometry.bottom, left: FrameGeometry.left, right: FrameGeometry.right };
    }
    // Where an app holds a bar slot on this screen (FV18, from the place
    // writer's state, never the compositor's layers): holes in the drawing and
    // in the input mask, so the pixels and the pointer there are the app's.
    readonly property list<rect> barHoles: {
        const bar = { deckWidth: FrameGeometry.barDeckWidth, deckEnd: FrameGeometry.barDeckEnd, railHeight: FrameGeometry.barRailHeight, railFoot: FrameGeometry.barRailFoot, deckHeight: FrameGeometry.barDeckHeight, railWidth: FrameGeometry.barRailWidth };
        const held = ["bottom", "left", "right"].filter(e => PlaceWriter.barHeldOn(root.screen?.name ?? "", e));
        return Frame.barHoles(root.width, root.height, FrameGeometry.outerMargin, root.sides(), bar, held).map(r => Qt.rect(r.x, r.y, r.width, r.height));
    }
    function barHole(i: int): rect {
        return i < root.barHoles.length ? root.barHoles[i] : Qt.rect(0, 0, 0, 0);
    }
    onBarHolesChanged: holeMask.requestPaint()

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
        Region {
            x: root.barHole(0).x
            y: root.barHole(0).y
            width: root.barHole(0).width
            height: root.barHole(0).height
            intersection: Intersection.Subtract
        }
        Region {
            x: root.barHole(1).x
            y: root.barHole(1).y
            width: root.barHole(1).width
            height: root.barHole(1).height
            intersection: Intersection.Subtract
        }
        Region {
            x: root.barHole(2).x
            y: root.barHole(2).y
            width: root.barHole(2).width
            height: root.barHole(2).height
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

    // The ring is one Glass with the window area cut out: no rim on the frame,
    // a shadow only (new-desktop-gap.md, the designer's answer). Its outer
    // corner is Metrics.radiusFrame.
    // Everything the frame draws is masked to outside the window area (LFX8;
    // gdl21: no frame shadow falls inside the ring), so its shadow lifts the
    // outer edge only and the windows sit level with the frame.
    Item {
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: holeMask
        }

        Glass {
            anchors.fill: parent
        anchors.margins: FrameGeometry.outerMargin
        radius: Metrics.radiusFrame
        cutout: Qt.rect(root.area.x - FrameGeometry.outerMargin, root.area.y - FrameGeometry.outerMargin, root.area.width, root.area.height)
        cutoutRadius: FrameGeometry.radius
        rimWidth: 0
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowBlur: 0.8
            shadowColor: Qt.alpha(Tokens.level("background", -2), 0.7)
        }
    }
    }

    Canvas {
        id: holeMask

        readonly property rect holeRect: {
            const r = Frame.shadowHole(root.width, root.height, FrameGeometry.outerMargin, root.sides());
            return Qt.rect(r.x, r.y, r.width, r.height);
        }

        anchors.fill: parent
        visible: false
        layer.enabled: true
        onHoleRectChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            // The mask reads alpha only; any theme role paints it.
            ctx.fillStyle = Tokens.level("foreground", 0);
            ctx.fillRect(0, 0, width, height);
            ctx.globalCompositeOperation = "destination-out";
            ctx.beginPath();
            ctx.roundedRect(holeRect.x, holeRect.y, holeRect.width, holeRect.height, FrameGeometry.radius, FrameGeometry.radius);
            ctx.fill();
            for (const h of root.barHoles)
                ctx.clearRect(h.x, h.y, h.width, h.height);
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
