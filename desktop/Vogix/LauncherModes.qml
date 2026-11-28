// desktop.json's launcher.modes (QG2b): one typed property per key, read by Config's
// JsonAdapter; nix/checks/desktop-config-keys.nix keeps the keys and the pin equal.
import Quickshell.Io

JsonObject {
    property LauncherMode apps: LauncherMode {}
    property LauncherMode background: LauncherMode {}
    property LauncherMode calc: LauncherMode {}
    property LauncherMode clipboard: LauncherMode {}
    property LauncherMode emoji: LauncherMode {}
    property LauncherMode files: LauncherMode {}
    property LauncherMode ssh: LauncherMode {}
    property LauncherMode theme: LauncherMode {}
}
