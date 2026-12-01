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

// The readout as two parts, drawn apart: the number and its unit.
const Unit = "dB";

function number(db, floorDb) {
    return readout(db, floorDb).replace(" " + Unit, "");
}

// The prototype's meters in its rail cell (concept.html:316, :344, :31-32):
// each part as its share of the cell's width, so a wider or narrower cell
// (desktop.json's chrome) carries them along.
const Prototype = { cell: 100, bar: 16, pairGap: 8, number: 22, unit: 12, label: 11 };

function sizes(cell) {
    const share = n => Math.round(n * cell / Prototype.cell);
    return { bar: share(Prototype.bar), pairGap: share(Prototype.pairGap), number: share(Prototype.number),
        unit: share(Prototype.unit), label: share(Prototype.label) };
}
