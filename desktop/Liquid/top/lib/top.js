.pragma library
.import "../../../Vogix/lib/type.js" as TypeScale
// The Liquid top bar's logic (VDL6): which workspaces are dots, the clock's
// and the date's formats, the weather line, and the marks the bar draws.
//
// The weather comes from Services/Weather, which keeps wttrbar's text
// ("☀️ 14°") and its tooltip with the markup stripped: the condition and the
// temperature on the first line ("Clear 14°"), and each day's high and low
// on a line of its own ("⬆️ 17° ⬇️ 9° …"). A part that isn't there reads as
// "", and the bar shows nothing for it.

var clockFormat = "HH:mm";
var dateFormat = "dddd d MMMM";

// A special workspace (Hyprland's "special:<name>", a scratchpad) is not a
// place in the run of dots.
function isPlace(name) {
    return !String(name).startsWith("special:");
}

// The temperature now, as "14°".
function temperature(text) {
    const m = /(-?\d+)\s*°/.exec(text || "");
    return m ? m[1] + "°" : "";
}

// The condition in words: the forecast's first line less its temperature.
function condition(forecast) {
    const first = (forecast || "").split("\n")[0];
    if (!/-?\d+\s*°/.test(first))
        return "";
    return first.replace(/[-+]?\d+\s*°.*$/, "").trim();
}

// Today's high and low, as "17° / 9°".
function range(forecast) {
    const m = /⬆\S*\s*(-?\d+)°\s*⬇\S*\s*(-?\d+)°/.exec(forecast || "");
    return m ? m[1] + "° / " + m[2] + "°" : "";
}

// The mark for a condition, from Vogix/Glyphs; "" when none fits, so an
// unknown condition draws no mark rather than a wrong one.
var weatherMarks = [
    { pattern: /snow|sleet|blizzard|ice/i, mark: "snow" },
    { pattern: /rain|drizzle|shower|thunder/i, mark: "rain" },
    { pattern: /cloud|overcast|fog|mist/i, mark: "cloud" },
    { pattern: /clear|sunny/i, mark: "sun" }
];

function weatherMark(condition) {
    for (const entry of weatherMarks)
        if (entry.pattern.test(condition || ""))
            return entry.mark;
    return "";
}

function volumeMark(muted) {
    return muted ? "speaker-muted" : "speaker";
}

// The day/night control (TBC1): its mark shows the polarity now, and a
// press steps the variant toward the other one, as the control panel's
// Theme tile does.
function polarityMark(polarity) {
    return polarity === "dark" ? "moon" : "sun";
}

function polarityStep(polarity) {
    return polarity === "dark" ? "lighter" : "darker";
}

// The panels the theme control and the bell open (Services/Panels names):
// the theme lives in the control panel, the bell's history in its own.
var themePanel = "control";
var bellPanel = "notifications";

// The type-size control (TSZ2): a click steps up and wraps to the smallest;
// a scroll steps either way and stops at the ends.
function nextTypeStep(step) {
    const i = TypeScale.steps.indexOf(step);
    return TypeScale.steps[(i + 1) % TypeScale.steps.length];
}

function scrolledTypeStep(step, direction) {
    const last = TypeScale.steps.length - 1;
    const i = Math.max(0, Math.min(last, TypeScale.steps.indexOf(step) + direction));
    return TypeScale.steps[i];
}
