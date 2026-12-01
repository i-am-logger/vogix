// The top bar of the Liquid frame (VDL6). Left: the launcher, the workspace
// dots and the focused window's title. Centre: the clock, the date and the
// weather. Right: the round controls, volume, network, the plugin slot, the
// bell and the menu. It draws what Services and Hyprland already hold;
// nothing here measures. The frame places it and gives it its size.
import QtQuick
import "top"

Item {
    id: root

    readonly property int inset: FrameGeometry.padding * 2

    Sky {
        id: sky
        anchors.centerIn: parent
    }

    Places {
        anchors.left: parent.left
        anchors.leftMargin: root.inset
        anchors.verticalCenter: parent.verticalCenter
        maxWidth: sky.x - 2 * root.inset
    }

    Controls {
        anchors.right: parent.right
        anchors.rightMargin: root.inset
        anchors.verticalCenter: parent.verticalCenter
    }
}
