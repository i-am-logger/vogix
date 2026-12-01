// The deck's power button (VDL11): a round glass button that opens the
// session menu (lock, log out, restart, power off).
import QtQuick
import qs.Components
import qs.Services
import qs.Vogix

Rectangle {
    id: root

    required property int size

    width: size
    height: size
    radius: width / 2
    color: area.containsMouse ? Qt.alpha(Tokens.level("foreground", 0), 0.08) : "transparent"
    border.width: 1
    border.color: Qt.alpha(Tokens.level("foreground", 0), 0.16)

    Accessible.role: Accessible.Button
    Accessible.name: "Power"

    Glyph {
        anchors.centerIn: parent
        name: "power"
        foreground: area.containsMouse ? Tokens.level("foreground", Theme.levels.steps) : Tokens.level("foreground", 0)
        size: Metrics.subtitle
    }

    MouseArea {
        id: area

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: Power.show()
    }
}
