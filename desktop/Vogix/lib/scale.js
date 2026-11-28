.pragma library
// The scaling model's arithmetic (#153), pure so the offscreen tests read it:
// the size unit from the type root, a floating surface's width clamped to its
// output, and a hairline as one device pixel. Metrics.qml exposes these.

// The size unit: a quarter of the body size, unrounded.
function unit(body) {
    return body / 4;
}

// A floating surface's width: its content's, but at most k of its output's
// logical width; an output not known yet (0) leaves it as is.
function fit(content, screenWidth, k) {
    return screenWidth > 0 ? Math.min(content, screenWidth * k) : content;
}

// One physical pixel in logical pixels at device pixel ratio dpr.
function hairline(dpr) {
    return dpr > 0 ? 1 / dpr : 1;
}
