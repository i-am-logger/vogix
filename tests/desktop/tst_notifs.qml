import QtQuick
import QtTest
import "../../desktop/Services/lib/notifs.js" as Notifs

// A card's actions, its click and its icon, from what the sender gave
// (Desktop Notifications: actions are identifier/label pairs; the "default"
// action is the one a click on the notification invokes, and need not be
// shown).
TestCase {
    name: "Notifs"

    function action(id, text) {
        return { identifier: id, text: text };
    }

    function test_buttons_are_every_action_but_the_default_in_order() {
        const acts = [action("later", "Later"), action("default", "Open"), action("mute", "Mute")];
        compare(Notifs.buttons(acts).map(a => a.identifier), ["later", "mute"]);
    }

    function test_no_actions_no_buttons() {
        compare(Notifs.buttons([]).length, 0);
        compare(Notifs.buttons(undefined).length, 0);
    }

    function test_the_default_action_is_found() {
        const acts = [action("later", "Later"), action("default", "Open")];
        compare(Notifs.defaultAction(acts).identifier, "default");
    }

    function test_without_a_default_a_click_invokes_nothing() {
        compare(Notifs.defaultAction([action("later", "Later")]), null);
        compare(Notifs.defaultAction([]), null);
    }

    function test_the_image_hint_comes_first() {
        compare(Notifs.iconSource({ image: "image://qsimage/1", appIcon: "baud", desktopIcon: "org.baud.terminal" }),
            "image://qsimage/1");
    }

    function test_then_the_app_icon() {
        compare(Notifs.iconSource({ image: "", appIcon: "baud", desktopIcon: "org.baud.terminal" }), "baud");
    }

    function test_then_the_desktop_entry_s_icon() {
        compare(Notifs.iconSource({ image: "", appIcon: "", desktopIcon: "org.baud.terminal" }), "org.baud.terminal");
    }

    function test_else_no_icon() {
        compare(Notifs.iconSource({ image: "", appIcon: "", desktopIcon: "" }), "");
    }

    // ── classes, lifetimes, quiet, grouping (05-notifications.md) ──
    readonly property int cardLifetime: 6000
    // Not the shipped 4 s: the lifetime must come from the argument.
    readonly property int feedLifetime: 3500
    readonly property int groupWindow: 10000
    readonly property int neverMerge: 0
    readonly property var unset: undefined

    function popup(key, appName, kind, at, group) {
        return { key: key, appName: appName, kind: kind, at: at, group: group };
    }

    function test_urgency_is_the_class() {
        compare(Notifs.kindOf(Notifs.Urgency.Low, false, Notifs.Origin.Bus), Notifs.Kind.Feed);
        compare(Notifs.kindOf(Notifs.Urgency.Normal, false, Notifs.Origin.Bus), Notifs.Kind.Card);
        compare(Notifs.kindOf(Notifs.Urgency.Critical, false, Notifs.Origin.Bus), Notifs.Kind.Alert);
    }

    function test_the_transient_hint_makes_a_feed_line() {
        compare(Notifs.kindOf(Notifs.Urgency.Normal, true, Notifs.Origin.Bus), Notifs.Kind.Feed);
    }

    function test_only_the_shell_posts_system_and_critical_stays_an_alert() {
        compare(Notifs.kindOf(Notifs.Urgency.Normal, false, Notifs.Origin.Shell), Notifs.Kind.System);
        compare(Notifs.kindOf(Notifs.Urgency.Critical, false, Notifs.Origin.Shell), Notifs.Kind.Alert);
    }

    function test_each_class_has_its_lifetime() {
        const serverDefault = -1;
        compare(Notifs.lifetimeOf(Notifs.Kind.Feed, serverDefault, unset, cardLifetime, feedLifetime), feedLifetime);
        compare(Notifs.lifetimeOf(Notifs.Kind.Card, serverDefault, unset, cardLifetime, feedLifetime), cardLifetime);
        compare(Notifs.lifetimeOf(Notifs.Kind.System, serverDefault, unset, cardLifetime, feedLifetime), cardLifetime);
        compare(Notifs.lifetimeOf(Notifs.Kind.Alert, serverDefault, unset, cardLifetime, feedLifetime), Notifs.Latched);
    }

    function test_a_rule_then_the_sender_set_the_lifetime_but_an_alert_stays_latched() {
        const ruleTimeout = 9000, senderTimeout = 3000;
        compare(Notifs.lifetimeOf(Notifs.Kind.Card, senderTimeout, ruleTimeout, cardLifetime, feedLifetime), ruleTimeout);
        compare(Notifs.lifetimeOf(Notifs.Kind.Card, senderTimeout, unset, cardLifetime, feedLifetime), senderTimeout);
        compare(Notifs.lifetimeOf(Notifs.Kind.Alert, senderTimeout, ruleTimeout, cardLifetime, feedLifetime), Notifs.Latched);
    }

    function test_quiet_sends_feed_and_cards_to_history_and_alerts_through() {
        compare(Notifs.routeOf(Notifs.Kind.Feed, true, false), Notifs.Route.History);
        compare(Notifs.routeOf(Notifs.Kind.Card, true, false), Notifs.Route.History);
        compare(Notifs.routeOf(Notifs.Kind.System, true, false), Notifs.Route.History);
        compare(Notifs.routeOf(Notifs.Kind.Alert, true, false), Notifs.Route.Stack);
    }

    function test_out_of_quiet_or_with_a_bypass_rule_everything_shows() {
        compare(Notifs.routeOf(Notifs.Kind.Card, false, false), Notifs.Route.Stack);
        compare(Notifs.routeOf(Notifs.Kind.Card, true, true), Notifs.Route.Stack);
    }

    function test_history_skips_transient_and_keeps_a_feed_line_only_when_asked() {
        compare(Notifs.keepsInHistory(Notifs.Kind.Card, unset), true);
        compare(Notifs.keepsInHistory(Notifs.Kind.Card, true), false);
        compare(Notifs.keepsInHistory(Notifs.Kind.Feed, unset), false);
        compare(Notifs.keepsInHistory(Notifs.Kind.Feed, false), true);
    }

    function test_a_second_card_from_the_app_within_the_window_merges() {
        const start = 1000;
        const first = popup(1, "mail", Notifs.Kind.Card, start, unset);
        compare(Notifs.groupHeadFor([first], "mail", Notifs.Kind.Card, start + groupWindow, groupWindow).key, first.key);
        compare(Notifs.groupHeadFor([first], "mail", Notifs.Kind.Card, start + groupWindow + 1, groupWindow), null);
        compare(Notifs.groupHeadFor([first], "chat", Notifs.Kind.Card, start, groupWindow), null);
        compare(Notifs.groupHeadFor([first], "mail", Notifs.Kind.Alert, start, groupWindow), null);
    }

    function test_a_group_window_of_0_never_merges() {
        const start = 1000;
        const first = popup(1, "mail", Notifs.Kind.Card, start, unset);
        compare(Notifs.groupHeadFor([first], "mail", Notifs.Kind.Card, start, neverMerge), null);
    }

    function test_the_stack_puts_alerts_on_top_keeps_the_newest_and_counts_the_rest() {
        const maxVisible = 3, at = 0;
        const popups = [popup(1, "a", Notifs.Kind.Card, at, unset), popup(2, "b", Notifs.Kind.Card, at, unset),
            popup(3, "c", Notifs.Kind.Alert, at, unset), popup(4, "d", Notifs.Kind.Card, at, unset),
            popup(5, "d", Notifs.Kind.Card, at, 4)];
        const stack = Notifs.stackOf(popups, maxVisible);
        compare(stack.shown.map(p => p.key), [3, 2, 4]);
        compare(Notifs.membersOf(popups, stack.shown[2].key), 2);
        compare(stack.hidden, 1);
    }

    // A history or state entry written before the rename (the spec's
    // "class") reads as kind and keeps no class; one with neither takes its
    // urgency's kind.
    function test_a_saved_entry_from_before_the_rename_reads_as_kind() {
        const saved = Notifs.fromSaved({ appName: "mail", urgency: Notifs.Urgency.Normal, "class": Notifs.Kind.Feed });
        compare(saved.kind, Notifs.Kind.Feed);
        compare("class" in saved, false);
        compare(Notifs.fromSaved({ urgency: Notifs.Urgency.Critical }).kind, Notifs.Kind.Alert);
    }
}
