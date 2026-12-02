// The power supply's reading for the Liquid frame's right rail (row 6b):
// watts and degrees with the time of the reading, from the sensors
// manifest's power-supply part. `vogix sensors power-supply` resolves its
// input files once at start and again only after a failed read (hwmon
// numbers can change on a driver reload); SysStat's hwmon timer calls
// sample(), since sysfs sends no change events.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Vogix
import qs.Services.Sensors
import "lib/power.js" as Power

Scope {
    id: root

    // Power.State: Absent (no manifest or no power supply), Value, or
    // Unreadable (the last read failed). Never a zero standing in for absent.
    property int state: Power.State.Absent
    property real watts: NaN
    property real celsius: NaN
    property date readAt
    // History<Watts>: one sample per hwmon tick (3 s), oldest first; a failed
    // read is NaN, a gap, never a zero (the meaning is Sparkline.values').
    readonly property int historyLength: 60
    property list<real> wattsHistory: []
    property string powerPath: ""
    property string temperaturePath: ""
    // Cells hold a lease while visible and viewable (SysStat.powerRefs).
    property int leases: 0
    readonly property bool wanted: Power.shouldSample(root.powerPath !== "", root.leases, LockState.locked)

    function resolve(): void {
        if (Config.sensors.manifest !== "" && !resolver.running)
            resolver.running = true;
    }

    function failed(): void {
        root.state = Power.State.Unreadable;
        root.wattsHistory = Power.pushHistory(root.wattsHistory, NaN, root.historyLength);
        root.powerPath = "";
        root.resolve();
    }

    function sample(): void {
        if (!root.wanted)
            return;
        powerFile.reload();
        if (root.temperaturePath !== "")
            temperatureFile.reload();
    }

    // Resolves when Config's manifest arrives or changes; absent when it empties.
    SensorResolution {
        id: resolution
        manifest: Config.sensors.manifest
        onRequested: root.resolve()
        onCleared: {
            root.powerPath = "";
            root.temperaturePath = "";
            root.state = Power.State.Absent;
        }
    }

    Process {
        id: resolver
        command: ["vogix", "sensors", "power-supply", Config.sensors.manifest]
        stdout: StdioCollector {
            onStreamFinished: {
                const inputs = Power.parseInputs(text);
                root.powerPath = inputs ? inputs.power : "";
                root.temperaturePath = inputs ? inputs.temperature : "";
                if (!inputs) {
                    root.state = Power.State.Absent;
                    resolution.absence = SensorResolution.NoPart;
                }

            }
        }
    }

    FileView {
        id: powerFile
        path: root.powerPath
        watchChanges: false
        onLoaded: {
            const reading = Power.watts(text());
            if (isNaN(reading)) {
                root.failed();
                return;
            }
            root.watts = reading;
            root.wattsHistory = Power.pushHistory(root.wattsHistory, reading, root.historyLength);
            root.readAt = new Date();
            root.state = Power.State.Value;
        }
        onLoadFailed: root.failed()
    }

    FileView {
        id: temperatureFile
        path: root.temperaturePath
        watchChanges: false
        onLoaded: root.celsius = Power.celsius(text())
        onLoadFailed: root.celsius = NaN
    }
}
