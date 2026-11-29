.pragma library
// The theme's levels (MT1b3b, decisions/0247), pure so the offscreen tests
// read it. theme.json's `levels` holds `steps` and, per scale, 2 * steps + 1
// hex strings, level -steps first; the levels build step computes them once
// per theme. Theme.qml converts each array to colours once, and
// Tokens.level(scale, j) paints from them.

// What a bad index paints: loud, and in no theme, so it is seen, never hidden.
const OUT_OF_RANGE = "#ff00ff";

// One scale's hex strings as colours, once per theme load.
function colours(hexes) {
    return hexes.map(hex => Qt.color(hex));
}

// Level j of a scale: entry j + steps. An index outside -steps..+steps, a
// fractional one, or a scale the theme carries no levels for paints
// OUT_OF_RANGE.
function at(levels, steps, j) {
    const index = j + steps;
    if (steps < 1 || !Number.isInteger(j) || index < 0 || index >= levels.length)
        return Qt.color(OUT_OF_RANGE);
    return levels[index];
}
