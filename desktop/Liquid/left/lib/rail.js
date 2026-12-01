.pragma library
// The left rail's readouts (gap page, "Left rail"): a meter's level in
// whole dB with a true minus, "−11 dB", and the floor while its monitor
// isn't capturing (a NaN level) or the level is below it.

const Minus = "−";

function readout(db, floorDb) {
    const shown = Math.round(Number.isNaN(db) ? floorDb : Math.max(db, floorDb));
    return shown < 0 ? Minus + (-shown) + " dB" : "0 dB";
}

// The widest text a readout takes, so the number never reflows.
function widest(floorDb) {
    return readout(floorDb, floorDb);
}
