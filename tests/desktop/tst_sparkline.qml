// The shared sparkline breaks at a gap (NaN: no reading was taken at that
// step) and never joins across it.
import QtQuick
import QtTest
import "../../desktop/Components/lib/sparkline.js" as Sparkline

TestCase {
    name: "Sparkline"

    function test_breaks_at_a_gap() {
        const split = Sparkline.runs([0.1, 0.2, NaN, 0.3, 0.4]);
        compare(split.length, 2, "SPARKLINE-GAP the line joins across a gap");
        compare(split[1].first, 3, "SPARKLINE-GAP the run after a gap moved");
        compare(split[1].values, [0.3, 0.4], "SPARKLINE-GAP a gap drawn as a value");
        compare(Sparkline.runs([0.5, 0.6]).length, 1, "SPARKLINE-GAP a whole history broke");
    }

    function test_leading_trailing_and_lone() {
        const leading = Sparkline.runs([NaN, 0.1, 0.2]);
        compare(leading.length, 1, "SPARKLINE-LEADING a leading gap drew");
        compare(leading[0].first, 1, "SPARKLINE-LEADING the run didn't start after the gap");
        compare(Sparkline.runs([0.1, 0.2, NaN])[0].values, [0.1, 0.2], "SPARKLINE-TRAILING a trailing gap drew");
        const lone = Sparkline.runs([0.1, 0.2, NaN, 0.5, NaN, 0.3, 0.4]);
        compare(lone.map(run => run.first), [0, 5], "SPARKLINE-LONE a lone point between gaps drew");
        compare(Sparkline.runs([NaN, NaN]).length, 0, "SPARKLINE-LONE an all-gap history drew");
    }
}
