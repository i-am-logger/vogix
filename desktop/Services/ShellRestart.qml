pragma Singleton
// A restart the deploy asks for (F4t): at once when the session is unlocked,
// else right after the next unlock, since the session lock lives in this
// process. Exit 75 is the unit's restart-me status (home-manager module).
import QtQuick
import Quickshell

Singleton {
    id: root

    property bool pending: false

    function request(): string {
        if (!LockState.locked) {
            Qt.exit(75);
            return "restarting";
        }
        root.pending = true;
        return "after-unlock";
    }

    Connections {
        target: LockState

        function onLockedChanged(): void {
            if (root.pending && !LockState.locked)
                Qt.exit(75);
        }
    }
}
