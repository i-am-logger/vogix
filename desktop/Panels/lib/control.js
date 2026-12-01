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
