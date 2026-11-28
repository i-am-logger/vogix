pragma ComponentBehavior: Bound
// One bar section: the widgets desktop.json names, in order, laid along
// the bar's axis. Names resolve through desktop.json's plugins
// (PluginRegistry): a plugin's layout name, or one of its variants' names,
// whose properties the widget gets as it is created; `custom/<name>` places a cell
// desktop.json defines. A name the registry lacks, a widget on a bar of
// the orientation the registry keeps it off, or an undefined custom cell
// renders LOUD — a magenta tile, and a warning naming why. The config is
// Nix-generated and both the options and `vogix desktop check` reject
// such placements, so seeing one is a generator bug. The axis context is
// injected post-load into any widget that declares `property BarAxis
// axis`.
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
    // here, the properties it is created with (a variant's), and
    // why it cannot render ("" when it can).
    // null until desktop.json has loaded, and for an empty name (a delegate
    // whose model entry is going away): nothing resolves, and
    // a slot loads nothing and warns nothing (PluginRegistry fills from it).
    function resolve(name: string): var {
        if (!Config.supported || name === "")
            return null;
        const unknown = problem => ({ source: "widgets/Unknown.qml", properties: {}, problem: problem });
        if (name.startsWith("custom/"))
            return (Config.doc.custom ?? {})[name.slice(7)] !== undefined
                ? { source: "widgets/CustomCell.qml", properties: {}, problem: "" }
                : unknown("desktop.json defines no such custom cell");
        const entry = PluginRegistry.bar[name];
        if (entry === undefined)
            return unknown("not a plugin or variant name in desktop.json's plugins");
        const orientation = root.vertical ? "vertical" : "horizontal";
        if ((entry.orientation ?? orientation) !== orientation)
            return unknown(entry.orientation + "-only, placed on a " + orientation + " bar");
        return { source: entry.source, properties: entry.properties, problem: "" };
    }

    flow: vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
    rowSpacing: Metrics.unit * 3
    columnSpacing: Metrics.unit * 3

    Repeater {
        model: root.names

        Loader {
            id: slot

            required property string modelData
            readonly property var resolved: root.resolve(slot.modelData)
            // The bar this slot sits on, for BarState's placement listing.
            readonly property BarAxis axis: root.axis

            // A variant's properties are set as the widget is created, so a
            // `required property` gets its value (setSource, not `source:`).
            function load(): void {
                if (slot.resolved === null)
                    slot.source = "";
                else
                    slot.setSource(slot.resolved.source, slot.resolved.properties);
            }
            onResolvedChanged: slot.load()
            Component.onCompleted: {
                BarState.place(slot);
                slot.load();
            }
            Component.onDestruction: BarState.unplace(slot)

            Layout.alignment: root.vertical ? Qt.AlignHCenter : Qt.AlignVCenter
            onLoaded: {
                if (slot.resolved !== null && slot.resolved.problem !== "")
                    console.warn("vogix: bar widget '" + slot.modelData + "' cannot render: " + slot.resolved.problem);
                // Duck-typed injection: bracket access, because the static
                // item type here is just Item. The keys are variables: Qt
                // 6.12's qmllint resolves a literal key against Item.
                const inject = { widgetName: slot.modelData, axis: root.axis };
                for (const key in inject) {
                    if (key in item)
                        item[key] = inject[key];
                }
            }
        }
    }
}
