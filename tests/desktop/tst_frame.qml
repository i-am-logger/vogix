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

    // Nothing the frame draws enters the reserved area (LFX8): its shadow is
    // masked to a hole exactly the window area, side by side.
    function test_the_shadow_hole_is_the_reserved_area(): void {
        const hole = Frame.shadowHole(1920, 1080, 8, sides);
        compare(hole.x, Frame.zone(8, sides, "left"));
        compare(hole.y, Frame.zone(8, sides, "top"));
        compare(1920 - hole.x - hole.width, Frame.zone(8, sides, "right"));
        compare(1080 - hole.y - hole.height, Frame.zone(8, sides, "bottom"));
    }

    function test_each_zone_reserves_margin_and_side(): void {
        compare(Frame.zone(8, sides, "top"), 48);
        compare(Frame.zone(8, sides, "right"), 72);
    }

}
