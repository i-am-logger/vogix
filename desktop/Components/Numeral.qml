// A number in the Liquid type scale (Vogix/Type): no zero padding, tabular
// figures so it doesn't jitter, at a Type role ("reading" or "clock"). The
// caller passes its theme role as `foreground`.
import QtQuick
import qs.Vogix

Text {
    id: root

    required property real value
    required property color foreground
    property int decimals: 0
    property string role: "reading"
    readonly property TypeRole typeRole: Type.role(role) ?? Type.body

    text: Type.numeral(value, decimals)
    color: foreground
    font.family: Type.resolvedFamily
    font.pixelSize: Type.px(typeRole, Metrics.body)
    font.weight: typeRole.weight
    font.features: ({ "tnum": 1 })
}
