pragma ComponentBehavior: Bound
// checks.desktop-smoke's geometry probe. The smoke stages it as shell.qml
// over a copy of the shipped QML tree, so `qs.` resolves to the shipped
// modules, and runs it with the shipped default desktop.json and every
// data source fed (desktop-geometry-feed.nix). The real Section loads the
// real widgets, backed by the real singletons, in real windows: one per
// bar edge, at that bar's size, holding every widget the registry
// (PluginRegistry: layout and variant names) lets that edge
// place. Three checks, one verdict (the
// exit status):
//
// - each Canvas a widget shows lays out at a non-zero size, measured on
//   the canvas itself (a FrameCell keeps a minimum size of its own
//   around empty content). `GEOMETRY <edge> <widget> <w>x<h>` per
//   canvas;
// - a frame of audio data resizes no canvas: the instruments keep their
//   footprint whether or not anything plays. `FOOTPRINT <edge> <widget>`
//   per canvas that moved;
// - every placement shows and fits its bar: a widget's extent across the
//   bar is within the bar's size, so a widget the registry does not
//   confine to one orientation fits both. `FIT <edge> <widget> <w>x<h> in
//   <size>` per widget.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import qs.Bar.widgets
import qs.Services
import qs.Vogix
import "Bar"

ShellRoot {
    id: root

    // The screenshot run (P1b3) reads memory from a fixed file, so the memory
    // widgets' shots don't follow the build machine.
    Component.onCompleted: {
        const meminfo = Quickshell.env("VOGIX_SHOTS_MEMINFO") ?? "";
        if (meminfo !== "")
            SysStat.meminfoPath = meminfo;
        const uptime = Quickshell.env("VOGIX_SHOTS_UPTIME") ?? "";
        if (uptime !== "")
            SysStat.uptimePath = uptime;
        const df = Quickshell.env("VOGIX_SHOTS_DF") ?? "";
        if (df !== "")
            SysStat.dfProgram = df;
    }

    readonly property list<string> names: Object.keys(PluginRegistry.bar)
    // Empty until desktop.json is read: each section records its bar's size
    // once, at creation, so a bar made before the document would record 0.
    readonly property list<string> edges: Config.supported ? Config.barEdges : []

    // The registry names a bar of this orientation may place.
    function placeable(vertical: bool): list<string> {
        const orientation = vertical ? "vertical" : "horizontal";
        return root.names.filter(n => (PluginRegistry.bar[n].orientation ?? orientation) === orientation);
    }

    // Every edge's section: { edge, size, vertical, section }.
    property var sections: []

    function canvasesUnder(item: Item): list<Item> {
        let found = [];
        for (let i = 0; i < item.children.length; i++) {
            const child = item.children[i];
            if (child instanceof Canvas)
                found.push(child);
            found = found.concat(root.canvasesUnder(child));
        }
        return found;
    }

    // The canvases a widget shows, itself included (the spectrums are one).
    function shownCanvases(item: Item): list<Item> {
        const own = item instanceof Canvas ? [item] : [];
        return own.concat(root.canvasesUnder(item)).filter(c => c.visible);
    }

    // [{ name, item }] for every widget a section loaded; a name that did
    // not load is logged and counted once.
    function loaded(edge: string, section: Item, report: bool): var {
        const out = [];
        for (let i = 0; i < section.children.length; i++) {
            const child = section.children[i];
            // Bracket access: modelData is the Section delegate's own
            // required property, not a Loader member.
            if (!(child instanceof Loader))
                continue;
            if (child.status !== Loader.Ready) {
                if (report) {
                    console.error("GEOMETRY", edge, child["modelData"], "did not load");
                    root.failures++;
                }
                continue;
            }
            out.push({ name: child["modelData"], item: child.item });
        }
        return out;
    }

    // "<edge> <widget>" for every loaded widget not showing.
    function hidden(): list<string> {
        const out = [];
        for (const s of root.sections)
            for (const w of root.loaded(s.edge, s.section, false))
                if (!w.item.visible)
                    out.push(`${s.edge} ${w.name}`);
        return out;
    }

    // The data a widget shows only in part until all of it has arrived,
    // named by what is still missing ([] once it all has): every UPower
    // device's properties (one row per battery); both privacy flags (a
    // glyph each), which come from two sources; a reading from every
    // tachometer the fan probe found (a cell per fan that spins); a df
    // answer for every mount point meters.mounts names (a cell each);
    // Hyprland's monitors, workspaces and windows (a block per workspace,
    // the focused one's label bold); a tray item (an icon); the night
    // light, stay-awake and reminder states (an indicator each); the
    // focused window's title; the keyboard's layouts and CAPS state (a
    // cell each); and the mode's entry in the mode table (its label).
    function missing(): list<string> {
        const out = [];
        if (!UPower.displayDevice.ready || ![...UPower.devices.values].every(d => d.ready))
            out.push("upower");
        if (!Privacy.micInUse || !Privacy.screencast)
            out.push("privacy");
        // The temperature cell shows as soon as a sensor is found; its
        // reading comes with the first sample (the fed sensor is not 0).
        if (SysStat.hasTemp && SysStat.cpuTempC === 0)
            out.push("temp");
        if (SysStat.fans.length === 0 || !SysStat.fans.every(f => f.read))
            out.push("fans");
        if (!SysStat.mountPoints.every(p => SysStat.mount(p) !== null))
            out.push("mounts");
        const workspaces = Hyprland.workspaces.values;
        const windows = workspaces.reduce((n, w) => n + (w.lastIpcObject.windows ?? 0), 0);
        if (Hyprland.focusedMonitor === null || workspaces.length === 0
                || Hyprland.toplevels.values.length !== windows)
            out.push("hyprland");
        if (SystemTray.items.values.length === 0)
            out.push("tray");
        if (!Nightlight.on || !StayAwake.on || Reminders.entries.length === 0)
            out.push("indicators");
        if (ActiveWindow.title === "")
            out.push("window");
        if (KbLayout.layouts.length === 0 || !KbLayout.capsKnown)
            out.push("keyboard");
        if (!root.sections.every(s => root.loaded(s.edge, s.section, false)
                .filter(w => w.name === "mode").every(w => w.item.entry !== null)))
            out.push("mode");
        return out;
    }

    // Lays every item under `item` out now, innermost first, rather than
    // on the next frame: a positioner or a layout computes its size in its
    // polish.
    function polishAll(item: Item): void {
        for (let i = 0; i < item.children.length; i++)
            root.polishAll(item.children[i]);
        item.ensurePolished();
    }

    property int failures: 0
    // edge/widget/index → "WxH", taken before the audio frame.
    property var before: ({})

    function measureCanvases(s: var, record: bool): void {
        for (const w of root.loaded(s.edge, s.section, record)) {
            const canvases = root.shownCanvases(w.item);
            for (let i = 0; i < canvases.length; i++) {
                const size = `${canvases[i].width}x${canvases[i].height}`;
                const key = `${s.edge} ${w.name} ${i}`;
                if (record) {
                    console.info("GEOMETRY", s.edge, w.name, size);
                    if (!(canvases[i].width >= 1 && canvases[i].height >= 1))
                        root.failures++;
                    root.before[key] = size;
                } else if (root.before[key] !== size) {
                    console.error("FOOTPRINT", s.edge, w.name, root.before[key], "->", size);
                    root.failures++;
                }
            }
        }
    }

    // Each variant's widget with the property values it was created with
    // (`VARIANT <edge> <name> <key>=<value>`), so desktop-smoke can see a
    // variant's values reach its widget (P1b1).
    // Every widget a section loads was created with that section's axis
    // (P1b2: Section passes it as an initial property; no duck typing).
    function checkAxes(s: var): void {
        for (const w of root.loaded(s.edge, s.section, false)) {
            if (w.item["axis"] !== s.section.axis) {
                console.error("AXIS", s.edge, w.name, "missing: the widget did not get its section's axis");
                root.failures++;
            }
        }
    }

    function reportVariants(s: var): void {
        for (const w of root.loaded(s.edge, s.section, false)) {
            const properties = PluginRegistry.bar[w.name]?.properties ?? {};
            for (const key in properties)
                console.info("VARIANT", s.edge, w.name, `${key}=${w.item[key]}`);
        }
    }

    function measureFit(s: var): void {
        for (const w of root.loaded(s.edge, s.section, false)) {
            const across = s.vertical ? w.item.width : w.item.height;
            const line = `${w.item.width}x${w.item.height} in ${s.size}`;
            if (across > s.size) {
                console.error("FIT", s.edge, w.name, line, "overflows its bar");
                root.failures++;
            } else {
                console.info("FIT", s.edge, w.name, line);
            }
        }
    }

    Variants {
        model: root.edges

        FloatingWindow {
            id: barWindow

            required property string modelData
            readonly property bool vertical: barWindow.modelData === "left" || barWindow.modelData === "right"
            // The bar's thickness as BarPanel takes it: a set size, else the
            // tuned one following the type root.
            readonly property int size: Config.barSize(barWindow.modelData)

            // The probe's bars are not live, so their widgets start no
            // samplers. Each bar holds the ones whose readings decide what
            // a cell shows, as a shown bar's stat cells would: memory (the
            // swap cell), fans (the fan cells) and the df gauges with their
            // I/O (the mount cells). Like a real bar, it exists only once
            // desktop.json has been read, so the first df already asks for
            // every mount point meters.mounts names.
            Component.onCompleted: SysStat.acquire(["memory", "fans", "mounts", "disk"])

            implicitWidth: barWindow.vertical ? barWindow.size : 1920
            implicitHeight: barWindow.vertical ? 1080 : barWindow.size

            Section {
                id: section

                names: root.placeable(barWindow.vertical)
                axis: BarAxis {
                    edge: barWindow.modelData
                    thickness: barWindow.size
                    vertical: barWindow.vertical
                }
                Component.onCompleted: root.sections = root.sections.concat([{
                    edge: barWindow.modelData,
                    size: barWindow.size,
                    vertical: barWindow.vertical,
                    section: section
                }])
            }
        }
    }

    // Measured once all four edges are laid out and every widget shows
    // the data it is fed, checked every 100 ms. There is no deadline: the
    // smoke's overall timeout is the only bound, and what the probe still
    // waits for is logged each time that changes (`GEOMETRY waiting for`).
    readonly property real startedAt: Date.now()
    property string waitingFor: ""

    Timer {
        id: ready

        interval: 100
        repeat: true
        running: true
        onTriggered: {
            const pending = (root.sections.length === 4 ? [] : [`${root.sections.length} of 4 bar edges`])
                .concat(root.hidden().map(p => `${p} (hidden)`), root.missing());
            if (pending.length > 0) {
                if (pending.join(", ") !== root.waitingFor) {
                    root.waitingFor = pending.join(", ");
                    console.info("GEOMETRY waiting for", root.waitingFor);
                }
                return;
            }
            ready.stop();
            console.info("GEOMETRY every widget showing after", Date.now() - root.startedAt, "ms");
            for (const s of root.sections)
                root.polishAll(s.section);
            for (const s of root.sections) {
                root.measureCanvases(s, true);
                root.measureFit(s);
                root.reportVariants(s);
                root.checkAxes(s);
            }
            // A frame of audio data. No tap is held here, so Cava's
            // ballistics do not run and the spectrums draw the frame
            // itself: it reaches every canvas through its bindings, and
            // the layout pass below settles any size it moved.
            Cava.values = Array(Cava.bars * 2).fill(0.5);
            // The decay clock is stopped on that frame: a tick between here
            // and the grab would move the bars and raise their caps.
            Cava.heldValues = [];
            Cava.capValues = [];
            Cava._settled = true;
            for (const s of root.sections) {
                root.polishAll(s.section);
                root.measureCanvases(s, false);
            }
            root.shoot();
        }
    }

    // The screenshot run (P1h): with VOGIX_SHOTS set to a directory, every
    // widget VOGIX_SHOTS_WIDGETS names (space-separated) is grabbed on
    // every edge it sits on, to `<edge>-<widget>.png`, before the probe
    // exits. desktop-smoke compares them to nix/checks/goldens/.
    readonly property string shotsDir: Quickshell.env("VOGIX_SHOTS") ?? ""
    readonly property list<string> shotWidgets: (Quickshell.env("VOGIX_SHOTS_WIDGETS") ?? "").split(" ").filter(n => n !== "")
    property int shotsPending: 0

    function finish(): void {
        Qt.exit(root.failures === 0 ? 0 : 1);
    }

    function shoot(): void {
        if (root.shotsDir === "")
            return root.finish();
        const shots = [];
        for (const s of root.sections)
            for (const w of root.loaded(s.edge, s.section, false))
                if (root.shotWidgets.includes(w.name))
                    shots.push({ path: `${root.shotsDir}/${s.edge}-${w.name}.png`, item: w.item });
        root.shotsPending = shots.length;
        if (shots.length === 0) {
            console.error("SHOT none of", root.shotWidgets.join(" "), "loaded");
            root.failures++;
            return root.finish();
        }
        // The host's time is pinned, so every widget that shows it reads
        // the same on every run.
        Time.pinnedAt = new Date(2026, 0, 1, 12, 34, 56);
        Time.source = Time.Pinned;
        for (const shot of shots) {
            const path = shot.path;
            const grabbed = shot.item.grabToImage(result => {
                if (!result.saveToFile(path)) {
                    console.error("SHOT could not write", path);
                    root.failures++;
                } else {
                    console.info("SHOT", path);
                }
                if (--root.shotsPending === 0)
                    root.finish();
            });
            if (!grabbed) {
                console.error("SHOT could not grab", path);
                root.failures++;
                if (--root.shotsPending === 0)
                    root.finish();
            }
        }
    }
}
