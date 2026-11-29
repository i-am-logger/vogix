// One hwmon fan in SysStat.fans: what data/fan-probe.sh found (lib/fans.js
// parseProbe), its latest reading and whether it has spun this session.
// SysStat makes it from fanType and destroys it when the fan leaves the table.
import QtQuick

QtObject {
    // The tachometer's sysfs path; it names the fan.
    required property string key
    property string chip
    property string index
    property string label
    // 0 when the chip reports no fanN_max.
    property real maxRpm
    // The latest reading, once there is one (read).
    property int rpm
    property bool read
    // It has spun this session: the cells list only those.
    property bool seen
}
