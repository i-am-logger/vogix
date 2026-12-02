// The accounts app (ACC1): one reading per account, its week's percent used,
// in the side dock. It reads only Services/Accounts.qml.
import QtQuick
import qs.Vogix
import qs.Services
import "../../AppKind"

AppView {
    id: root

    side: Component {
        Rectangle {
            color: Tokens.color("popup", "background")

            Column {
                anchors.fill: parent
                anchors.margins: Metrics.body

                Repeater {
                    model: Accounts.rows

                    Text {
                        required property string account
                        required property real used
                        objectName: "accounts-row-" + account
                        text: account + "  " + Math.round(used) + " %"
                        textFormat: Text.PlainText
                        font.pixelSize: Metrics.body
                        color: Tokens.color("popup", "foreground")
                    }
                }
            }
        }
    }
}
