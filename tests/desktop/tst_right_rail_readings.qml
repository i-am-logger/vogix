import QtQuick
import QtTest
import "../../desktop/Liquid/right/lib/right.js" as Right
import "../../desktop/Services/lib/power.js" as Power

// The right rail's new readings (RRD2, right-rail-readings.md): a reading is
// present, absent or unreadable; absent hides its part, unreadable says so,
// never a default; a Watts history scales to its own peak, never a percent
// scale; the rail holds every reading it draws, all released on lock.
TestCase {
    name: "RightRailReadings"

    readonly property real warm: 58.4
    readonly property real drawing: 289.6
    readonly property real low: 150
    readonly property real high: 600
    readonly property real gap: NaN

    function test_a_temperature_in_each_state() {
        compare(Right.temperature(Power.State.Value, warm), "58 °C");
        compare(Right.temperature(Power.State.Absent, warm), "");
        compare(Right.temperature(Power.State.Unreadable, NaN), Right.Unreadable);
    }

    function test_power_in_each_state() {
        compare(Right.watts(Power.State.Value, drawing), "290");
        compare(Right.watts(Power.State.Absent, drawing), "");
        compare(Right.watts(Power.State.Unreadable, NaN), Right.Unreadable);
    }

    function test_a_watts_history_scales_to_its_own_peak() {
        const scaled = Right.toPeak([low, gap, high]);
        compare(scaled[0], low / high);
        verify(Number.isNaN(scaled[1]));
        compare(scaled[2], 1);
        compare(Right.toPeak([gap, gap]).length, 2);
    }

    function test_the_rail_holds_the_new_readings() {
        for (const key of ["power", "gpuTemperature", "memoryTemperature"])
            verify(Right.Readings.includes(key), key + " is not held by the rail");
    }
}
