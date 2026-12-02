// Primary network state: ethernet/wifi icon, muted when disconnected, a
// warning-colored network-off glyph when the shell has no NetworkManager
// backend (so an unknown state never reads as "disconnected"); click
// opens the network panel.
import QtQuick
import qs.Bar.widgets
import qs.Services
import qs.Vogix

BarText {
    id: root

    text: {
        if (!NetworkBackend.attached)
            return "󰲛";
        if (NetworkBackend.wifiConnected)
            return "󰤨";
        return NetworkBackend.wiredConnected ? "󰈀" : "󰤮";
    }
    color: !NetworkBackend.attached ? Tokens.color("meter", "mid")
        : NetworkBackend.wifiConnected || NetworkBackend.wiredConnected ? Tokens.color("bar", "foreground")
        : Tokens.color("bar", "muted")

    MouseArea {
        anchors.fill: parent
        onClicked: root.axis?.togglePanel("network", root) ?? Panels.toggle("network")
    }
}
