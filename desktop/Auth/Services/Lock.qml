pragma Singleton
// The session lock: ONE WlSessionLock and ONE PamContext for the whole
// session (surfaces render per screen but authentication is singular).
// Locking REFUSES when the PAM service file is absent — never an
// unlockable screen. `secure` is the compositor's own confirmation that
// every output is covered.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import qs.Lock
import qs.Vogix

Singleton {
    id: root

    readonly property LockSettings conf: Config.lock
    readonly property string pamService: conf.pamService || "vogix-lock"
    property bool pamPresent: false

    // WlSessionLock's lockStateChanged is not reliable across versions:
    // 0.3.1 emits it when a lock ends but not when one engages, and 0.3.2's
    // unlock() emits it only if the session is still locked afterwards, so
    // a clean unlock emits nothing. A binding on sessionLock.locked would
    // go stale either way. The state is re-read after a lock request, after
    // an unlock, and on each of its signals instead.
    readonly property bool locked: root._locked
    readonly property bool secure: sessionLock.secure
    property bool _locked: false

    // The display daemon refuses a change while locked; it reads the lock itself
    // when it starts, so a restarted daemon needs no resend (D1b).
    onLockedChanged: {
        Quickshell.execDetached(["vogix", "display", root.locked ? "locked" : "unlocked"]);
        // The shell's display state (decision 0239 call 2), written below.
        stateFile.setText(root.locked ? "locked\n" : "unlocked\n");
    }

    // Auth state shared by every per-screen surface.
    property string authMessage: ""
    property bool authError: false
    property bool inProgress: false
    property var pendingResponse: null

    function lock(): string {
        if (!(conf.enable ?? true))
            return "refused: lock disabled in desktop.json";
        // Read the PAM file now, not only at start (F10): if it went away since,
        // a lock that engaged could never be unlocked.
        pamFile.reload();
        pamFile.waitForJob();
        if (!root.pamPresent) {
            console.warn("vogix: refusing to lock — /etc/pam.d/" + root.pamService
                + " is not configured (an unlockable screen is worse than an unlocked one)");
            return "refused: PAM service '" + root.pamService + "' not configured";
        }
        sessionLock.locked = true;
        root._locked = sessionLock.locked;
        return "locking";
    }

    function status(): string {
        return root.secure ? "secure" : (root.locked ? "locked" : "unlocked");
    }

    function submit(password: string): void {
        if (root.inProgress)
            return;
        root.authError = false;
        root.authMessage = "";
        root.inProgress = true;
        root.pendingResponse = password;
        pam.start();
    }

    FileView {
        id: pamFile
        path: "/etc/pam.d/" + root.pamService
        watchChanges: false
        onLoaded: root.pamPresent = true
        onLoadFailed: root.pamPresent = false
    }

    PamContext {
        id: pam
        config: root.pamService

        onResponseRequiredChanged: {
            if (responseRequired && root.pendingResponse !== null) {
                respond(root.pendingResponse);
                root.pendingResponse = null;
            }
        }

        onMessageChanged: {
            if (message !== "") {
                root.authMessage = message;
                root.authError = messageIsError;
            }
        }

        onCompleted: result => {
            root.inProgress = false;
            root.pendingResponse = null;
            if (result === PamResult.Success) {
                root.authMessage = "";
                root.authError = false;
                sessionLock.locked = false;
                root._locked = sessionLock.locked;
                root.restartIfReplaced();
            } else {
                // Wrong password / PAM failure: the screen STAYS locked.
                if (root.authMessage === "") {
                    root.authMessage = "Authentication failed";
                    root.authError = true;
                }
            }
        }
    }

    // The state the shell displays (decision 0239 call 2): written by atomic
    // rename into vogix-auth's runtime directory, which the unit makes 0700
    // with files 0600 (P9). Nothing here reads it back.
    readonly property string runtimeRoot: (Quickshell.env("XDG_RUNTIME_DIR") ?? "") + "/vogix-auth"

    FileView {
        id: stateFile
        path: root.runtimeRoot + "/state"
        atomicWrites: true
        blockLoading: true
        Component.onCompleted: setText(root.locked ? "locked\n" : "unlocked\n")
    }

    // Where this instance runs from, for the verb's IPC (qs -p).
    FileView {
        path: root.runtimeRoot + "/config-path"
        atomicWrites: true
        Component.onCompleted: setText(Quickshell.shellDir + "\n")
    }

    // P6: a switch never restarts vogix-auth (X-SwitchMethod keep-old). When the
    // unit now runs another store path, this instance restarts itself after an
    // unlock has completed, never while locked.
    FileView {
        id: expected
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/vogix-auth/expected"
        watchChanges: false
    }

    function restartIfReplaced(): void {
        expected.reload();
        const wanted = expected.text().trim();
        if (!root.locked && wanted.length > 0 && wanted !== Quickshell.shellDir)
            Quickshell.execDetached(["systemctl", "--user", "--no-block", "restart", "vogix-auth"]);
    }

    WlSessionLock {
        id: sessionLock

        onLockStateChanged: root._locked = sessionLock.locked
        onSecureStateChanged: root._locked = sessionLock.locked

        LockSurface {}
    }
}
