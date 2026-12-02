.pragma library
// The place seam between the shell and an app host (VDS1). The shell writes
// $XDG_RUNTIME_DIR/vogix/place/<app-id>.json by rename; the host reads it and,
// once its surface has the rect, answers with placed/<app-id>.json. Logical
// pixels, relative to the named output. Pure functions; the QML does the I/O.

var schema = 1;
// The four views, each with the edges it may take (the contract golden,
// fixtures/placements.json, holds the same). The user picks the view; the app
// never places itself. A window has no edge and no rect: the compositor tiles
// it. The three shell-placed views need both.
var placementEdges = {
    "window": [],
    "docked-side": ["left", "right"],
    "docked-bar": ["bottom", "left", "right"],
    "popup": ["bottom", "left", "right"]
};
var placeKeys = ["schema", "app", "serial", "placement", "screen", "edge", "rect", "anchor"];
var rectKeys = ["x", "y", "w", "h"];

function fail(why) {
    return { ok: false, why: why };
}

function isCount(value) {
    return Number.isInteger(value) && value >= 0;
}

function unknownKeys(object, known) {
    return Object.keys(object).filter(k => known.indexOf(k) < 0);
}

// A place file's text, for the app `appId` → { ok: true, place } or { ok: false, why }.
function parse(text, appId) {
    let raw;
    try {
        raw = JSON.parse(text);
    } catch (e) {
        return fail("not JSON");
    }
    if (raw === null || typeof raw !== "object" || Array.isArray(raw))
        return fail("not an object");
    const extra = unknownKeys(raw, placeKeys);
    if (extra.length > 0)
        return fail("unknown key " + extra[0]);
    if (raw.schema !== schema)
        return fail("schema is not " + schema);
    if (raw.app !== appId)
        return fail("app is not " + appId);
    if (!isCount(raw.serial))
        return fail("serial is not a whole number");
    const names = Object.keys(placementEdges);
    if (names.indexOf(raw.placement) < 0)
        return fail("placement is not one of " + names.join(", "));
    if (typeof raw.screen !== "string" || raw.screen.length === 0)
        return fail("screen is not a name");
    const edges = placementEdges[raw.placement];
    if (edges.length === 0) {
        if (raw.edge !== undefined || raw.rect !== undefined || raw.anchor !== undefined)
            return fail("a window has no edge or rect");
        return { ok: true, place: raw };
    }
    if (edges.indexOf(raw.edge) < 0)
        return fail("edge is not one of " + edges.join(", "));
    const r = raw.rect;
    if (r === null || typeof r !== "object" || unknownKeys(r, rectKeys).length > 0)
        return fail("rect is not {x, y, w, h}");
    if (!Number.isInteger(r.x) || !Number.isInteger(r.y) || !isCount(r.w) || !isCount(r.h) || r.w === 0 || r.h === 0)
        return fail("rect needs whole x and y and a positive w and h");
    // A pop-up carries its bar form's rect as `anchor` (FV19); nothing else does.
    if (raw.placement === "popup") {
        const a = raw.anchor;
        if (a === null || typeof a !== "object" || unknownKeys(a, rectKeys).length > 0 || !Number.isInteger(a.x) || !Number.isInteger(a.y) || !isCount(a.w) || !isCount(a.h) || a.w === 0 || a.h === 0)
            return fail("a pop-up needs its bar form's rect as anchor");
    } else if (raw.anchor !== undefined) {
        return fail("only a pop-up has an anchor");
    }
    return { ok: true, place: raw };
}

// A checked place back to the text the shell writes.
function encode(place) {
    const written = {
        schema: schema, app: place.app, serial: place.serial, placement: place.placement,
        screen: place.screen
    };
    if (placementEdges[place.placement].length > 0) {
        written.edge = place.edge;
        written.rect = { x: place.rect.x, y: place.rect.y, w: place.rect.w, h: place.rect.h };
        if (place.placement === "popup")
            written.anchor = { x: place.anchor.x, y: place.anchor.y, w: place.anchor.w, h: place.anchor.h };
    }
    return JSON.stringify(written);
}

// The host's answer once its surface has the place with this serial.
function encodePlaced(appId, serial, pid) {
    return JSON.stringify({ schema: schema, app: appId, serial: serial, pid: pid });
}

// What a restarted shell takes back from a place it finds at start (FV23),
// once its host is known alive: the list that holds it again ("docks",
// "bars", or "" for a window), and a place to write over it, or null. A
// pop-up does not survive a restart: it falls to its bar form at its anchor,
// under the serial after `serial`.
function takeBack(place, serial) {
    if (place.placement === "docked-side")
        return { hold: "docks", edge: place.edge, screen: place.screen, rewrite: null };
    if (place.placement === "docked-bar")
        return { hold: "bars", edge: place.edge, screen: place.screen, rewrite: null };
    if (place.placement === "popup")
        return {
            hold: "bars", edge: place.edge, screen: place.screen,
            rewrite: { app: place.app, serial: serial + 1, placement: "docked-bar", screen: place.screen, edge: place.edge, rect: place.anchor }
        };
    return { hold: "", edge: "", screen: place.screen, rewrite: null };
}
