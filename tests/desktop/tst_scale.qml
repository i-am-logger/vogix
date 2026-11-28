import QtQuick
import QtTest
import "../../desktop/Vogix/lib/scale.js" as Scale

// The scaling model (#153): the floating surfaces, sized in units, fit every
// output they can land on, and a hairline is one device pixel at any scale.
TestCase {
    name: "Scale"

    // Each surface's content width in units (Metrics.u * n), as the shell
    // sizes it: panel, notification card, polkit dialog, lock box, OSD,
    // power menu.
    readonly property var surfaces: ({ panel: 95, card: 110, polkit: 110, lock: 80, osd: 70, power: 75 })
    // Outputs as Hyprland scales them: physical width and scale.
    readonly property var outputs: [
        { name: "1080p@1", width: 1920, dpr: 1 },
        { name: "1440p@1.25", width: 2560, dpr: 1.25 },
        { name: "4K@1.5", width: 3840, dpr: 1.5 },
        { name: "4K@2", width: 3840, dpr: 2 },
        { name: "narrow@1", width: 400, dpr: 1 }
    ]

    function test_surfaces_fit_every_output() {
        const u = Scale.unit(16);
        for (const o of outputs) {
            const logical = o.width / o.dpr;
            for (const name in surfaces) {
                const content = u * surfaces[name];
                const w = Scale.fit(content, logical, 0.9);
                verify(w <= logical * 0.9, o.name + " " + name + ": " + w + " > " + logical * 0.9);
                if (content <= logical * 0.9)
                    compare(w, content, o.name + " " + name + " keeps its content width");
            }
        }
    }

    function test_narrow_output_clamps() {
        compare(Scale.fit(440, 400, 0.9), 360);
    }

    function test_unknown_output_keeps_content() {
        compare(Scale.fit(440, 0, 0.9), 440);
    }

    function test_unit_follows_the_type_root() {
        compare(Scale.unit(16), 4);
        compare(Scale.unit(20), 5);
    }

    function test_hairline_is_one_device_pixel() {
        for (const o of outputs)
            compare(Scale.hairline(o.dpr) * o.dpr, 1, o.name);
        compare(Scale.hairline(0), 1);
    }
}
