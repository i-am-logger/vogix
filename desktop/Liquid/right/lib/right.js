.pragma library
.import "../../../Services/lib/power.js" as Power
// The right rail's numbers (gap page, "Right rail"): whole numbers with no
// leading zeros, and the empty string for a reading the host lacks (NaN),
// so a missing reading draws nothing rather than a 0.

const MinutesPerHour = 60;
const HoursPerDay = 24;
const SecondsPerMinute = 60;

function whole(x) {
    return Number.isNaN(x) ? "" : String(Math.round(x));
}

// A 0..1 fraction as a whole percent, without its unit.
function percent(fraction) {
    return Number.isNaN(fraction) ? "" : whole(fraction * 100);
}

function celsius(x) {
    return Number.isNaN(x) ? "" : whole(x) + " °C";
}

// What a used fraction leaves free.
function free(used) {
    return Number.isNaN(used) ? NaN : 1 - used;
}

function twoDigits(n) {
    return n < 10 ? "0" + n : String(n);
}

// Uptime the short way (UPT1): days and hours from a day, hours and
// minutes from an hour, and minutes alone under an hour ("1 min").
function uptime(seconds) {
    const minutes = Math.floor(seconds / SecondsPerMinute);
    const hours = Math.floor(minutes / MinutesPerHour);
    const days = Math.floor(hours / HoursPerDay);
    if (days > 0)
        return { values: [String(days), twoDigits(hours % HoursPerDay)], units: ["d", "h"] };
    if (hours > 0)
        return { values: [String(hours), twoDigits(minutes % MinutesPerHour)], units: ["h", "min"] };
    return { values: [String(minutes)], units: ["min"] };
}

// A reading in its three states (right-rail-readings.md): a value is drawn,
// an absent reading hides its part, an unreadable one says so; never a
// default in place of a reading.
const Unreadable = "unreadable";
const WattsUnit = "W";

function stated(state, value, format) {
    return state === Power.State.Value ? format(value) : state === Power.State.Unreadable ? Unreadable : "";
}

function temperature(state, degrees) {
    return stated(state, degrees, celsius);
}

function watts(state, power) {
    return stated(state, power, whole);
}

// A Watts history drawn against its own peak, never a percent scale; a gap
// (NaN) stays a gap.
function toPeak(history) {
    const peak = Math.max(0, ...history.filter(v => !Number.isNaN(v)));
    return history.map(v => peak > 0 ? v / peak : NaN);
}

// Every reading the rail draws, held while it is viewable and released on
// lock (the rail's Lease).
const Readings = ["cpu", "memory", "gpu", "uptime", "temp", "mounts", "power", "gpuTemperature", "memoryTemperature"];

// A row with two readings (the GPU's use and temperature) shows while either
// is present and hides only when both are absent (RRD6, architect's call).
function shown(hasUse, temperatureState) {
    return hasUse || temperatureState !== Power.State.Absent;
}

// A byte count the disk cell shows (DSK1, game designer; DSK2): nothing for
// an absent count.
// The units a byte count reads in, smallest first, each a thousand of the
// one before (DSK2): the value keeps two or three digits, rounded, never cut.
const ByteUnits = [{ unit: "MB", bytes: 1e6 }, { unit: "GB", bytes: 1e9 }, { unit: "TB", bytes: 1e12 }];
const NextUnit = 1000;
const WholeFrom = 10;

function rounded(value) {
    return value < WholeFrom ? value.toFixed(1) : String(Math.round(value));
}

function bytes(count) {
    if (Number.isNaN(count))
        return { value: "", unit: "" };
    let at = 0;
    while (at < ByteUnits.length - 1 && Number(rounded(count / ByteUnits[at].bytes)) >= NextUnit)
        at++;
    return { value: rounded(count / ByteUnits[at].bytes), unit: ByteUnits[at].unit };
}

// The total beneath the free space: "of 1.9 TB".
function ofTotal(count) {
    const total = bytes(count);
    return total.value === "" ? "" : "of " + total.value + " " + total.unit;
}
