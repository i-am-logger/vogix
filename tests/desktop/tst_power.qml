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

    function test_watts_history_keeps_its_length_and_gaps() {
        const full = Power.pushHistory([1, 2, 3], 4, 3);
        compare(full.length, 3, "POWER-HISTORY grows past its length");
        compare(full[2], 4, "POWER-HISTORY the newest sample isn't last");
        compare(full[0], 2, "POWER-HISTORY the oldest sample wasn't dropped");
        const gap = Power.pushHistory([1], NaN, 3);
        compare(gap.length, 2, "POWER-HISTORY an unreadable sample left no gap");
        verify(isNaN(gap[1]), "POWER-HISTORY an unreadable sample drawn as a value");
    }

    function test_part_temperature_input() {
        compare(Power.parseTemperatureInput('{"power":null,"temperature":"/h/temp2_input"}'), "/h/temp2_input", "PART-TEMPERATURE the input wasn't read");
        compare(Power.parseTemperatureInput('{"power":null,"temperature":null}'), "", "PART-TEMPERATURE a part with no channel read as present");
        compare(Power.parseTemperatureInput("null"), "", "PART-TEMPERATURE an absent part read as present");
    }
}
