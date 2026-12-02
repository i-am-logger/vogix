pragma Singleton
// The Liquid frame's sizes (VDL2): the seam every surface row reads. The
// outer margin and the radius are the window chrome Hyprland draws
// (desktop.json's chrome), so the frame and the windows share one source;
// each side's thickness and the inner sizes a cell may use follow the type
// root through Metrics.
import QtQuick
import qs.Vogix
import "lib/frame.js" as Frame

QtObject {
    readonly property int outerMargin: Config.chrome.gapOuter
    readonly property int radius: Config.chrome.radius
    // Each band is desktop.json's chrome (LFX16), in px at the shipped type
    // root: the one source Nix writes, so no band is typed here.
    readonly property int top: Metrics.px(Config.chrome.frameTop)
    readonly property int bottom: Metrics.px(Config.chrome.frameBottom)
    readonly property int left: Metrics.px(Config.chrome.frameSide)
    readonly property int right: Metrics.px(Config.chrome.frameSide)
    // The space a cell inside a side may use: the side less its padding.
    readonly property int sidePadding: Metrics.px(Config.chrome.frameSidePadding)
    // The side dock's width (FV4), desktop.json's chrome like the bands.
    readonly property int dock: Metrics.px(Config.chrome.frameDock)
    // The bar form's slot (FV17), desktop.json's chrome like the bands.
    readonly property int barDeckWidth: Metrics.px(Config.chrome.barDeckWidth)
    readonly property int barDeckEnd: Metrics.px(Config.chrome.barDeckEnd)
    readonly property int barRailHeight: Metrics.px(Config.chrome.barRailHeight)
    readonly property int barRailFoot: Metrics.px(Config.chrome.barRailFoot)
    readonly property int barDeckHeight: Metrics.px(Config.chrome.barDeckHeight)
    readonly property int barRailWidth: Metrics.px(Config.chrome.barRailWidth)
    // The app's pop-up (FV19), desktop.json's chrome like the bands.
    readonly property int popupWidth: Metrics.px(Config.chrome.popupWidth)
    readonly property int popupHeight: Metrics.px(Config.chrome.popupHeight)
    readonly property int popupGap: Metrics.px(Config.chrome.popupGap)
    readonly property int padding: Metrics.px(6)
    readonly property int railInnerWidth: Frame.sideInner(right, sidePadding)
    readonly property int barInnerHeight: top - 2 * padding
    readonly property int deckInnerHeight: bottom - 2 * padding
}
