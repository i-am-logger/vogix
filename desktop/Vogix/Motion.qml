// The shell's motion tokens: every animation's duration and curve, from the
// motion rules (game-designer's 30-motion.md; decisions/0247 B). No surface
// or plugin writes its own duration (checks.desktop-motion); a Timer's
// interval is not motion. Like Metrics' multiplier table these are shell
// design constants, deliberately NOT in desktop.json.
//
// A curve is an Easing.BezierSpline control-point list: (x1, y1, x2, y2) and
// the end point (1, 1), so `easing.bezierCurve: Motion.enterCurve`.
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    // motion.press: the press-down state shows at once, and lifts in 80 ms.
    readonly property int pressIn: 0
    readonly property int pressOut: 80
    // motion.hover: the hover tint, one design-system level up.
    readonly property int hover: 60
    // motion.in (`in` is a JavaScript keyword): panels, popups and menus
    // opening, 160 ms ease-out.
    readonly property int enter: 160
    readonly property list<real> enterCurve: [0.2, 0, 0, 1, 1, 1]
    // motion.out: closing, 100 ms ease-in; always faster than enter.
    readonly property int exit: 100
    readonly property list<real> exitCurve: [0.4, 0, 1, 1, 1, 1]
    // motion.move: something that changes place, 200 ms ease-in-out (the
    // curve is designer-myoslabs', 30-motion.md:23).
    readonly property int move: 200
    readonly property list<real> moveCurve: [0.4, 0, 0.2, 1, 1, 1]
    // motion.theme: a palette change crossfades all at once.
    readonly property int theme: 600
    // motion.frame: one design-system level per frame in a pulse or blink.
    readonly property real frame: 1000 / 30
    // motion.afterglow: a meter or spectrum segment decays over 6 levels,
    // one per frame.
    readonly property int afterglowLevels: 6
    // The row stagger: each row appears 12 ms after the one above it
    // (06-control.md:10).
    readonly property int stagger: 12
    // motion.spring.day and .night: the world's open; they replace enter's
    // curve only.
    readonly property real springDayDamping: 0.8
    readonly property int springDay: 160
    readonly property real springNightDamping: 0.9
    readonly property int springNight: 200

    // The shell's animations from before the tokens, each kept at its value:
    // the wallpaper's crossfade between two images,
    readonly property int wallpaperFade: 400
    // the lock box's refused-PIN shake (out, across, back),
    readonly property int shakeStep: 40
    readonly property int shakeSwing: 80
    // and the screensaver's ambient drift, one period per axis: the blob's
    // x and y, then the clock's.
    readonly property int blobDriftX: 60000
    readonly property int blobDriftY: 83000
    readonly property int clockDriftX: 127000
    readonly property int clockDriftY: 101000
}
