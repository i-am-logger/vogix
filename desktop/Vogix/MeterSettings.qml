// desktop.json's meters (QG2b): one typed property per key, read by Config's
// JsonAdapter; nix/checks/desktop-config-keys.nix keeps the keys and the pin equal.
import Quickshell.Io

JsonObject {
    property int history
    property list<string> mounts
    property int sampleMs
    property SpectrumSettings spectrum: SpectrumSettings {}
    property MeterThresholds thresholds: MeterThresholds {}
    property VuSettings vu: VuSettings {}
}
