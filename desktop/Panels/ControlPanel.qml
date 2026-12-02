pragma ComponentBehavior: Bound
// The control centre (06-control.md): every switch at once, as tiles in the
// spec's fixed order, filled when on and an outline when off, each with its
// state in words. 1-8 toggle by order, the arrows move the focus ring, Space
// toggles the focused tile, Escape closes (PanelPopup). The header names the
// world and day or night. Hardware the host lacks draws no tile.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Networking
import qs.Panels
import qs.Services
import qs.Vogix
import "lib/control.js" as ControlLib

ColumnLayout {
    id: root

    spacing: Metrics.u
    focus: true
    Component.onCompleted: root.forceActiveFocus()

    property int focused: 0
    // Set by the first key press: the focus outline shows only after it.
    property bool keyboardUsed: false
    // 06-control.md, Tiles: 18 u by 9 u, rounded at Metrics.radiusControl.
    readonly property real tileWidth: 26 * Metrics.u
    readonly property real tileHeight: 12 * Metrics.u
    // Wide enough for a full row of equal tiles (LFX13).
    implicitWidth: ControlLib.gridWidth(root.tileWidth, Metrics.u)
    readonly property list<ControlTile> drawn: ControlLib.drawn(tiles.order)

    ControlTileSet {
        id: tiles

        wifi.present: Networking.devices.values.some(d => d.type === DeviceType.Wifi)
        wifi.on: Networking.wifiEnabled ?? false
        wifi.detail: wifi.on ? "on" : "off"
        bluetooth.present: Bluetooth.defaultAdapter !== null
        bluetooth.on: Bluetooth.defaultAdapter?.enabled ?? false
        bluetooth.detail: {
            const linked = Bluetooth.devices.values.filter(d => d.connected).length;
            return !bluetooth.on ? "off" : linked > 0 ? linked + " linked" : "on";
        }
        quiet.on: Notifs.dnd
        quiet.detail: quiet.on ? "on" : "off"
        night.on: Nightlight.on
        night.detail: night.on ? "on" : "off"
        awake.on: StayAwake.on
        awake.detail: awake.on ? "on" : "off"
        // Not balanced is the tile on (architect, CC1a); it names the profile.
        power.present: PowerProfile.profilesAvailable
        power.on: PowerProfile.profile !== "balanced"
        power.detail: PowerProfile.profile
        theme.on: Theme.polarity === "dark"
        theme.detail: Theme.polarity === "dark" ? "night" : "day"
        display.detail: "displays"
    }

    // A click or Space: each tile's own switch.
    function toggle(tile: ControlTile): void {
        switch (tile) {
        case tiles.wifi:
            Networking.wifiEnabled = !Networking.wifiEnabled;
            break;
        case tiles.bluetooth:
            Bluetooth.defaultAdapter.enabled = !Bluetooth.defaultAdapter.enabled;
            break;
        case tiles.quiet:
            Notifs.setDnd(!Notifs.dnd);
            break;
        case tiles.night:
            Nightlight.toggle();
            break;
        case tiles.awake:
            StayAwake.toggle();
            break;
        case tiles.power:
            PowerProfile.set(ControlLib.nextProfile(PowerProfile.profiles, PowerProfile.profile));
            break;
        case tiles.theme:
            // Day or night: step the world's variant toward the other polarity.
            Quickshell.execDetached(["vogix", "theme", "set", "-v", Theme.polarity === "dark" ? "lighter" : "darker"]);
            break;
        case tiles.display:
            // Its inline detail is CC1b; until then the monitor panel.
            Panels.show("monitor");
            break;
        }
    }

    Keys.onPressed: event => {
        root.keyboardUsed = true;
        const n = event.key - Qt.Key_0;
        const byNumber = event.key >= Qt.Key_1 && event.key <= Qt.Key_8 ? ControlLib.tileForKey(tiles.order, n) : null;
        const step = event.key === Qt.Key_Left ? ControlLib.Step.Left : event.key === Qt.Key_Right ? ControlLib.Step.Right
            : event.key === Qt.Key_Up ? ControlLib.Step.Up : event.key === Qt.Key_Down ? ControlLib.Step.Down : 0;
        if (byNumber !== null) {
            root.toggle(byNumber);
            event.accepted = true;
        } else if (step !== 0) {
            root.focused = ControlLib.moved(root.drawn.length, root.focused, step);
            event.accepted = true;
        } else if (event.key === Qt.Key_Space && root.drawn.length > 0) {
            root.toggle(root.drawn[root.focused]);
            event.accepted = true;
        }
    }

    RowLayout {
        Layout.fillWidth: true

        PanelLabel {
            text: ControlLib.title(Config.look === "liquid")
            font.pixelSize: Config.look === "liquid" ? Type.px(Type.label, Metrics.body) : Metrics.body
            font.weight: Config.look === "liquid" ? Type.label.weight : Font.Bold
            color: Tokens.color("popup", ControlLib.titleRole(Config.look === "liquid"))
        }

        Item {
            Layout.fillWidth: true
        }

        PanelLabel {
            text: Theme.name + " · " + (Theme.polarity === "dark" ? "night" : "day")
            color: Tokens.color("popup", "muted")
        }
    }

    GridLayout {
        columns: ControlLib.Columns
        columnSpacing: Metrics.u
        rowSpacing: Metrics.u

        Repeater {
            model: root.drawn

            Rectangle {
                id: cell

                required property ControlTile modelData
                required property int index

                Layout.preferredWidth: root.tileWidth
                Layout.preferredHeight: root.tileHeight
                radius: Metrics.radiusControl
                // Shape first: filled when on, an outline when off.
                readonly property bool liquid: Config.look === "liquid"
                readonly property color bright: Tokens.level("foreground", Theme.levels.steps)

                // Under look liquid an "on" tile is greys only (LFX24): a light
                // foreground tint, a bright one-pixel rim and bright words. The
                // classic look keeps its accent fill.
                color: cell.liquid
                    ? Qt.alpha(Tokens.level("foreground", 0), ControlLib.tileTint(cell.modelData.on))
                    : cell.modelData.on ? Tokens.color("popup", "accent") : "transparent"
                border.width: cell.liquid ? 1 : Math.max(1, Metrics.u / 4)
                border.color: cell.liquid ? Qt.alpha(cell.bright, ControlLib.rimAlpha(cell.modelData.on))
                    : root.focused === cell.index ? Tokens.color("popup", "foreground") : Tokens.color("popup", "muted")

                // Under look liquid, keyboard focus is its own bright outline.
                Rectangle {
                    visible: cell.liquid && ControlLib.focusShown(root.keyboardUsed, root.focused === cell.index)
                    anchors.fill: parent
                    readonly property real outline: Math.max(1, Metrics.u / 4)
                    anchors.margins: -2 * outline
                    radius: Metrics.radiusControl
                    color: "transparent"
                    border.width: outline
                    border.color: cell.bright
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Metrics.u
                    spacing: 0

                    PanelLabel {
                        text: ControlLib.tileTitle(cell.liquid, cell.modelData.name, cell.modelData.label, cell.modelData.detail)
                        Layout.fillWidth: true
                        color: cell.liquid && cell.modelData.on ? cell.bright : Tokens.color("popup", "foreground")
                    }

                    PanelLabel {
                        text: ControlLib.tileState(cell.liquid, cell.modelData.name, cell.modelData.label, cell.modelData.detail)
                        Layout.fillWidth: true
                        font.pixelSize: Type.px(Type.caption, Metrics.body)
                        color: cell.liquid && cell.modelData.on ? cell.bright : Tokens.color("popup", "muted")
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        root.focused = cell.index;
                        root.toggle(cell.modelData);
                    }
                }
            }
        }
    }

    // OUT, MIC and LIGHT (the Liquid still): the default sink's and
    // source's volume and the backlight, each drawn at the level it has and
    // set by a drag. A level of -1 (no device) draws no row.
    component LevelSlider: RowLayout {
        id: slider

        required property string label
        required property real level
        signal moved(real level)

        visible: slider.level >= 0
        Layout.fillWidth: true
        spacing: Metrics.u

        PanelLabel {
            text: slider.label
            color: Tokens.color("popup", "muted")
            Layout.preferredWidth: Metrics.u * 12
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: Metrics.u * 3

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: Metrics.u
                radius: height / 2
                color: Tokens.color("popup", "muted")
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width * Math.max(0, Math.min(1, slider.level))
                height: Metrics.u
                radius: height / 2
                color: Tokens.color("popup", "foreground")
            }

            MouseArea {
                anchors.fill: parent
                onPressed: mouse => slider.moved(Math.max(0, Math.min(1, mouse.x / width)))
                onPositionChanged: mouse => slider.moved(Math.max(0, Math.min(1, mouse.x / width)))
            }
        }

        PanelLabel {
            text: Type.numeral(slider.level * 100, 0) + " %"
            color: Tokens.color("popup", "muted")
        }
    }

    LevelSlider {
        label: "OUT"
        level: Audio.sink?.audio?.volume ?? -1
        onMoved: level => {
            if (Audio.sink?.audio)
                Audio.sink.audio.volume = level;
        }
    }

    LevelSlider {
        label: "MIC"
        level: Audio.source?.audio?.volume ?? -1
        onMoved: level => {
            if (Audio.source?.audio)
                Audio.source.audio.volume = level;
        }
    }

    LevelSlider {
        label: "LIGHT"
        level: Brightness.level
        onMoved: level => Brightness.set(level)
    }
}
