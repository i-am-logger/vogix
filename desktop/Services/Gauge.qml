// One capacity gauge in SysStat.gauges that a block device backs
// (data/block-devices.sh, lib/blockdev.js): the kernel device as
// /proc/diskstats names it, and that device's live I/O. SysStat makes it
// once from the device probe and updates it in place on every sample. A
// gauge with no block device (tmpfs) has no record.
import QtQuick

QtObject {
    // The gauge's name: a mount point, or "swap".
    required property string name
    required property string device
    // Bytes/s, reads plus writes, once there is a rate (ioRead).
    property real io
    property bool ioRead
    // The device's sector count at the last sample, once there is one.
    property real sectors
    property bool sectorsRead
}
