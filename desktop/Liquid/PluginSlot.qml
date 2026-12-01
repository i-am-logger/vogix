// Where a plugin sits in the Liquid frame (VDL2 stub): one of a closed set
// of places. A later row loads its plugin; nothing is loaded here.
import QtQuick

Item {
    enum Section {
        TopEnd,
        RightFoot,
        LeftFoot,
        DeckEnd
    }

    required property int section
}
