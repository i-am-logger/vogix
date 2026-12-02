// The Liquid pop-ups (VDL12): the notification history groups by app with
// critical cards pinned above, and the control panel's tiles carry the
// still's words and no font mark (a font mark is what draws an empty square).
import QtQuick
import QtTest
import qs.Panels
import "../../desktop/Notifications/lib/history.js" as History
import "../../desktop/Panels/lib/control.js" as Control
import "../../desktop/Panels/lib/area.js" as Area
import qs.Geometry

TestCase {
    name: "Popups"

    ControlTileSet {
        id: tiles
    }

    function card(key, appName, at, urgency) {
        return { key: key, appName: appName, at: at, urgency: urgency };
    }

    function test_history_groups_by_app_newest_first() {
        const h = History.grouped([
            card(1, "Calendar", 100, 1), card(2, "vogix", 300, 1), card(3, "Calendar", 200, 1),
            card(4, "Battery", 400, 2), card(5, "firefox", 50, 1)
        ]);
        compare(h.pinned.map(c => c.key), [4]);
        compare(h.groups.map(g => g.appName), ["vogix", "Calendar", "firefox"]);
        compare(h.groups[1].items.map(c => c.key), [3, 1]);
    }

    function test_history_empty() {
        const h = History.grouped([]);
        compare(h.pinned.length, 0);
        compare(h.groups.length, 0);
    }

    function test_tiles_carry_the_still_words() {
        compare(tiles.order.map(t => t.label),
            ["Wi-Fi", "Bluetooth", "Quiet", "Night light", "Stay awake", "Power profile", "Theme", "Display"]);
    }

    function test_tiles_draw_no_font_mark() {
        for (const t of tiles.order)
            compare(t.glyph, undefined, t.name + " carries no font mark");
    }

    function test_a_card_stamps_hours_and_minutes() {
        compare(History.stamp(new Date(2026, 11, 1, 21, 4, 33).getTime()), "21:04");
        compare(History.stamp(new Date(2026, 11, 1, 7, 9, 0).getTime()), "07:09");
        compare(History.stamp(undefined), "--:--");
    }

    function test_the_control_grid_holds_four_equal_tiles() {
        compare(Control.Columns, 4);
        compare(Control.gridWidth(100, 8), 424);
    }

    // LFX18: under look liquid a pop-up stays inside the frame's inner area
    // (the chrome's outer margin plus each band), at the shipped bands and at
    // twice them; the classic look keeps the bars' thicknesses.
    function test_a_liquid_popup_stays_inside_the_frame() {
        for (const k of [1, 2]) {
            const screen = Qt.size(1920 * k, 1080 * k);
            const outer = 0, top = 60 * k, bottom = 76 * k, side = 132 * k;
            const area = Placement.freeArea(screen,
                Area.inset(true, outer, top, 24), Area.inset(true, outer, bottom, 24),
                Area.inset(true, outer, side, 24), Area.inset(true, outer, side, 24));
            for (const popup of [Qt.size(440 * k, 300 * k), Qt.size(4000, 3000)]) {
                const o = Placement.popupOrigin("", Qt.rect(0, 0, 0, 0), popup, area);
                verify(o.x >= outer + side && o.y >= outer + top, "scale " + k + ": the origin is inside");
                verify(Math.min(o.x + popup.width, area.x + area.width) <= screen.width - outer - side,
                    "scale " + k + ": the right edge is inside the frame");
            }
        }
        compare(Area.inset(false, 0, 60, 24), 24);
    }

    // LFX24: an "on" tile is greys only, a light foreground tint over the
    // glass; an "off" tile is the plain glass.
    function test_an_on_tile_is_a_light_tint() {
        compare(Control.tileTint(true), 0.1);
        compare(Control.tileTint(false), 0);
    }

    // Under look liquid a card carries no lifetime bar (game-designer, SML1).
    function test_liquid_cards_carry_no_lifetime_bar() {
        verify(!History.lifetimeBar(true, 5000));
        verify(History.lifetimeBar(false, 5000));
        verify(!History.lifetimeBar(false, 0));
    }
}
