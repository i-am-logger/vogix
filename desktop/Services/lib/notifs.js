.pragma library
// A notification's actions, click and icon, from what its sender gave.
// Desktop Notifications: actions are identifier/label pairs, and the one
// keyed "default" is the action a click on the notification invokes, which
// need not be shown. Pure functions; Popups.qml draws the card.

// Every action but the default, in the sender's order: the card's buttons.
function buttons(actions) {
    return (actions || []).filter(a => a.identifier !== "default");
}

// The action a click on the card body invokes, or null: the click then
// dismisses the card.
function defaultAction(actions) {
    return (actions || []).find(a => a.identifier === "default") || null;
}

// The card's icon: the image hint, else the sender's icon name, else its
// desktop entry's icon, else none.
function iconSource(card) {
    return card.image || card.appIcon || card.desktopIcon || "";
}

// ── classes, lifetimes, quiet, grouping (05-notifications.md: urgency is the shape) ──

// The freedesktop urgency levels (notification spec, "Urgency Levels").
var Urgency = Object.freeze({ Low: 0, Normal: 1, Critical: 2 });

// Where a notification came from: an app over D-Bus, or vogix's own services
// inside the shell. Only the shell's own posts are `system`, so no app can
// claim the system edge.
var Origin = Object.freeze({ Bus: "bus", Shell: "shell" });

// The four classes: feed (one line), card, alert (latched), system. Kind is the
// spec's "class" (05-notifications.md); QML can't name a property `class`.
var Kind = Object.freeze({ Feed: "feed", Card: "card", Alert: "alert", System: "system" });

// Where a notification goes: the popup stack, or history only.
var Route = Object.freeze({ Stack: "stack", History: "history" });

// A lifetime of 0: the popup stays until it is acted on or dismissed.
var Latched = 0;


// Critical is an alert whoever sent it; then vogix's own posts are system;
// then low urgency or the transient hint makes a feed line.
function kindOf(urgency, transient, origin) {
    if (urgency === Urgency.Critical)
        return Kind.Alert;
    if (origin === Origin.Shell)
        return Kind.System;
    if (urgency === Urgency.Low || transient)
        return Kind.Feed;
    return Kind.Card;
}

// How long a popup lives. An alert is latched. A per-app rule wins, then the
// sender's own timeout (0 = never), then the class's: desktop.json's feed lifetime, the
// card lifetime for cards and system.
function lifetimeOf(kind, senderTimeout, ruleTimeout, cardLifetime, feedLifetime) {
    if (kind === Kind.Alert)
        return Latched;
    if (ruleTimeout !== undefined && ruleTimeout !== null)
        return ruleTimeout;
    if (senderTimeout >= 0)
        return senderTimeout;
    return kind === Kind.Feed ? feedLifetime : cardLifetime;
}

// Quiet (do-not-disturb, or a fullscreen window) sends feed lines and cards
// to history; alerts and rule-exempt apps still come through.
function routeOf(kind, quiet, bypass) {
    if (!quiet || kind === Kind.Alert || bypass)
        return Route.Stack;
    return Route.History;
}

// History keeps everything but a transient notification (the spec: it
// "by-pass[es] the server's persistence"), and keeps a feed line only when
// its sender cleared the transient hint, which is how an app asks.
function keepsInHistory(kind, transientHint) {
    if (transientHint === true)
        return false;
    return kind !== Kind.Feed || transientHint === false;
}

// The card a new card from the same app merges into: the newest group head
// of that app that arrived within desktop.json's group window, or null; a
// window of 0 never merges.
function groupHeadFor(popups, appName, kind, now, groupWindow) {
    if (kind !== Kind.Card || groupWindow === 0)
        return null;
    const heads = (popups || []).filter(p => !p.group && p.kind === Kind.Card && p.appName === appName
        && now - p.at <= groupWindow);
    return heads.length > 0 ? heads[heads.length - 1] : null;
}

// How many cards a group head stands for: itself and those merged into it.
function membersOf(popups, key) {
    return 1 + (popups || []).filter(m => m.group === key).length;
}

// What the stack shows: group heads only (membersOf counts each); alerts
// above the rest; at most maxVisible, newest kept; `hidden` is the "+N".
function stackOf(popups, maxVisible) {
    const heads = (popups || []).filter(p => !p.group);
    const alerts = heads.filter(p => p.kind === Kind.Alert);
    const rest = heads.filter(p => p.kind !== Kind.Alert);
    const keptAlerts = alerts.slice(Math.max(0, alerts.length - maxVisible));
    const room = maxVisible - keptAlerts.length;
    const keptRest = rest.slice(Math.max(0, rest.length - room));
    const shown = keptAlerts.concat(keptRest);
    return { shown: shown, hidden: heads.length - shown.length };
}

// A saved popup or history entry as this shell reads it: one written before
// the rename carries `class`, which becomes `kind`; one with neither takes
// the kind its urgency gives.
function fromSaved(entry) {
    const kind = entry.kind ?? entry["class"] ?? kindOf(entry.urgency, false, Origin.Bus);
    const read = Object.assign({}, entry, { kind: kind });
    delete read["class"];
    return read;
}
