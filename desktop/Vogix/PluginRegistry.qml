pragma Singleton
// The plugin registry (V2 §2): the plugins desktop.json lists, Nix-generated
// from their manifests with their store paths. `bar` maps each bar plugin's
// layout name to { id, orientation, source }, the entry point a bar Section
// loads. A first-party plugin (trust stamped by Nix, never by its manifest)
// loads from this shell's own tree, the same files as its store path, so its
// `qs.*` imports resolve. No other trust loads yet.
import QtQuick

QtObject {
    readonly property var bar: {
        const out = {};
        for (const p of (Config.supported ? (Config.doc.plugins ?? []) : [])) {
            if (p.trust !== "first-party" || !(p.kinds ?? []).includes("bar-widget"))
                continue;
            out[p.layout] = {
                id: p.id,
                orientation: p.orientation ?? undefined,
                source: Qt.resolvedUrl("../plugins/" + p.layout + "/" + p.entry.barWidget)
            };
        }
        return out;
    }
}
