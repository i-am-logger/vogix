.pragma library

// SysStat's status line, which the lock-sampling check reads: the samplers a
// reader holds, in this order, or "none". Pure; SysStat passes what it holds.
var Samplers = ["cpu", "memory", "net", "disk", "gpu", "uptime", "temp", "fans", "mounts", "power", "gpuTemperature", "memoryTemperature"];

// `held`: sampler name → whether a reader holds it now.
function line(held) {
    const on = Samplers.filter(name => held[name] === true);
    return on.length > 0 ? on.join(",") : "none";
}
