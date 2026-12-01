// One tile of the control panel (06-control.md §Tiles): filled when on, an
// outline when off, its state in words below the label. A tile whose
// hardware the host lacks is not present: not drawn, not bound to a key.
import QtQuick

QtObject {
    required property string name
    required property string label
    property bool on
    property string detail
    property bool present: true
}
