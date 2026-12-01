// The one panel popup window, hosting whichever panel qs.Services.Panels
// has open: beside the bar whose widget summoned it, centred on that
// widget, on that bar's screen; a panel opened by the verb sits under the
// top bar's end on the focused monitor. Escape closes.
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Geometry
import qs.Liquid
import qs.Services
import qs.Vogix
import "lib/area.js" as Area

PanelWindow {
    id: root

    // exclusionMode Ignore places this from the raw screen edge, so the
    // live bar thicknesses are insets — a parked bar reclaims its space
    // immediately.
    // Under look liquid, inside the frame's inner area; otherwise beside the
    // bars (LFX18).
    readonly property bool liquid: Config.look === "liquid"
    readonly property rect area: Placement.freeArea(
        Qt.size(root.screen?.width ?? 0, root.screen?.height ?? 0),
        Area.inset(root.liquid, FrameGeometry.outerMargin, FrameGeometry.top, BarState.thickness("top")),
        Area.inset(root.liquid, FrameGeometry.outerMargin, FrameGeometry.bottom, BarState.thickness("bottom")),
        Area.inset(root.liquid, FrameGeometry.outerMargin, FrameGeometry.left, BarState.thickness("left")),
        Area.inset(root.liquid, FrameGeometry.outerMargin, FrameGeometry.right, BarState.thickness("right")))
    readonly property point origin: Placement.popupOrigin(
        Panels.anchorEdge, Panels.anchorRect,
        Qt.size(root.implicitWidth, root.implicitHeight), root.area)

    screen: {
        if (Panels.anchorScreen)
            return Panels.anchorScreen;
        const name = Hyprland.focusedMonitor?.name ?? "";
        return Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0] ?? null;
    }

    visible: Panels.open !== ""
    anchors {
        top: true
        left: true
    }
    margins.top: origin.y
    margins.left: origin.x
    // At least the panels' common width; wider when a panel needs it (the
    // control grid, LFX13).
    implicitWidth: Metrics.fit(Math.max(Metrics.px(380), content.implicitWidth + 2 * Metrics.px(12)),
        root.screen?.width ?? 0, 0.9)
    implicitHeight: Math.min(560, content.implicitHeight + 26)
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    // The compositor blurs behind this namespace under look liquid
    // (nix/modules/appearance/liquid-layers.nix).
    WlrLayershell.namespace: "vogix-liquid-popup-panel"
    WlrLayershell.keyboardFocus: visible
        ? WlrKeyboardFocus.OnDemand
        : WlrKeyboardFocus.None

    Rectangle {
        id: ground

        readonly property bool liquid: Config.look === "liquid"

        anchors.fill: parent
        color: ground.liquid ? "transparent" : Tokens.color("popup", "background")
        border.width: ground.liquid ? 0 : Metrics.hairline(Screen.devicePixelRatio)
        border.color: Tokens.color("popup", "border")

        // Under look liquid, glass like the windows (the owner: "the popup
        // window is solid and not glass as the windows, should be same"): the
        // tint and a one-pixel rim over the compositor's blur, not the frame's
        // lens. The classic look keeps its solid ground and creates no Glass.
        Loader {
            anchors.fill: parent
            active: ground.liquid
            sourceComponent: Glass {
                mode: Glass.Blur
                radius: Metrics.radiusControl
                rimWidth: Metrics.hairline(Screen.devicePixelRatio)
            }
        }

        Loader {
            id: content
            anchors {
                fill: parent
                margins: Metrics.px(12)
            }
            source: {
                switch (Panels.open) {
                case "audio": return "AudioPanel.qml";
                case "audio-out": return "AudioOutPanel.qml";
                case "audio-in": return "AudioInPanel.qml";
                case "network": return "NetworkPanel.qml";
                case "bluetooth": return "BluetoothPanel.qml";
                case "power": return "PowerPanel.qml";
                case "monitor": return "MonitorPanel.qml";
                case "tailscale": return "TailscalePanel.qml";
                case "calendar": return "CalendarPanel.qml";
                case "weather": return "WeatherPanel.qml";
                case "agents": return "AgentsPanel.qml";
                case "control": return "ControlPanel.qml";
                case "notifications": return "NotificationsPanel.qml";
                default: return "";
                }
            }
        }

        Keys.onEscapePressed: Panels.close()
    }
}
