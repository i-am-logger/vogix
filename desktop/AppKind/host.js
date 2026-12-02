.pragma library
.import "Place.js" as Place

// The app host's reading of its place (FV3): pure, so the offscreen tests
// read it; AppHost.qml does the I/O. The view shown comes from the place file
// alone (the app never places itself). A newer serial replaces what is
// shown; a bad file or an older serial leaves it and says why.

function none() {
    return { view: "", edge: "", rect: null, screen: "", serial: -1, why: "" };
}

function read(text, appId, shown) {
    const checked = Place.parse(text, appId);
    if (!checked.ok)
        return Object.assign({}, shown, { why: checked.why });
    const place = checked.place;
    if (place.serial <= shown.serial)
        return Object.assign({}, shown, { why: "serial " + place.serial + " is not newer than " + shown.serial });
    return {
        view: place.placement,
        edge: place.edge ?? "",
        rect: place.rect ?? null,
        anchor: place.anchor ?? null,
        screen: place.screen,
        serial: place.serial,
        why: ""
    };
}

// The answer once the view shown has its place: the same serial.
function answer(appId, shown, pid) {
    return Place.encodePlaced(appId, shown.serial, pid);
}

// The layer namespace of the host's surface for a view: the dock and the bar
// by edge, the pop-up one name; a window is the app's own toplevel (none).
function namespace(view, edge) {
    switch (view) {
    case "docked-side":
        return "vogix-liquid-dock-" + edge;
    case "docked-bar":
        return "vogix-liquid-bar-" + edge;
    case "popup":
        return "vogix-liquid-popup-app";
    default:
        return "";
    }
}

// The host process's own pid, from /proc/self/stat's first field; -1 unread.
function pidOf(statText) {
    const field = statText.trim().split(" ")[0];
    return /^\d+$/.test(field) ? Number(field) : -1;
}

// Whether placed is due for the serial shown: only once its surface is
// mapped at the rect, and only once per serial.
function due(shownSerial, mapped, answeredSerial) {
    return shownSerial >= 0 && mapped && shownSerial > answeredSerial;
}

// Whether the surface that reported is mapped for the place shown (FV13): its
// namespace is the place's (view and edge) and, for a shell-placed view, its
// size is the rect's; a window only needs to be shown. The old dock of an
// equal size never answers a move.
function mapped(view, edge, rectWidth, rectHeight, surfaceNamespace, surfaceShown, surfaceWidth, surfaceHeight) {
    if (!surfaceShown || surfaceNamespace !== namespace(view, edge))
        return false;
    return view === "window" || (surfaceWidth === rectWidth && surfaceHeight === rectHeight);
}

// The place command the user's click on the bar form asks for (FV22): the
// pop-up while the bar form is shown alone, the bar form back while its
// pop-up is open; nothing from another view. The shell decides; the host
// only asks, and remembers nothing: the view shown says which.
function barClick(appId, view, edge) {
    switch (view) {
    case "docked-bar":
        return place(appId, "popup", edge);
    case "popup":
        return place(appId, "docked-bar", edge);
    default:
        return [];
    }
}

// Escape in the pop-up asks for the bar form back; nothing from another view.
function escape(appId, view, edge) {
    return view === "popup" ? place(appId, "docked-bar", edge) : [];
}

// The one place command, as `vogix desktop place` takes it.
function place(appId, view, edge) {
    return ["vogix", "desktop", "place", appId, view, edge];
}

// Whether the bar form's own surface is up (ESC3): while it is placed, and
// while its pop-up is open over it at the anchor. One surface across both, so
// opening the pop-up never unmaps the bar form under the pointer.
function barShown(view, anchorWidth) {
    return view === "docked-bar" || (view === "popup" && anchorWidth > 0);
}

// A place as the host holds it (ESC6): one record of plain typed fields,
// made whole from what read returned and assigned in one statement, so no
// surface ever sees half of one place and half of the next.
function record(shown) {
    const rect = shown.rect ?? {}, anchor = shown.anchor ?? {};
    return {
        view: shown.view, edge: shown.edge, screenName: shown.screen, serial: shown.serial,
        rectX: rect.x ?? 0, rectY: rect.y ?? 0, rectWidth: rect.w ?? 0, rectHeight: rect.h ?? 0,
        anchorX: anchor.x ?? 0, anchorY: anchor.y ?? 0, anchorWidth: anchor.w ?? 0, anchorHeight: anchor.h ?? 0
    };
}
