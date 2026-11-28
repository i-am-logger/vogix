// One popup in Notifs.popups: what its card draws and what save() keeps.
// Notifs makes it from popupType and destroys it when the popup is dropped.
import QtQuick

QtObject {
    required property int key
    property string appName
    property string summary
    property string body
    property int urgency
    // lib/notifs.js Kind, the spec's "class" (05-notifications.md).
    property string kind
    // The head this card merged into; 0 while it heads its own group.
    property int group
    // A Theme.semantic role from the app's rule; "" for none.
    property string accent
    // Its lifetime in ms; 0 is latched (lib/notifs.js Latched).
    property int timeout
    // When it arrived, in epoch ms.
    property real at
    property bool live
    property list<CardAction> actions
    property string appIcon
    property string image
    property string desktopIcon
}
