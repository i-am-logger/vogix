import QtQuick
import QtTest
import "../../desktop/Vogix/lib/scale.js" as Scale
import "../../desktop/Liquid/right/lib/right.js" as Right
import "../../desktop/Liquid/lib/frame.js" as Frame
import "chrome.js" as Chrome

// The right rail's rows fit its column (LFX11): every row's widest content,
// laid out as StatRow lays it out, is no wider than the rail's inner width,
// at the shipped type root and at Config's fallback root, measured in the
// font the gate's VM draws with (DejaVu Sans, nix/vm/test-vm.nix).
TestCase {
    name: "RightRailFit"

    // The type roots the rail is drawn at: the shipped one (defaults.nix
    // tunedFontSize, desktop.json's font.reference) and Config's fallback.
    readonly property int shippedRoot: 21
    readonly property int fallbackRoot: 16
    readonly property list<int> roots: [shippedRoot, fallbackRoot]


    // Metrics' type tokens and spacing unit as multiples of the root.
    readonly property real titleRatio: 1.167
    readonly property real microRatio: 0.72
    readonly property real unitRatio: 0.25
    readonly property int smallestUnit: 2

    readonly property string family: "DejaVu Sans"
    readonly property int hour: 3600
    readonly property int day: 24 * hour
    readonly property real fullLoad: 1
    readonly property real hottest: 100
    readonly property real widestFree: 999e9
    readonly property real widestTotal: 999.9e12
    readonly property real widestWatts: 1999

    TextMetrics {
        id: metrics
        font.family: family
    }

    function widthOf(text: string, pixelSize: int): real {
        metrics.font.pixelSize = pixelSize;
        metrics.text = text;
        return metrics.advanceWidth;
    }

    // FrameGeometry.railInnerWidth at a root: the chrome's side and its
    // padding (desktop.json, chrome.js from the check) following the root,
    // in whole pixels as its int properties hold them.
    function innerWidth(root: int): int {
        const side = Math.trunc(Scale.px(Chrome.frameSide, root, shippedRoot));
        const padding = Math.trunc(Scale.px(Chrome.frameSidePadding, root, shippedRoot));
        return Frame.sideInner(side, padding);
    }

    // Each row at its widest: its label, value and unit pairs, and the line
    // beneath (the temperature), as RightRail fills them.
    function rows(): var {
        const percent = Right.percent(fullLoad);
        const uptime = Right.uptime(99 * day + 23 * hour);
        return [
            { label: "CPU", values: [percent], units: ["%"], beneath: Right.celsius(hottest) },
            { label: "GPU", values: [percent], units: ["%"], beneath: Right.Unreadable },
            { label: "MEM", values: [percent], units: ["%"], beneath: Right.Unreadable },
            { label: "PSU", values: [Right.whole(widestWatts)], units: [Right.WattsUnit], beneath: Right.celsius(hottest) },
            { label: "DISK FREE", values: [Right.bytes(widestFree).value], units: [Right.bytes(widestFree).unit], beneath: Right.ofTotal(widestTotal) },
            { label: "UPTIME", values: uptime.values, units: uptime.units, beneath: "" }
        ];
    }

    // StatRow's widest line: the label and the line beneath at micro, and
    // the value pairs (value at title, unit at micro, unit/4 apart, pairs
    // unit/2 apart) on one line.
    function rowWidth(row: var, root: int): real {
        const title = Math.round(root * titleRatio);
        const micro = Math.round(root * microRatio);
        const unit = Math.max(smallestUnit, Math.round(root * unitRatio));
        let pairs = 0;
        for (let i = 0; i < row.values.length; i++)
            pairs += (i > 0 ? unit / 2 : 0) + widthOf(row.values[i], title) + unit / 4 + widthOf(row.units[i], micro);
        return Math.max(widthOf(row.label, micro), widthOf(row.beneath, micro), pairs);
    }

    function test_the_font_is_real() {
        verify(widthOf("100", Math.round(shippedRoot * titleRatio)) > 0, "no font in the test environment: widths measure 0");
    }

    function test_every_row_fits_the_rail() {
        const over = [];
        for (const root of roots) {
            const inner = innerWidth(root);
            for (const row of rows()) {
                const width = rowWidth(row, root);
                if (width > inner)
                    over.push(row.label + " at root " + root + ": " + Math.ceil(width) + " > " + inner);
            }
        }
        compare(over, []);
    }
}
