pragma Singleton
// The plugin registry (V2 §2): the plugins desktop.json lists, Nix-generated
// from their manifests with their store paths. `bar` maps each name a bar may
// place to { id, orientation, source, properties }: a plugin's layout name, or
// each of its variants' names when it has variants (P1b1), whose properties
// the Section passes to the widget as it creates it. A first-party plugin
// (trust stamped by Nix, never by its manifest) loads from this shell's own
// tree, the same files as its store path, so its `qs.*` imports resolve. No
// other trust loads yet.
import QtQuick

QtObject {
    readonly property var bar: {
        const out = {};
        for (const p of (Config.supported ? (Config.doc.plugins ?? []) : [])) {
            if (p.trust !== "first-party" || !(p.kinds ?? []).includes("bar-widget"))
                continue;
            const entry = properties => ({
                id: p.id,
                orientation: p.orientation ?? undefined,
                source: Qt.resolvedUrl("../plugins/" + p.layout + "/" + p.entry.barWidget),
                properties: properties
            });
            const variants = p.variants ?? null;
            if (variants === null)
                out[p.layout] = entry({});
            else
                for (const name in variants)
                    out[name] = entry(variants[name]);
        }
        return out;
    }
}
