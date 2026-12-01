// One control in the top bar (VDL6): a named mark (Vogix/Glyphs), in a soft
// round when `round` is set (the round controls), bare otherwise (volume,
// network, the menu). A press emits `activated`; a button without a handler
// sets `interactive: false` and reads as a mark only. The caller passes the
// mark's theme role as `foreground`.
import QtQuick
import qs.Components
import qs.Liquid
import qs.Vogix

Rectangle {
    id: root

    required property string mark
    required property color foreground
    property bool round: false
    property bool interactive: true

    signal activated

    implicitWidth: FrameGeometry.barInnerHeight
    implicitHeight: FrameGeometry.barInnerHeight
    radius: width / 2
    color: root.round ? Qt.alpha(Tokens.level("foreground", 0), 0.1) : "transparent"

    Glyph {
        anchors.centerIn: parent
        name: root.mark
        foreground: root.foreground
        size: Math.round(root.height * 0.6)
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        cursorShape: Qt.PointingHandCursor
        onClicked: root.activated()
    }
}
