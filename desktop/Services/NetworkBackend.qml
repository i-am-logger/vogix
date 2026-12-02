pragma Singleton
// Whether quickshell's Networking has its NetworkManager backend, and the
// way back when it does not. quickshell builds that backend once per
// process, so a shell that starts before NetworkManager is on the system
// bus has no network state for its whole life. Only in that state, a
// dbus-monitor subscription waits for NetworkManager to take its bus name
// (an event, not a poll), and a shell run by systemd then exits with
// status 75, which the vogix-desktop unit answers with a fresh start that
// attaches. A restart due while the session is locked waits for the
// unlock, so the lock surface never drops out from under the user.
//
// It also holds the network's typed state and actions (NET1): why Wi-Fi or
// wired is absent, whether the toolkit scans, and the last action's
// failure, cleared at the next action. A passphrase goes straight to the
// toolkit and is never kept, logged or shown.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Services
import "lib/dbus.js" as DBus
import "lib/network.js" as Network

Singleton {
    id: root

    readonly property string service: "org.freedesktop.NetworkManager"
    readonly property bool attached: Networking.backend !== NetworkBackendType.None
    // systemd sets INVOCATION_ID for every unit it runs. An unsupervised
    // shell (a dev `qs -p`, the smoke) has nothing to start it again, so it
    // only reports the missing backend.
    readonly property bool selfRestarts: (Quickshell.env("INVOCATION_ID") ?? "") !== ""
    // NetworkManager has taken its bus name since the shell started
    // without it.
    property bool appeared: false
    property var _parse: DBus.initialState()

    readonly property WifiDevice wifiDevice: root._device(DeviceType.Wifi) as WifiDevice
    readonly property NetworkDevice wiredDevice: root._device(DeviceType.Wired)
    readonly property string wifiAbsent: Network.wifiAbsent(root.attached, root.wifiDevice !== null)
    readonly property string wiredAbsent: Network.wiredAbsent(root.attached, root.wiredDevice !== null)
    readonly property bool scanning: root.wifiDevice?.scannerEnabled ?? false
    readonly property bool wifiEnabled: Networking.wifiEnabled ?? false
    readonly property bool wifiConnected: root.wifiDevice?.connected ?? false
    readonly property list<NetworkDevice> wiredDevices: Networking.devices.values.filter(device => device.type === DeviceType.Wired)
    readonly property bool wiredConnected: root.wiredDevices.some(device => device.connected)
    readonly property string failureWords: root.failure === null ? "" : Network.failureWords(root.failure)
    readonly property Failure failure: root._failed ? failureValue : null
    property bool _failed: false
    property WifiNetwork _pending: null

    component Failure: QtObject {
        property string action
        property string target
        property string reason
    }

    Failure {
        id: failureValue
    }

    function _device(type: int): NetworkDevice {
        for (const device of Networking.devices.values)
            if (device.type === type)
                return device;
        return null;
    }

    function _begin(): void {
        root._failed = false;
    }

    function _fail(action: string, target: string, reason: string): void {
        const f = Network.failure(action, target, reason);
        failureValue.action = f.action;
        failureValue.target = f.target;
        failureValue.reason = f.reason;
        root._failed = true;
    }

    // A network NetworkManager does not know needs one unless it is open.
    function needsPassphrase(network: WifiNetwork): bool {
        return !network.known && network.security !== WifiSecurityType.Open;
    }

    // An empty passphrase connects with what NetworkManager already knows.
    function connect(network: WifiNetwork, passphrase: string): void {
        root._begin();
        if (root.wifiDevice === null)
            return root._fail(Network.Action.Connect, network.name, Network.Reason.Absent);
        root._pending = network;
        if (passphrase === "")
            network.connect();
        else
            network.connectWithPsk(passphrase);
    }

    function disconnect(network: WifiNetwork): void {
        root._begin();
        network.disconnect();
    }

    function setWifi(enabled: bool): void {
        root._begin();
        if (!root.attached)
            return root._fail(Network.Action.SetWifi, "", Network.Reason.Absent);
        Networking.wifiEnabled = enabled;
    }

    function setScanning(enabled: bool): void {
        root._begin();
        if (root.wifiDevice === null)
            return root._fail(Network.Action.Scan, "", Network.Reason.Absent);
        root.wifiDevice.scannerEnabled = enabled;
    }

    Connections {
        target: root._pending

        function onConnectionFailed(reason: int): void {
            root._fail(Network.Action.Connect, root._pending.name, Network.failReason(reason, {
                NoSecrets: ConnectionFailReason.NoSecrets,
                WifiAuthTimeout: ConnectionFailReason.WifiAuthTimeout
            }));
        }
    }

    function _onAppeared(): void {
        if (root.appeared)
            return;
        root.appeared = true;
        root._restartIfUnlocked();
    }

    function _restartIfUnlocked(): void {
        if (!root.appeared || LockState.locked)
            return;
        console.info("NetworkBackend: NetworkManager appeared after the shell started; restarting to attach");
        Qt.exit(75);
    }

    Connections {
        target: LockState

        function onLockedChanged(): void {
            root._restartIfUnlocked();
        }
    }

    Process {
        id: watchProc

        running: !root.attached && root.selfRestarts && !root.appeared
        command: ["dbus-monitor", "--system", DBus.ownerChangeRule(root.service)]

        stdout: SplitParser {
            onRead: line => {
                const r = DBus.step(root._parse, line);
                root._parse = r.state;
                if (r.event === null)
                    return;
                if (r.event.kind === "subscribed")
                    presenceProc.running = true;
                else if (r.event.name === root.service && r.event.newOwner !== "")
                    root._onAppeared();
            }
        }

        onRunningChanged: {
            if (!running && !root.attached && root.selfRestarts && !root.appeared)
                console.warn("NetworkBackend: dbus-monitor exited; the shell will not reattach to NetworkManager on its own");
        }
    }

    // Closes the gap between quickshell giving up on the backend and the
    // subscription taking effect: asked once, as soon as the monitor is
    // live.
    Process {
        id: presenceProc

        command: ["dbus-send", "--system", "--print-reply", "--dest=org.freedesktop.DBus",
            "/org/freedesktop/DBus", "org.freedesktop.DBus.NameHasOwner", "string:" + root.service]

        stdout: StdioCollector {
            onStreamFinished: {
                if (DBus.hasOwnerReply(text))
                    root._onAppeared();
            }
        }
    }
}
