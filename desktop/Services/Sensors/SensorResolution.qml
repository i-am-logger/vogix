// When a sensor reading asks `vogix sensors` for its input files: the reading
// follows the configuration's manifest. Pure QML (no I/O), so the logic tests
// load it; PowerSupply and PartTemperature run the resolver on `requested`.
import QtQuick

QtObject {
    id: root

    // desktop.json's sensors.manifest; "" until Config has loaded, or with none.
    property string manifest: ""
    // Why the reading is absent: no manifest, or the resolver found no part.
    enum Absence {
        NoManifest,
        NoPart
    }
    property int absence: SensorResolution.NoManifest

    // Run the resolver for `manifest` now.
    signal requested
    // The manifest emptied: drop the resolved inputs.
    signal cleared

    onManifestChanged: {
        if (root.manifest === "") {
            root.absence = SensorResolution.NoManifest;
            root.cleared();
        } else {
            root.requested();
        }
    }

    // A manifest already set at creation sends no change.
    Component.onCompleted: {
        if (root.manifest !== "")
            root.requested();
    }
}
