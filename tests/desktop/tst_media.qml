import QtQuick
import QtTest
import "../../desktop/Services/lib/media.js" as Media

// Media's tracks (MED1; the deck's line since VDL11): the playing track for
// the deck, the active player's track for the media app, plain text, null
// when absent.
TestCase {
    name: "Media"

    readonly property var playing: ({ isPlaying: true, trackTitle: " Weightless ", trackArtist: "Marconi Union" })
    readonly property var paused: ({ isPlaying: false, trackTitle: "Weightless", trackArtist: "" })

    function test_a_playing_track_gives_its_title_and_artist(): void {
        const line = Media.track(playing);
        compare(line.title, "Weightless");
        compare(line.artist, "Marconi Union");
    }

    function test_nothing_playing_leaves_the_track_empty(): void {
        compare(Media.track(null), null);
        compare(Media.track(paused), null);
        compare(Media.track({ isPlaying: true, trackTitle: "  ", trackArtist: "Someone" }), null);
    }

    function test_a_paused_player_still_gives_its_line(): void {
        compare(Media.line(paused).title, "Weightless");
        compare(Media.line(paused).artist, "");
    }

    function test_no_player_or_no_title_gives_no_line(): void {
        compare(Media.line(null), null);
        compare(Media.line({ isPlaying: true, trackTitle: "", trackArtist: "Someone" }), null);
    }
}
