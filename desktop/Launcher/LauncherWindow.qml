pragma ComponentBehavior: Bound
// The launcher overlay: one centered panel with a query field and a result
// list, rendering whatever provider qs.Services.Launcher has active.
import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.Services
import qs.Vogix

PanelWindow {
    id: root

    visible: Launcher.open
    anchors {}
    implicitWidth: Metrics.fit(Metrics.px(640), root.screen?.width ?? 0, 0.9)
    implicitHeight: Metrics.px(460)
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    onVisibleChanged: {
        if (visible) {
            input.text = Launcher.query;
            input.forceActiveFocus();
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Tokens.color("launcher", "background")
        border.width: Metrics.hairline(Screen.devicePixelRatio)
        border.color: Tokens.color("launcher", "border")

        ColumnLayout {
            anchors {
                fill: parent
                margins: Metrics.px(14)
            }
            spacing: Metrics.px(10)

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: Launcher.prompt !== "" ? Launcher.prompt : Launcher.mode
                    color: Tokens.color("launcher", "accent")
                    font.family: Config.fontFamily
                    font.pixelSize: Metrics.body
                    font.bold: true
                }

                TextField {
                    id: input
                    Layout.fillWidth: true
                    placeholderText: Launcher.mode === "input" ? "Type and press Enter" : "Search…"
                    color: Tokens.color("launcher", "foreground")
                    placeholderTextColor: Tokens.color("launcher", "muted")
                    font.family: Config.fontFamily
                    font.pixelSize: Metrics.body
                    background: Rectangle {
                        color: Tokens.color("launcher", "selection")
                    }
                    onTextEdited: Launcher.setQuery(text)
                    onAccepted: Launcher.activate(Launcher.cursor)
                    Keys.onDownPressed: Launcher.moveCursor(1)
                    Keys.onUpPressed: Launcher.moveCursor(-1)
                    Keys.onEscapePressed: Launcher.close()
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: Launcher.items
                currentIndex: Launcher.cursor
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

                delegate: Rectangle {
                    id: row

                    required property var modelData
                    required property int index

                    width: list.width
                    height: Metrics.px(36)
                    color: row.index === Launcher.cursor
                        ? Tokens.color("launcher", "selection")
                        : "transparent"

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: Metrics.px(10)
                            rightMargin: Metrics.px(10)
                        }
                        spacing: Metrics.px(10)

                        Text {
                            visible: row.modelData.icon !== ""
                            text: row.modelData.icon
                            color: Tokens.color("launcher", "accent")
                            font.family: Config.fontFamily
                            font.pixelSize: Metrics.title
                        }

                        Text {
                            Layout.fillWidth: true
                            text: row.modelData.label
                            elide: Text.ElideRight
                            color: Tokens.color("launcher", "foreground")
                            font.family: Config.fontFamily
                            font.pixelSize: Metrics.body
                        }

                        Text {
                            visible: row.modelData.sublabel !== ""
                            text: row.modelData.sublabel
                            color: Tokens.color("launcher", "muted")
                            font.family: Config.fontFamily
                            font.pixelSize: Metrics.bodySmall
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: Launcher.activate(row.index)
                    }
                }
            }
        }
    }
}
