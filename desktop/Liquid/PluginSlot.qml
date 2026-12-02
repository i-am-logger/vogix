// Where a plugin sits in the Liquid frame (VDL2 stub): one of a closed set
// of places. A later row loads its plugin; nothing is loaded here.
import QtQuick
import Quickshell
import qs.AppKind

Item {
    id: slot

    enum Section {
        TopEnd,
        RightFoot,
        LeftFoot,
        DeckEnd
    }

    required property int section

    // The edge this slot is the bar form's place on (FV17): while an app is
    // docked in that bar, the slot stays empty.
    readonly property string edge: section === PluginSlot.DeckEnd ? "bottom"
        : section === PluginSlot.LeftFoot ? "left"
        : section === PluginSlot.RightFoot ? "right" : ""
    readonly property string screenName: (QsWindow.window as PanelWindow)?.screen?.name ?? ""

    visible: slot.edge === "" || !PlaceWriter.barHeldOn(slot.screenName, slot.edge)
}
