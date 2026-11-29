pragma Singleton
// The lock as the shell sees it: display state only (decision 0239 call 2).
// vogix-auth holds the lock and writes `locked` or `unlocked` to its state file;
// the shell reads it on change, and asks for a lock through the verb, which
// fails loudly when vogix-auth is not running (P8).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool locked: false

    function lock(): string {
        Quickshell.execDetached(["vogix", "desktop", "lock"]);
        return "locking";
    }

    FileView {
        path: (Quickshell.env("XDG_RUNTIME_DIR") ?? "") + "/vogix-auth/state"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.locked = text().trim() === "locked"
        onLoadFailed: root.locked = false
    }
}
