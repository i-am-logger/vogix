pragma ComponentBehavior: Bound
// The top bar's left (VDL6): the launcher grid, one dot per workspace with
// the current one drawn as a pill, then the focused window's title, cut
// short to `maxWidth`. A dot's click focuses its workspace through
// HyprlandWorkspace.activate(); a scratchpad has no dot (lib/top.js).
import QtQuick
import Quickshell.Hyprland
import qs.Services
import qs.Vogix
import "lib/top.js" as Top

Row {
    id: root

    // The widest the whole group may draw, so the title never runs under
    // the clock.
    required property real maxWidth

    spacing: Metrics.px(12)

    ControlButton {
        id: launcher
        anchors.verticalCenter: parent.verticalCenter
        mark: "launcher"
        foreground: Tokens.color("bar", "foreground")
        onActivated: Launcher.toggle()
    }

    Row {
        id: dots
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.px(8)

        Repeater {
            model: Hyprland.workspaces.values.filter(w => Top.isPlace(w.name))

            Rectangle {
                id: dot

                required property HyprlandWorkspace modelData

                readonly property int size: Metrics.px(11)

                width: dot.modelData.focused ? Metrics.px(32) : dot.size
                height: dot.size
                radius: height / 2
                color: dot.modelData.focused ? Tokens.color("bar", "selection")
                    : dot.modelData.urgent ? Tokens.color("bar", "urgent")
                    : Tokens.color("bar", "muted")

                Behavior on width {
                    NumberAnimation {
                        duration: Motion.move
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Motion.moveCurve
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Metrics.px(4)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dot.modelData.activate()
                }
            }
        }
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, Math.min(implicitWidth, root.maxWidth - launcher.width - dots.width - 2 * root.spacing))
        visible: text !== ""
        // A window's title comes from the application: plain text only.
        text: ActiveWindow.title
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.semantic.foreground_bright ?? Tokens.color("bar", "foreground")
        font.family: Type.resolvedFamily
        font.pixelSize: Type.px(Type.title, Metrics.body)
        font.weight: Type.title.weight
    }
}
