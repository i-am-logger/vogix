.pragma library
// The network backend's seam (NET1): absence and failure as typed values.
// Pure functions; NetworkBackend.qml reads the toolkit and acts. A
// passphrase passes straight through to the toolkit and is never an input
// here, so nothing this file returns can carry it.

// Why a part is missing. A closed set; its words are derived below.
var Absent = Object.freeze({ None: "None", NoService: "NoService", NoWifi: "NoWifi", NoWired: "NoWired" });

var Action = Object.freeze({ Connect: "Connect", Disconnect: "Disconnect", SetWifi: "SetWifi", Scan: "Scan" });

var Reason = Object.freeze({
    NeedsPassphrase: "NeedsPassphrase",
    WrongPassphrase: "WrongPassphrase",
    Absent: "Absent",
    Other: "Other"
});

function wifiAbsent(attached, hasWifiDevice) {
    return !attached ? Absent.NoService : hasWifiDevice ? Absent.None : Absent.NoWifi;
}

function wiredAbsent(attached, hasWiredDevice) {
    return !attached ? Absent.NoService : hasWiredDevice ? Absent.None : Absent.NoWired;
}

function absentWords(absent) {
    switch (absent) {
    case Absent.NoService:
        return "NetworkManager is not running";
    case Absent.NoWifi:
        return "No Wi-Fi device";
    case Absent.NoWired:
        return "No wired device";
    default:
        return "";
    }
}

// The toolkit's ConnectionFailReason value → Reason. `kinds` maps the
// toolkit's names to its values, so this file names no toolkit type.
function failReason(reason, kinds) {
    if (reason === kinds.NoSecrets)
        return Reason.NeedsPassphrase;
    if (reason === kinds.WifiAuthTimeout)
        return Reason.WrongPassphrase;
    return Reason.Other;
}

function failure(action, target, reason) {
    return Object.freeze({ action: action, target: target, reason: reason });
}

function failureWords(f) {
    const verb = { Connect: "connect to", Disconnect: "disconnect from", SetWifi: "switch Wi-Fi", Scan: "scan" }[f.action];
    const why = {
        NeedsPassphrase: "a passphrase is needed",
        WrongPassphrase: "wrong passphrase",
        Absent: "the device is missing",
        Other: "it failed"
    }[f.reason];
    return "Couldn't " + verb + (f.target === "" ? "" : " " + f.target) + ": " + why;
}
