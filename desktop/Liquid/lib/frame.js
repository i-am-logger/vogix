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

