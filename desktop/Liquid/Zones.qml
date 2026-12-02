pragma ComponentBehavior: Bound
// The Liquid frame's space on one screen (VDL2): four empty edge surfaces,
// each holding its side's exclusive zone (the outer margin and the side),
// so tiled windows stay inside the ring. A side with an app docked on it
// (FV4, AppKind/PlaceWriter) reserves the sidebar too, so windows give way. They draw nothing and take no input.
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.AppKind

Scope {
    id: root

    required property ShellScreen screen

    Variants {
        model: ["top", "bottom", "left", "right"]

        PanelWindow {
            required property string modelData

            screen: root.screen
            anchors {
                top: modelData !== "bottom"
                bottom: modelData !== "top"
                left: modelData !== "right"
                right: modelData !== "left"
            }
            // As thick as the space it reserves, so its size names its zone.
            implicitWidth: exclusiveZone
            implicitHeight: exclusiveZone
            exclusiveZone: FrameGeometry.outerMargin + (modelData === "top" ? FrameGeometry.top
                : modelData === "bottom" ? FrameGeometry.bottom
                : modelData === "left" ? FrameGeometry.left : FrameGeometry.right)
                + (PlaceWriter.dockedOn(root.screen.name, modelData) ? FrameGeometry.dock : 0)
            WlrLayershell.namespace: "vogix-liquid-zone-" + modelData
            color: "transparent"
            mask: Region {}
        }
    }
}
