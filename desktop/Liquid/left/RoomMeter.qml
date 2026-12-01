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

    spacing: Metrics.unit

    Text {
        text: root.label
        textFormat: Text.PlainText
        font.pixelSize: Metrics.micro
        color: Tokens.color("meter", "label")
        anchors.horizontalCenter: parent.horizontalCenter
    }

    Row {
        spacing: Metrics.unit
        anchors.horizontalCenter: parent.horizontalCenter

        Repeater {
            model: root.levels.length

            RailMeter {
                id: meter

                required property int index

                value: root.levels[meter.index]
                peak: root.peaks[meter.index]
            }
        }
    }

    NumericText {
        text: Rail.readout(root.db, root.floorDb)
        widestText: Rail.widest(root.floorDb)
        font.pixelSize: Metrics.micro
        color: Tokens.color("meter", "label")
        anchors.horizontalCenter: parent.horizontalCenter
    }
}
