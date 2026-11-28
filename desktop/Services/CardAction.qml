// One of a card's actions, copied from the sender's (not Quickshell's
// NotificationAction, which only a Notification makes): invoke() goes through
// the live Notification that Notifs.liveRefs holds for the card.
import QtQuick

QtObject {
    required property string identifier
    required property string text
}
