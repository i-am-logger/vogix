// One part's temperature for the Liquid frame's right rail (the graphics and
// memory cells): degrees with the time of the reading, from the sensors
// manifest's part of `kind`. `vogix sensors part` resolves its input file once
// at start and again only after a failed read; SysStat's hwmon timer calls
// sample(), since sysfs sends no change events.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Vogix
import qs.Services.Sensors
import "lib/power.js" as Power

Scope {
    id: root

    // The manifest's part kind: "graphics" or "memory".
    required property string kind
    // Power.State: Absent (no manifest, no such part, or its sensors aren't
    // loaded), Value, or Unreadable (the last read failed).
    property int state: Power.State.Absent
    property real celsius: NaN
    property date readAt
    property string temperaturePath: ""
    // Cells hold a lease while visible and viewable (SysStat's refs).
    property int leases: 0
    readonly property bool wanted: Power.shouldSample(root.temperaturePath !== "", root.leases, LockState.locked)

    function resolve(): void {
        if (Config.sensors.manifest !== "" && !resolver.running)
            resolver.running = true;
    }

    function sample(): void {
        if (root.wanted)
            temperatureFile.reload();
    }

    // Resolves when Config's manifest arrives or changes; absent when it empties.
    SensorResolution {
        id: resolution
        manifest: Config.sensors.manifest
        onRequested: root.resolve()
        onCleared: {
            root.temperaturePath = "";
            root.state = Power.State.Absent;
        }
    }

    Process {
        id: resolver
        command: ["vogix", "sensors", "part", root.kind, Config.sensors.manifest]
        stdout: StdioCollector {
            onStreamFinished: {
                root.temperaturePath = Power.parseTemperatureInput(text);
                if (root.temperaturePath === "") {
                    root.state = Power.State.Absent;
                    resolution.absence = SensorResolution.NoPart;
                }

            }
        }
    }

    FileView {
        id: temperatureFile
        path: root.temperaturePath
        watchChanges: false
        onLoaded: {
            const reading = Power.celsius(text());
            if (isNaN(reading)) {
                root.state = Power.State.Unreadable;
                root.temperaturePath = "";
                root.resolve();
                return;
            }
            root.celsius = reading;
            root.readAt = new Date();
            root.state = Power.State.Value;
        }
        onLoadFailed: {
            root.state = Power.State.Unreadable;
            root.temperaturePath = "";
            root.resolve();
        }
    }
}
