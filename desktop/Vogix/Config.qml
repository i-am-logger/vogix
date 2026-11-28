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
        property var bars: ({})
        property var custom: ({})
        property DecorationSettings decorations: DecorationSettings {}
        property FontSettings font: FontSettings {}
        property var idle: ({})
        property LauncherSettings launcher: LauncherSettings {}
        property LockSettings lock: LockSettings {}
        property MeterSettings meters: MeterSettings {}
        property NightlightSettings nightlight: NightlightSettings {}
        property NotificationSettings notifications: NotificationSettings {}
        property OsdSettings osd: OsdSettings {}
        property var plugins: []
        property ToggleSettings polkit: ToggleSettings {}
        property ToggleSettings power: ToggleSettings {}
        property var surfaces: ({})
        property WeatherSettings weather: WeatherSettings {}

        // Last on purpose: JsonAdapter fills properties in declaration order,
        // so `supported` turns true only once every other key has its value
        // (otherwise the bars resolve against an empty plugin list).
        property int schema: 0
    }

    // The desktop.json schema this shell reads. A document of any other
    // schema was written by a different vogix than the one running: it is
    // refused LOUDLY and its bars stay off until a rebuild regenerates it.
    readonly property int schema: 3
    readonly property bool supported: document.schema === schema

    // Each bar's thickness resolved into `size` (lib/scale.js resolveBars), at
    // the document's own font size read in this same expression.
    readonly property var bars: supported ? Scale.resolveBars(document.bars ?? ({}), document.font.size || 16) : ({})
    readonly property string fontFamily: document.font.family || "monospace"
    readonly property int fontSize: document.font.size || 16

    readonly property BackgroundSettings background: document.background
    readonly property alias custom: document.custom
    readonly property DecorationSettings decorations: document.decorations
    readonly property FontSettings font: document.font
    readonly property alias idle: document.idle
    readonly property LauncherSettings launcher: document.launcher
    readonly property LockSettings lock: document.lock
    readonly property MeterSettings meters: document.meters
    readonly property NightlightSettings nightlight: document.nightlight
    readonly property NotificationSettings notifications: document.notifications
    readonly property OsdSettings osd: document.osd
    readonly property alias plugins: document.plugins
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
