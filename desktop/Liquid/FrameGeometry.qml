pragma Singleton
// The Liquid frame's sizes (VDL2): the seam every surface row reads. The
// outer margin and the radius are the window chrome Hyprland draws
// (desktop.json's chrome), so the frame and the windows share one source;
// each side's thickness and the inner sizes a cell may use follow the type
// root through Metrics.
import QtQuick
import qs.Vogix

QtObject {
    readonly property int outerMargin: Config.chrome.gapOuter
    readonly property int radius: Config.chrome.radius
    readonly property int top: Metrics.px(40)
    readonly property int bottom: Metrics.px(48)
    readonly property int left: Metrics.px(64)
    readonly property int right: Metrics.px(64)
    // The space a cell inside a side may use: the side less its padding.
    readonly property int padding: Metrics.px(6)
    readonly property int railInnerWidth: right - 2 * padding
    readonly property int barInnerHeight: top - 2 * padding
    readonly property int deckInnerHeight: bottom - 2 * padding
}
