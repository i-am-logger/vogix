.pragma library
// The Liquid type scale (VDL4), Vogix/Type's logic: seven roles, each a size
// as a ratio of the type root and a weight on Qt 6's scale (Font.Light 300,
// Normal 400, Medium 500, DemiBold 600). The set is closed: an unknown role
// is logged, never drawn blank. px() multiplies and rounds, with no floor or
// ceiling of its own.

// The two families a role is set in (LFX30): words in desktop.json's
// font.family, numbers in its font.numbersFamily (Config). A closed pair.
var Families = Object.freeze({ Words: "words", Numbers: "numbers" });

var roles = {
    // Large numerals: the clock, light, in words; each reading (32, 608, -11)
    // in numbers, as gdl21's mono readouts.
    clock: { size: 3.0, weight: 300, family: Families.Words },
    reading: { size: 1.6, weight: 600, family: Families.Numbers },
    // The window title and the date.
    title: { size: 1.0, weight: 600, family: Families.Words },
    body: { size: 1.0, weight: 400, family: Families.Words },
    // A line under a reading ("1.3 of 1.9 TB used").
    caption: { size: 0.72, weight: 400, family: Families.Words },
    // A reading's unit (%, °C, dB), set right after it.
    unit: { size: 0.62, weight: 400, family: Families.Words },
    // A cell's name (CPU, OUT), only where one is needed.
    label: { size: 0.56, weight: 500, family: Families.Words }
};
var names = Object.keys(roles);
var clock = roles.clock, reading = roles.reading, title = roles.title, body = roles.body,
    caption = roles.caption, unit = roles.unit, label = roles.label;

function role(name) {
    if (names.indexOf(name) < 0) {
        console.error("Type: no role named " + name);
        return undefined;
    }
    return roles[name];
}

function px(r, root) {
    return Math.round(r.size * root);
}

// A number as text: no zero padding, `decimals` places, never "-0".
function numeral(value, decimals) {
    const s = Number(value).toFixed(decimals);
    return /^-0(\.0+)?$/.test(s) ? s.slice(1) : s;
}
