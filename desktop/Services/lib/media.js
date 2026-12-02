.pragma library
// Media's logic (MED1): a player's track as two plain strings, or null, so a
// view shows its empty state rather than a placeholder.

// The track a player holds, playing or not; null with no title.
function line(player) {
    if (!player)
        return null;
    const title = String(player.trackTitle ?? "").trim();
    if (title === "")
        return null;
    return { title: title, artist: String(player.trackArtist ?? "").trim() };
}

// The playing track (the deck's now-playing line); null when nothing plays.
function track(player) {
    return player?.isPlaying ? line(player) : null;
}
