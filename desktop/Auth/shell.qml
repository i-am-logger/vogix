// vogix-auth: the session lock in its own Quickshell config, process and user
// unit (decision 0239; research/F4.md). It holds the lock, its surfaces and the
// PAM context, and loads no plugin. The shell only asks it to lock (the
// `vogix desktop lock` verb) and reads the state file it writes.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Services

ShellRoot {
    // The lock runs from startup: its PAM preflight and its state file.
    readonly property QtObject lock: Lock

    // P4: lock and status only; nothing unlocks, submits or carries text.
    IpcHandler {
        target: "lock"

        function lock(): string { return Lock.lock(); }
        function status(): string { return Lock.status(); }
    }
}
