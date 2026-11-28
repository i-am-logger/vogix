// desktop.json's notifications (appRules is keyed by app name: QG2c) (QG2b): one typed property per key, read by Config's
// JsonAdapter; nix/checks/desktop-config-keys.nix keeps the keys and the pin equal.
import Quickshell.Io

JsonObject {
    property var appRules
    property int defaultTimeout
    property bool enable
    property int feedLifetime
    property int groupWindow
    property int maxVisible
}
