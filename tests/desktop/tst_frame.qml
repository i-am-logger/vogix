import QtQuick
import QtTest
import "../../desktop/Liquid/lib/frame.js" as Frame

// The Liquid frame's ring (VDL2): the window area it leaves is the screen
// less the outer margin and each side's thickness, and its inner corners
// are the chrome radius; the zones each side reserves add up to the same.
TestCase {
    name: "Frame"

    readonly property var sides: ({ top: 40, bottom: 48, left: 64, right: 64 })

    function test_inner_area_is_the_screen_less_margin_and_sides(): void {
        const r = Frame.inner(1920, 1080, 8, sides);
        compare(r.x, 72);
        compare(r.y, 48);
        compare(r.width, 1920 - 72 - 72);
        compare(r.height, 1080 - 48 - 56);
    }

    function test_each_zone_reserves_margin_and_side(): void {
        compare(Frame.zone(8, sides, "top"), 48);
        compare(Frame.zone(8, sides, "right"), 72);
    }

    function test_the_ring_path_has_an_outer_and_an_inner_loop(): void {
        const svg = Frame.ringPath(1920, 1080, 8, sides, 12);
        compare((svg.match(/M/g) ?? []).length, 2);
        verify(svg.indexOf("A 12 12") >= 0);
    }
}
