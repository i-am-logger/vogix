import QtQuick
import QtTest
import "../../desktop/Vogix/lib/levels.js" as Levels

// The theme's levels (MT1b3b, decisions/0247): theme.json's `levels` arrays
// become colours once, level j of a scale is entry j + steps, and an index
// outside -steps..+steps, a fractional one or an unknown scale paints loud
// magenta, so a bad index is seen on screen, never hidden.
TestCase {
    name: "Levels"

    // Two steps either side: five entries per scale, level -2 first.
    readonly property int steps: 2
    readonly property list<string> active: ["#000010", "#000020", "#000030", "#000040", "#000050"]
    readonly property color magenta: Levels.OUT_OF_RANGE

    // Level j paints the out-of-range colour; a lookup that returns nothing fails here, named.
    function paintsMagenta(colours: list<color>, steps: int, j: real): bool {
        const got = Levels.at(colours, steps, j);
        return got !== undefined && Qt.colorEqual(got, magenta);
    }

    function test_each_array_becomes_colours(): void {
        const colours = Levels.colours(active);
        compare(colours.length, 5);
        verify(Qt.colorEqual(colours[0], "#000010"), "MARK-MT1B3B colours");
    }

    function test_level_j_is_entry_j_plus_steps(): void {
        const colours = Levels.colours(active);
        verify(Qt.colorEqual(Levels.at(colours, steps, -2), "#000010"), "MARK-MT1B3B -2");
        verify(Qt.colorEqual(Levels.at(colours, steps, 0), "#000030"), "MARK-MT1B3B 0");
        verify(Qt.colorEqual(Levels.at(colours, steps, 2), "#000050"), "MARK-MT1B3B +2");
    }

    function test_an_index_out_of_range_paints_magenta(): void {
        const colours = Levels.colours(active);
        for (const j of [3, -3, 10, 0.5]) {
            verify(paintsMagenta(colours, steps, j), "MARK-MT1B3B out of range " + j);
        }
    }

    function test_a_scale_without_levels_paints_magenta(): void {
        verify(paintsMagenta(Levels.colours([]), steps, 0), "MARK-MT1B3B empty");
        verify(paintsMagenta(Levels.colours(active), 0, 0), "MARK-MT1B3B no steps");
    }
}
