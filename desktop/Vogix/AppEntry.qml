// One installed app in desktop.json's `apps` (FV5): its id and the views it
// offers, from its manifest; Nix stamps the trust.
import Quickshell.Io

JsonObject {
    property string id
    property list<string> views
    property string trust
}
