// One bar in desktop.json (QG2c, decisions/0241): bars.<edge>. `sizing` is
// "fixed", the user's px used exactly, or "tuned", the shipped px following
// the type root; `size` is always real px.
import Quickshell.Io

JsonObject {
    property bool enable
    property string sizing
    property int size
    property BarLayout layout: BarLayout {}
}
