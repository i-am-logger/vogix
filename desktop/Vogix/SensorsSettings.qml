// desktop.json's sensors (SENS1v): the mynixos sensors manifest's store path,
// or null when none is set; read by SENS1w's rail cells.
// nix/checks/desktop-config-keys.nix keeps the keys and the pin equal.
import Quickshell.Io

JsonObject {
    property string manifest
}
