pragma Singleton
// The shell's notification server — the org.freedesktop.Notifications owner
// (mako's replacement). Rules come from desktop.json: normal popups expire,
// CRITICAL never does, per-app rules pin timeout/accent/DND-bypass.
//
// Live popups are mirrored to ONE state file (atomic setText) so a shell
// restart mid-YubiKey-prompt loses nothing; a capped history feeds
// `vogix desktop notify history` (read directly by the CLI, no IPC needed).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.Vogix
import "lib/notifs.js" as NotifsLib

Singleton {
    id: root

    // The popups, oldest first: NotificationPopup records made from
    // popupType, destroyed when dropped. liveRefs holds each live popup's
    // server object (not serializable), looked up by key (liveOf).
    property list<NotificationPopup> popups
    property list<NotificationRef> liveRefs
    property bool dnd: false
    property int nextKey: 1

    readonly property NotificationSettings conf: Config.notifications
    readonly property bool enabled: conf.enable ?? true

    function ruleFor(appName) {
        return (conf.appRules ?? {})[appName] ?? {};
    }

    // Quiet: do-not-disturb, or the focused window is fullscreen (games,
    // video, presentations). Hyprland's fullscreen event updates ActiveWindow.
    readonly property bool quiet: root.dnd || (ActiveWindow.geometry?.fullscreen ?? 0) > 0

    // A popup shows unless quiet holds it back (alerts and rule-exempt apps
    // always show).
    function shows(p: NotificationPopup): bool {
        return NotifsLib.routeOf(p.kind, root.quiet, ruleFor(p.appName).bypassDnd ?? false) === NotifsLib.Route.Stack;
    }

    function liveOf(key: int): Notification {
        return root.liveRefs.find(r => r.key === key)?.notification ?? null;
    }

    Component {
        id: popupType
        NotificationPopup {}
    }

    Component {
        id: actionType
        CardAction {}
    }

    Component {
        id: refType
        NotificationRef {}
    }

    NotificationServer {
        id: server
        bodySupported: true
        persistenceSupported: true
        // GetCapabilities lists `actions` and `icon-static` only because a
        // card shows them: senders read the list to know (baud's notify.rs).
        actionsSupported: true
        imageSupported: true
        keepOnReload: true

        onNotification: n => {
            if (!root.enabled)
                return;
            const rule = root.ruleFor(n.appName);
            const kind = NotifsLib.kindOf(n.urgency, n.transient, NotifsLib.Origin.Bus);
            // The transient hint as the sender set it: true, false, or unset.
            const transientHint = n.transient ? true : (n.hints.transient === false ? false : undefined);
            const now = Date.now();
            const head = NotifsLib.groupHeadFor(root.popups, n.appName, kind, now, root.conf.groupWindow);
            const fields = {
                key: root.nextKey++,
                appName: n.appName,
                summary: n.summary,
                body: n.body,
                urgency: n.urgency,
                kind: kind,
                group: head ? head.key : 0,
                accent: rule.accent ?? "",
                // 0 = never expires: an alert is latched (the mako rule this
                // shell inherits); a sender's -1 = this server's default.
                timeout: NotifsLib.lifetimeOf(kind, n.expireTimeout, rule.timeout, root.conf.defaultTimeout,
                    root.conf.feedLifetime),
                at: now,
                live: true,
                appIcon: n.appIcon,
                image: n.image,
                desktopIcon: n.desktopEntry !== "" ? (DesktopEntries.byId(n.desktopEntry)?.icon ?? "") : ""
            };
            if (NotifsLib.keepsInHistory(kind, transientHint))
                root.appendHistory(fields);
            // Quiet sends it straight to history: it never pops up, and an
            // untracked notification is let go by the server.
            if (NotifsLib.routeOf(kind, root.quiet, rule.bypassDnd ?? false) === NotifsLib.Route.History)
                return;
            n.tracked = true;
            const entry = popupType.createObject(root, fields);
            // Copies: the live NotificationAction objects stay on the server
            // object in liveRefs, which invoke() goes through.
            entry.actions = Array.from(n.actions ?? []).map(a => actionType.createObject(entry,
                { identifier: a.identifier, text: a.text }));
            root.liveRefs = Array.from(root.liveRefs).concat([refType.createObject(root,
                { key: fields.key, notification: n })]);
            n.closed.connect(() => root.drop(fields.key));
            root.popups = Array.from(root.popups).concat([entry]);
            root.save();
        }
    }

    // Remove from the model (server object may already be gone). Cards that
    // merged into it regroup under the oldest of them.
    function drop(key: int): void {
        const members = root.popups.filter(p => p.group === key);
        members.forEach(p => p.group = p.key === members[0].key ? 0 : members[0].key);
        const gone = root.popups.find(p => p.key === key);
        const goneRef = root.liveRefs.find(r => r.key === key);
        root.liveRefs = root.liveRefs.filter(r => r.key !== key);
        root.popups = root.popups.filter(p => p.key !== key);
        goneRef?.destroy();
        gone?.destroy();
        root.save();
    }

    function dismiss(key: int): void {
        // A merged card goes with the card it merged into.
        root.popups.filter(p => p.group === key).forEach(p => root.dismiss(p.key));
        const n = root.liveOf(key);
        if (n)
            n.dismiss(); // closed() drops the entry
        else
            root.drop(key); // restored entry: no live object
    }

    // A button: invoke that action on the live notification. Quickshell
    // sends ActionInvoked and closes the notification unless it is
    // resident; closed() drops the card.
    function invoke(key: int, identifier: string): void {
        const n = root.liveOf(key);
        const action = n ? Array.from(n.actions ?? []).find(a => a.identifier === identifier) : null;
        if (action)
            action.invoke();
        else
            root.dismiss(key);
    }

    // A click on the card body: the sender's default action when it has
    // one, else a dismiss. A restored card has no live object, so it has
    // no actions and its click dismisses.
    function click(key: int): void {
        const entry = root.popups.find(p => p.key === key);
        const action = entry && root.liveOf(key) ? NotifsLib.defaultAction(entry.actions) : null;
        if (action)
            root.invoke(key, action.identifier);
        else
            root.dismiss(key);
    }

    // What each card offers, for `qs ipc call notify cards`: its button
    // identifiers, its default action and its icon source.
    function cards(): string {
        return JSON.stringify(root.popups.map(p => ({
            key: p.key,
            appName: p.appName,
            buttons: NotifsLib.buttons(p.actions).map(a => a.identifier),
            defaultAction: NotifsLib.defaultAction(p.actions)?.identifier ?? "",
            icon: NotifsLib.iconSource(p)
        })));
    }

    // The newest card's button at `position` (0 for the first), as the card
    // shows them; no such button runs nothing.
    function invokeNewest(position: int) {
        const entry = root.popups[root.popups.length - 1];
        const button = entry ? NotifsLib.buttons(entry.actions)[position] : undefined;
        if (button)
            root.invoke(entry.key, button.identifier);
    }

    function dismissNewest() {
        if (root.popups.length > 0)
            root.dismiss(root.popups[root.popups.length - 1].key);
    }

    function dismissAll() {
        [...root.popups].forEach(p => root.dismiss(p.key));
    }

    function expire(key: int): void {
        root.popups.filter(p => p.group === key).forEach(p => root.expire(p.key));
        const n = root.liveOf(key);
        if (n)
            n.expire();
        else
            root.drop(key);
    }

    function setDnd(v) {
        root.dnd = v;
        dndFile.setText(JSON.stringify({ dnd: v }));
    }

    // ── persistence ──
    // Every field but the live server object survives a restart — `at`
    // included, so a restored card still stamps when it ARRIVED. Not its
    // actions (the sender's ids die with the server object) nor its image
    // (an image hint is served by this process only).
    function save() {
        stateFile.setText(JSON.stringify(root.popups.map(p => ({
            key: p.key, appName: p.appName, summary: p.summary, kind: p.kind, group: p.group,
            body: p.body, urgency: p.urgency, accent: p.accent,
            timeout: p.timeout, at: p.at, live: false,
            actions: [], appIcon: p.appIcon ?? "", image: "", desktopIcon: p.desktopIcon ?? ""
        }))));
    }

    function appendHistory(entry) {
        const h = root.history();
        h.push({
            at: new Date().toISOString(), appName: entry.appName,
            summary: entry.summary, body: entry.body, urgency: entry.urgency, kind: entry.kind
        });
        historyFile.setText(JSON.stringify(h.slice(-100)));
    }

    // An entry saved before the rename carries `class`: it reads as `kind`,
    // and appendHistory writes it back that way.
    function history() {
        try {
            return (JSON.parse(historyFile.text()) ?? []).map(NotifsLib.fromSaved);
        } catch (e) {
            return [];
        }
    }

    FileView {
        id: stateFile
        path: Paths.stateRoot + "/desktop/notifications.json"
        watchChanges: false
        onLoaded: {
            // Restore what a crash/restart left behind — mid-prompt criticals
            // must survive. Restored entries have no live server object.
            try {
                const kept = JSON.parse(text());
                if (Array.isArray(kept) && kept.length > 0 && root.popups.length === 0) {
                    root.popups = kept.map(NotifsLib.fromSaved).map(p => popupType.createObject(root, {
                        key: p.key, appName: p.appName, summary: p.summary, body: p.body,
                        urgency: p.urgency, kind: p.kind, group: p.group ?? 0, accent: p.accent ?? "",
                        timeout: p.timeout, at: p.at, live: false, appIcon: p.appIcon ?? "",
                        image: "", desktopIcon: p.desktopIcon ?? ""
                    }));
                    root.nextKey = 1 + kept.reduce((m, p) => Math.max(m, p.key), 0);
                }
            } catch (e) {}
        }
    }

    FileView {
        id: historyFile
        path: Paths.stateRoot + "/desktop/notifications-history.json"
        watchChanges: false
    }

    FileView {
        id: dndFile
        path: Paths.stateRoot + "/desktop/dnd.json"
        watchChanges: false
        onLoaded: {
            try {
                root.dnd = JSON.parse(text()).dnd === true;
            } catch (e) {}
        }
    }
}
