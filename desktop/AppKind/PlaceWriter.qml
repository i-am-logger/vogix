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
    // The apps whose pop-up is open (FV19); each keeps its entry in `bars`.
    property list<Dock> popups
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
        const popups = [];
        for (const p of root.popups) {
            if (p.app === app)
                p.destroy();
            else
                popups.push(p);
        }
        root.popups = popups;
    }

    function write(app: string, text: string): void {
        const dir = Paths.runtimeRoot + "/place";
        Quickshell.execDetached(["sh", "-c", "printf %s \"$3\" > \"$1/.$2.tmp\" && mv \"$1/.$2.tmp\" \"$1/$2.json\"", "sh", dir, app, text]);
    }

    // A pop-up opens over the bar form its app holds on that edge of that
    // screen, and only there (FV19): the bar entry stays, so the slot and the
    // frame's hole stay; the place carries both rects. Bottom edge only for now.
    function openPopup(app: string, edge: string, screen: ShellScreen): string {
        if (!root.bars.some(b => b.app === app && b.screen === screen.name && b.edge === edge))
            return app + " holds no bar slot on the " + edge + " edge of " + screen.name;
        if (edge !== "bottom")
            return "a pop-up opens on the bottom edge only, for now";
        const sides = { top: FrameGeometry.top, bottom: FrameGeometry.bottom, left: FrameGeometry.left, right: FrameGeometry.right };
        const bar = { deckWidth: FrameGeometry.barDeckWidth, deckEnd: FrameGeometry.barDeckEnd, railHeight: FrameGeometry.barRailHeight, railFoot: FrameGeometry.barRailFoot, deckHeight: FrameGeometry.barDeckHeight, railWidth: FrameGeometry.barRailWidth };
        const a = Frame.barRect(screen.width, screen.height, FrameGeometry.outerMargin, sides, edge, bar);
        const p = Frame.popupRect(screen.width, screen.height, FrameGeometry.outerMargin, sides, edge, a, { width: FrameGeometry.popupWidth, height: FrameGeometry.popupHeight, gap: FrameGeometry.popupGap });
        root.serial += 1;
        root.popups = [...root.popups.filter(o => o.app !== app), dock.createObject(root, { app: app, edge: edge, screen: screen.name })];
        root.write(app, Place.encode({ app: app, serial: root.serial, placement: "popup", screen: screen.name, edge: edge, rect: { x: p.x, y: p.y, w: p.width, h: p.height }, anchor: { x: a.x, y: a.y, w: a.width, h: a.height } }));
        return "popup " + edge;
    }

    function set(app: string, view: string, edge: string): string {
        // An id no installed app has, or a view it does not offer, is refused
        // before anything is written or started (FV5).
        const refused = AppRegistry.refusal(app, view);
        if (refused !== "")
            return refused;
        const screen = root.focusedScreen();
        if (screen === null)
            return "no screen";
        if (view === "popup")
            return root.openPopup(app, edge, screen);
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
            const bar = { deckWidth: FrameGeometry.barDeckWidth, deckEnd: FrameGeometry.barDeckEnd, railHeight: FrameGeometry.barRailHeight, railFoot: FrameGeometry.barRailFoot, deckHeight: FrameGeometry.barDeckHeight, railWidth: FrameGeometry.barRailWidth };
            const r = Frame.barRect(screen.width, screen.height, FrameGeometry.outerMargin, sides, edge, bar);
            place.edge = edge;
            place.rect = { x: r.x, y: r.y, w: r.width, h: r.height };
            root.bars = [...root.bars, dock.createObject(root, { app: app, edge: edge, screen: screen.name })];
        }
        root.write(app, Place.encode(place));
        Quickshell.execDetached(["systemctl", "--user", "start", "vogix-app@" + app + ".service"]);
        return view + (view !== "window" ? " " + edge : "");
    }

    // A restarted shell takes its places back (FV23): each place file whose
    // host's placed answer names a live pid is read through Place.parse and
    // held again; a pop-up is rewritten as its bar form. Read once, at start.
    function takeBack(app: string, text: string): void {
        const read = Place.parse(text, app);
        if (!read.ok)
            return;
        root.serial = Math.max(root.serial, read.place.serial);
        const back = Place.takeBack(read.place, root.serial);
        if (back.hold === "")
            return;
        const held = dock.createObject(root, { app: app, edge: back.edge, screen: back.screen });
        if (back.hold === "docks")
            root.docks = [...root.docks, held];
        else
            root.bars = [...root.bars, held];
        if (back.rewrite !== null) {
            root.serial = back.rewrite.serial;
            root.write(app, Place.encode(back.rewrite));
        }
    }

    Process {
        running: true
        command: ["sh", "-c", "cd \"$1\" || exit 0; for f in place/*.json; do [ -e \"$f\" ] || continue; a=${f#place/}; a=${a%.json}; pid=$(grep -o '\"pid\": *[0-9]*' \"placed/$a.json\" 2>/dev/null | grep -o '[0-9]*$'); [ -n \"$pid\" ] && kill -0 \"$pid\" 2>/dev/null || continue; printf '%s\\t%s\\n' \"$a\" \"$(tr -d '\\n' < \"$f\")\"; done", "sh", Paths.runtimeRoot]
        stdout: SplitParser {
            onRead: line => {
                const tab = line.indexOf("\t");
                if (tab > 0)
                    root.takeBack(line.slice(0, tab), line.slice(tab + 1));
            }
        }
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
