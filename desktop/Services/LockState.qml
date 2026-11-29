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
        locker.running = true;
        return "locking";
    }

    // F4y (f4x finding 2): a refused lock, or no vogix-auth, is said, not
    // silent; the suspend hook's --wait-secure check is unchanged.
    Process {
        id: locker
        command: ["vogix", "desktop", "lock"]
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                console.warn("vogix: the lock was not taken (vogix desktop lock exited " + exitCode
                    + "); is vogix-auth running?");
        }
    }

    FileView {
        path: (Quickshell.env("XDG_RUNTIME_DIR") ?? "") + "/vogix-auth/state"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.locked = text().trim() === "locked"
        onLoadFailed: root.locked = false
    }
}
