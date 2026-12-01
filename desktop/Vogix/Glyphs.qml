pragma Singleton
// The named marks (VDL4), each an SVG path in a 24-unit box that
// Components/Glyph strokes; the data is lib/glyphs.js.
import QtQuick
import "lib/glyphs.js" as Lib

QtObject {
    readonly property real box: Lib.box
    readonly property real stroke: Lib.stroke
    readonly property list<string> names: Lib.names

    function path(name: string): string {
        return Lib.path(name);
    }
}
