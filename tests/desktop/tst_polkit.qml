// The polkit dialog's submit (desktop/Polkit/lib/polkit.js): the flow gets
// what was typed, and the field is empty after every submit, a wrong
// password included (F9).
import QtQuick
import QtTest
import "../../desktop/Polkit/lib/polkit.js" as Polkit

TestCase {
    name: "Polkit"

    readonly property string typed: "wrong-password-marker"

    QtObject {
        id: field
        property string text: ""
    }

    QtObject {
        id: flow
        property var responses: []
        function submit(response) {
            responses = responses.concat([response]);
        }
    }

    function init(): void {
        field.text = typed;
        flow.responses = [];
    }

    function test_the_flow_gets_what_was_typed(): void {
        Polkit.submit(field, flow);
        compare(flow.responses, [typed]);
    }

    function test_the_field_is_empty_after_a_submit(): void {
        Polkit.submit(field, flow);
        compare(field.text, "", "the password stays in the field after submit");
    }

    function test_the_field_is_empty_after_every_retry(): void {
        Polkit.submit(field, flow);
        field.text = typed;
        Polkit.submit(field, flow);
        compare(field.text, "");
        compare(flow.responses, [typed, typed]);
    }

    function test_no_flow_still_clears_the_field(): void {
        Polkit.submit(field, null);
        compare(field.text, "");
    }
}
