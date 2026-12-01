// The Liquid material (VDL2: a translucent tint and its rim). Its interface
// is fixed; the lens and the blur fill it in a later row.
import QtQuick
import qs.Vogix

Rectangle {
    enum Mode {
        Lens,
        Blur
    }

    property int mode: Glass.Lens
    property color tint: Qt.alpha(Tokens.level("background", 0), 0.55)

    color: tint
    border.width: 1
    border.color: Qt.alpha(Tokens.level("foreground", 0), 0.18)
}
