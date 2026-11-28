// The polkit authentication agent + its dialog: a centered prompt with
// exclusive keyboard focus while an authentication flow is active.
import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Polkit
import qs.Vogix
import "lib/polkit.js" as Polkit

Scope {
    id: root

    PolkitAgent {
        id: agent
    }

    PanelWindow {
        id: dialog
        visible: agent.flow !== null && !(agent.flow?.isCompleted ?? true)
        anchors {}
        implicitWidth: Metrics.fit(Metrics.px(440), dialog.screen?.width ?? 0, 0.9)
        implicitHeight: box.implicitHeight + 32
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "vogix-polkit"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: visible
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None

        onVisibleChanged: {
            if (visible) {
                input.text = "";
                input.forceActiveFocus();
            }
        }

        Rectangle {
            id: box
            anchors.centerIn: parent
            width: parent.width - 32
            implicitHeight: col.implicitHeight + 40
            color: Tokens.color("polkit", "background")
            border.width: Metrics.hairline(Screen.devicePixelRatio)
            border.color: Tokens.color("polkit", "border")

            ColumnLayout {
                id: col
                anchors {
                    fill: parent
                    margins: Metrics.px(20)
                }
                spacing: Metrics.px(10)

                Text {
                    Layout.fillWidth: true
                    text: "Authentication required"
                    color: Tokens.color("polkit", "accent")
                    font.family: Config.fontFamily
                    font.pixelSize: Metrics.title
                    font.bold: true
                }

                Text {
                    Layout.fillWidth: true
                    text: agent.flow?.message ?? ""
                    color: Tokens.color("polkit", "foreground")
                    font.family: Config.fontFamily
                    font.pixelSize: Metrics.body
                    wrapMode: Text.Wrap
                }

                Text {
                    Layout.fillWidth: true
                    visible: (agent.flow?.supplementaryMessage ?? "") !== ""
                    text: agent.flow?.supplementaryMessage ?? ""
                    color: (agent.flow?.supplementaryIsError ?? false)
                        ? Tokens.color("polkit", "danger")
                        : Tokens.color("polkit", "muted")
                    font.family: Config.fontFamily
                    font.pixelSize: Metrics.bodySmall
                    wrapMode: Text.Wrap
                }

                TextField {
                    id: input
                    Layout.fillWidth: true
                    visible: agent.flow?.isResponseRequired ?? false
                    echoMode: (agent.flow?.responseVisible ?? false)
                        ? TextInput.Normal
                        : TextInput.Password
                    placeholderText: agent.flow?.inputPrompt ?? "Password"
                    color: Tokens.color("polkit", "foreground")
                    font.family: Config.fontFamily
                    font.pixelSize: Metrics.body
                    onAccepted: Polkit.submit(input, agent.flow)
                }

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: Metrics.px(12)

                    Text {
                        text: "Cancel (Esc)"
                        color: Tokens.color("polkit", "muted")
                        font.family: Config.fontFamily
                        font.pixelSize: Metrics.bodySmall

                        MouseArea {
                            anchors.fill: parent
                            onClicked: agent.flow?.cancelAuthenticationRequest()
                        }
                    }

                    Text {
                        text: "Authenticate (Enter)"
                        color: Tokens.color("polkit", "accent")
                        font.family: Config.fontFamily
                        font.pixelSize: Metrics.bodySmall

                        MouseArea {
                            anchors.fill: parent
                            onClicked: agent.flow?.submit(input.text)
                        }
                    }
                }
            }

            Keys.onEscapePressed: agent.flow?.cancelAuthenticationRequest()
        }
    }
}
