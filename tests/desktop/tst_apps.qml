import QtQuick
import QtTest
import "../../desktop/Vogix/lib/apps.js" as Apps

// The installed apps (FV5): a place is refused, before anything is written
// or started, for an id no installed app has or a view the app does not
// offer; an empty list refuses every id.
TestCase {
    name: "Apps"

    readonly property var installed: [{ id: "media", views: ["window", "docked-side"] }]

    function test_known_id_and_offered_view_pass(): void {
        compare(Apps.refusal(installed, "media", "docked-side"), "");
        compare(Apps.refusal(installed, "media", "window"), "");
    }

    function test_unknown_id_is_refused(): void {
        verify(Apps.refusal(installed, "notes", "window") !== "");
        verify(Apps.refusal(installed, "../media", "window") !== "");
    }

    function test_unoffered_view_is_refused(): void {
        verify(Apps.refusal(installed, "media", "popup") !== "");
    }

    function test_empty_list_refuses_every_id(): void {
        verify(Apps.refusal([], "media", "window") !== "");
    }
}
