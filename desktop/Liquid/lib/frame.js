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

// One rounded rectangle as an SVG loop, clockwise.
function loop(x, y, w, h, r) {
    return "M " + (x + r) + " " + y + " H " + (x + w - r) + " A " + r + " " + r + " 0 0 1 " + (x + w) + " " + (y + r)
        + " V " + (y + h - r) + " A " + r + " " + r + " 0 0 1 " + (x + w - r) + " " + (y + h)
        + " H " + (x + r) + " A " + r + " " + r + " 0 0 1 " + x + " " + (y + h - r)
        + " V " + (y + r) + " A " + r + " " + r + " 0 0 1 " + (x + r) + " " + y + " Z";
}

// The ring as one path: the outer loop and the window area's loop, filled
// even-odd so the middle stays empty. The outer corners are the radius
// grown by the thinnest side, so the band keeps an even curve.
function ringPath(width, height, margin, sides, radius) {
    const i = inner(width, height, margin, sides);
    const grow = Math.min(sides.top, sides.bottom, sides.left, sides.right);
    return loop(margin, margin, width - 2 * margin, height - 2 * margin, radius + grow) + " " + loop(i.x, i.y, i.width, i.height, radius);
}
