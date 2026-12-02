import QtQuick
import QtTest
import "../../desktop/AppKind/host.js" as Host

// The app host's own surfaces (FV3, architect's calls in "## Changes"): one
// layer namespace per shell-placed view and edge, none for the window (the
// app's own toplevel); the answer's pid is the host process's own.
TestCase {
    name: "AppKindSurfaces"

    function test_each_view_has_its_namespace() {
        compare(Host.namespace("docked-side", "left"), "vogix-liquid-dock-left");
        compare(Host.namespace("docked-bar", "bottom"), "vogix-liquid-bar-bottom");
        compare(Host.namespace("popup", "bottom"), "vogix-liquid-popup-app");
        compare(Host.namespace("window", ""), "");
    }

    function test_the_pid_is_the_first_field_of_its_stat() {
        compare(Host.pidOf("4242 (quickshell) S 1 4242 4242 0 -1"), 4242);
        compare(Host.pidOf(""), -1);
    }
}
