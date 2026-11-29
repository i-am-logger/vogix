// A custom cell (`custom/<name>` in a bar layout): the output of a command
// the user configured in desktop.json `custom`, in the Flight Deck
// stat-cell shape — the break-title frame, an optional gauge, then the
// value. json output sets the gauge and the value's level color; a failed
// run reads ERR in the danger color. A click runs the entry's onClick (or
// re-runs the command when it has none). On a rail the title cuts to four
// characters and the value elides at the bar's width.
import QtQuick
import qs.Bar.widgets
import qs.Components
import qs.Services
import qs.Vogix

FrameCell {
    id: root

    // Injected by Section after load: "custom/<name>".
    property string widgetName: ""

    readonly property bool vertical: axis?.vertical ?? false
    readonly property string cellName: widgetName.startsWith("custom/") ? widgetName.slice(7) : ""
    readonly property CustomDefinition def: Config.customDefinition(cellName)
    readonly property CustomRunner runner: Custom.runner(cellName)
    readonly property bool failed: (runner?.failure ?? "") !== ""
    readonly property string level: failed ? "danger" : (runner?.level ?? "normal")
    readonly property real meterValue: failed ? -1 : (runner?.meter ?? -1)
    // Room for the value inside a rail: the bar's width less the cell's
    // side padding and a unit of air on each side.
    readonly property real railRoom: (axis?.thickness ?? 0) - 2 * padH - 4 * Metrics.unit

    // The runner counts this cell as placed while it exists, and as live
    // while its bar is (BarState.live: shown, not parked, the screen in
    // use); its command runs only while some cell is live. The name and
    // the axis arrive after the cell is created, so both holds follow
    // whichever name the cell currently shows.
    readonly property string liveName: (root.axis?.live ?? false) ? root.cellName : ""
    property string _placed: ""
    property string _held: ""

    function _place(next: string): void {
        if (root._placed !== "")
            Custom.unplace(root._placed);
        root._placed = next;
        if (next !== "")
            Custom.place(next);
    }

    function _hold(next: string): void {
        if (root._held !== "")
            Custom.release(root._held);
        root._held = next;
        if (next !== "")
            Custom.acquire(next);
    }

    onCellNameChanged: _place(cellName)
    onLiveNameChanged: _hold(liveName)
    Component.onDestruction: {
        _hold("");
        _place("");
    }

    title: {
        const t = root.def === null || root.def.title === "" ? root.cellName : root.def.title;
        return root.vertical ? t.slice(0, 4) : t;
    }
    padH: vertical ? 6 : 8
    padV: vertical ? 6 : 3
    interactive: true
    onClicked: Custom.click(root.cellName)

    TextMetrics {
        id: reserve
        font: valueText.font
        text: root.def?.widest ?? ""
    }

    Grid {
        columns: root.vertical ? 1 : 2
        spacing: root.vertical ? Metrics.unit : Metrics.unit * 2
        verticalItemAlignment: Grid.AlignVCenter
        horizontalItemAlignment: Grid.AlignHCenter

        SegmentedMeter {
            visible: root.meterValue >= 0
            vertical: root.vertical
            width: root.vertical ? Math.round(Metrics.body * 0.75) : Metrics.body * 3
            height: root.vertical ? Metrics.body * 3.5 : Math.round(Metrics.body * 0.55)
            value: Math.max(0, root.meterValue)
            low: Tokens.color("meter", "low")
            mid: Tokens.color("meter", "mid")
            high: Tokens.color("meter", "high")
            unlit: Tokens.color("meter", "unlit")
            capColor: Tokens.color("meter", "cap")
        }

        NumericText {
            id: valueText

            readonly property real natural: Math.ceil(Math.max(implicitWidth, reserve.width))

            text: root.failed ? "ERR" : (root.runner?.text ?? "")
            width: root.vertical && root.railRoom > 0 ? Math.min(natural, root.railRoom) : natural
            elide: Text.ElideRight
            font.pixelSize: Metrics.bodySmall
            color: root.level === "danger" ? Tokens.color("meter", "high")
                : root.level === "warning" ? Tokens.color("meter", "mid")
                : Tokens.color("bar", "foreground")
        }
    }
}
