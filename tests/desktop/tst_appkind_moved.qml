import QtQuick
import QtTest
import "../../desktop/AppKind/host.js" as Host

// placed is answered only by the surface of that place (FV13): its
// namespace (view and edge) and its size; a move between places of equal
// size is never answered by the old surface.
TestCase {
    name: "AppKindMoved"

    readonly property int dockWidth: 400
    readonly property int dockHeight: 944
    readonly property bool shown: true

    function test_the_old_dock_does_not_answer_the_new_place() {
        verify(!Host.mapped("docked-side", "right", dockWidth, dockHeight, "vogix-liquid-dock-left", shown, dockWidth, dockHeight));
    }

    function test_the_new_dock_answers_its_place() {
        verify(Host.mapped("docked-side", "right", dockWidth, dockHeight, "vogix-liquid-dock-right", shown, dockWidth, dockHeight));
    }

    function test_a_surface_of_another_size_does_not_answer() {
        verify(!Host.mapped("docked-side", "right", dockWidth, dockHeight, "vogix-liquid-dock-right", shown, dockWidth, dockHeight / 2));
    }

    function test_the_window_answers_once_shown() {
        verify(Host.mapped("window", "", 0, 0, "", shown, dockWidth, dockHeight));
        verify(!Host.mapped("window", "", 0, 0, "", !shown, dockWidth, dockHeight));
    }
}
