pragma ComponentBehavior: Bound
// Notification popups: a top-right column of glass cards on the focused
// monitor (VDL12: the tint and a one-pixel rim over the compositor's blur),
// each titled by its app; a critical card reads "ALERT :: APPNAME" on a
// danger frame and never auto-expires. Under look classic the 3px drain bar along the bottom
// shows the card's real remaining lifetime (it resets exactly when the
// expiry timer does). Overflow past maxVisible queues, announced by the
// +N QUEUED line.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Bar.widgets
import qs.Components
import qs.Geometry
import qs.Liquid
import qs.Services
import qs.Vogix
import "../Services/lib/notifs.js" as NotifsLib
import "lib/history.js" as History
import "../Panels/lib/area.js" as Area

PanelWindow {
    id: root

    // Alerts above cards, merged cards counted on their head, at most
    // maxVisible (lib/notifs.js stackOf); quiet holds the rest back.
    readonly property list<NotificationPopup> eligible: Notifs.popups.filter(p => Notifs.shows(p))
    readonly property list<NotificationPopup> visiblePopups: NotifsLib.stackOf(eligible,
        Config.notifications.maxVisible).shown
    readonly property int queued: NotifsLib.stackOf(eligible, Config.notifications.maxVisible).hidden

    // exclusionMode Ignore places the column from the raw screen edge, so
    // every bar's live thickness (0 when off or parked) is an inset: the
    // column takes the top-right corner of what the bars leave free.
    // Under look liquid, inside the frame's inner area; otherwise beside the
    // bars (LFX18).
    readonly property bool liquid: Config.look === "liquid"
    readonly property rect area: Placement.freeArea(
        Qt.size(root.screen?.width ?? 0, root.screen?.height ?? 0),
        Area.inset(root.liquid, FrameGeometry.outerMargin, FrameGeometry.top, BarState.thickness("top")),
        Area.inset(root.liquid, FrameGeometry.outerMargin, FrameGeometry.bottom, BarState.thickness("bottom")),
        Area.inset(root.liquid, FrameGeometry.outerMargin, FrameGeometry.left, BarState.thickness("left")),
        Area.inset(root.liquid, FrameGeometry.outerMargin, FrameGeometry.right, BarState.thickness("right")))
    readonly property point origin: Placement.popupOrigin(
        "", Qt.rect(0, 0, 0, 0), Qt.size(root.implicitWidth, root.implicitHeight), root.area)

    // Follow the focused monitor; fall back to the first screen.
    screen: {
        const name = Hyprland.focusedMonitor?.name ?? "";
        return Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0] ?? null;
    }

    visible: visiblePopups.length > 0
    anchors {
        top: true
        left: true
    }
    margins.top: origin.y
    margins.left: origin.x
    implicitWidth: Metrics.fit(Metrics.px(440), root.screen?.width ?? 0, 0.9)
    // Never taller than the free area. The column hangs from the window's
    // bottom, so past that height the OLDEST cards run off the top and the
    // newest card and the queue line stay on screen.
    implicitHeight: Math.min(column.implicitHeight, area.height)
    color: "transparent"
    // The compositor blurs behind this namespace under look liquid
    // (nix/modules/appearance/liquid-layers.nix).
    WlrLayershell.namespace: "vogix-liquid-popup-notifications"
    exclusionMode: ExclusionMode.Ignore

    ColumnLayout {
        id: column
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        spacing: 8

        Repeater {
            model: root.visiblePopups

            Item {
                id: card

                required property NotificationPopup modelData
                readonly property bool critical: card.modelData.urgency === 2
                // The sender's image, icon name or desktop entry's icon, as
                // an image URL: an icon name goes through the icon theme.
                readonly property string iconUrl: {
                    const src = NotifsLib.iconSource(card.modelData);
                    if (src === "")
                        return "";
                    if (src.startsWith("/"))
                        return "file://" + src;
                    return src.includes(":") ? src : Quickshell.iconPath(src, true);
                }
                readonly property list<CardAction> buttons: NotifsLib.buttons(card.modelData.actions)
                readonly property color accentColor:
                    card.modelData.accent && Theme.semantic[card.modelData.accent]
                        ? Theme.semantic[card.modelData.accent]
                        : (card.critical
                            ? Tokens.color("notification", "urgent")
                            : Tokens.color("notification", "accent"))

                Layout.fillWidth: true
                implicitHeight: frame.implicitHeight + 3

                // Under look liquid, glass like the windows (the owner's "should
                // be same"): the tint over the compositor's blur. The classic
                // look keeps its solid ground and creates no Glass.
                Rectangle {
                    anchors.fill: frame
                    anchors.topMargin: frame.frameTop
                    visible: Config.look !== "liquid"
                    color: Tokens.color("notification", "background")

                    ScanlineOverlay {}
                }

                Loader {
                    anchors.fill: frame
                    anchors.topMargin: frame.frameTop
                    active: Config.look === "liquid"
                    sourceComponent: Glass {
                        mode: Glass.Blur
                        radius: Metrics.radiusControl
                    }
                }

                // The card body's click, beneath the frame so the buttons
                // inside it take their own clicks: the sender's default
                // action when it has one, else a dismiss.
                MouseArea {
                    anchors.fill: parent
                    onClicked: Notifs.click(card.modelData.key)
                }

                // An alert under look liquid: a danger edge on the card's left, no
                // red box (LFX13).
                Rectangle {
                    anchors.left: frame.left
                    anchors.top: frame.top
                    anchors.bottom: frame.bottom
                    anchors.topMargin: frame.frameTop
                    width: Metrics.u
                    radius: width / 2
                    visible: Config.look === "liquid" && card.critical
                    color: Tokens.color("notification", "urgent")
                }

                FrameCell {
                    id: frame

                    anchors.left: parent.left
                    anchors.right: parent.right
                    // Under look liquid the card has no frame or legend: its app and
                    // time are the first line inside it (LFX13).
                    title: Config.look === "liquid" ? "" : (card.critical ? "ALERT :: " : "") + card.modelData.appName
                    titleColor: card.critical
                        ? Tokens.color("notification", "urgent")
                        : Tokens.color("notification", "muted")
                    frameColor: Config.look === "liquid" ? "transparent"
                        : card.critical ? Tokens.color("notification", "urgent") : Tokens.color("notification", "border")
                    padH: 16
                    padV: 12

                    // Sized from the card, whose width the column imposes
                    // — never from the slot (see FrameCell).
                    ColumnLayout {
                        width: card.width - frame.padH * 2
                        spacing: 5

                        Text {
                            Layout.fillWidth: true
                            visible: Config.look === "liquid"
                            text: card.modelData.appName + " · " + History.stamp(card.modelData.at)
                            textFormat: Text.PlainText
                            color: Tokens.color("notification", "muted")
                            font.family: Type.resolvedFamily
                            font.pixelSize: Type.px(Type.caption, Metrics.body)
                            elide: Text.ElideRight
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Image {
                                visible: card.iconUrl !== "" && status === Image.Ready
                                source: card.iconUrl
                                Layout.preferredWidth: Metrics.subtitle * 1.5
                                Layout.preferredHeight: Metrics.subtitle * 1.5
                                sourceSize.width: Metrics.subtitle * 3
                                sourceSize.height: Metrics.subtitle * 3
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                            }

                            Text {
                                Layout.fillWidth: true
                                text: card.modelData.summary
                                color: Theme.semantic.foreground_bright ?? Tokens.color("notification", "foreground")
                                font.family: Config.fontFamily
                                font.pixelSize: Metrics.subtitle
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            // Arrival time; a card restored from a state
                            // file that never recorded one says so rather
                            // than stamping the restore.
                            Text {
                                visible: Config.look !== "liquid"
                                text: typeof card.modelData.at === "number"
                                    ? Qt.formatTime(new Date(card.modelData.at), "HH:mm:ss")
                                    : "--:--:--"
                                color: Tokens.color("notification", "muted")
                                font.family: Config.fontFamily
                                font.pixelSize: Metrics.micro
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: card.modelData.body !== ""
                            text: card.modelData.body
                            color: Tokens.color("notification", "foreground")
                            font.family: Config.fontFamily
                            font.pixelSize: Metrics.bodySmall
                            wrapMode: Text.Wrap
                            maximumLineCount: 6
                            elide: Text.ElideRight
                        }

                        // Every action but the default one, as text buttons
                        // in the sender's order.
                        RowLayout {
                            Layout.alignment: Qt.AlignRight
                            visible: card.buttons.length > 0
                            spacing: Metrics.px(12)

                            Repeater {
                                model: card.buttons

                                Text {
                                    required property CardAction modelData

                                    text: modelData.text
                                    color: card.accentColor
                                    font.family: Config.fontFamily
                                    font.pixelSize: Metrics.bodySmall

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: Notifs.invoke(card.modelData.key, parent.modelData.identifier)
                                    }
                                }
                            }
                        }
                    }
                }

                // The lifetime made visible: a 3px fill draining along a
                // faint track. Restarts with the Timer below when the card
                // is recreated, so it never lies about remaining time.
                Rectangle {
                    visible: History.lifetimeBar(Config.look === "liquid", card.modelData.timeout)
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 3
                    color: Qt.alpha(Tokens.color("notification", "muted"), 0.35)

                    Rectangle {
                        property real drainFrac: 1

                        anchors.left: parent.left
                        height: parent.height
                        width: parent.width * drainFrac
                        color: card.accentColor

                        NumberAnimation on drainFrac {
                            from: 1
                            to: 0
                            duration: Math.max(1, card.modelData.timeout)
                            running: card.modelData.timeout > 0
                        }
                    }
                }

                // Timer (timeout): the notification's own expiry (the timeout its sender set)
                Timer {
                    interval: Math.max(1, card.modelData.timeout)
                    running: card.modelData.timeout > 0
                    onTriggered: Notifs.expire(card.modelData.key)
                }
            }
        }

        HudLabel {
            visible: root.queued > 0
            Layout.alignment: Qt.AlignRight
            text: "+" + root.queued + " QUEUED"
            font.pixelSize: Metrics.micro
            color: Tokens.color("notification", "muted")
        }
    }
}
