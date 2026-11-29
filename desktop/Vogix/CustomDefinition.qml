// One custom cell in desktop.json's `custom` list (schema 5): what
// programs.vogix.desktop.custom.<name> sets, with its name. JsonAdapter makes
// it from Config's customType (quickshell patch 0003, decisions/0236).
import Quickshell.Io

JsonObject {
    property string name
    property string title
    property string command
    // "text" or "json".
    property string output
    // Seconds between runs; 0 when it runs once (null in desktop.json).
    property int interval
    property list<string> watch
    property bool stream
    property string onClick
    property string widest
}
