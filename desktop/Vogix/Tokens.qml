// Surface color tokens: { slot, alpha } resolved against the CURRENT
// theme's semantic table — one lookup, identical in QML and the v2 Rust
// shell. Before desktop.json and the theme have loaded nothing is painted
// (transparent). After that, a missing token or unknown slot is a generator
// bug (the config is Nix-generated): it logs a warning naming the token and
// paints the theme's danger role, never a colour outside the theme (SH1).
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    function color(surface: string, name: string): color {
        // `warning` is the semantic record's last key, and JsonAdapter fills in
        // declaration order: once it is set, every slot is.
        if (!Config.supported || !Theme.semantic.warning)
            return "transparent";
        const token = (Config.surfaces[surface] ?? {})[name];
        const hex = token ? Theme.semantic[token.slot] : undefined;
        if (!hex) {
            console.warn("vogix: surface token " + surface + "." + name
                + (token ? " names slot '" + token.slot + "', which the theme lacks" : " is not in desktop.json"));
            return Theme.semantic.danger;
        }
        return Qt.alpha(hex, token.alpha ?? 1.0);
    }
}
