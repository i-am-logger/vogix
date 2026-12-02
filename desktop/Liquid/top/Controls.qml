// The top bar's right (VDL6, TBC1): the round controls (day/night, which
// steps the variant, and the theme, which opens the control panel), then volume, network, the plugin slot, the
// bell and the menu. Each mark reflects a reading Services and Quickshell
// already hold: volume its sink's mute, network whether a device is
// connected (no mark while the network backend isn't attached, so an
// unknown state never reads as disconnected), the bell the quiet setting.
import QtQuick
import Quickshell
import Quickshell.Networking
import qs.Liquid
import qs.Services
import qs.Vogix
import "lib/top.js" as Top

Row {
    id: root

    readonly property color mark: Tokens.color("bar", "foreground")
    readonly property color dim: Tokens.color("bar", "muted")
    readonly property bool connected: Networking.devices.values.some(d => d.connected)

    spacing: Metrics.px(10)

    TypeSizeControl {
        anchors.verticalCenter: parent.verticalCenter
    }

    ControlButton {
        anchors.verticalCenter: parent.verticalCenter
        round: true
        mark: Top.polarityMark(Theme.polarity)
        foreground: root.mark
        onActivated: Quickshell.execDetached(["vogix", "theme", "set", "-v", Top.polarityStep(Theme.polarity)])
    }

    ControlButton {
        anchors.verticalCenter: parent.verticalCenter
        round: true
        mark: "contrast"
        foreground: root.mark
        onActivated: Panels.toggle(Top.themePanel)
    }

    ControlButton {
        anchors.verticalCenter: parent.verticalCenter
        mark: Top.volumeMark(Audio.sink?.audio?.muted ?? false)
        foreground: root.mark
        onActivated: Panels.toggle("audio")
    }

    ControlButton {
        anchors.verticalCenter: parent.verticalCenter
        visible: NetworkBackend.attached
        mark: "wifi"
        foreground: root.connected ? root.mark : root.dim
        onActivated: Panels.toggle("network")
    }

    PluginSlot {
        anchors.verticalCenter: parent.verticalCenter
        section: PluginSlot.TopEnd
        height: FrameGeometry.barInnerHeight
    }

    // The bell opens the notification history; dim while quiet.
    ControlButton {
        anchors.verticalCenter: parent.verticalCenter
        onActivated: Panels.toggle(Top.bellPanel)
        mark: "bell"
        foreground: Notifs.dnd ? root.dim : root.mark
    }

    ControlButton {
        anchors.verticalCenter: parent.verticalCenter
        mark: "menu"
        foreground: root.mark
        onActivated: Panels.toggle("control")
    }
}
