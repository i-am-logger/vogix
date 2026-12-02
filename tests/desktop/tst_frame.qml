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


    // The side dock (FV4): the sidebar sits beside the rail from the top bar
    // to the deck, `dock` wide, mirrored left and right; docking an edge
    // widens that edge's zone by the dock, so tiled windows give way. The
    // width is the test's own: where it lives is settled elsewhere.
    readonly property int dock: 400

    function test_dock_region_sits_beside_the_rail(): void {
        const l = Frame.dockRect(1920, 1080, 8, sides, "left", dock);
        compare(l.x, 140);
        compare(l.y, 68);
        compare(l.width, 400);
        compare(l.height, 1080 - 68 - 84);
        const r = Frame.dockRect(1920, 1080, 8, sides, "right", dock);
        compare(r.x, 1920 - 140 - 400);
        compare(r.y, 68);
        compare(r.width, 400);
        compare(r.height, l.height);
    }

    function test_docking_widens_the_zone(): void {
        const docked = Frame.withDock(sides, dock, ["left"]);
        compare(Frame.zone(8, docked, "left"), 8 + 132 + 400);
        compare(Frame.zone(8, docked, "right"), 8 + 132);
        compare(Frame.inner(1920, 1080, 8, docked).x, 540);
        compare(Frame.inner(1920, 1080, 8, docked).width, 1920 - 540 - 140);
        compare(Frame.zone(8, Frame.withDock(sides, dock, []), "left"), 8 + 132);
    }

    // The bar form (FV17): an app docked in the bar takes its edge's slot, at
    // the designer's figures (aca1/desk/accounts.js:197): on the deck 400 wide,
    // ending 70 before its right end, 62 high centred in its band; at a rail's
    // foot 92 wide centred in its column, 170 high, 6 above the rail's end (FV21).
    readonly property var bar: ({ deckWidth: 400, deckHeight: 62, deckEnd: 70, railWidth: 92, railHeight: 170, railFoot: 6 })

    function test_bar_slot_sits_at_its_edge(): void {
        const b = Frame.barRect(1920, 1080, 8, sides, "bottom", bar);
        compare(b.x, 140 + 1640 - 70 - 400);
        compare(b.y, 68 + 928 + 7);
        compare(b.width, 400);
        compare(b.height, 62);
        const l = Frame.barRect(1920, 1080, 8, sides, "left", bar);
        compare(l.x, 8 + 20);
        compare(l.y, 68 + 928 - 6 - 170);
        compare(l.width, 92);
        compare(l.height, 170);
        const r = Frame.barRect(1920, 1080, 8, sides, "right", bar);
        compare(r.x, 140 + 1640 + 20);
        compare(r.y, l.y);
        compare(r.width, 92);
        compare(r.height, 170);
    }

    // The frame's holes (FV18): where an app holds a bar slot the frame draws
    // nothing and takes no input; one rect per held edge, none when none.
    function test_held_bar_slots_are_holes(): void {
        compare(Frame.barHoles(1920, 1080, 8, sides, bar, []).length, 0);
        const holes = Frame.barHoles(1920, 1080, 8, sides, bar, ["bottom", "left"]);
        compare(holes.length, 2);
        compare(holes[0].x, Frame.barRect(1920, 1080, 8, sides, "bottom", bar).x);
        compare(holes[1].y, Frame.barRect(1920, 1080, 8, sides, "left", bar).y);
    }
}
