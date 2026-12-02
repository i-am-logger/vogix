// A fixture app that leaves views out (FV8, FV10): it offers the window view
// alone, so the gate can see a docked, bar or pop-up place refused.
import QtQuick
import qs.Vogix
import "../../AppKind"

AppView {
    window: Component {
        Text {
            text: "demo-window"
            textFormat: Text.PlainText
            font.pixelSize: Metrics.body
            color: Tokens.color("popup", "foreground")
        }
    }
}
