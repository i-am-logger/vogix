.pragma library
// The power supply's reading (row 6b): sysfs text to typed values. Pure
// functions; PowerSupply.qml does the I/O.

// Absent: no manifest, or no power supply in it. Unreadable: a read failed.
var State = { Absent: 0, Value: 1, Unreadable: 2 };

// `vogix sensors power-supply` output → { power, temperature } input paths
// (temperature "" when the part has none), or null when there is no supply.
function parseInputs(text) {
    let inputs;
    try {
        inputs = JSON.parse(text);
    } catch (e) {
        return null;
    }
    if (inputs === null || typeof inputs.power !== "string" || inputs.power === "")
        return null;
    return { power: inputs.power, temperature: typeof inputs.temperature === "string" ? inputs.temperature : "" };
}

// An hwmon power input (microwatts) → watts; NaN unless it is a whole number.
function watts(text) {
    const value = text.trim();
    return /^[0-9]+$/.test(value) ? Number(value) / 1000000 : NaN;
}

// An hwmon temperature input (millidegrees) → degrees Celsius; NaN unless whole.
function celsius(text) {
    const value = text.trim();
    return /^-?[0-9]+$/.test(value) ? Number(value) / 1000 : NaN;
}

// Whether to read the supply now: only with its inputs resolved, while a
// lease is held (a cell visible and viewable), and never while locked.
function shouldSample(resolved, leases, locked) {
    return resolved && leases > 0 && !locked;
}

// A history (History<Watts>): the last `length` samples, oldest first, one per
// hwmon tick. An unreadable sample is kept as NaN, a gap, never a zero.
function pushHistory(history, value, length) {
    const next = history.concat([value]);
    return next.length > length ? next.slice(next.length - length) : next;
}

// `vogix sensors part` output → the part's temperature input path, or "" when
// the part is absent or has no temperature channel.
function parseTemperatureInput(text) {
    let inputs;
    try {
        inputs = JSON.parse(text);
    } catch (e) {
        return "";
    }
    return inputs !== null && typeof inputs.temperature === "string" ? inputs.temperature : "";
}
