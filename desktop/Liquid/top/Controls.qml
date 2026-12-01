// The top bar's right (VDL6): the round controls (night and day, the theme
// commands the bar already ran), then volume, network, the plugin slot, the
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

    ControlButton {
        anchors.verticalCenter: parent.verticalCenter
        round: true
        mark: "moon"
        foreground: root.mark
        onActivated: Quickshell.execDetached(["vogix", "theme", "set", "-v", "darker"])
    }

    ControlButton {
        anchors.verticalCenter: parent.verticalCenter
        round: true
        mark: "sun"
        foreground: root.mark
        onActivated: Quickshell.execDetached(["vogix", "theme", "set", "-v", "lighter"])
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

    // The notification history opens from here once its pop-up exists; until
    // then the bell is a mark only.
    ControlButton {
        anchors.verticalCenter: parent.verticalCenter
        interactive: false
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
