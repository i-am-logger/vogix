// A widget name desktop.json carries but its section cannot render: not a
// plugin or variant name, on a bar of the orientation its manifest keeps it
// off, or an undefined custom cell. Loud, because the config is Nix-generated
// and seeing this is a generator bug; Section logs the reason beside it.
// Drawn in the theme's danger role and hatched: no real alarm in vogix is
// hatched, so it reads as a generator bug in every theme, day or night,
// whatever hue danger has (SH1, designer-myoslabs).
import QtQuick
import QtQuick.Window
import qs.Bar.widgets
import qs.Vogix

Rectangle {
    id: root

    property string widgetName: "widget"
    readonly property color danger: Theme.semantic.danger

    implicitWidth: label.implicitWidth + Metrics.unit * 4
    implicitHeight: label.implicitHeight + Metrics.unit * 2
    color: Qt.alpha(root.danger, 0.25)
    border.color: root.danger
    border.width: Metrics.unit / 2

    onDangerChanged: hatch.requestPaint()

    // 45° hatch lines in solid danger, one device pixel wide.
    Canvas {
        id: hatch

        anchors.fill: parent
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.strokeStyle = root.danger;
            ctx.lineWidth = Metrics.hairline(root.Window.window?.devicePixelRatio ?? 1);
            const step = Metrics.unit * 2;
            for (let x = -height; x < width; x += step) {
                ctx.beginPath();
                ctx.moveTo(x, height);
                ctx.lineTo(x + height, 0);
                ctx.stroke();
            }
        }
    }

    BarText {
        id: label

        anchors.centerIn: parent
        text: "?" + root.widgetName
        color: Theme.semantic.foreground_bright
    }
}
