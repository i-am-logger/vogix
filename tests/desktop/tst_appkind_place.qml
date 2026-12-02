// The place seam (VDS1, desktop/AppKind/Place.js): the shell's place files
// and the host's placed answer, against the fixtures the shell builds on.
import QtQuick
import QtTest
import "../../desktop/AppKind/Place.js" as Place

TestCase {
    name: "AppKindPlace"

    // A fixture's text, from desktop/AppKind/fixtures.
    function fixture(name: string): string {
        const request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl("../../desktop/AppKind/fixtures/" + name), false);
        request.send();
        return request.responseText;
    }

    function test_places_read_and_write_back_data() {
        return [{ tag: "window.json" }, { tag: "docked-side-left.json" }, { tag: "docked-side-right.json" }, { tag: "docked-bar-bottom.json" }, { tag: "popup-bottom.json" }, { tag: "popup-left.json" }, { tag: "popup-right.json" }];
    }

    function test_places_read_and_write_back(data) {
        const text = fixture(data.tag);
        const read = Place.parse(text, "vogix.hello");
        verify(read.ok, "PLACE-VALID " + data.tag + ": " + read.why);
        compare(JSON.parse(Place.encode(read.place)), JSON.parse(text), "PLACE-ROUNDTRIP " + data.tag);
    }

    function test_bad_places_are_refused_data() {
        return [
            { tag: "bad-edge.json", why: "edge" },
            { tag: "bad-schema.json", why: "schema" },
            { tag: "bad-rect.json", why: "rect" },
            { tag: "bad-app.json", why: "app" },
            { tag: "bad-key.json", why: "unknown key" },
            { tag: "bad-placement.json", why: "placement" },
            { tag: "bad-window-placed.json", why: "window" },
            { tag: "bad-side-edge.json", why: "edge" },
            { tag: "bad-bar-no-rect.json", why: "rect" },
            { tag: "not-json", why: "not JSON" }
        ];
    }

    function test_bad_places_are_refused(data) {
        const text = data.tag === "not-json" ? "{" : fixture(data.tag);
        const read = Place.parse(text, "vogix.hello");
        verify(!read.ok, "PLACE-REFUSED " + data.tag + " was accepted");
        verify(read.why.indexOf(data.why) >= 0, "PLACE-WHY " + data.tag + ": " + read.why);
    }

    function test_placed_answer_is_the_fixture() {
        compare(JSON.parse(Place.encodePlaced("vogix.hello", 3, 4242)), JSON.parse(fixture("placed.json")), "PLACE-PLACED");
    }

    // The contract golden the Rust placement type reads too: the four wire
    // names and each one's edges, the same in both.
    function test_closed_sets_are_the_golden() {
        const golden = JSON.parse(fixture("placements.json"));
        compare(golden.schema, Place.schema, "PLACE-GOLDEN schema");
        compare(Place.placementEdges, golden.placements, "PLACE-GOLDEN the closed sets aren't the golden");
    }

    // A restarted shell takes its places back (FV23): a side dock and a bar
    // form are held again as they were; a pop-up falls to its bar form, at
    // its anchor, under a new serial; a window holds nothing.
    function test_restart_takes_places_back() {
        const popup = Place.parse(fixture("popup-bottom.json"), "vogix.hello").place;
        const fallen = Place.takeBack(popup, 7);
        compare(fallen.hold, "bars", "PLACE-RESTART a pop-up's bar slot is held again");
        compare(fallen.edge, "bottom");
        compare(fallen.rewrite.placement, "docked-bar", "PLACE-RESTART a pop-up falls to its bar form");
        compare(fallen.rewrite.serial, 8, "PLACE-RESTART the rewrite takes a new serial");
        compare(fallen.rewrite.rect, popup.anchor, "PLACE-RESTART the bar form stays at its anchor");
        verify(Place.parse(Place.encode(fallen.rewrite), "vogix.hello").ok, "PLACE-RESTART the rewrite is a valid place");
        const bar = Place.takeBack(Place.parse(fixture("docked-bar-bottom.json"), "vogix.hello").place, 7);
        compare(bar.hold, "bars");
        compare(bar.rewrite, null, "PLACE-RESTART a bar form is kept as written");
        const side = Place.takeBack(Place.parse(fixture("docked-side-left.json"), "vogix.hello").place, 7);
        compare(side.hold, "docks", "PLACE-RESTART a side dock is held again");
        compare(side.edge, "left");
        compare(side.rewrite, null);
        const window = Place.takeBack(Place.parse(fixture("window.json"), "vogix.hello").place, 7);
        compare(window.hold, "", "PLACE-RESTART a window holds nothing");
    }
}
