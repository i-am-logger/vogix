pragma Singleton
// The Liquid type scale (VDL4): seven roles sized from the type root
// (Metrics.body, desktop.json font.size), each with a weight; the logic is
// lib/type.js. Each role names its family, words or numbers (LFX30),
// set in desktop.json's font.family or font.numbersFamily through Config.
import QtQuick
import Quickshell.Io
import "lib/type.js" as Lib

QtObject {
    id: type

    // The words face (desktop.json font.family), for text set outside a role.
    readonly property string resolvedFamily: Config.fontFamily

    readonly property TypeRole clock: TypeRole { size: Lib.clock.size; weight: Lib.clock.weight; family: Lib.clock.family }
    readonly property TypeRole reading: TypeRole { size: Lib.reading.size; weight: Lib.reading.weight; family: Lib.reading.family }
    readonly property TypeRole title: TypeRole { size: Lib.title.size; weight: Lib.title.weight; family: Lib.title.family }
    readonly property TypeRole body: TypeRole { size: Lib.body.size; weight: Lib.body.weight; family: Lib.body.family }
    readonly property TypeRole caption: TypeRole { size: Lib.caption.size; weight: Lib.caption.weight; family: Lib.caption.family }
    readonly property TypeRole unit: TypeRole { size: Lib.unit.size; weight: Lib.unit.weight; family: Lib.unit.family }
    readonly property TypeRole label: TypeRole { size: Lib.label.size; weight: Lib.label.weight; family: Lib.label.family }
    readonly property list<string> names: Lib.names

    // The type step (TSZ2), read from the file `vogix desktop type-size`
    // writes by rename; px() below is the one place it applies.
    readonly property list<int> steps: Lib.steps
    property int step: 0
    readonly property FileView stepFile: FileView {
        path: Paths.stateRoot + "/" + Lib.stepFile
        watchChanges: true
        onFileChanged: reload()
        onLoaded: type.step = Lib.stepOf(text())
        onLoadFailed: type.step = 0
    }

    function role(name: string): TypeRole {
        return Lib.role(name) === undefined ? null : type[name];
    }


    // The face a role is set in: numbers in font.numbersFamily, words in
    // font.family.
    function face(r: TypeRole): string {
        return r.family === Lib.Families.Numbers ? Config.numbersFamily : Config.fontFamily;
    }
    function px(r: TypeRole, root: real): int {
        return Lib.px(r, root, type.step);
    }

    function numeral(value: real, decimals: int): string {
        return Lib.numeral(value, decimals);
    }
}
