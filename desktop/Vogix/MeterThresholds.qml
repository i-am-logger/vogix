// desktop.json's meters.thresholds (QG2b): one typed property per key, read by Config's
// JsonAdapter; nix/checks/desktop-config-keys.nix keeps the keys and the pin equal.
import Quickshell.Io

JsonObject {
    property Threshold cpu: Threshold {}
    property Threshold cpuTemp: Threshold {}
    property Threshold fan: Threshold {}
    property Threshold gpu: Threshold {}
    property Threshold memory: Threshold {}
    property Threshold swap: Threshold {}
}
