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

    // The place shown, held whole (ESC6): one typed record, replaced in a
    // single assignment, so every surface binds to one place and never sees
    // half of one place and half of the next. While a pop-up is open, the
    // anchor is its bar form's rect (FV19).
    component Place: QtObject {
        property string view: ""
        property string edge: ""
        property string screenName: ""
        property int serial: -1
        property int rectX: 0
        property int rectY: 0
        property int rectWidth: 0
        property int rectHeight: 0
        property int anchorX: 0
        property int anchorY: 0
        property int anchorWidth: 0
        property int anchorHeight: 0
    }

    property Place shown: Place {
        id: nothing
    }

    Component {
        id: placeKind

        Place {}
    }

    property int pid: -1
    // What the shown surface reports, and the last serial answered: placed
    // waits until the surface for the serial shown is mapped at its rect.
    property string surfaceNamespace: ""
    property bool surfaceVisible: false
    property int surfaceWidth: 0
    property int surfaceHeight: 0
    property int answeredSerial: -1
    readonly property bool mapped: Host.mapped(root.shown.view, root.shown.edge, root.shown.rectWidth, root.shown.rectHeight, root.surfaceNamespace, root.surfaceVisible, root.surfaceWidth, root.surfaceHeight)
    // The layer surface the place needs, by namespace: a new namespace is a
    // new surface (a layer namespace is fixed when the surface is made). The
    // bar form has its own surface below (ESC3).
    readonly property string layerNamespace: root.shown.view !== "" && root.shown.view !== "window" && root.shown.view !== "docked-bar" && root.shownComponent() !== null && root.screen !== null ? Host.namespace(root.shown.view, root.shown.edge) : ""

    onMappedChanged: root.answerIfDue()
    onShownChanged: root.answerIfDue()
    Component.onCompleted: if (root.appId === "") {
        console.warn("vogix app host: no VOGIX_APP_ID");
        Qt.exit(1);
    }

    function answerIfDue(): void {
        if (!Host.due(root.shown.serial, root.mapped, root.answeredSerial))
            return;
        root.answeredSerial = root.shown.serial;
        placed.setText(Host.answer(root.appId, { serial: root.shown.serial }, root.pid));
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

    readonly property ShellScreen screen: Quickshell.screens.find(s => s.name === root.shown.screenName) ?? null

    function shownComponent(): Component {
        switch (root.shown.view) {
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
        const last = { view: root.shown.view, edge: root.shown.edge, rect: null, screen: root.shown.screenName, serial: root.shown.serial, why: "" };
        const shown = Host.read(text, root.appId, last);
        if (shown.why !== "") {
            console.warn("vogix app host:", root.appId, shown.why);
            return;
        }
        // A new place (view or edge) is a new surface: nothing is mapped for it yet.
        if (Host.namespace(shown.view, shown.edge) !== Host.namespace(root.shown.view, root.shown.edge) || shown.view !== root.shown.view)
            root.report("", false, 0, 0);
        const before = root.shown;
        root.shown = placeKind.createObject(root, Host.record(shown));
        if (before !== nothing)
            before.destroy();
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
        active: root.shown.view === "window" && root.app.window !== null

        FloatingWindow {
            title: root.appId
            onBackingWindowVisibleChanged: root.report("", backingWindowVisible, width, height)

            Loader {
                anchors.fill: parent
                sourceComponent: root.app.window
            }
        }
    }

    // The bar form's one surface (ESC3): at the place's rect while it is
    // placed, kept at the anchor while its pop-up is open (FV19), so opening
    // the pop-up never unmaps it under the pointer and takes the keyboard
    // from the pop-up. Keyed by namespace: a new edge is a new surface.
    Variants {
        model: Host.barShown(root.shown.view, root.shown.anchorWidth) && root.app.bar !== null && root.screen !== null ? [Host.namespace("docked-bar", root.shown.edge)] : []

        PanelWindow {
            id: bar

            required property string modelData
            readonly property bool placedHere: root.shown.view === "docked-bar"

            function reportIfPlaced(): void {
                if (bar.placedHere)
                    root.report(bar.modelData, bar.backingWindowVisible, bar.width, bar.height);
            }

            screen: root.screen
            WlrLayershell.namespace: bar.modelData
            WlrLayershell.layer: WlrLayer.Top
            exclusionMode: ExclusionMode.Ignore
            anchors.top: true
            anchors.left: true
            margins.top: bar.placedHere ? root.shown.rectY : root.shown.anchorY
            margins.left: bar.placedHere ? root.shown.rectX : root.shown.anchorX
            implicitWidth: bar.placedHere ? root.shown.rectWidth : root.shown.anchorWidth
            implicitHeight: bar.placedHere ? root.shown.rectHeight : root.shown.anchorHeight
            color: "transparent"
            onPlacedHereChanged: bar.reportIfPlaced()
            onBackingWindowVisibleChanged: bar.reportIfPlaced()
            onWidthChanged: bar.reportIfPlaced()
            onHeightChanged: bar.reportIfPlaced()

            Loader {
                anchors.fill: parent
                sourceComponent: root.app.bar
            }

            // A click on the bar form opens its pop-up; a second closes it (FV22).
            MouseArea {
                anchors.fill: parent
                onClicked: root.ask(Host.barClick(root.appId, root.shown.view, root.shown.edge))
            }
        }
    }

    // The dock and the pop-up: a layer surface at exactly the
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
            margins.top: root.shown.rectY
            margins.left: root.shown.rectX
            implicitWidth: root.shown.rectWidth
            implicitHeight: root.shown.rectHeight
            color: "transparent"
            onBackingWindowVisibleChanged: root.report(layer.modelData, backingWindowVisible, width, height)
            onWidthChanged: root.report(layer.modelData, backingWindowVisible, width, height)
            onHeightChanged: root.report(layer.modelData, backingWindowVisible, width, height)
            // The pop-up takes keys when the user gives them, as the shell's
            // own pop-ups do (FV22).
            WlrLayershell.keyboardFocus: root.shown.view === "popup" ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

            // Escape in the pop-up closes it (FV22).
            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.ask(Host.escape(root.appId, root.shown.view, root.shown.edge))

                Loader {
                    anchors.fill: parent
                    sourceComponent: root.shownComponent()
                }
            }
        }
    }
}
