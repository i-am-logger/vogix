// The desktop.json reader (per-user shell configuration, Nix-generated).
// watchChanges is OFF: home-manager swaps the store symlink with ln -sfn,
// invisible to the watcher — the unit's X-Reload-Triggers + ExecReload
// deliver config changes as the same IPC reload the theme uses.
// The document is read through a typed JsonAdapter (QG2b): each fixed record
// is a named type (FontSettings, MeterSettings, …), so qmllint checks every
// read. Keys whose names vary (bars, custom, surfaces), the plugin list and
// idle (each timeout is null when off)
// stay `var` here, at the adapter edge, until QG2c.
pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "lib/scale.js" as Scale

Singleton {
    id: root

    // The document, one typed property per key; FileView fills it on load.
    JsonAdapter {
        id: document

        property BackgroundSettings background: BackgroundSettings {}
        property Bars bars: Bars {}
        // The installed apps (FV5): AppEntry records, Nix-generated.
        property list<JsonObject> apps
        property Component appsType: AppEntry {}
        property list<JsonObject> custom
        property Component customType: CustomDefinition {}
        property FontSettings font: FontSettings {}
        property var idle: ({})
        property LauncherSettings launcher: LauncherSettings {}
        property LockSettings lock: LockSettings {}
        property MeterSettings meters: MeterSettings {}
        property NightlightSettings nightlight: NightlightSettings {}
        property SensorsSettings sensors: SensorsSettings {}
        property NotificationSettings notifications: NotificationSettings {}
        property OsdSettings osd: OsdSettings {}
        property var plugins: []
        property ToggleSettings polkit: ToggleSettings {}
        property ToggleSettings power: ToggleSettings {}
        property var surfaces: ({})
        property WeatherSettings weather: WeatherSettings {}
        property ChromeSettings chrome: ChromeSettings {}
        // The look (VDL5): "classic" or "liquid", programs.vogix.appearance.look.
        property string look: "classic"

        // Last on purpose: JsonAdapter fills properties in declaration order,
        // so `supported` turns true only once every other key has its value
        // (otherwise the bars resolve against an empty plugin list).
        property int schema: 0
    }

    // The desktop.json schema this shell reads. A document of any other
    // schema was written by a different vogix than the one running: it is
    // refused LOUDLY and its bars stay off until a rebuild regenerates it.
    readonly property int schema: 5
    readonly property bool supported: document.schema === schema

    // The bars as desktop.json holds them, a typed record per edge (QG2c), and
    // the edges in the document's order.
    readonly property Bars bars: document.bars
    // The window chrome Hyprland draws, for the Liquid frame (VDL2).
    readonly property ChromeSettings chrome: document.chrome
    // classic or liquid (VDL5's key), read by the look switch in shell.qml.
    readonly property string look: document.look
    readonly property list<string> barEdges: ["bottom", "left", "right", "top"]

    // An edge's record, or null before the document is supported.
    function bar(edge: string): BarConfig {
        return root.supported ? root.bars[edge] ?? null : null;
    }

    // An edge's thickness at the document's own font size, read in this same
    // call, so a bar is never sized from a fallback type root (V7).
    function barSize(edge: string): int {
        const conf = root.bar(edge);
        return conf ? Scale.barThickness(conf.sizing, conf.size, document.font.size || 16, document.font.reference) : 0;
    }
    readonly property string fontFamily: document.font.family || "monospace"
    readonly property string numbersFamily: document.font.numbersFamily || fontFamily
    readonly property int fontSize: document.font.size || 16

    readonly property BackgroundSettings background: document.background
    readonly property alias custom: document.custom

    // The custom cell with this name, or null (an unknown custom cell).
    function customDefinition(name: string): CustomDefinition {
        return (document.custom.find(cell => cell.name === name) as CustomDefinition) ?? null;
    }
    readonly property FontSettings font: document.font
    readonly property alias idle: document.idle
    readonly property LauncherSettings launcher: document.launcher
    readonly property LockSettings lock: document.lock
    readonly property MeterSettings meters: document.meters
    readonly property NightlightSettings nightlight: document.nightlight
    readonly property SensorsSettings sensors: document.sensors
    readonly property NotificationSettings notifications: document.notifications
    readonly property OsdSettings osd: document.osd
    readonly property alias plugins: document.plugins
    readonly property alias apps: document.apps
    readonly property ToggleSettings polkit: document.polkit
    readonly property ToggleSettings power: document.power
    readonly property alias surfaces: document.surfaces
    readonly property WeatherSettings weather: document.weather

    function reload(): void {
        view.reload();
    }

    FileView {
        id: view
        path: Paths.stateRoot + "/desktop.json"
        watchChanges: false
        adapter: document
        onLoaded: {
            if (document.schema !== root.schema)
                console.warn("vogix: desktop.json schema " + document.schema
                    + " is not supported (this shell reads schema " + root.schema
                    + "); rebuild to regenerate it");
        }
        onLoadFailed: console.warn("vogix: cannot read", path)
    }
}
