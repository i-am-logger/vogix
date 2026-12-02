// desktop.json's chrome (CH1b): the window chrome Hyprland draws, from the CH1
// tokens with the owner's override applied, in logical px.
// nix/checks/desktop-config-keys.nix keeps the keys and the pin equal.
import Quickshell.Io

JsonObject {
    property int radius
    property int gapInner
    property int gapOuter
    property int focusBorder
    // The Liquid frame's bands (LFX17), read through Metrics.px.
    property int frameTop
    property int frameBottom
    property int frameDock
    property int barDeckWidth
    property int barDeckEnd
    property int barRailHeight
    property int barRailFoot
    property int barDeckHeight
    property int barRailWidth
    property int popupWidth
    property int popupHeight
    property int popupGap
    property int frameSide
    property int frameSidePadding
}
