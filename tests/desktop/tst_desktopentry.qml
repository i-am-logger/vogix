import QtQuick
import QtTest
import "../../desktop/Services/lib/desktopentry.js" as DesktopEntryLib

TestCase {
    name: "DesktopEntry"

    readonly property string appName: "Files"
    readonly property string appIcon: "folder"
    readonly property string appLocation: "/usr/share/applications/files.desktop"

    function strip(command, icon) {
        return DesktopEntryLib.commandWithoutFieldCodes(command, appName, icon, appLocation);
    }

    function test_file_and_url_codes_are_removed() {
        compare(strip(["files", "%U"], appIcon), ["files"]);
        compare(strip(["files", "%f", "%F", "%u"], appIcon), ["files"]);
    }

    function test_icon_becomes_a_flag_or_nothing() {
        compare(strip(["files", "%i"], appIcon), ["files", "--icon", "folder"]);
        compare(strip(["files", "%i"], ""), ["files"]);
    }

    function test_name_location_and_percent_expand_inside_an_argument() {
        compare(strip(["files", "--class=%c", "--from=%k", "100%%"], appIcon),
                ["files", "--class=Files", "--from=/usr/share/applications/files.desktop", "100%"]);
    }

    readonly property string appTerminal: "foot"

    function test_a_launch_runs_as_a_unit_in_app_slice() {
        compare(DesktopEntryLib.appSliceCommand(["files"], ""),
                ["systemd-run", "--user", "--slice=app.slice", "--collect", "--quiet", "--", "files"]);
        compare(DesktopEntryLib.appSliceCommand(["files"], "/home/vogix"),
                ["systemd-run", "--user", "--slice=app.slice", "--collect", "--quiet",
                 "--working-directory=/home/vogix", "--", "files"]);
    }

    function test_an_app_launches_through_the_app_slice_wrap() {
        const command = DesktopEntryLib.entryCommand(["files", "%U"], appName, appIcon, false, appTerminal);
        compare(DesktopEntryLib.appSliceCommand(command, ""),
                ["systemd-run", "--user", "--slice=app.slice", "--collect", "--quiet", "--", "files"]);
    }

    function test_a_terminal_entry_runs_in_the_terminal() {
        compare(DesktopEntryLib.entryCommand(["htop"], appName, appIcon, true, appTerminal), ["foot", "-e", "htop"]);
    }

    function test_deprecated_codes_are_removed() {
        compare(strip(["files", "%d", "%D", "%n", "%N", "%v", "%m"], appIcon), ["files"]);
    }
}
