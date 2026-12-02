pragma ComponentBehavior: Bound
// The host of one vogix app, its own process (FV3, four-views-of-an-app.md
// row 3 and "## Changes"): it watches its place file, shows the app in that
// view on a surface it creates at exactly the file's rect, and once that
// surface is mapped at the rect answers placed, by rename, with the serial shown and its own pid. The shell
// decides every rect but the window's, which the compositor tiles.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "host.js" as Host

Scope {
    id: root

    required property AppView app
    readonly property string appId: Quickshell.env("VOGIX_APP_ID") ?? ""
    readonly property string runtime: (Quickshell.env("XDG_RUNTIME_DIR") ?? "") + "/vogix"

    // The place shown, field by field (typed, from host.js read).
    property string view: ""
    property string edge: ""
    property string screenName: ""
    property int serial: -1
    property int rectX: 0
    property int rectY: 0
    property int rectWidth: 0
    property int rectHeight: 0
    property int pid: -1
    // What the shown surface reports, and the last serial answered: placed
    // waits until the surface for the serial shown is mapped at its rect.
    property bool surfaceVisible: false
    property int surfaceWidth: 0
    property int surfaceHeight: 0
    property int answeredSerial: -1
    readonly property bool mapped: root.surfaceVisible
        && (root.view === "window" || (root.surfaceWidth === root.rectWidth && root.surfaceHeight === root.rectHeight))

    onMappedChanged: root.answerIfDue()
    onSerialChanged: root.answerIfDue()
    Component.onCompleted: if (root.appId === "") {
        console.warn("vogix app host: no VOGIX_APP_ID");
        Qt.exit(1);
    }

    function answerIfDue(): void {
        if (!Host.due(root.serial, root.mapped, root.answeredSerial))
            return;
        root.answeredSerial = root.serial;
        placed.setText(Host.answer(root.appId, { serial: root.serial }, root.pid));
    }

    function report(visible: bool, width: int, height: int): void {
        root.surfaceVisible = visible;
        root.surfaceWidth = width;
        root.surfaceHeight = height;
    }

    readonly property ShellScreen screen: Quickshell.screens.find(s => s.name === root.screenName) ?? null

    function shownComponent(): Component {
        switch (root.view) {
        case "docked-side":
            return root.app.side;
        case "docked-bar":
            return root.app.bar;
        case "popup":
            return root.app.popup;
        default:
            return null;
        }
    }

    function take(text: string): void {
        const last = { view: root.view, edge: root.edge, rect: null, screen: root.screenName, serial: root.serial, why: "" };
        const shown = Host.read(text, root.appId, last);
        if (shown.why !== "") {
            console.warn("vogix app host:", root.appId, shown.why);
            return;
        }
        // A new view is a new surface: nothing is mapped for it yet.
        if (shown.view !== root.view)
            root.report(false, 0, 0);
        root.view = shown.view;
        root.edge = shown.edge;
        root.screenName = shown.screen;
        root.rectX = shown.rect?.x ?? 0;
        root.rectY = shown.rect?.y ?? 0;
        root.rectWidth = shown.rect?.w ?? 0;
        root.rectHeight = shown.rect?.h ?? 0;
        root.serial = shown.serial;
    }

    FileView {
        path: "/proc/self/stat"
        watchChanges: false
        onLoaded: root.pid = Host.pidOf(text())
    }

    // The place file, watched (inotify), never polled.
    FileView {
        path: root.runtime + "/place/" + root.appId + ".json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.take(text())
    }

    FileView {
        id: placed

        path: root.runtime + "/placed/" + root.appId + ".json"
        atomicWrites: true
    }

    // The window: the app's own toplevel, tiled by the compositor.
    LazyLoader {
        active: root.view === "window" && root.app.window !== null

        FloatingWindow {
            title: root.appId
            onBackingWindowVisibleChanged: root.report(backingWindowVisible, width, height)

            Loader {
                anchors.fill: parent
                sourceComponent: root.app.window
            }
        }
    }

    // The dock, the bar form and the pop-up: a layer surface at exactly the
    // place's rect, on the named output.
    LazyLoader {
        active: root.view !== "" && root.view !== "window" && root.shownComponent() !== null && root.screen !== null

        PanelWindow {
            screen: root.screen
            WlrLayershell.namespace: Host.namespace(root.view, root.edge)
            WlrLayershell.layer: WlrLayer.Top
            exclusionMode: ExclusionMode.Ignore
            anchors.top: true
            anchors.left: true
            margins.top: root.rectY
            margins.left: root.rectX
            implicitWidth: root.rectWidth
            implicitHeight: root.rectHeight
            color: "transparent"
            onBackingWindowVisibleChanged: root.report(backingWindowVisible, width, height)
            onWidthChanged: root.report(backingWindowVisible, width, height)
            onHeightChanged: root.report(backingWindowVisible, width, height)

            Loader {
                anchors.fill: parent
                sourceComponent: root.shownComponent()
            }
        }
    }
}
