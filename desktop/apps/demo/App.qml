// The app host's fixture app (FV6, FV10): each of the four views names
// itself, so the tests and the gate see which view the host shows. Loaded by
// the root's app.qml; installed only where a configuration lists "demo".
import QtQuick
import qs.Vogix
import "../../AppKind"

AppView {
    id: root

    readonly property Component named: Component {
        Rectangle {
            color: Tokens.color("popup", "background")

            Text {
                anchors.centerIn: parent
                text: "demo"
                textFormat: Text.PlainText
                font.pixelSize: Metrics.body
                color: Tokens.color("popup", "foreground")
            }
        }
    }

    window: root.named
    side: root.named
    bar: root.named
    popup: root.named
}
