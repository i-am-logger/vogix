// The power supply's reading (Services/lib/power.js, row 6b): the resolver's
// output and the hwmon inputs, typed; a missing or broken value is never 0.
import QtQuick
import QtTest
import "../../desktop/Services/lib/power.js" as Power

TestCase {
    name: "Power"

    function test_inputs() {
        compare(Power.parseInputs('{"power":"/h/power1_input","temperature":"/h/temp1_input"}'),
            { power: "/h/power1_input", temperature: "/h/temp1_input" }, "POWER-INPUTS both");
        compare(Power.parseInputs('{"power":"/h/power1_input","temperature":null}'),
            { power: "/h/power1_input", temperature: "" }, "POWER-INPUTS no temperature");
        compare(Power.parseInputs("null"), null, "POWER-INPUTS absent");
        compare(Power.parseInputs("{"), null, "POWER-INPUTS broken");
    }

    function test_watts_and_degrees() {
        compare(Power.watts("290000000\n"), 290, "POWER-WATTS microwatts");
        verify(isNaN(Power.watts("")), "POWER-WATTS empty read as a number");
        verify(isNaN(Power.watts("abc")), "POWER-WATTS text read as a number");
        compare(Power.celsius("38000\n"), 38, "POWER-CELSIUS millidegrees");
        compare(Power.celsius("-5000"), -5, "POWER-CELSIUS below zero");
        verify(isNaN(Power.celsius("x")), "POWER-CELSIUS text read as a number");
    }

    function test_samples_only_leased_and_unlocked() {
        verify(Power.shouldSample(true, 1, false), "POWER-SAMPLE a leased, unlocked supply isn't read");
        verify(!Power.shouldSample(true, 1, true), "POWER-SAMPLE read while locked");
        verify(!Power.shouldSample(true, 0, false), "POWER-SAMPLE read with no lease");
        verify(!Power.shouldSample(false, 1, false), "POWER-SAMPLE read before its inputs resolved");
    }
}
