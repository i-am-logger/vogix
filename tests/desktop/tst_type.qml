// The Liquid type scale and the marks (VDL4): every role is sized from the
// type root with a weight, numerals carry no zero padding, and every mark the
// Liquid still shows is a drawn path, never a font codepoint.
import QtQuick
import QtTest
import "../../desktop/Vogix/lib/type.js" as Type
import "../../desktop/Vogix/lib/glyphs.js" as Glyphs
import "../../desktop/Osd/pill.js" as Pill

TestCase {
    name: "Type"

    readonly property var roles: ["clock", "reading", "title", "body", "caption", "unit", "label"]

    function test_every_role_has_a_size_and_a_weight() {
        for (const r of roles) {
            verify(Type[r] !== undefined, r + " is a role");
            verify(Type[r].size > 0, r + " has a size");
            verify(Type[r].weight > 0, r + " has a weight");
        }
        // LFX30: each role names its family from a closed pair.
        for (const r of roles)
            verify([Type.Families.Words, Type.Families.Numbers].indexOf(Type[r].family) >= 0, r + " names words or numbers");
        compare(Type.reading.family, Type.Families.Numbers);
        compare(Type.reading.weight, 600);
        compare(Type.clock.family, Type.Families.Words);
        compare(Type.body.family, Type.Families.Words);
        compare(Type.names, roles);
        compare(Type.role("no-such-role"), undefined);
    }

    function test_clock_is_largest_and_light() {
        for (const r of roles)
            verify(Type.px(Type.clock, 21) >= Type.px(Type[r], 21), "the clock is at least " + r);
        compare(Type.clock.weight, Font.Light);
        verify(Type.px(Type.unit, 21) < Type.px(Type.reading, 21), "a unit is smaller than its reading");
        verify(Type.px(Type.label, 21) < Type.px(Type.body, 21), "a label is smaller than body text");
    }

    function test_sizes_follow_the_root() {
        compare(Type.px(Type.body, 21), 21);
        verify(Type.px(Type.clock, 42) > Type.px(Type.clock, 21));
    }

    function test_numerals_have_no_zero_padding() {
        compare(Type.numeral(3, 0), "3");
        compare(Type.numeral(41.6, 0), "42");
        compare(Type.numeral(-11.04, 1), "-11.0");
        compare(Type.numeral(608, 0), "608");
    }


    function test_the_pill_names_a_drawn_mark() {
        for (const [kind, muted] of [["volume", false], ["volume", true], ["brightness", false]])
            verify(Glyphs.names.indexOf(Pill.glyph(kind, muted)) >= 0, kind + (muted ? " muted" : "") + " is a drawn mark");
        compare(Pill.glyph("unknown", false), "");
    }
    function test_every_mark_of_the_still_is_drawn() {
        const still = ["launcher", "menu", "power", "bell", "speaker", "speaker-muted", "microphone",
            "microphone-muted", "wifi", "contrast", "sun", "moon", "cloud", "rain", "snow", "disk"];
        for (const m of still)
            verify(Glyphs.names.indexOf(m) >= 0, m + " is named");
        for (const m of Glyphs.names) {
            const p = Glyphs.path(m);
            verify(/^M[-0-9. ,MmLlHhVvCcSsQqTtAaZz]+$/.test(p), m + " is an SVG path: " + p);
        }
        compare(Glyphs.path("no-such-mark"), "");
    }

    // The type step (TSZ2): a closed set of five, -2 to +2; absent or out of
    // range reads as step 0, his configured size exactly.
    function test_type_step() {
        compare(Type.steps, [-2, -1, 0, 1, 2]);
        compare(Type.stepOf("1\n"), 1);
        compare(Type.stepOf("-2"), -2);
        compare(Type.stepOf(""), 0);
        compare(Type.stepOf("3"), 0);
        compare(Type.stepOf("1.5"), 0);
        compare(Type.stepOf("big"), 0);
        compare(Type.px(Type.body, 20, 0), Type.px(Type.body, 20));
        verify(Type.px(Type.body, 20, 1) > Type.px(Type.body, 20, 0));
        verify(Type.px(Type.body, 20, -1) < Type.px(Type.body, 20, 0));
    }
}
