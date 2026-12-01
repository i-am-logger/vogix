import QtQuick
import QtTest
import "../../desktop/Liquid/left/lib/rail.js" as Rail

// The left rail's readouts (gap page, "Left rail"): a level in dB beneath
// each meter, written "−11 dB" with a true minus, rounded to whole dB, and
// the floor while the meter's monitor isn't capturing.
TestCase {
    name: "LeftRail"

    readonly property real floorDb: -40
    readonly property real quietDb: -11.4
    readonly property real loudDb: -0.3
    readonly property real notCapturing: NaN

    function test_a_level_reads_in_whole_dB_with_a_true_minus() {
        compare(Rail.readout(quietDb, floorDb), "−11 dB");
    }

    function test_full_scale_reads_0_dB_without_a_sign() {
        compare(Rail.readout(loudDb, floorDb), "0 dB");
    }

    function test_below_the_floor_reads_the_floor() {
        compare(Rail.readout(floorDb - 6, floorDb), "−40 dB");
    }

    function test_a_meter_not_capturing_reads_the_floor() {
        compare(Rail.readout(notCapturing, floorDb), "−40 dB");
    }

    function test_the_widest_readout_is_the_floor() {
        compare(Rail.widest(floorDb), "−40 dB");
    }
}
