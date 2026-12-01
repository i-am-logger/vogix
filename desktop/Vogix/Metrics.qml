pragma Singleton
// The shell's type + density scale: every type token and spacing unit
// derives multiplicatively from ONE root (desktop.json font.size), so text,
// meters and cell padding follow a single number. Every size is in logical
// pixels as a multiple of `u`, never a pixel literal (checks.desktop-units),
// and Qt maps logical pixels through each output's scale. The floating
// surfaces size by content, clamped to their output (fit). Bar thickness is
// its own per-edge setting (bars.<edge>.size). The multiplier table is a
// shell design constant, deliberately NOT in desktop.json.
import QtQuick
import Quickshell
import "lib/scale.js" as Scale

Singleton {
    id: root

    // The rem root.
    readonly property int body: Config.fontSize

    // Type tokens (multiplicative, rounded).
    readonly property int micro: Math.round(body * 0.72)
    readonly property int caption: Math.round(body * 0.833)
    readonly property int bodySmall: Math.round(body * 0.917)
    readonly property int subtitle: Math.round(body * 1.083)
    readonly property int title: Math.round(body * 1.167)
    readonly property int heading: Math.round(body * 1.333)
    readonly property int display: body * 2

    // Density units: spacing = unit * n; chip = the square hit target for
    // workspace boxes / mode pills / tray icons.
    readonly property int unit: Math.max(2, Math.round(body * 0.25))
    readonly property int chip: body + 8

    // The size unit (lib/scale.js): a size is `u * n`, so it follows the
    // type root.
    readonly property real u: Scale.unit(body)

    // Radii (decisions/0252): a corner rounds only by a named radius here,
    // never a number at the use site. A control tile's world material, 2 u
    // (06-control.md, Tiles).
    readonly property real radiusControl: 2 * u
    // The Liquid frame (VDL2): its sides, tuned at the shipped type root, and
    // its outer corner, the window chrome's radius grown by the thinnest side
    // so the band keeps an even curve. FrameGeometry reads them.
    readonly property real frameTop: px(40)
    readonly property real frameBottom: px(48)
    readonly property real frameSide: px(64)
    readonly property real radiusFrame: Config.chrome.radius + Math.min(frameTop, frameBottom, frameSide)

    // A size tuned in pixels at the shipped type root (21), following the
    // actual root: Metrics.px(440) is 440 at the default and scales with
    // font.size. Today's surfaces use it; new sizes use `u`.
    function px(n: real): real {
        return Scale.px(n, body, Config.font.reference);
    }

    // A bar's thickness: desktop.json's set size as given, else its tuned
    // thickness following the type root.
    function barThickness(size: var, tuned: real): int {
        return Scale.barThickness(size, tuned, body);
    }

    // A floating surface's width, clamped to k of its output's width.
    function fit(content: real, screenWidth: real, k: real): real {
        return Scale.fit(content, screenWidth, k);
    }

    // One device pixel in logical pixels, so a hairline stays crisp at a
    // fractional output scale.
    function hairline(dpr: real): real {
        return Scale.hairline(dpr);
    }
}
