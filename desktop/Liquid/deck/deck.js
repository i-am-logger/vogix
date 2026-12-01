.pragma library
// The Liquid deck's logic (VDL11): what the track line shows, the scope's
// trace and where the power button sits. The QML draws; this decides.

// The playing track as two plain strings, or null when nothing plays, so
// the track area stays empty rather than showing a placeholder.
function track(player) {
    if (!player || !player.isPlaying)
        return null;
    const title = String(player.trackTitle ?? "").trim();
    if (title === "")
        return null;
    return { title: title, artist: String(player.trackArtist ?? "").trim() };
}

// The scope is live while it has a waveform to draw.
function live(samples) {
    return (samples?.length ?? 0) >= 2;
}

// The scope holds the sample tap only while it is on screen and the
// session is viewable (BarState.viewable), so a locked session samples
// nothing and sampling resumes on unlock.
function samples(visible, viewable) {
    return visible && viewable;
}

// The scope's trace across a width × height box: one point per sample,
// -1..1 onto the height with up positive, clamped inside the box. At rest
// it is the flat line through the middle.
function trace(samples, width, height) {
    const middle = height / 2;
    if (!live(samples))
        return [{ x: 0, y: middle }, { x: width, y: middle }];
    const step = width / (samples.length - 1);
    const points = [];
    for (let i = 0; i < samples.length; i++)
        points.push({ x: i * step, y: middle - Math.min(1, Math.max(-1, samples[i])) * middle });
    return points;
}

// The power button sits in the frame's bottom-left corner, centred on the
// left rail's axis: the deck starts where the rail ends, so that axis is
// half a rail to the deck's left.
function powerX(railWidth, buttonWidth) {
    return -railWidth / 2 - buttonWidth / 2;
}

// The level of the scope's trace on the foreground scale (DS §4): bright
// while there is signal; at rest the flat line stays, since silence is true
// state, dimmed toward the background.
const restingLevel = -4;

function scopeLevel(live, steps) {
    return live ? steps : restingLevel;
}
