import QtQuick
import QtTest
import "../../desktop/Liquid/deck/deck.js" as Deck
import "../../desktop/Osd/pill.js" as Pill

// The Liquid deck (VDL11): the track line shows only a playing track, as
// plain text; the scope's trace spans its box with the flat line at rest;
// the power button is centred on the left rail's axis; the volume pill's
// fill and number follow the Osd value, with no gauge for -1.
TestCase {
    name: "Deck"

    readonly property var playing: ({ isPlaying: true, trackTitle: " Weightless ", trackArtist: "Marconi Union" })

    function test_a_playing_track_gives_its_title_and_artist(): void {
        const line = Deck.track(playing);
        compare(line.title, "Weightless");
        compare(line.artist, "Marconi Union");
    }

    function test_nothing_playing_leaves_the_track_empty(): void {
        compare(Deck.track(null), null);
        compare(Deck.track({ isPlaying: false, trackTitle: "Weightless", trackArtist: "" }), null);
        compare(Deck.track({ isPlaying: true, trackTitle: "  ", trackArtist: "Someone" }), null);
    }

    function test_the_scope_at_rest_is_a_flat_line_across_its_box(): void {
        const flat = Deck.trace([], 200, 40);
        compare(flat.length, 2);
        compare(flat[0].x, 0);
        compare(flat[0].y, 20);
        compare(flat[1].x, 200);
        compare(flat[1].y, 20);
        verify(!Deck.live([]));
    }

    function test_the_trace_spans_the_box_and_holds_its_samples_inside_it(): void {
        const points = Deck.trace([0, 1, -1, 3], 300, 40);
        compare(points.length, 4);
        compare(points[0].y, 20);
        compare(points[1].y, 0);
        compare(points[2].y, 40);
        compare(points[3].x, 300);
        compare(points[3].y, 0);
        verify(Deck.live([0, 1]));
    }

    function test_the_power_button_is_centred_on_the_left_rails_axis(): void {
        // the deck starts where the rail ends, so the rail's axis is half a rail to its left
        const x = Deck.powerX(64, 36);
        compare(x + 36 / 2, -64 / 2);
    }

    function test_the_pill_fills_to_the_value_and_says_its_percent(): void {
        compare(Pill.fill(0.62), 0.62);
        compare(Pill.percent(0.62), "62");
        compare(Pill.fill(1.4), 1);
        compare(Pill.percent(1.4), "100");
    }

    function test_no_gauge_means_no_fill_and_no_number(): void {
        compare(Pill.fill(-1), 0);
        compare(Pill.percent(-1), "");
        verify(!Pill.gauged(-1));
        verify(Pill.gauged(0));
    }

    function test_the_pill_names_its_kind_by_glyph_and_mute(): void {
        verify(Pill.glyph("volume", false) !== Pill.glyph("volume", true));
        verify(Pill.glyph("brightness", false) !== Pill.glyph("volume", false));
        compare(Pill.glyph("keyboard", false), "");
    }

    function test_the_scope_at_rest_is_dimmed_and_bright_with_signal(): void {
        // silence is true state: the flat line stays, at foreground -4
        compare(Deck.scopeLevel(false, 10), -4);
        compare(Deck.scopeLevel(true, 10), 10);
    }

    function test_the_scope_samples_only_while_on_screen_and_viewable(): void {
        // a locked session is not viewable, so the deck holds no tap then
        verify(Deck.samples(true, true));
        verify(!Deck.samples(true, false));
        verify(!Deck.samples(false, true));
    }
}
