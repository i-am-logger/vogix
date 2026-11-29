pragma Singleton
pragma ComponentBehavior: Bound
// The custom cells' commands (desktop.json `custom`): one runner per
// entry, shared by every cell that places it (`custom/<name>`) on every
// bar and screen. A runner knows how many of those cells exist (placed)
// and how many sit on a bar that is on screen (live); its command runs
// only while one is live.
import QtQuick
import Quickshell
import qs.Vogix

Singleton {
    id: root

    readonly property var defs: Config.custom
    readonly property list<string> names: Object.keys(defs)

    // Per cell name, how many cells exist and how many are live. A count
    // changes on its CustomRef, so the runner reading it re-evaluates.
    property list<CustomRef> placedRefs
    property list<CustomRef> liveRefs

    function countOf(refs: list<CustomRef>, name: string): int {
        return refs.find(r => r.name === name)?.count ?? 0;
    }

    // The refs with name's count moved by delta; a new name gets its ref.
    function _count(refs: list<CustomRef>, name: string, delta: int): list<CustomRef> {
        const ref = refs.find(r => r.name === name) ?? refType.createObject(root, { name: name });
        ref.count = Math.max(0, ref.count + delta);
        return refs.includes(ref) ? refs : Array.from(refs).concat([ref]);
    }

    Component {
        id: refType
        CustomRef {}
    }

    function place(name: string): void {
        root.placedRefs = root._count(root.placedRefs, name, 1);
    }

    function unplace(name: string): void {
        root.placedRefs = root._count(root.placedRefs, name, -1);
    }

    function acquire(name: string): void {
        root.liveRefs = root._count(root.liveRefs, name, 1);
    }

    function release(name: string): void {
        root.liveRefs = root._count(root.liveRefs, name, -1);
    }

    function runner(name: string): CustomRunner {
        const all = runners.instances;
        for (let i = 0; i < all.length; i++) {
            if (all[i].name === name)
                return all[i];
        }
        return null;
    }

    function click(name: string): void {
        runner(name)?.click();
    }

    // A refresh while no bar shows the cell is kept for when one does.
    function refresh(name: string): string {
        const r = runner(name);
        if (r === null)
            return "unknown custom cell: " + name;
        if (!r.placed)
            return "inactive: no bar shows custom/" + name;
        r.trigger();
        return r.active ? "refreshing" : "queued: custom/" + name + " runs once its bar is on screen";
    }

    function status(name: string): string {
        const r = runner(name);
        return r === null ? "unknown custom cell: " + name : r.status;
    }

    Variants {
        id: runners
        model: root.names

        CustomRunner {
            id: entry

            required property string modelData

            name: entry.modelData
            def: root.defs[entry.modelData] ?? ({})
            placed: root.countOf(root.placedRefs, entry.modelData) > 0
            active: root.countOf(root.liveRefs, entry.modelData) > 0
        }
    }
}
