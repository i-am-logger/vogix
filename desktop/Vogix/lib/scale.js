.pragma library
// The scaling model's arithmetic (#153), pure so the offscreen tests read it:
// the size unit from the type root, a floating surface's width clamped to its
// output, and a hairline as one device pixel. Metrics.qml exposes these.

// The size unit: a quarter of the body size, unrounded.
function unit(body) {
    return body / 4;
}

// n logical pixels as tuned at `reference` (desktop.json's font.reference, from
// defaults.nix), following the actual root: at the reference it is n. With no
// reference read yet, n as tuned.
function px(n, body, reference) {
    return reference > 0 ? n * body / reference : n;
}

// A bar's thickness (0241): "fixed" is the user's px exactly; "tuned" is the
// shipped px following the type root, in whole px.
function barThickness(sizing, size, body, reference) {
    return sizing === "fixed" ? size : Math.round(px(size, body, reference));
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
