import QtQuick
import QtTest
import "../../desktop/Liquid/right/lib/right.js" as Right

// The disk cell's words (DSK1, game designer): free space in whole GB, in TB
// with one decimal from 1000 GB, and the total beneath as "of 1.9 TB".
TestCase {
    name: "RightRailDisk"

    readonly property real gigabyte: 1e9
    readonly property real terabyte: 1000 * gigabyte

    function test_free_space_under_a_terabyte_is_whole_gigabytes() {
        compare(Right.bytes(600.7 * gigabyte).value, "600");
        compare(Right.bytes(600.7 * gigabyte).unit, "GB");
    }

    function test_from_a_terabyte_it_is_terabytes_with_one_decimal() {
        compare(Right.bytes(1.23 * terabyte).value, "1.2");
        compare(Right.bytes(1.23 * terabyte).unit, "TB");
    }

    function test_the_total_reads_beneath() {
        compare(Right.ofTotal(1.9 * terabyte), "of 1.9 TB");
        compare(Right.ofTotal(NaN), "");
    }
}
