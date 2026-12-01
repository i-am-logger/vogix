// The top bar's centre (VDL6): the clock in large light numerals, the date
// in words ("Saturday 28 November"), and the weather from Services/Weather
// (its mark, "14°", "Clear", "17° / 9°"). A weather part that isn't there
// is not drawn, and without a reading the weather is not drawn at all. The
// clock opens the calendar, the weather its forecast.
import QtQuick
import Quickshell
import qs.Components
import qs.Liquid
import qs.Services
import qs.Vogix
import "lib/top.js" as Top

Row {
    id: root

    // The time shown: the host's time source (Vogix/Time) over the system
    // clock, which ticks once a minute.
    readonly property date shownDate: Time.shown(clock.date)

    readonly property string temperature: Weather.enabled ? Top.temperature(Weather.text) : ""
    readonly property string condition: Top.condition(Weather.forecast)
    readonly property string range: Top.range(Weather.forecast)
    readonly property color dim: Tokens.color("bar", "muted")

    spacing: Metrics.px(12)

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // The clock's role is the type scale's largest; inside the bar it fits
    // the bar's inner height.
    Text {
        anchors.verticalCenter: parent.verticalCenter
        height: FrameGeometry.barInnerHeight
        text: Qt.formatDateTime(root.shownDate, Top.clockFormat)
        color: Theme.semantic.foreground_bright ?? Tokens.color("bar", "foreground")
        font.family: Type.resolvedFamily
        font.pixelSize: Type.px(Type.clock, Metrics.body)
        font.weight: Type.clock.weight
        font.features: ({ "tnum": 1 })
        fontSizeMode: Text.VerticalFit
        verticalAlignment: Text.AlignVCenter

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: Panels.toggle("calendar")
        }
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Qt.formatDateTime(root.shownDate, Top.dateFormat)
        color: root.dim
        font.family: Type.resolvedFamily
        font.pixelSize: Type.px(Type.body, Metrics.body)
        font.weight: Type.body.weight
    }

    Row {
        id: weather
        anchors.verticalCenter: parent.verticalCenter
        visible: root.temperature !== ""
        spacing: Metrics.px(6)

        Glyph {
            anchors.verticalCenter: parent.verticalCenter
            visible: name !== ""
            name: Top.weatherMark(root.condition)
            foreground: Tokens.color("bar", "foreground")
            size: Type.px(Type.title, Metrics.body)
        }

        // Every weather part comes from wttr.in: plain text only.
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.temperature
            textFormat: Text.PlainText
            color: Tokens.color("bar", "foreground")
            font.family: Type.resolvedFamily
            font.pixelSize: Type.px(Type.title, Metrics.body)
            font.weight: Type.title.weight
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ""
            text: root.condition
            textFormat: Text.PlainText
            color: root.dim
            font.family: Type.resolvedFamily
            font.pixelSize: Type.px(Type.body, Metrics.body)
            font.weight: Type.body.weight
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ""
            text: root.range
            textFormat: Text.PlainText
            color: root.dim
            font.family: Type.resolvedFamily
            font.pixelSize: Type.px(Type.caption, Metrics.body)
            font.weight: Type.caption.weight
        }

        HoverHandler {
            cursorShape: Qt.PointingHandCursor
        }

        TapHandler {
            onTapped: Panels.toggle("weather")
        }
    }
}
