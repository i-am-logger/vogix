import QtQuick
import QtTest
import "../../desktop/AppKind/host.js" as Host

// The app host reading its place (FV3, four-views-of-an-app.md row 3): the
// view shown comes from the place file alone; a newer serial replaces the
// shown place, a bad or older file leaves it and says why; the answer
// echoes the serial of the place shown.
TestCase {
    name: "AppKindHost"

    readonly property string app: "media"
    readonly property int pid: 4242
    readonly property string window: '{"schema":1,"app":"media","serial":3,"placement":"window","screen":"DP-1"}'
    readonly property string side: '{"schema":1,"app":"media","serial":4,"placement":"docked-side","screen":"DP-1","edge":"left","rect":{"x":10,"y":68,"w":320,"h":900}}'
    readonly property string olderBar: '{"schema":1,"app":"media","serial":2,"placement":"docked-bar","screen":"DP-1","edge":"bottom","rect":{"x":0,"y":1004,"w":400,"h":76}}'

    function test_nothing_is_shown_before_a_place() {
        compare(Host.none().view, "");
    }

    function test_a_window_place_shows_the_window() {
        const shown = Host.read(window, app, Host.none());
        compare(shown.view, "window");
        compare(shown.serial, 3);
        compare(shown.why, "");
    }

    function test_a_side_place_carries_its_edge_and_rect() {
        const shown = Host.read(side, app, Host.read(window, app, Host.none()));
        compare(shown.view, "docked-side");
        compare(shown.edge, "left");
        compare(shown.rect.w, 320);
    }

    function test_a_bad_file_keeps_the_shown_place() {
        const shown = Host.read("{", app, Host.read(window, app, Host.none()));
        compare(shown.view, "window");
        compare(shown.why, "not JSON");
    }

    function test_an_older_serial_keeps_the_shown_place() {
        const shown = Host.read(olderBar, app, Host.read(window, app, Host.none()));
        compare(shown.view, "window");
        verify(shown.why !== "");
    }

    function test_the_answer_echoes_the_serial_shown() {
        const answer = JSON.parse(Host.answer(app, Host.read(side, app, Host.none()), pid));
        compare(answer.serial, 4);
        compare(answer.app, app);
        compare(answer.pid, pid);
    }
}
