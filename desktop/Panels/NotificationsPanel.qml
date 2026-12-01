pragma ComponentBehavior: Bound
// The notification history (VDL12), opened by `vogix desktop panel
// notifications` and the top bar's bell: critical cards pinned above, then
// every other card grouped by app, newest first (Notifications/lib/history.js).
// "clear" dismisses an app's cards; "CLEAR ALL" dismisses every card. Text from
// a sender is shown as plain text.
import QtQuick
import QtQuick.Layouts
import qs.Panels
import qs.Services
import qs.Vogix
import "../Notifications/lib/history.js" as History

ColumnLayout {
    id: root

    readonly property list<NotificationPopup> pinned: History.grouped([...Notifs.popups]).pinned
    readonly property list<string> apps: History.grouped([...Notifs.popups]).groups.map(g => g.appName)

    function itemsOf(appName: string): list<NotificationPopup> {
        return History.grouped([...Notifs.popups]).groups.find(g => g.appName === appName)?.items ?? [];
    }

    spacing: Metrics.u

    component Card: ColumnLayout {
        id: card

        required property NotificationPopup modelData

        Layout.fillWidth: true
        spacing: 0

        RowLayout {
            Layout.fillWidth: true

            PanelLabel {
                text: card.modelData.appName
                textFormat: Text.PlainText
                color: Tokens.color("popup", "muted")
                font.pixelSize: Type.px(Type.caption, Metrics.body)
                Layout.fillWidth: true
            }

            PanelLabel {
                text: card.modelData.at > 0 ? Qt.formatTime(new Date(card.modelData.at), "hh:mm") : ""
                color: Tokens.color("popup", "muted")
                font.pixelSize: Type.px(Type.caption, Metrics.body)
            }
        }

        PanelLabel {
            text: card.modelData.summary
            textFormat: Text.PlainText
            font.weight: Type.title.weight
            Layout.fillWidth: true
        }

        PanelLabel {
            visible: text !== ""
            text: card.modelData.body
            textFormat: Text.PlainText
            color: Tokens.color("popup", "muted")
            font.pixelSize: Type.px(Type.caption, Metrics.body)
            Layout.fillWidth: true
        }

        MouseArea {
            Layout.fillWidth: true
            Layout.fillHeight: true
            onClicked: Notifs.click(card.modelData.key)
        }
    }

    RowLayout {
        Layout.fillWidth: true

        PanelLabel {
            text: "NOTIFICATIONS"
            color: Tokens.color("popup", "muted")
            font.pixelSize: Type.px(Type.label, Metrics.body)
            font.weight: Type.label.weight
            Layout.fillWidth: true
        }

        PanelLabel {
            visible: Notifs.popups.length > 0
            text: "CLEAR ALL"
            color: Tokens.color("popup", "muted")
            font.pixelSize: Type.px(Type.label, Metrics.body)
            font.weight: Type.label.weight

            MouseArea {
                anchors.fill: parent
                onClicked: Notifs.dismissAll()
            }
        }
    }

    PanelLabel {
        visible: Notifs.popups.length === 0
        text: "Nothing new"
        color: Tokens.color("popup", "muted")
    }

    Repeater {
        model: root.pinned

        Card {}
    }

    Repeater {
        model: root.apps

        ColumnLayout {
            id: group

            required property string modelData
            readonly property list<NotificationPopup> items: root.itemsOf(modelData)

            Layout.fillWidth: true
            spacing: Metrics.u

            RowLayout {
                Layout.fillWidth: true

                PanelLabel {
                    text: group.modelData + " · " + group.items.length
                    textFormat: Text.PlainText
                    color: Tokens.color("popup", "muted")
                    font.pixelSize: Type.px(Type.caption, Metrics.body)
                    Layout.fillWidth: true
                }

                PanelLabel {
                    text: "clear"
                    color: Tokens.color("popup", "muted")
                    font.pixelSize: Type.px(Type.caption, Metrics.body)

                    MouseArea {
                        anchors.fill: parent
                        onClicked: [...group.items].forEach(c => Notifs.dismiss(c.key))
                    }
                }
            }

            Repeater {
                model: group.items

                Card {}
            }
        }
    }
}
