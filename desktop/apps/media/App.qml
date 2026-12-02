// The media app (MED1), thin: its bar form shows the active player's title,
// or its empty state with no player. Media state comes from qs.Services only.
import QtQuick
import qs.Vogix
import qs.Services
import "../../AppKind"

AppView {
    id: root

    bar: Component {
        Rectangle {
            color: Tokens.color("popup", "background")

            Text {
                readonly property bool empty: Media.title === ""

                anchors.centerIn: parent
                text: empty ? "Nothing playing" : Media.title
                textFormat: Text.PlainText
                elide: Text.ElideRight
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Metrics.body
                color: Tokens.color("popup", "foreground")
            }
        }
    }
}
