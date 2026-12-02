import QtQuick
import QtTest
import "../../desktop/Liquid/right/lib/right.js" as Right

// Uptime the short way (UPT1, game designer): under an hour, minutes only,
// "1 min"; from an hour up, hours and minutes, and days and hours from a day.
TestCase {
    name: "RightRailUptime"

    readonly property int minute: 60
    readonly property int hour: 60 * minute

    function test_under_an_hour_is_minutes_only() {
        const parts = Right.uptime(minute);
        compare(parts.values, ["1"]);
        compare(parts.units, ["min"]);
        compare(Right.uptime(59 * minute).values, ["59"]);
    }

    function test_from_an_hour_it_is_hours_and_minutes() {
        const parts = Right.uptime(hour);
        compare(parts.values, ["1", "00"]);
        compare(parts.units, ["h", "min"]);
    }
}
