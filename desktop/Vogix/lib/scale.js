.pragma library
// The scaling model's arithmetic (#153), pure so the offscreen tests read it:
// the size unit from the type root, a floating surface's width clamped to its
// output, and a hairline as one device pixel. Metrics.qml exposes these.

// The type root the shell's sizes were tuned at: desktop.json's shipped
// font.size (nix/modules/desktop/defaults.nix; checks.desktop-units holds
// the two equal).
var REF_BODY = 21;

// The size unit: a quarter of the body size, unrounded.
function unit(body) {
    return body / 4;
}

// n logical pixels as tuned at the reference type root, following the
// actual root: at the shipped default it is n, so a size keeps its look.
function px(n, body) {
    return n * body / REF_BODY;
}

// A bar's thickness: a set size is logical px as given; unset (desktop.json
// omits it), the edge's tuned thickness follows the type root, in whole px.
function barThickness(size, tuned, body) {
    return size !== undefined && size !== null ? size : Math.round(px(tuned, body));
}

// desktop.json's bars with each one's thickness resolved into `size`: a set
// size as given, else the tuned thickness at `body`, the document's own type
// root. Config resolves them in the same read as the font size, so a bar is
// never sized from a type root the document does not hold (a bar built while
// the root was still the fallback stayed at it). The document is not changed.
function resolveBars(bars, body) {
    var resolved = {};
    for (var edge in bars) {
        var conf = Object.assign({}, bars[edge]);
        conf.size = barThickness(conf.size, conf.tunedSize !== undefined ? conf.tunedSize : 32, body);
        resolved[edge] = conf;
    }
    return resolved;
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
