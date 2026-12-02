pragma ComponentBehavior: Bound
// The one entry for vogix apps (FV10): `quickshell -p <root>/app.qml` with
// VOGIX_APP_ID set. It loads apps/<id>/App.qml by path, as the shell loads a
// plugin's file, so the app's `qs.` imports resolve against this root, and
// hands the app's views to the host. No id, or no such app: it exits 1.
import QtQuick
import Quickshell
import "AppKind"

ShellRoot {
    id: root

    readonly property string appId: Quickshell.env("VOGIX_APP_ID") ?? ""

    Component.onCompleted: if (root.appId === "") {
        console.warn("vogix app: no VOGIX_APP_ID");
        Qt.exit(1);
    }

    Loader {
        id: appFile

        source: root.appId === "" ? "" : Qt.resolvedUrl("apps/" + root.appId + "/App.qml")
        onStatusChanged: if (appFile.status === Loader.Error) {
            console.warn("vogix app: cannot load", appFile.source);
            Qt.exit(1);
        }
    }

    LazyLoader {
        active: appFile.status === Loader.Ready

        AppHost {
            app: appFile.item as AppView
        }
    }
}
