.pragma library
// The control panel's keys over its tiles (06-control.md §Keyboard). Pure.

// Tiles per row.
var Columns = 4;

// What an arrow key moves the focus by, over the drawn tiles in rows.
var Step = Object.freeze({ Left: -1, Right: 1, Up: -Columns, Down: Columns });

// The drawn tiles: the fixed order without the absent ones.
function drawn(order) {
    return Array.from(order || []).filter(t => t.present);
}

// Number key n (1-8) toggles the n-th tile of the fixed order; an absent
// tile is bound to no key, so its number does nothing.
function tileForKey(order, n) {
    const tile = Array.from(order || [])[n - 1];
    return tile && tile.present ? tile : null;
}

// The focus after an arrow: it stays put at an edge.
function moved(count, index, step) {
    const next = index + step;
    return next >= 0 && next < count ? next : index;
}

// The Power tile steps to the next profile, wrapping (architect, CC1a).
function nextProfile(profiles, current) {
    const all = Array.from(profiles || []);
    return all[(all.indexOf(current) + 1) % all.length];
}

// The width of the control panel's grid: Columns equal tiles and the gaps
// between them, so the panel is wide enough for a full row (LFX13).
function gridWidth(tile, gap) {
    return Columns * tile + (Columns - 1) * gap;
}

// How strongly an "on" tile tints the glass with the foreground under look
// liquid: greys only, since "on" is neither selection nor an error (the
// designer, LFX24); an "off" tile is the plain glass.
function tileTint(on) {
    return on ? 0.1 : 0;
}

// The power tile's short profile names under look liquid: the long ones do
// not fit the tile's name line (game-designer, SML1).
var ProfileNames = Object.freeze({ "power-saver": "Saver", "balanced": "Balanced", "performance": "Fast" });

// A tile's name line: under look liquid the power tile names its profile.
function tileTitle(liquid, name, label, detail) {
    if (liquid && name === "power")
        return ProfileNames.hasOwnProperty(detail) ? ProfileNames[detail] : detail;
    return label;
}

// A tile's state line: under look liquid the power tile says what it is.
function tileState(liquid, name, label, detail) {
    return liquid && name === "power" ? label.toLowerCase() : detail;
}

// The panel's title: a plain word under look liquid, capitals under classic.
function title(liquid) {
    return liquid ? "Control" : "CONTROL";
}

// The popup role the title is drawn in: the label role's grey under look
// liquid (amber means a warning), the accent under classic.
function titleRole(liquid) {
    return liquid ? "muted" : "accent";
}

// An off tile's rim under look liquid: the bright foreground at this alpha
// (game-designer, QTR1; the prototype's 22%).
var OffRim = 0.22;

// The rim's alpha under look liquid: bright when on, faint when off.
function rimAlpha(on) {
    return on ? 1 : OffRim;
}

// The focus outline shows only while the keyboard is in use.
function focusShown(keyboardUsed, focused) {
    return keyboardUsed && focused;
}
