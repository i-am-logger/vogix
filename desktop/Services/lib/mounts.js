.pragma library
// Filesystem capacity for SysStat's gauges: what a `df --output=pcent,
// fstype,target` run says about the mount points it was asked for, and
// which configured gauges a host has. Pure functions; SysStat.qml runs df.

// df's rows for the asked `points` → { usage: { point: 0..1 },
// capacity: { point: { totalBytes, freeBytes } } where df gave -B1 size,
// used and avail (DSK1), rootFsType }. A row counts only when its TARGET is a point that was
// asked for: df drops a path that does not exist, and answers for one
// that exists but is not a mount point with the filesystem containing it
// (a plain /persist directory reports "/"). rootFsType is "" when "/" was
// not reported.
function parseDf(text, points) {
    const usage = {};
    const capacity = {};
    let rootFsType = "";
    for (const line of text.split("\n")) {
        const m = line.match(/^\s*(\d+)%\s+(?:(\d+)\s+(\d+)\s+(\d+)\s+)?(\S+)\s+(\S.*)$/);
        if (!m || !points.includes(m[6]))
            continue;
        usage[m[6]] = Math.max(0, Math.min(1, Number(m[1]) / 100));
        if (m[2] !== undefined)
            capacity[m[6]] = { totalBytes: Number(m[2]), freeBytes: Number(m[4]) };
        if (m[6] === "/")
            rootFsType = m[5];
    }
    return { usage: usage, capacity: capacity, rootFsType: rootFsType };
}

// A root on tmpfs or ramfs is per-boot scratch (the impermanence layout):
// the storage is on the mounts listed beside it.
function inMemory(fsType) {
    return fsType === "tmpfs" || fsType === "ramfs";
}

// The configured gauges this host has, in their configured order: a
// mount point df measured (the root only while it is not RAM-backed),
// and `swap` while swap exists.
function present(gaugePoints, usage, rootInMemory, hasSwap) {
    const out = [];
    for (const p of gaugePoints) {
        const has = p === "swap" ? hasSwap
            : p === "/" ? usage[p] !== undefined && !rootInMemory
            : usage[p] !== undefined;
        if (has)
            out.push(p);
    }
    return out;
}
