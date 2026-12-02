import QtQuick
import QtTest
import "../../desktop/Liquid/right/lib/right.js" as Right

// The disk cell's words (DSK1, game designer): free space in whole GB, in TB
// with one decimal from 1000 GB, and the total beneath as "of 1.9 TB".
TestCase {
    name: "RightRailDisk"

    readonly property real gigabyte: 1e9
    readonly property real terabyte: 1000 * gigabyte
    readonly property real megabyte: gigabyte / 1000

    // DSK2: the unit follows the size and the value is rounded, never cut.
    function test_a_small_disk_reads_in_megabytes() {
        compare(Right.bytes(0.96 * gigabyte).value, "960");
        compare(Right.bytes(0.96 * gigabyte).unit, "MB");
        compare(Right.ofTotal(1.04 * gigabyte), "of 1.0 GB");
        compare(Right.bytes(9.64 * gigabyte).value, "9.6");
    }

    function test_a_large_disk_rounds_up_into_the_next_unit() {
        compare(Right.bytes(999.6 * gigabyte).value, "1.0");
        compare(Right.bytes(999.6 * gigabyte).unit, "TB");
        compare(Right.bytes(45.3 * gigabyte).value, "45");
        compare(Right.bytes(4.5 * megabyte).value, "4.5");
    }

    function test_free_space_under_a_terabyte_is_whole_gigabytes() {
        compare(Right.bytes(600.7 * gigabyte).value, "601");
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
