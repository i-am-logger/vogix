import QtQuick
import QtTest
import "../../desktop/Liquid/lib/frame.js" as Frame

// The Liquid frame's ring (VDL2): the window area it leaves is the screen
// less the outer margin and each side's thickness, and its inner corners
// are the chrome radius; the zones each side reserves add up to the same.
TestCase {
    name: "Frame"

    // The Liquid bands at the 1080p reference (LFX15, concept.html:43, :168,
    // :171, flush per :196-197), with the side column's padding (:175).
    readonly property var sides: ({ top: 60, bottom: 76, left: 132, right: 132 })
    readonly property int sidePadding: 16

    function test_inner_area_is_the_screen_less_margin_and_sides(): void {
        const r = Frame.inner(1920, 1080, 8, sides);
        compare(r.x, 140);
        compare(r.y, 68);
        compare(r.width, 1920 - 140 - 140);
        compare(r.height, 1080 - 68 - 84);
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
        compare(Frame.zone(8, sides, "top"), 68);
        compare(Frame.zone(8, sides, "bottom"), 84);
        compare(Frame.zone(8, sides, "left"), 140);
        compare(Frame.zone(8, sides, "right"), 140);
    }

    // The rail's cells get the side column less its padding: 100 at 1080p.
    function test_a_side_cell_is_the_column_less_its_padding(): void {
        compare(Frame.sideInner(sides.right, sidePadding), 100);
    }

}
