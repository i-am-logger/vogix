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
