pragma ComponentBehavior: Bound
// One bar section: the widgets desktop.json names, in order, laid along
// the bar's axis. Names resolve through desktop.json's plugins
// (PluginRegistry): a plugin's layout name, or one of its variants' names,
// whose properties the widget gets as it is created; `custom/<name>` places a cell
// desktop.json defines. A name the registry lacks, a widget on a bar of
// the orientation the registry keeps it off, or an undefined custom cell
// renders LOUD — a magenta tile, and a warning naming why. The config is
// Nix-generated and both the options and `vogix desktop check` reject
// such placements, so seeing one is a generator bug. Every widget is created
// with its initial properties (setSource): a plugin widget its bar's `axis`
// and its variant's values, a custom cell `axis` and its name, Unknown its name.
import QtQuick
import QtQuick.Layouts
import qs.Bar.widgets
import qs.Services
import qs.Vogix

GridLayout {
    id: root

    property list<string> names
    property BarAxis axis: null

    readonly property bool vertical: axis?.vertical ?? false

    // { source, properties, problem }: the component that renders `name`
    // here, the properties it is created with (its axis, a variant's
    // values, a name), and
    // why it cannot render ("" when it can).
    // null until desktop.json has loaded, and for an empty name (a delegate
    // whose model entry is going away): nothing resolves, and
    // a slot loads nothing and warns nothing (PluginRegistry fills from it).
    function resolve(name: string): var {
        if (!Config.supported || name === "")
            return null;
        const unknown = problem => ({ source: "widgets/Unknown.qml", properties: { widgetName: name }, problem: problem });
        if (name.startsWith("custom/"))
            return Config.customDefinition(name.slice(7)) !== null
                ? { source: "widgets/CustomCell.qml", properties: { axis: root.axis, widgetName: name }, problem: "" }
                : unknown("desktop.json defines no such custom cell");
        const entry = PluginRegistry.bar[name];
        if (entry === undefined)
            return unknown("not a plugin or variant name in desktop.json's plugins");
        const orientation = root.vertical ? "vertical" : "horizontal";
        if ((entry.orientation ?? orientation) !== orientation)
            return unknown(entry.orientation + "-only, placed on a " + orientation + " bar");
        return { source: entry.source, properties: Object.assign({ axis: root.axis }, entry.properties), problem: "" };
    }

    flow: vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
    rowSpacing: Metrics.unit * 3
    columnSpacing: Metrics.unit * 3

    Repeater {
        model: root.names

        Loader {
            id: slot

            required property string modelData
            // What resolve() answers for this slot, as JSON (its bar's axis
            // by name, a QtObject): the slot reloads when that changes.
            readonly property string resolution: JSON.stringify(root.resolve(slot.modelData),
                (key, value) => key === "axis" ? "the bar's axis" : value)
            // Why the widget cannot render ("" when it can).
            readonly property string problem: root.resolve(slot.modelData)?.problem ?? ""
            // The bar this slot sits on, for BarState's placement listing.
            readonly property BarAxis axis: root.axis

            // A variant's properties are set as the widget is created, so a
            // `required property` gets its value (setSource, not `source:`).
            function load(): void {
                const resolved = root.resolve(slot.modelData);
                if (resolved === null)
                    slot.source = "";
                else
                    slot.setSource(resolved.source, resolved.properties);
            }
            onResolutionChanged: slot.load()
            Component.onCompleted: {
                BarState.place(slot);
                slot.load();
            }
            Component.onDestruction: BarState.unplace(slot)

            Layout.alignment: root.vertical ? Qt.AlignHCenter : Qt.AlignVCenter
            onLoaded: {
                if (slot.problem !== "")
                    console.warn("vogix: bar widget '" + slot.modelData + "' cannot render: " + slot.problem);
            }
        }
    }
}
