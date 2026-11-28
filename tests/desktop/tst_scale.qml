import QtQuick
import QtTest
import "../../desktop/Vogix/lib/scale.js" as Scale

// The scaling model (#153): the floating surfaces, sized in units, fit every
// output they can land on, and a hairline is one device pixel at any scale.
TestCase {
    name: "Scale"

    // Each surface's content width as tuned at the shipped type root
    // (Metrics.px(n)): panel, notification card, polkit dialog, lock box,
    // OSD, power menu, launcher.
    readonly property var surfaces: ({ panel: 380, card: 440, polkit: 440, lock: 320, osd: 280, power: 300, launcher: 640 })
    // Outputs as Hyprland scales them: physical width and scale. 1080p at
    // scale 1 is the smallest output vogix supports (decision 0193).
    readonly property var outputs: [
        { name: "1080p@1", width: 1920, dpr: 1 },
        { name: "1440p@1.25", width: 2560, dpr: 1.25 },
        { name: "4K@1.5", width: 3840, dpr: 1.5 },
        { name: "4K@2", width: 3840, dpr: 2 }
    ]

    // At the shipped type root a tuned size is exactly what it was tuned at,
    // so moving to units changes nothing a host sees; another root scales it.
    function test_tuned_sizes_hold_at_the_shipped_root() {
        compare(Scale.px(440, Scale.REF_BODY), 440);
        compare(Scale.px(10, Scale.REF_BODY), 10);
        compare(Scale.px(420, 16), 320);
    }

    function test_surfaces_fit_every_output() {
        for (const o of outputs) {
            const logical = o.width / o.dpr;
            for (const name in surfaces) {
                const content = Scale.px(surfaces[name], Scale.REF_BODY);
                const w = Scale.fit(content, logical, 0.9);
                verify(w <= logical * 0.9, o.name + " " + name + ": " + w + " > " + logical * 0.9);
                if (content <= logical * 0.9)
                    compare(w, content, o.name + " " + name + " keeps its content width");
            }
        }
    }

    // A set bars.<edge>.size is px as given at any type root; unset, the
    // edge's tuned thickness is itself at the shipped root and scales with it.
    function test_set_bar_size_wins() {
        compare(Scale.barThickness(40, 96, Scale.REF_BODY), 40);
        compare(Scale.barThickness(40, 96, 28), 40);
    }

    function test_unset_bar_size_follows_the_type_root() {
        compare(Scale.barThickness(undefined, 96, Scale.REF_BODY), 96);
        compare(Scale.barThickness(null, 128, 16), 98);
        compare(Scale.barThickness(undefined, 114, 28), 152);
    }

    // desktop.json's bars with each thickness resolved into `size` at the
    // document's own type root, so no reader can size a bar from another one.
    function test_bars_resolve_their_thickness_at_the_document_root() {
        const bars = { top: { enable: true, tunedSize: 96 }, right: { enable: true, tunedSize: 114, size: 40 } };
        const shipped = Scale.resolveBars(bars, Scale.REF_BODY);
        compare(shipped.top.size, 96);
        compare(shipped.right.size, 40);
        compare(shipped.top.enable, true);
        compare(Scale.resolveBars(bars, 16).top.size, 73);
        verify(bars.top.size === undefined, "the document itself is not changed");
    }

    // Content wider than k of the smallest supported output is clamped to it.
    function test_wide_content_clamps_on_1080p() {
        compare(Scale.fit(2000, 1920, 0.9), 1728);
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
