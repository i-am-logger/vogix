// desktop.json's launcher (menu is a list of objects: QG2c) (QG2b): one typed property per key, read by Config's
// JsonAdapter; nix/checks/desktop-config-keys.nix keeps the keys and the pin equal.
import Quickshell.Io

JsonObject {
    property bool enable
    property var menu
    property LauncherModes modes: LauncherModes {}
}
