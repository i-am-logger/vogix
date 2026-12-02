import QtQuick
import QtTest
import "../../desktop/AppKind/Place.js" as Place
import "../../desktop/Liquid/lib/frame.js" as Frame

// The pop-up over the bar form (FV19): its place carries both rects, `rect`
// (the pop-up) and `anchor` (the bar form, required for a pop-up and refused
// elsewhere), and on the bottom edge it is centred on the bar form, `gap`
// above the deck's top edge, inside the window area.
TestCase {
    name: "Popup"

    readonly property var sides: ({ top: 60, bottom: 76, left: 132, right: 132 })
    readonly property var bar: ({ deckWidth: 400, deckHeight: 62, deckEnd: 70, railWidth: 92, railHeight: 170, railFoot: 6 })
    readonly property var popup: ({ width: 420, height: 286, gap: 14 })

    function place(placement: string, extra: var): string {
        return JSON.stringify(Object.assign({ schema: 1, app: "demo", serial: 2, placement: placement, screen: "Virtual-1", edge: "bottom", rect: { x: 1, y: 2, w: 3, h: 4 } }, extra));
    }

    function test_a_popup_carries_its_anchor(): void {
        verify(Place.parse(place("popup", { anchor: { x: 1310, y: 1000, w: 400, h: 68 } }), "demo").ok);
        verify(!Place.parse(place("popup", {}), "demo").ok);
        verify(!Place.parse(place("docked-bar", { anchor: { x: 1, y: 2, w: 3, h: 4 } }), "demo").ok);
        const written = JSON.parse(Place.encode({ app: "demo", serial: 2, placement: "popup", screen: "Virtual-1", edge: "bottom", rect: { x: 1, y: 2, w: 3, h: 4 }, anchor: { x: 5, y: 6, w: 7, h: 8 } }));
        compare(written.anchor.x, 5);
    }

    function test_bottom_popup_sits_over_its_bar_form(): void {
        const b = Frame.barRect(1920, 1080, 8, sides, "bottom", bar);
        const p = Frame.popupRect(1920, 1080, 8, sides, "bottom", b, popup);
        compare(p.width, 420);
        compare(p.height, 286);
        compare(p.x + p.width / 2, b.x + b.width / 2);
        compare(p.y + p.height, 68 + 928 - 14);
    }

    function test_bottom_popup_stays_inside_the_window_area(): void {
        const p = Frame.popupRect(1920, 1080, 8, sides, "bottom", { x: 1600, y: 1000, width: 400, height: 68 }, popup);
        compare(p.x + p.width, 140 + 1640);
    }

    // Left and right (FV23, the designer's figures at 1080p): beside the
    // rail, `gap` in from the inner area's edge, bottom edges level with the
    // bar form's, clamped inside the inner area.
    function test_side_popups_sit_beside_the_rail(): void {
        for (const edge of ["left", "right"]) {
            const b = Frame.barRect(1920, 1080, 0, sides, edge, bar);
            const p = Frame.popupRect(1920, 1080, 0, sides, edge, b, popup);
            compare(p.x, edge === "left" ? 146 : 1354, "POPUP-SIDE " + edge + " x");
            compare(p.width, 420);
            compare(p.height, 286);
            compare(p.y + p.height, b.y + b.height, "POPUP-SIDE " + edge + " bottom edges level");
        }
    }

    function test_side_popup_stays_inside_the_window_area(): void {
        const p = Frame.popupRect(1920, 1080, 0, sides, "left", { x: 40, y: 70, width: 92, height: 170 }, popup);
        compare(p.y, 60, "POPUP-SIDE clamped to the inner area's top");
    }
}
