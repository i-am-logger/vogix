.pragma library
// The Liquid frame's ring (VDL2): a band around the screen, `margin` in
// from its edge, each side as thick as `sides` says; the window area is
// what it leaves, with inner corners of the chrome radius.

function zone(margin, sides, edge) {
    return margin + sides[edge];
}

function inner(width, height, margin, sides) {
    const x = zone(margin, sides, "left"), y = zone(margin, sides, "top");
    return { x: x, y: y, width: width - x - zone(margin, sides, "right"), height: height - y - zone(margin, sides, "bottom") };
}


// The hole the frame's drawing is masked to (LFX8): exactly the window
// area, so nothing the frame draws, its shadow included, enters the space
// the zones reserve.
function shadowHole(width, height, margin, sides) {
    return inner(width, height, margin, sides);
}

// The side dock (FV4): the sidebar sits beside the rail on `edge`, from
// the top bar to the deck, `dock` wide; mirrored left and right.
function dockRect(width, height, margin, sides, edge, dock) {
    const area = inner(width, height, margin, sides);
    return { x: edge === "left" ? area.x : area.x + area.width - dock, y: area.y, width: dock, height: area.height };
}

// The bar form (FV17): an app docked in the bar takes its edge's slot. On the
// deck (bottom) it is `bar.deckWidth` wide, ending `bar.deckEnd` before the
// deck's right end; at a rail's foot it is `bar.railHeight` high,
// `bar.railFoot` above the rail's end; `bar.deckHeight` high on the deck and
// `bar.railWidth` wide on a rail, centred in its band (FV21).
function barRect(width, height, margin, sides, edge, bar) {
    const area = inner(width, height, margin, sides);
    if (edge === "bottom")
        return { x: area.x + area.width - bar.deckEnd - bar.deckWidth, y: area.y + area.height + Math.round((sides.bottom - bar.deckHeight) / 2), width: bar.deckWidth, height: bar.deckHeight };
    const x = (edge === "left" ? margin : area.x + area.width) + Math.round((sides[edge] - bar.railWidth) / 2);
    return { x: x, y: area.y + area.height - bar.railFoot - bar.railHeight, width: bar.railWidth, height: bar.railHeight };
}

// The pop-up over its bar form (FV19): `popup.width` by `popup.height`. On
// the bottom edge it is centred on the bar form `anchor`, `popup.gap` above
// the deck's top edge, and kept inside the window area.
function popupRect(width, height, margin, sides, edge, anchor, popup) {
    const area = inner(width, height, margin, sides);
    // Left and right (FV23): beside the rail, `gap` in from the inner area's
    // edge, bottom edges level with the bar form's, clamped inside the area.
    if (edge === "left" || edge === "right") {
        const x = edge === "left" ? area.x + popup.gap : area.x + area.width - popup.gap - popup.width;
        const level = anchor.y + anchor.height - popup.height;
        const y = Math.max(area.y, Math.min(area.y + area.height - popup.height, level));
        return { x: x, y: y, width: popup.width, height: popup.height };
    }
    const centred = Math.round(anchor.x + anchor.width / 2 - popup.width / 2);
    const x = Math.max(area.x, Math.min(area.x + area.width - popup.width, centred));
    return { x: x, y: area.y + area.height - popup.gap - popup.height, width: popup.width, height: popup.height };
}

// The frame's holes (FV18): one bar-slot rect for each edge in `held`, where
// an app's bar form sits; the frame draws nothing there and takes no input.
function barHoles(width, height, margin, sides, bar, held) {
    return held.map(edge => barRect(width, height, margin, sides, edge, bar));
}

// The sides with each docked edge widened by the dock: the zones reserve
// them, so tiled windows give way to the sidebar.
function withDock(sides, dock, docked) {
    const widened = Object.assign({}, sides);
    for (const edge of docked)
        widened[edge] = sides[edge] + dock;
    return widened;
}

// The width a cell inside a side column may use (LFX16): the side less its
// padding on both edges.
function sideInner(side, padding) {
    return side - 2 * padding;
}
