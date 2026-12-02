pragma ComponentBehavior: Bound
// The type-size control (TSZ2): "Aa" over a row of five dots, the current
// step's dot bright. A click steps up and wraps; a scroll steps either way
// and stops at the ends. Both run `vogix desktop type-size <step>`; the step
// comes back through Type's watch of the type-step file, never from here.
import QtQuick
import Quickshell
import qs.Liquid
import qs.Vogix
import "lib/top.js" as Top

Item {
    id: root

    readonly property color bright: Theme.semantic.foreground_bright ?? Tokens.color("bar", "foreground")

    function set(step: int): void {
        Quickshell.execDetached(["vogix", "desktop", "type-size", String(step)]);
    }

    implicitWidth: FrameGeometry.barInnerHeight
    implicitHeight: FrameGeometry.barInnerHeight

    Text {
        id: mark
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: dots.top
        anchors.bottomMargin: Metrics.px(4)
        text: "Aa"
        color: root.bright
        font.family: Type.resolvedFamily
        font.pixelSize: Math.round(root.height * 0.6)
        font.weight: Font.DemiBold
    }

    Row {
        id: dots
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        spacing: Metrics.px(3)

        Repeater {
            model: Type.steps

            Rectangle {
                id: dot

                required property int modelData

                width: Metrics.px(3)
                height: Metrics.px(3)
                radius: width / 2
                color: dot.modelData === Type.step ? root.bright : Tokens.level("foreground", -4)
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.set(Top.nextTypeStep(Type.step))
        onWheel: wheel => {
            if (wheel.angleDelta.y !== 0)
                root.set(Top.scrolledTypeStep(Type.step, wheel.angleDelta.y > 0 ? 1 : -1));
        }
    }
}
