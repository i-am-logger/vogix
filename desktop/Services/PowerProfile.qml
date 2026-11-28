pragma Singleton
// The power profile (power-profiles-daemon, through powerprofilesctl) and the
// kernel line the Power panel shows. Read from startup, on this service's own
// lifecycle, and re-read after every set; the panel only binds (QG3: a panel
// never loads on show).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property list<string> profiles: ["power-saver", "balanced", "performance"]

    // The daemon's own answer: what `powerprofilesctl get` printed. It
    // prints a profile name only when the daemon answered (a failure goes
    // to stderr, a missing binary prints nothing), so a known name IS the
    // availability signal.
    property string profile: ""
    readonly property bool profilesAvailable: profiles.includes(profile)
    readonly property bool setting: setProc.running

    property string uname: ""

    Component.onCompleted: {
        profileProc.running = true;
        unameProc.running = true;
    }

    function set(p: string): void {
        setProc.command = ["powerprofilesctl", "set", p];
        setProc.running = true;
    }

    Process {
        id: profileProc
        command: ["powerprofilesctl", "get"]
        stdout: StdioCollector {
            onStreamFinished: root.profile = text.trim()
        }
    }

    // The highlight follows the daemon, never the click: whatever the set
    // did (a refused profile included), the row re-reads the result.
    Process {
        id: setProc
        onRunningChanged: {
            if (!running)
                profileProc.running = true;
        }
    }

    Process {
        id: unameProc
        command: ["uname", "-snrm"]
        stdout: StdioCollector {
            onStreamFinished: root.uname = text.trim()
        }
    }
}
