// The on-screen display (VDL11): a pill centred above the bottom edge that
// appears on a volume or brightness change and goes, driven entirely by
// qs.Services.Osd state: the kind's glyph, the level's track and its number,
// or a message alone.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Services
import qs.Vogix
import "pill.js" as Pill

PanelWindow {
    id: root

    screen: {
        const name = Hyprland.focusedMonitor?.name ?? "";
        return Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0] ?? null;
    }

    visible: Osd.visible
    anchors.bottom: true
    // exclusionMode Ignore: measured from the raw screen edge, so the
    // bottom bar's live thickness is added by hand.
    margins.bottom: BarState.thickness("bottom") + 64
    implicitWidth: Metrics.fit(Metrics.px(340), root.screen?.width ?? 0, 0.9)
    implicitHeight: Metrics.px(56)
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore

    readonly property color bright: Tokens.level("foreground", Theme.levels.steps)
    readonly property color resting: Tokens.level("foreground", 0)

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Tokens.color("osd", "background")
        border.width: 1
        border.color: Qt.alpha(root.resting, 0.16)

        Row {
            anchors.centerIn: parent
            width: parent.width - parent.height
            spacing: Metrics.px(14)
            visible: Osd.message === ""

            Text {
                id: glyph

                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ""
                text: Pill.glyph(Osd.kind, Osd.muted) || Osd.kind
                textFormat: Text.PlainText
                color: Osd.muted ? root.resting : root.bright
                font.family: Config.fontFamily
                font.pixelSize: Metrics.subtitle
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: Pill.gauged(Osd.value)
                width: parent.width - glyph.width - number.width - 2 * parent.spacing
                height: Metrics.px(6)
                radius: height / 2
                color: Qt.alpha(root.resting, 0.16)

                Rectangle {
                    width: parent.width * Pill.fill(Osd.value)
                    height: parent.height
                    radius: height / 2
                    color: Osd.muted ? root.resting : root.bright
                }
            }

            Text {
                id: number

                anchors.verticalCenter: parent.verticalCenter
                text: Osd.muted ? "muted" : Pill.percent(Osd.value)
                textFormat: Text.PlainText
                color: root.resting
                font.family: Config.fontFamily
                font.pixelSize: Metrics.body
            }
        }

        Text {
            anchors.centerIn: parent
            width: parent.width - parent.height
            visible: Osd.message !== ""
            horizontalAlignment: Text.AlignHCenter
            text: Osd.message
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.bright
            font.family: Config.fontFamily
            font.pixelSize: Metrics.body
        }
    }
}
