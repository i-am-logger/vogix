// The Liquid pop-ups (VDL12): the notification history groups by app with
// critical cards pinned above, and the control panel's tiles carry the
// still's words and no font mark (a font mark is what draws an empty square).
import QtQuick
import QtTest
import qs.Panels
import "../../desktop/Notifications/lib/history.js" as History
import "../../desktop/Panels/lib/control.js" as Control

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
}
