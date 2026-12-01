// desktop.json's font (QG2b): one typed property per key, read by Config's
// JsonAdapter; nix/checks/desktop-config-keys.nix keeps the keys and the pin equal.
import Quickshell.Io

JsonObject {
    property string family
    // Numeric readouts (LFX27): the UI family unless set; mono under liquid.
    property string numbersFamily
    property int size
    // The type root the tuned sizes are measured at (defaults.nix, 0241).
    property int reference
}
