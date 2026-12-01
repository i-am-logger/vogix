.pragma library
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

// Uptime as two value and unit pairs: days and hours, or hours and
// minutes under a day.
function uptime(seconds) {
    const minutes = Math.floor(seconds / SecondsPerMinute);
    const hours = Math.floor(minutes / MinutesPerHour);
    const days = Math.floor(hours / HoursPerDay);
    return days > 0
        ? { values: [String(days), twoDigits(hours % HoursPerDay)], units: ["d", "h"] }
        : { values: [String(hours), twoDigits(minutes % MinutesPerHour)], units: ["h", "min"] };
}
