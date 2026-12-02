import QtQuick
import QtTest
import qs.Panels
import "../../desktop/Panels/lib/control.js" as Control

// The control panel's tiles and keys (06-control.md: Tiles, Keyboard).
TestCase {
    name: "Control"

    ControlTileSet {
        id: tiles
    }

    // A host with no Wi-Fi and no Bluetooth adapter.
    ControlTileSet {
        id: noRadios
        wifi.present: false
        bluetooth.present: false
    }

    readonly property int firstKey: 1
    readonly property int quietKey: 3
    readonly property int pastTheTiles: 9
    readonly property int tileCount: 8
    readonly property int start: 0

    function test_each_named_tile_is_in_the_order_exactly_once() {
        const named = [tiles.wifi, tiles.bluetooth, tiles.quiet, tiles.night, tiles.awake, tiles.power,
            tiles.theme, tiles.display];
        compare(tiles.order.length, named.length);
        named.forEach(t => compare(Array.from(tiles.order).filter(o => o === t).length, 1, t.name));
    }

    function test_a_number_key_toggles_its_tile_in_the_fixed_order() {
        compare(Control.tileForKey(tiles.order, firstKey), tiles.wifi);
        compare(Control.tileForKey(tiles.order, quietKey), tiles.quiet);
        compare(Control.tileForKey(tiles.order, pastTheTiles), null);
    }

    function test_an_absent_tile_is_not_drawn_and_its_key_does_nothing() {
        compare(Control.drawn(noRadios.order).map(t => t.name), ["quiet", "night", "awake", "power", "theme", "display"]);
        compare(Control.tileForKey(noRadios.order, firstKey), null);
        compare(Control.tileForKey(noRadios.order, quietKey), noRadios.quiet);
    }

    function test_arrows_move_along_rows_and_stop_at_the_edges() {
        compare(Control.moved(tileCount, start, Control.Step.Right), start + 1);
        compare(Control.moved(tileCount, start, Control.Step.Left), start);
        compare(Control.moved(tileCount, start, Control.Step.Up), start);
        compare(Control.moved(tileCount, start, Control.Step.Down), Control.Columns);
        compare(Control.moved(tileCount, Control.Columns, Control.Step.Down), Control.Columns);
    }

    function test_power_steps_through_the_profiles_and_wraps() {
        const profiles = ["power-saver", "balanced", "performance"];
        compare(Control.nextProfile(profiles, "power-saver"), "balanced");
        compare(Control.nextProfile(profiles, "balanced"), "performance");
        compare(Control.nextProfile(profiles, "performance"), "power-saver");
    }

    // Under look liquid the power tile names its profile on the name line and
    // says "power profile" beneath (game-designer, SML1); classic is unchanged.
    function test_liquid_power_tile_names_the_profile() {
        compare(Control.tileTitle(true, "power", "Power profile", "performance"), "Fast");
        compare(Control.tileTitle(true, "power", "Power profile", "power-saver"), "Saver");
        compare(Control.tileTitle(true, "power", "Power profile", "balanced"), "Balanced");
        compare(Control.tileState(true, "power", "Power profile", "balanced"), "power profile");
        compare(Control.tileTitle(false, "power", "Power profile", "balanced"), "Power profile");
        compare(Control.tileState(false, "power", "Power profile", "balanced"), "balanced");
        compare(Control.tileTitle(true, "night", "Night light", "on"), "Night light");
        compare(Control.tileState(true, "night", "Night light", "on"), "on");
    }

    // Under look liquid the panel's title is a plain word in the label role's
    // grey, never the accent (game-designer, CTL1); classic is unchanged.
    function test_liquid_title_is_a_plain_grey_word() {
        compare(Control.title(true), "Control");
        compare(Control.titleRole(true), "muted");
        compare(Control.title(false), "CONTROL");
        compare(Control.titleRole(false), "accent");
    }

    // Under look liquid an off tile keeps a faint rim, an on tile a bright one,
    // and the focus outline shows only once the keyboard is in use (QTR1).
    function test_liquid_rims_and_keyboard_focus() {
        compare(Control.rimAlpha(true), 1);
        compare(Control.rimAlpha(false), Control.OffRim);
        verify(Control.OffRim > 0 && Control.OffRim < 1);
        verify(!Control.focusShown(false, true));
        verify(Control.focusShown(true, true));
        verify(!Control.focusShown(true, false));
    }
}
