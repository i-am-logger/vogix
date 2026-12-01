// The deck's playing track (VDL11): the title over the artist, as plain
// text. Empty when nothing plays.
import QtQuick
import qs.Vogix

Column {
    id: root

    // From deck.js's track(); both empty when nothing plays.
    required property string title
    required property string artist
    // The artist sits a few levels toward the background (DS §4).
    readonly property int artistLevel: -3

    visible: root.title !== ""
    spacing: 0

    Text {
        width: root.width
        text: root.title
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Tokens.level("foreground", Theme.levels.steps)
        font.family: Config.fontFamily
        font.pixelSize: Metrics.body
        font.weight: Font.DemiBold
    }

    Text {
        width: root.width
        visible: text !== ""
        text: root.artist
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Tokens.level("foreground", root.artistLevel)
        font.family: Config.fontFamily
        font.pixelSize: Metrics.caption
    }
}
