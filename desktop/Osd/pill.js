.pragma library
// The volume pill's logic (VDL11): its fill and number from the Osd value
// (0..1, -1 for no gauge), and the glyph that names its kind.

function gauged(value) {
    return value >= 0;
}

function fill(value) {
    return gauged(value) ? Math.min(1, value) : 0;
}

function percent(value) {
    return gauged(value) ? String(Math.round(fill(value) * 100)) : "";
}

// A kind without a glyph shows its message alone.
function glyph(kind, muted) {
    if (kind === "volume")
        return muted ? "󰖁" : "󰕾";
    if (kind === "brightness")
        return "󰃠";
    return "";
}
