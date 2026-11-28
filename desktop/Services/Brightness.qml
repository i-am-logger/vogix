pragma Singleton
// Backlight through brightnessctl: read from startup and every 30 s, on this
// service's own lifecycle (QG3: the Monitor panel only binds); set fires
// the OSD like the volume path does.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Services

Singleton {
    id: root

    property real level: -1   // 0..1, -1 = unread/no backlight

    Component.onCompleted: root.refresh()

    // A backlight can change outside vogix (keys, a power daemon dimming).
    // Timer (poll): a named poll: the backlight changes outside vogix, and no change event is wired in
    Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }

    function refresh(): void {
        readProc.running = false;
        readProc.running = true;
    }

    function set(value: real): void {
        const pct = Math.round(Math.max(0, Math.min(1, value)) * 100);
        Quickshell.execDetached(["brightnessctl", "set", pct + "%"]);
        root.level = pct / 100;
        Osd.show("brightness", root.level, false, "");
    }

    Process {
        id: readProc
        command: ["brightnessctl", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                // machine format: device,class,current,percent%,max
                const m = text.trim().split(",");
                if (m.length >= 5) {
                    const cur = Number(m[2]);
                    const max = Number(m[4]);
                    if (max > 0)
                        root.level = cur / max;
                }
            }
        }
    }
}
