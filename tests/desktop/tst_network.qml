// NET1: the network backend's seam (desktop/Services/lib/network.js).
// Absence is a closed set whose words are derived, never stored; a failed
// action is a typed value {action, target, reason} that never carries the
// passphrase.
import QtQuick
import QtTest
import "../../desktop/Services/lib/network.js" as Network

TestCase {
    name: "Network"

    readonly property var toolkitReasons: ({ NoSecrets: 7, WifiAuthTimeout: 8, WifiNetworkLost: 9 })
    readonly property string passphrase: "planted-passphrase-net1"

    function test_wifi_reads_why_it_is_absent() {
        compare(Network.wifiAbsent(false, false), Network.Absent.NoService);
        compare(Network.wifiAbsent(true, false), Network.Absent.NoWifi);
        compare(Network.wifiAbsent(true, true), Network.Absent.None);
    }

    function test_wired_reads_why_it_is_absent() {
        compare(Network.wiredAbsent(false, false), Network.Absent.NoService);
        compare(Network.wiredAbsent(true, false), Network.Absent.NoWired);
        compare(Network.wiredAbsent(true, true), Network.Absent.None);
    }

    function test_absence_is_a_closed_set_with_derived_words() {
        compare(Object.keys(Network.Absent).sort().join(), "NoService,NoWifi,NoWired,None");
        verify(Object.isFrozen(Network.Absent));
        compare(Network.absentWords(Network.Absent.None), "");
        for (const key of ["NoService", "NoWifi", "NoWired"])
            verify(Network.absentWords(Network.Absent[key]).length > 0, key);
    }

    function test_toolkit_fail_reasons_map_to_typed_reasons() {
        compare(Network.failReason(7, toolkitReasons), Network.Reason.NeedsPassphrase);
        compare(Network.failReason(8, toolkitReasons), Network.Reason.WrongPassphrase);
        compare(Network.failReason(9, toolkitReasons), Network.Reason.Other);
        compare(Network.failReason(42, toolkitReasons), Network.Reason.Other);
    }

    function test_a_failure_is_action_target_reason_only() {
        const f = Network.failure(Network.Action.Connect, "Home", Network.Reason.WrongPassphrase);
        compare(Object.keys(f).sort().join(), "action,reason,target");
        verify(Object.isFrozen(f));
        compare(f.action, Network.Action.Connect);
        compare(f.target, "Home");
        compare(f.reason, Network.Reason.WrongPassphrase);
        verify(Network.failureWords(f).indexOf("Home") >= 0);
    }

    function test_a_failure_never_carries_the_passphrase() {
        const f = Network.failure(Network.Action.Connect, "Home", Network.Reason.WrongPassphrase);
        verify(JSON.stringify(f).indexOf(passphrase) < 0);
        verify(Network.failureWords(f).indexOf(passphrase) < 0);
        compare(Network.failure.length, 3);
    }
}
