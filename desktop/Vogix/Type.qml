pragma Singleton
// The Liquid type scale (VDL4): seven roles sized from the type root
// (Metrics.body, desktop.json font.size), each with a weight; the logic is
// lib/type.js. Inter is the family; until it is installed, fontconfig's
// sans-serif is the named fallback.
import QtQuick
import "lib/type.js" as Lib

QtObject {
    id: type

    readonly property string family: Lib.family
    // fontconfig's generic family, which always resolves to an installed face.
    readonly property string fallbackFamily: "sans-serif"
    readonly property string resolvedFamily: Qt.fontFamilies().indexOf(family) >= 0 ? family : fallbackFamily

    readonly property TypeRole clock: TypeRole { size: Lib.clock.size; weight: Lib.clock.weight }
    readonly property TypeRole reading: TypeRole { size: Lib.reading.size; weight: Lib.reading.weight }
    readonly property TypeRole title: TypeRole { size: Lib.title.size; weight: Lib.title.weight }
    readonly property TypeRole body: TypeRole { size: Lib.body.size; weight: Lib.body.weight }
    readonly property TypeRole caption: TypeRole { size: Lib.caption.size; weight: Lib.caption.weight }
    readonly property TypeRole unit: TypeRole { size: Lib.unit.size; weight: Lib.unit.weight }
    readonly property TypeRole label: TypeRole { size: Lib.label.size; weight: Lib.label.weight }
    readonly property list<string> names: Lib.names

    function role(name: string): TypeRole {
        return Lib.role(name) === undefined ? null : type[name];
    }

    function px(r: TypeRole, root: real): int {
        return Lib.px(r, root);
    }

    function numeral(value: real, decimals: int): string {
        return Lib.numeral(value, decimals);
    }
}
