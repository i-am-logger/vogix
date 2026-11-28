// The theme.json contract reader. watchChanges is OFF on purpose: a theme
// switch swaps a store symlink, which Qt's file watcher never sees — the
// reload arrives as the `vogix desktop reload` verb over IPC instead.
// The document is read through a typed JsonAdapter (QG2b): each key is a
// property of a named record, so qmllint checks every read and no `var`
// carries the document. A key the document lacks reads "" (Tokens.qml turns
// a missing colour into its loud magenta).
pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // The document, one typed property per key; FileView fills it on load.
    JsonAdapter {
        id: document

        property string theme: "vogix"
        property string variant: ""
        property string polarity: "dark"
        property SemanticColours semantic: SemanticColours {}
        property PaletteColours palette: PaletteColours {}
    }

    // The 17 semantic colours: praxis Vogix16Semantic::key() plus `selection`
    // (SEL1: active[-2], the focused border and workspace pill; see
    // nix/modules/applications/vogix-desktop.nix).
    component SemanticColours: JsonObject {
        property string active
        property string background
        property string background_selection
        property string background_surface
        property string danger
        property string foreground_border
        property string foreground_bright
        property string foreground_comment
        property string foreground_heading
        property string foreground_text
        property string highlight
        property string link
        property string notice
        property string selection
        property string special
        property string success
        property string warning
    }

    // The 16 base slots, base00 to base0F.
    component PaletteColours: JsonObject {
        property string base00
        property string base01
        property string base02
        property string base03
        property string base04
        property string base05
        property string base06
        property string base07
        property string base08
        property string base09
        property string base0A
        property string base0B
        property string base0C
        property string base0D
        property string base0E
        property string base0F
    }

    readonly property SemanticColours semantic: document.semantic
    readonly property PaletteColours palette: document.palette
    readonly property string name: document.theme
    readonly property string variant: document.variant
    readonly property string polarity: document.polarity

    function reload(): void {
        view.reload();
    }

    FileView {
        id: view
        path: Paths.configRoot + "/vogix-desktop/theme.json"
        watchChanges: false
        adapter: document
        onLoadFailed: console.warn("vogix: cannot read", path)
    }
}
