// The live server object behind popup `key`, which invoke(), dismiss() and
// expire() go through; a restored popup has none.
import QtQuick
import Quickshell.Services.Notifications

QtObject {
    required property int key
    required property Notification notification
}
