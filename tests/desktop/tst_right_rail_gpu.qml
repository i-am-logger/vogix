import QtQuick
import QtTest
import "../../desktop/Liquid/right/lib/right.js" as Right
import "../../desktop/Services/lib/power.js" as Power

// The GPU row (RRD6, architect's call): it shows when its use or its
// temperature is present, hiding only the absent part, and hides only when
// both are absent.
TestCase {
    name: "RightRailGpu"

    readonly property bool noUse: false
    readonly property bool use: true

    function test_a_temperature_only_host_shows_the_row() {
        verify(Right.shown(noUse, Power.State.Value));
        verify(Right.shown(noUse, Power.State.Unreadable));
    }

    function test_use_alone_shows_the_row() {
        verify(Right.shown(use, Power.State.Absent));
    }

    function test_both_absent_hides_the_row() {
        verify(!Right.shown(noUse, Power.State.Absent));
    }
}
