// A reading's unit (%, °C, dB) in the Liquid type scale's unit role, set
// right after its Numeral. The caller passes the dim foreground step as
// `foreground`; the component holds no colour of its own.
import QtQuick
import qs.Vogix

Text {
    required property color foreground

    color: foreground
    font.family: Type.resolvedFamily
    font.pixelSize: Type.px(Type.unit, Metrics.body)
    font.weight: Type.unit.weight
}
