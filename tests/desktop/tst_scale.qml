import QtQuick
import QtTest
import "../../desktop/Vogix/lib/scale.js" as Scale

// The scaling model (#153): the floating surfaces, sized in units, fit every
// output they can land on, and a hairline is one device pixel at any scale.
TestCase {
    name: "Scale"

    // A reference root for these cases; the shipped one lives in defaults.nix.
    readonly property int tunedAt: 20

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
        compare(Scale.px(440, tunedAt, tunedAt), 440);
        compare(Scale.px(10, tunedAt, tunedAt), 10);
        compare(Scale.px(400, 16, tunedAt), 320);
    }

    function test_surfaces_fit_every_output() {
        for (const o of outputs) {
            const logical = o.width / o.dpr;
            for (const name in surfaces) {
                const content = Scale.px(surfaces[name], tunedAt, tunedAt);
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
        compare(Scale.barThickness("fixed", 40, tunedAt, tunedAt), 40);
        compare(Scale.barThickness("fixed", 40, 28, tunedAt), 40);
    }

    function test_unset_bar_size_follows_the_type_root() {
        compare(Scale.barThickness("tuned", 96, tunedAt, tunedAt), 96);
        compare(Scale.barThickness("tuned", 128, 16, tunedAt), 102);
        compare(Scale.barThickness("tuned", 114, 28, tunedAt), 160);
    }

    // A bar's thickness at the document's own type root: a set size as given,
    // an unset one (0) the tuned thickness at that root.
    function test_bars_resolve_their_thickness_at_the_document_root() {
        compare(Scale.barThickness("tuned", 96, tunedAt, tunedAt), 96);
        compare(Scale.barThickness("fixed", 40, tunedAt, tunedAt), 40);
        compare(Scale.barThickness("tuned", 96, 16, tunedAt), 77);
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
