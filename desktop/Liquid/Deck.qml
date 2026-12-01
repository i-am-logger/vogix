// The deck of the Liquid frame (VDL11): the power button in the frame's
// bottom-left corner on the left rail's axis, then the playing track, the
// live scope unboxed in the centre, and a plugin's place at the right end.
// The volume pill is the Osd's, above the deck.
import QtQuick
import qs.Services
import "deck"
import "deck/deck.js" as DeckLogic

Item {
    id: root

    // The power button belongs to the frame's corner, outside the deck's box.
    PowerButton {
        id: power

        x: DeckLogic.powerX(FrameGeometry.left, width)
        anchors.verticalCenter: parent.verticalCenter
        size: FrameGeometry.deckInnerHeight
    }

    Track {
        anchors.left: parent.left
        anchors.leftMargin: FrameGeometry.padding
        anchors.right: scope.left
        anchors.rightMargin: FrameGeometry.padding
        anchors.verticalCenter: parent.verticalCenter
        title: DeckLogic.track(Media.playingPlayer)?.title ?? ""
        artist: DeckLogic.track(Media.playingPlayer)?.artist ?? ""
    }

    Scope {
        id: scope

        anchors.centerIn: parent
        height: FrameGeometry.deckInnerHeight
        width: height * scope.aspect
    }

    PluginSlot {
        section: PluginSlot.DeckEnd
        anchors.left: scope.right
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: FrameGeometry.padding
    }
}
