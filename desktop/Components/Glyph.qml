// A named mark (Vogix/Glyphs), stroked as a vector path at `size`, in the
// theme role the caller passes as `foreground`. It holds no colour of its own.
import QtQuick
import QtQuick.Shapes
import qs.Vogix

Item {
    id: root

    required property string name
    required property color foreground
    property real size: Metrics.body

    implicitWidth: size
    implicitHeight: size

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        transform: Scale {
            xScale: root.size / Glyphs.box
            yScale: root.size / Glyphs.box
        }

        ShapePath {
            strokeColor: root.foreground
            strokeWidth: Glyphs.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathSvg {
                path: Glyphs.path(root.name)
            }
        }
    }
}
