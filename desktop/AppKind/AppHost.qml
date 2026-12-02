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
    // While a pop-up is open, its bar form's rect (FV19, the place's anchor).
    property int anchorX: 0
    property int anchorY: 0
    property int anchorWidth: 0
    property int anchorHeight: 0
    property int pid: -1
    // What the shown surface reports, and the last serial answered: placed
    // waits until the surface for the serial shown is mapped at its rect.
    property string surfaceNamespace: ""
    property bool surfaceVisible: false
    property int surfaceWidth: 0
    property int surfaceHeight: 0
    property int answeredSerial: -1
    readonly property bool mapped: Host.mapped(root.view, root.edge, root.rectWidth, root.rectHeight, root.surfaceNamespace, root.surfaceVisible, root.surfaceWidth, root.surfaceHeight)
    // The layer surface the place needs, by namespace: a new namespace is a
    // new surface (a layer namespace is fixed when the surface is made).
    readonly property string layerNamespace: root.view !== "" && root.view !== "window" && root.shownComponent() !== null && root.screen !== null ? Host.namespace(root.view, root.edge) : ""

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

    // Runs a place command the user's click or key asked for (FV22); an
    // empty one asks nothing.
    function ask(command: list<string>): void {
        if (command.length > 0)
            Quickshell.execDetached(command);
    }

    function report(name: string, visible: bool, width: int, height: int): void {
        root.surfaceNamespace = name;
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
        // A new place (view or edge) is a new surface: nothing is mapped for it yet.
        if (Host.namespace(shown.view, shown.edge) !== Host.namespace(root.view, root.edge) || shown.view !== root.view)
            root.report("", false, 0, 0);
        root.view = shown.view;
        root.edge = shown.edge;
        root.screenName = shown.screen;
        root.rectX = shown.rect?.x ?? 0;
        root.rectY = shown.rect?.y ?? 0;
        root.rectWidth = shown.rect?.w ?? 0;
        root.rectHeight = shown.rect?.h ?? 0;
        root.anchorX = shown.anchor?.x ?? 0;
        root.anchorY = shown.anchor?.y ?? 0;
        root.anchorWidth = shown.anchor?.w ?? 0;
        root.anchorHeight = shown.anchor?.h ?? 0;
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
            onBackingWindowVisibleChanged: root.report("", backingWindowVisible, width, height)

            Loader {
                anchors.fill: parent
                sourceComponent: root.app.window
            }
        }
    }

    // While the pop-up is open its bar form stays mapped at the anchor (FV19).
    LazyLoader {
        active: root.view === "popup" && root.anchorWidth > 0 && root.app.bar !== null && root.screen !== null

        PanelWindow {
            screen: root.screen
            WlrLayershell.namespace: Host.namespace("docked-bar", root.edge)
            WlrLayershell.layer: WlrLayer.Top
            exclusionMode: ExclusionMode.Ignore
            anchors.top: true
            anchors.left: true
            margins.top: root.anchorY
            margins.left: root.anchorX
            implicitWidth: root.anchorWidth
            implicitHeight: root.anchorHeight
            color: "transparent"

            Loader {
                anchors.fill: parent
                sourceComponent: root.app.bar
            }

            // A second click on the bar form closes its pop-up (FV22).
            MouseArea {
                anchors.fill: parent
                onClicked: root.ask(Host.barClick(root.appId, root.view, root.edge))
            }
        }
    }

    // The dock, the bar form and the pop-up: a layer surface at exactly the
    // place's rect, on the named output.
    Variants {
        model: root.layerNamespace === "" ? [] : [root.layerNamespace]

        PanelWindow {
            id: layer

            required property string modelData

            screen: root.screen
            WlrLayershell.namespace: layer.modelData
            WlrLayershell.layer: WlrLayer.Top
            exclusionMode: ExclusionMode.Ignore
            anchors.top: true
            anchors.left: true
            margins.top: root.rectY
            margins.left: root.rectX
            implicitWidth: root.rectWidth
            implicitHeight: root.rectHeight
            color: "transparent"
            onBackingWindowVisibleChanged: root.report(layer.modelData, backingWindowVisible, width, height)
            onWidthChanged: root.report(layer.modelData, backingWindowVisible, width, height)
            onHeightChanged: root.report(layer.modelData, backingWindowVisible, width, height)
            // The pop-up takes keys when the user gives them, as the shell's
            // own pop-ups do (FV22).
            WlrLayershell.keyboardFocus: root.view === "popup" ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

            // Escape in the pop-up closes it; a click on the bar form opens
            // its pop-up (FV22).
            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.ask(Host.escape(root.appId, root.view, root.edge))

                Loader {
                    anchors.fill: parent
                    sourceComponent: root.shownComponent()
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.view === "docked-bar"
                    onClicked: root.ask(Host.barClick(root.appId, root.view, root.edge))
                }
            }
        }
    }
}
