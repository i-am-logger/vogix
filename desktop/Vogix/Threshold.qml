// desktop.json's meter threshold (QG2b): one typed property per key, read by Config's
// JsonAdapter; nix/checks/desktop-config-keys.nix keeps the keys and the pin equal.
import Quickshell.Io

JsonObject {
    property real warn
    property real danger
}
