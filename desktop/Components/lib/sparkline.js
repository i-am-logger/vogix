.pragma library

// A sparkline's runs: the history split at each gap (NaN, no reading taken at
// that step), so the line breaks there and never joins across it. Each run is
// { first, values }: `first` is its index in the history, `values` its
// samples, oldest first. A lone point between two gaps is not drawn: a run
// needs two samples to be a line.
function runs(history) {
    const found = [];
    let current = null;
    for (let i = 0; i <= history.length; i++) {
        if (i < history.length && !Number.isNaN(history[i])) {
            if (current === null)
                current = { first: i, values: [] };
            current.values.push(history[i]);
            continue;
        }
        if (current !== null && current.values.length > 1)
            found.push(current);
        current = null;
    }
    return found;
}
