import QtQuick
import QtTest
import "../../desktop/Liquid/left/lib/rail.js" as Rail
import "../../desktop/Liquid/lib/frame.js" as Frame
import "chrome.js" as Chrome

// The left rail's meters fill its cell as the prototype draws them
// (concept.html:316, :344, :31-32, LFX23): in the 100 px cell a bar is 16 px,
// the stereo pair 8 px apart, the dB number 22 px over a 12 px unit and an
// 11 px label, all following the cell's width from desktop.json's chrome.
TestCase {
    name: "LeftRailSizes"

    readonly property int cell: Frame.sideInner(Chrome.frameSide, Chrome.frameSidePadding)
    readonly property real floorDb: -40
    readonly property real quietDb: -11.4

    function test_the_meters_follow_the_cell() {
        const sizes = Rail.sizes(cell);
        compare(cell, 100);
        compare(sizes.bar, 16);
        compare(sizes.pairGap, 8);
        compare(sizes.number, 22);
        compare(sizes.unit, 12);
        compare(sizes.label, 11);
    }

    function test_half_the_cell_halves_the_meters() {
        compare(Rail.sizes(cell / 2).bar, 8);
    }

    function test_the_number_and_its_unit_are_apart() {
        compare(Rail.number(quietDb, floorDb), "−11");
        compare(Rail.number(NaN, floorDb), "−40");
        compare(Rail.Unit, "dB");
    }
}
