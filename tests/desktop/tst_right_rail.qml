import QtQuick
import QtTest
import "../../desktop/Liquid/right/lib/right.js" as Right

// The right rail's numbers (gap page, "Right rail"): whole numbers with no
// leading zeros, a large value and a small unit, nothing for a reading the
// host lacks, and uptime in days and hours (minutes under a day).
TestCase {
    name: "RightRail"

    readonly property real quarter: 0.032
    readonly property real full: 1
    readonly property real absent: NaN
    readonly property real cpuCelsius: 58.4
    readonly property real psuWatts: 289.6
    readonly property int minute: 60
    readonly property int hour: 60 * minute
    readonly property int day: 24 * hour

    function test_a_percent_has_no_leading_zeros() {
        compare(Right.percent(quarter), "3");
        compare(Right.percent(full), "100");
    }

    function test_an_absent_reading_shows_nothing() {
        compare(Right.percent(absent), "");
        compare(Right.whole(absent), "");
        compare(Right.celsius(absent), "");
    }

    function test_watts_and_degrees_are_whole() {
        compare(Right.whole(psuWatts), "290");
        compare(Right.celsius(cpuCelsius), "58 °C");
    }

    function test_uptime_is_days_and_hours() {
        const parts = Right.uptime(3 * day + 7 * hour + 5 * minute);
        compare(parts.values, ["3", "07"]);
        compare(parts.units, ["d", "h"]);
    }

    function test_under_a_day_uptime_is_hours_and_minutes() {
        const parts = Right.uptime(7 * hour + 5 * minute);
        compare(parts.values, ["7", "05"]);
        compare(parts.units, ["h", "min"]);
    }

    function test_free_is_what_is_not_used() {
        compare(Right.percent(Right.free(0.61)), "39");
        compare(Right.free(absent), absent);
    }
}
