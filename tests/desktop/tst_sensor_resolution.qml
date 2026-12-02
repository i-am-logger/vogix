// A sensor reading created before Config has loaded resolves once the manifest
// arrives, again when it changes, and goes absent (no manifest) when it empties.
import QtQuick
import QtTest
import qs.Services.Sensors

TestCase {
    name: "SensorResolution"

    SensorResolution {
        id: resolution
    }

    SignalSpy {
        id: requests
        target: resolution
        signalName: "requested"
    }

    SignalSpy {
        id: clears
        target: resolution
        signalName: "cleared"
    }

    function test_follows_the_manifest() {
        compare(requests.count, 0, "SENSOR-RESOLVE resolved with no manifest");
        resolution.manifest = "/etc/sensors.json";
        compare(requests.count, 1, "SENSOR-RESOLVE the arriving manifest wasn't resolved");
        resolution.manifest = "/etc/other.json";
        compare(requests.count, 2, "SENSOR-RESOLVE a changed manifest wasn't resolved");
        resolution.manifest = "";
        compare(clears.count, 1, "SENSOR-ABSENT an emptied manifest kept its inputs");
        compare(resolution.absence, SensorResolution.NoManifest, "SENSOR-ABSENT no reason given");
    }
}
