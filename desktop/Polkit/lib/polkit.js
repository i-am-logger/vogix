.pragma library
// The polkit dialog's submit: what the field holds goes to the flow, and the
// field is emptied first, so a wrong password never stays on screen or in
// the field while PAM answers (F9, auth-surfaces.md §3). Pure;
// PolkitDialog.qml passes its field and the agent's flow.

// Take the field's text, clear the field, then hand the text to the flow.
function submit(field, flow) {
    const response = field.text;
    field.text = "";
    if (flow)
        flow.submit(response);
}
