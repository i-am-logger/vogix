// The Liquid material (VDL2's interface, VDL3's lens). Mode Lens bends the
// wallpaper under the glass at its edges, with the rim following the shape;
// mode Blur is the tint and rim over the compositor's blur, for pop-ups,
// windows, and any machine where the lens can't draw: the shader failed, or
// the wallpaper isn't a still image. Set a cutout to make the glass a ring.
import QtQuick
import qs.Services
import qs.Vogix

Rectangle {
    id: glass

    enum Mode {
        Lens,
        Blur
    }

    property int mode: Glass.Lens
    property color tint: Qt.alpha(Tokens.level("background", 0), 0.55)
    // The hole of a ring, in the glass's own coordinates; empty for none.
    property rect cutout: Qt.rect(0, 0, 0, 0)
    property real cutoutRadius: 0
    // How far in from the rim the lens bends.
    property real bend: Metrics.unit * 6
    // The rim's width: 0 for the frame (shadow only), 1 for a pop-up's hairline.
    property real rimWidth: 1

    readonly property string wallpaperPath: {
        const current = Backgrounds.current;
        return current && (current.kind === "image" || current.kind === "generated") ? "file://" + current.path : "";
    }
    readonly property bool lensDrawn: glass.mode === Glass.Lens && glass.wallpaperPath !== ""
        && wallpaperImage.status === Image.Ready && lens.status !== ShaderEffect.Error
    readonly property color rimColor: Qt.alpha(Tokens.level("foreground", 0), 0.18)

    color: glass.lensDrawn ? "transparent" : glass.tint
    border.width: glass.lensDrawn ? 0 : glass.rimWidth
    border.color: glass.rimColor

    // The wallpaper as the screen shows it, cropped to the screen the same
    // way, so the lens bends exactly what lies under the glass.
    Image {
        id: wallpaperImage
        visible: false
        width: glass.Window.width
        height: glass.Window.height
        source: glass.mode === Glass.Lens ? glass.wallpaperPath : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }

    ShaderEffectSource {
        id: wallpaperTexture
        sourceItem: wallpaperImage
        hideSource: true
        live: false
        visible: false
    }

    ShaderEffect {
        id: lens
        anchors.fill: parent
        visible: glass.lensDrawn
        fragmentShader: Qt.resolvedUrl("glass.frag.qsb")

        property size size: Qt.size(glass.width, glass.height)
        property point origin: glass.mapToItem(null, 0, 0, glass.width, glass.height)
        property size screen: Qt.size(glass.Window.width, glass.Window.height)
        property real radius: glass.radius
        property rect cutout: glass.cutout
        property real cutoutRadius: glass.cutoutRadius
        property real bend: glass.bend
        property color tint: glass.tint
        property color rim: glass.rimColor
        property real rimWidth: glass.rimWidth
        property variant wallpaper: wallpaperTexture
    }
}
