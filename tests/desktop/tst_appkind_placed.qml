import QtQuick
import QtTest
import "../../desktop/AppKind/host.js" as Host

// placed never precedes the mapped surface (FV3, architect's call in the
// note's Changes): the answer for a serial is due only once the surface for
// that serial is mapped at its rect, and only once.
TestCase {
    name: "AppKindPlaced"

    readonly property int shown: 4
    readonly property int answeredBefore: 3
    readonly property bool mapped: true
    readonly property bool unmapped: false

    function test_not_due_before_the_surface_maps() {
        verify(!Host.due(shown, unmapped, answeredBefore));
    }

    function test_due_once_mapped() {
        verify(Host.due(shown, mapped, answeredBefore));
    }

    function test_never_twice_for_a_serial() {
        verify(!Host.due(shown, mapped, shown));
    }

    function test_nothing_is_due_before_a_place() {
        verify(!Host.due(-1, mapped, -1));
    }
}
