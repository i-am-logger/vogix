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

    // [{ key, appName, summary, body, urgency, class, group, accent, timeout, at, live }]
    // `class` is the notification's shape (lib/notifs.js Class); `group` is
    // the key of the card it merged into, 0 for a card of its own.
    // `at` is the arrival time (epoch ms); `live` indexes into liveRefs
    // (server objects are not serializable).
    property var popups: []
    property var liveRefs: ({})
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
    // always show). A card restored from before NT1a has no class: its
    // urgency gives it one.
    function shows(p) {
        const cls = p.class ?? NotifsLib.classOf(p.urgency, false, NotifsLib.Origin.Bus);
        return NotifsLib.routeOf(cls, root.quiet, ruleFor(p.appName).bypassDnd ?? false) === NotifsLib.Route.Stack;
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
            const cls = NotifsLib.classOf(n.urgency, n.transient, NotifsLib.Origin.Bus);
            // The transient hint as the sender set it: true, false, or unset.
            const transientHint = n.transient ? true : (n.hints.transient === false ? false : undefined);
            const now = Date.now();
            const head = NotifsLib.groupHeadFor(root.popups, n.appName, cls, now, root.conf.groupWindow);
            const entry = {
                key: root.nextKey++,
                appName: n.appName,
                summary: n.summary,
                body: n.body,
                urgency: n.urgency,
                class: cls,
                group: head ? head.key : 0,
                accent: rule.accent ?? null,
                // 0 = never expires: an alert is latched (the mako rule this
                // shell inherits); a sender's -1 = this server's default.
                timeout: NotifsLib.lifetimeOf(cls, n.expireTimeout, rule.timeout, root.conf.defaultTimeout,
                    root.conf.feedLifetime),
                at: now,
                live: true,
                // Plain copies: the live NotificationAction objects stay on
                // the server object in liveRefs, which invoke() goes through.
                actions: Array.from(n.actions ?? []).map(a => ({ identifier: a.identifier, text: a.text })),
                appIcon: n.appIcon,
                image: n.image,
                desktopIcon: n.desktopEntry !== "" ? (DesktopEntries.byId(n.desktopEntry)?.icon ?? "") : ""
            };
            if (NotifsLib.keepsInHistory(cls, transientHint))
                root.appendHistory(entry);
            // Quiet sends it straight to history: it never pops up, and an
            // untracked notification is let go by the server.
            if (NotifsLib.routeOf(cls, root.quiet, rule.bypassDnd ?? false) === NotifsLib.Route.History)
                return;
            n.tracked = true;
            root.liveRefs[entry.key] = n;
            n.closed.connect(() => root.drop(entry.key));
            root.popups = root.popups.concat([entry]);
            root.save();
        }
    }

    // Remove from the model (server object may already be gone). Cards that
    // merged into it regroup under the oldest of them.
    function drop(key) {
        const members = root.popups.filter(p => p.group === key);
        if (members.length > 0)
            root.popups = root.popups.map(p => p.group !== key ? p
                : Object.assign({}, p, { group: p.key === members[0].key ? 0 : members[0].key }));
        delete root.liveRefs[key];
        root.popups = root.popups.filter(p => p.key !== key);
        root.save();
    }

    function dismiss(key) {
        // A merged card goes with the card it merged into.
        root.popups.filter(p => p.group === key).forEach(p => root.dismiss(p.key));
        const n = root.liveRefs[key];
        if (n)
            n.dismiss(); // closed() drops the entry
        else
            root.drop(key); // restored entry: no live object
    }

    // A button: invoke that action on the live notification. Quickshell
    // sends ActionInvoked and closes the notification unless it is
    // resident; closed() drops the card.
    function invoke(key, identifier) {
        const n = root.liveRefs[key];
        const action = n ? Array.from(n.actions ?? []).find(a => a.identifier === identifier) : null;
        if (action)
            action.invoke();
        else
            root.dismiss(key);
    }

    // A click on the card body: the sender's default action when it has
    // one, else a dismiss. A restored card has no live object, so it has
    // no actions and its click dismisses.
    function click(key) {
        const entry = root.popups.find(p => p.key === key);
        const action = entry && root.liveRefs[key] ? NotifsLib.defaultAction(entry.actions) : null;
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

    function expire(key) {
        root.popups.filter(p => p.group === key).forEach(p => root.expire(p.key));
        const n = root.liveRefs[key];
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
            key: p.key, appName: p.appName, summary: p.summary, class: p.class, group: p.group,
            body: p.body, urgency: p.urgency, accent: p.accent,
            timeout: p.timeout, at: p.at, live: false,
            actions: [], appIcon: p.appIcon ?? "", image: "", desktopIcon: p.desktopIcon ?? ""
        }))));
    }

    function appendHistory(entry) {
        const h = root.history();
        h.push({
            at: new Date().toISOString(), appName: entry.appName,
            summary: entry.summary, body: entry.body, urgency: entry.urgency, class: entry.class
        });
        historyFile.setText(JSON.stringify(h.slice(-100)));
    }

    function history() {
        try {
            return JSON.parse(historyFile.text()) ?? [];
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
                    root.popups = kept.map(p => Object.assign({ class: NotifsLib.classOf(p.urgency, false, NotifsLib.Origin.Bus), group: 0 }, p));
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
