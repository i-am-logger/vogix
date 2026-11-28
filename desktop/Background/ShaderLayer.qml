// The built-in "aurora" live background: the precompiled fragment shader
// (data/aurora.frag.qsb, baked at package build) with the CURRENT theme's
// slots as uniforms — a theme switch recolors the sky live. `running`
// implements the pause policy: the clock stops, the last frame stands, the
// GPU goes quiet. Degrades to 15 fps by design — a background, not a game.
import QtQuick
import Quickshell
import qs.Vogix

ShaderEffect {
    id: layer

    property bool running: true

    property real time: 0
    property color base00: Theme.semantic.background ?? "transparent"
    property color base01: Theme.semantic.background_surface ?? "transparent"
    property color accentA: Theme.semantic.active ?? "transparent"
    property color accentB: Theme.semantic.link ?? "transparent"

    fragmentShader: "file://" + Quickshell.shellDir + "/data/aurora.frag.qsb"

    FrameAnimation {
        running: layer.running
        onTriggered: {
            // ~15 fps is plenty for a slow drift; skip frames instead of
            // rendering every vsync.
            layer.time += frameTime;
        }
    }
}
