pragma Singleton
pragma ComponentBehavior: Bound
// The shell's side of the place seam (FV4). `vogix desktop place` calls the
// `place` IPC target's set(app, view, edge). A docked side records its edge,
// so that edge's zone widens and tiled windows give way, and the place file
// $XDG_RUNTIME_DIR/vogix/place/<app>.json is written by rename with the
// sidebar's rect beside the rail (Place.js encodes it). The app's host is its
// own process and draws its own surface: the shell starts
// vogix-app@<app>.service (a no-op while it runs) and only makes room.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Liquid
import qs.Vogix
import "Place.js" as Place
import "../Liquid/lib/frame.js" as Frame

Singleton {
    id: root

    component Dock: QtObject {
        required property string app
        required property string edge
        required property string screen
    }

    // The apps docked on a side now, one each.
    property list<Dock> docks
    // The apps docked in a bar slot now (FV17); that slot stays empty.
    property list<Dock> bars
    // Rises with every write, so it rises for every app.
    property int serial: 0

    function dockedOn(screen: string, edge: string): bool {
        return root.docks.some(d => d.screen === screen && d.edge === edge);
    }

    function barHeldOn(screen: string, edge: string): bool {
        return root.bars.some(b => b.screen === screen && b.edge === edge);
    }

    function focusedScreen(): ShellScreen {
        const name = Hyprland.focusedMonitor?.name ?? "";
        return Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0] ?? null;
    }

    function undock(app: string): void {
        const kept = [];
        for (const d of root.docks) {
            if (d.app === app)
                d.destroy();
            else
                kept.push(d);
        }
        root.docks = kept;
        const bars = [];
        for (const b of root.bars) {
            if (b.app === app)
                b.destroy();
            else
                bars.push(b);
        }
        root.bars = bars;
    }

    function write(app: string, text: string): void {
        const dir = Paths.runtimeRoot + "/place";
        Quickshell.execDetached(["sh", "-c", "printf %s \"$3\" > \"$1/.$2.tmp\" && mv \"$1/.$2.tmp\" \"$1/$2.json\"", "sh", dir, app, text]);
    }

    function set(app: string, view: string, edge: string): string {
        // An id no installed app has, or a view it does not offer, is refused
        // before anything is written or started (FV5).
        const refused = AppRegistry.refusal(app, view);
        if (refused !== "")
            return refused;
        if (view === "popup")
            return view + " is not placed by the shell yet";
        const screen = root.focusedScreen();
        if (screen === null)
            return "no screen";
        root.undock(app);
        root.serial += 1;
        const place = { app: app, serial: root.serial, placement: view, screen: screen.name };
        if (view === "docked-side") {
            if (Place.placementEdges[view].indexOf(edge) < 0)
                return "a side dock's edge is left or right";
            const sides = { top: FrameGeometry.top, bottom: FrameGeometry.bottom, left: FrameGeometry.left, right: FrameGeometry.right };
            const r = Frame.dockRect(screen.width, screen.height, FrameGeometry.outerMargin, sides, edge, FrameGeometry.dock);
            place.edge = edge;
            place.rect = { x: r.x, y: r.y, w: r.width, h: r.height };
            root.docks = [...root.docks, dock.createObject(root, { app: app, edge: edge, screen: screen.name })];
        }
        if (view === "docked-bar") {
            if (Place.placementEdges[view].indexOf(edge) < 0)
                return "a bar slot's edge is bottom, left or right";
            const sides = { top: FrameGeometry.top, bottom: FrameGeometry.bottom, left: FrameGeometry.left, right: FrameGeometry.right };
            const bar = { deckWidth: FrameGeometry.barDeckWidth, deckEnd: FrameGeometry.barDeckEnd, railHeight: FrameGeometry.barRailHeight, railFoot: FrameGeometry.barRailFoot, inset: FrameGeometry.barInset };
            const r = Frame.barRect(screen.width, screen.height, FrameGeometry.outerMargin, sides, edge, bar);
            place.edge = edge;
            place.rect = { x: r.x, y: r.y, w: r.width, h: r.height };
            root.bars = [...root.bars, dock.createObject(root, { app: app, edge: edge, screen: screen.name })];
        }
        root.write(app, Place.encode(place));
        Quickshell.execDetached(["systemctl", "--user", "start", "vogix-app@" + app + ".service"]);
        return view + (view !== "window" ? " " + edge : "");
    }

    Component {
        id: dock

        Dock {}
    }

    IpcHandler {
        target: "place"

        function set(app: string, view: string, edge: string): string {
            return root.set(app, view, edge);
        }
    }
}
