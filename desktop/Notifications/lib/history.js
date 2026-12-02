.pragma library
// The notification history panel's order (VDL12): critical cards pinned
// above, newest first; every other card grouped by app, the group with the
// newest card first, each group newest first.

const Critical = 2;

function newestFirst(a, b) {
    return b.at - a.at;
}

function grouped(cards) {
    const pinned = cards.filter(c => c.urgency === Critical).sort(newestFirst);
    const byApp = {};
    for (const c of cards.filter(c => c.urgency !== Critical))
        (byApp[c.appName] = byApp[c.appName] ?? []).push(c);
    const groups = Object.keys(byApp).map(appName => ({ appName: appName, items: byApp[appName].sort(newestFirst) }));
    groups.sort((a, b) => b.items[0].at - a.items[0].at);
    return { pinned: pinned, groups: groups };
}

// A card's arrival time as hh:mm, without seconds; "--:--" for a card
// restored from a state file that never recorded one.
function stamp(at) {
    if (typeof at !== "number" || !(at > 0))
        return "--:--";
    const d = new Date(at);
    const two = n => (n < 10 ? "0" : "") + n;
    return two(d.getHours()) + ":" + two(d.getMinutes());
}

// Whether a card draws its lifetime bar: classic only, and only when it expires.
function lifetimeBar(liquid, timeout) {
    return !liquid && timeout > 0;
}
