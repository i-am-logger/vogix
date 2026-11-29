// The control panel's eight tiles in the spec's fixed order (muscle memory:
// connectivity, quiet, light, then power and look). `order` is built from
// the named tiles, never authored as a second list; tst_control checks that
// each named tile is in it exactly once.
import QtQuick

QtObject {
    readonly property ControlTile wifi: ControlTile { name: "wifi"; label: "Wi-Fi" }
    readonly property ControlTile bluetooth: ControlTile { name: "bluetooth"; label: "Bluetooth" }
    readonly property ControlTile quiet: ControlTile { name: "quiet"; label: "Quiet" }
    readonly property ControlTile night: ControlTile { name: "night"; label: "Night" }
    readonly property ControlTile awake: ControlTile { name: "awake"; label: "Awake" }
    readonly property ControlTile power: ControlTile { name: "power"; label: "Power"; glyph: "◑" }
    readonly property ControlTile theme: ControlTile { name: "theme"; label: "Theme"; glyph: "◐" }
    readonly property ControlTile display: ControlTile { name: "display"; label: "Display"; glyph: "▣" }
    readonly property list<ControlTile> order: [wifi, bluetooth, quiet, night, awake, power, theme, display]
}
