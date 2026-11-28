pragma Singleton
// The host's time source (P1C). A plugin that shows the time keeps its own
// SystemClock, which ticks only while its bar is live, and shows
// `Time.shown(clock.date)`. desktop-smoke's screenshot run pins it
// (source = Time.Pinned, pinnedAt set), so its shots don't change with the
// time; nothing else sets it.
import QtQuick

QtObject {
    enum Source {
        Live,
        Pinned
    }

    property int source: Time.Live
    property date pinnedAt

    function shown(systemDate: date): date {
        return source === Time.Pinned ? pinnedAt : systemDate;
    }
}
