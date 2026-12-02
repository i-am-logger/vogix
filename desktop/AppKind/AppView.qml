// What an app offers the host (FV3, architect's call 1): one Component per
// view. An absent view (null) is not offered, and the host never shows it.
// The app draws only the view it is given; it never places itself.
import QtQuick

QtObject {
    property Component window: null
    property Component side: null
    property Component bar: null
    property Component popup: null
}
