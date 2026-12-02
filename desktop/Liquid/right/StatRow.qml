pragma ComponentBehavior: Bound
// One of the right rail's rows (the machine): a plain label, one large value
// with a small unit (two pairs for uptime), the temperature beneath where
// the host has one, then a bar or a small history where the row has one.
// No boxed header; an empty value, temperature or history draws nothing.
import QtQuick
import qs.Components
import qs.Vogix

Column {
    id: root

    required property string label
    required property list<string> values
    required property list<string> units
    property string temperature: ""
    property list<real> history: []
    // A 0..1 fill drawn as a bar under the value; NaN draws no bar.
    property real fill: NaN

    spacing: Metrics.unit / 2

    Text {
        text: root.label
        textFormat: Text.PlainText
        font.pixelSize: Metrics.micro
        color: Tokens.color("meter", "label")
    }

    Row {
        spacing: Metrics.unit / 2

        Repeater {
            model: root.values.length

            Row {
                id: pair

                required property int index

                spacing: Metrics.unit / 4

                Text {
                    text: root.values[pair.index]
                    textFormat: Text.PlainText
                    font.pixelSize: Metrics.title
                    font.family: Config.numbersFamily
                    color: Tokens.color("bar", "foreground")
                }

                Text {
                    text: root.units[pair.index]
                    textFormat: Text.PlainText
                    font.pixelSize: Metrics.micro
                    color: Tokens.color("meter", "label")
                }
            }
        }
    }

    Text {
        visible: root.temperature !== ""
        text: root.temperature
        textFormat: Text.PlainText
        font.family: Config.numbersFamily
        font.pixelSize: Metrics.micro
        color: Tokens.color("meter", "label")
    }

    Rectangle {
        visible: !Number.isNaN(root.fill)
        width: root.width
        height: Metrics.unit / 2
        color: Tokens.color("meter", "unlit")

        Rectangle {
            width: parent.width * (Number.isNaN(root.fill) ? 0 : root.fill)
            height: parent.height
            color: Tokens.color("bar", "foreground")
        }
    }

    Sparkline {
        visible: root.history.length > 0
        width: root.width
        height: 2 * Metrics.unit
        values: root.history
        lineColor: Tokens.color("bar", "foreground")
        secondaryColor: Tokens.color("bar", "foreground")
    }
}
