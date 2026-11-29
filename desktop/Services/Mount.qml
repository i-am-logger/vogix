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
}
