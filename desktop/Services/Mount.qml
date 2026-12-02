// One mount point df measured, in SysStat.mounts (lib/mounts.js parseDf).
// SysStat updates it in place each df. A mount that goes away loses its
// record, and a configured path this host does not mount never has one:
// that absence is the point, since a 0% row would read as an empty
// filesystem instead of no filesystem.
import QtQuick

QtObject {
    required property string point
    // Used fraction, 0..1.
    property real used
    // Its capacity as byte counts (df -B1 size and avail); NaN until df
    // reports them, so an absent reading hides rather than reads as 0.
    property real totalBytes: NaN
    property real freeBytes: NaN
}
