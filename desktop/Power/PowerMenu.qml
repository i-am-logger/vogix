// The power menu: a small centered overlay listing the session-ending
// actions from qs.Services.Power. Keyboard-first; Escape closes.
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.Services
import qs.Vogix

PanelWindow {
    id: root

    visible: Power.open
    anchors {}
    implicitWidth: Metrics.fit(Metrics.px(300), root.screen?.width ?? 0, 0.9)
    implicitHeight: box.implicitHeight + 24
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    onVisibleChanged: {
        if (visible)
            keys.forceActiveFocus();
    }

    Rectangle {
        id: box
        anchors.centerIn: parent
        width: parent.width - 24
        implicitHeight: col.implicitHeight + 28
        color: Tokens.color("power", "background")
        border.width: Metrics.hairline(Screen.devicePixelRatio)
        border.color: Tokens.color("power", "border")

        focus: true

        Item {
            id: keys
            focus: true
            Keys.onDownPressed: Power.moveCursor(1)
            Keys.onUpPressed: Power.moveCursor(-1)
            Keys.onEscapePressed: Power.close()
            Keys.onReturnPressed: Power.run(Power.actions[Power.cursor].action)
            Keys.onEnterPressed: Power.run(Power.actions[Power.cursor].action)
        }

        ColumnLayout {
            id: col
            anchors {
                fill: parent
                margins: Metrics.px(14)
            }
            spacing: 4

            Repeater {
                model: Power.actions

                delegate: Rectangle {
                    id: row

                    required property PowerAction modelData
                    required property int index

                    Layout.fillWidth: true
                    height: Metrics.px(40)
                    color: row.index === Power.cursor
                        ? Tokens.color("power", "selection")
                        : "transparent"

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: Metrics.px(12)
                            rightMargin: Metrics.px(12)
                        }
                        spacing: Metrics.px(12)

                        Text {
                            text: row.modelData.icon
                            color: row.modelData.action === "poweroff" || row.modelData.action === "reboot"
                                ? Tokens.color("power", "danger")
                                : Tokens.color("power", "accent")
                            font.family: Config.fontFamily
                            font.pixelSize: Metrics.heading
                        }

                        Text {
                            Layout.fillWidth: true
                            text: row.modelData.label
                            color: Tokens.color("power", "foreground")
                            font.family: Config.fontFamily
                            font.pixelSize: Metrics.body
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: Power.run(row.modelData.action)
                    }
                }
            }
        }
    }
}
