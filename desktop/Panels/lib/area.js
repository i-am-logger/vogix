.pragma library
// One inset of the area a pop-up is placed in (LFX18). Under look liquid it
// is the frame's: the chrome's outer margin plus that side's band, as
// FrameGeometry reads them from desktop.json. The classic look keeps the
// bar's live thickness on that side.
function inset(liquid, outerMargin, band, barThickness) {
    return liquid ? outerMargin + band : barThickness;
}
