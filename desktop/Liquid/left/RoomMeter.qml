pragma ComponentBehavior: Bound
// One of the left rail's meters (the room): a plain label, the meter's
// columns side by side (one for MIC, two for the stereo OUT) with their
// peak markers, and the level in dB beneath, all centred on the rail.
import QtQuick
import qs.Bar.widgets
import qs.Components
import qs.Vogix
import "lib/rail.js" as Rail

Column {
    id: root

    required property string label
    // Each column's level and held peak, 0..1 in the meter's dB window.
    required property list<real> levels
    required property list<real> peaks
    // The level beneath, in dB: NaN while the monitor isn't capturing.
    required property real db
    required property real floorDb
    // The rail cell's width (FrameGeometry.railInnerWidth): every size follows it.
    required property real cell

    readonly property int barWidth: Rail.sizes(cell).bar
    readonly property int pairGap: Rail.sizes(cell).pairGap
    readonly property int numberSize: Rail.sizes(cell).number
    readonly property int unitSize: Rail.sizes(cell).unit
    readonly property int labelSize: Rail.sizes(cell).label

    spacing: Metrics.unit

    Text {
        text: root.label
        textFormat: Text.PlainText
        font.pixelSize: root.labelSize
        color: Tokens.color("meter", "label")
        anchors.horizontalCenter: parent.horizontalCenter
    }

    Row {
        spacing: root.pairGap
        anchors.horizontalCenter: parent.horizontalCenter

        Repeater {
            model: root.levels.length

            RailMeter {
                id: meter

                required property int index

                width: root.barWidth
                value: root.levels[meter.index]
                peak: root.peaks[meter.index]
            }
        }
    }

    Row {
        spacing: Metrics.unit / 2
        anchors.horizontalCenter: parent.horizontalCenter

        NumericText {
            id: number

            text: Rail.number(root.db, root.floorDb)
            widestText: Rail.number(root.floorDb, root.floorDb)
            font.pixelSize: root.numberSize
            font.weight: Font.DemiBold
            color: Tokens.color("bar", "foreground")
        }

        Text {
            anchors.baseline: number.baseline
            text: Rail.Unit
            textFormat: Text.PlainText
            font.pixelSize: root.unitSize
            color: Tokens.color("meter", "label")
        }
    }
}
