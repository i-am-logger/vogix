import QtQuick
import QtTest
import "../../desktop/Liquid/top/lib/top.js" as Top

// The Liquid top bar's logic (VDL6): which workspaces are dots, the clock's
// and the date's formats, the weather line read from wttrbar's text and its
// forecast, and the marks the round controls draw.
TestCase {
    name: "TopBar"

    // wttrbar's output, as Services/Weather keeps it: the text, and the
    // tooltip with its markup stripped.
    readonly property string sampleText: "☀️ 14°"
    readonly property string sampleForecast: "Clear 14°\nFeels like: 12°\nWind: 9Km/h\nHumidity: 61%\nLocation: Berlin\n\nToday, 28 Nov\n⬆️ 17° ⬇️ 9° 🌅 07:51 🌇 15:57\n"

    function test_places() {
        verify(Top.isPlace("1"));
        verify(Top.isPlace("web"));
        // A scratchpad is not a place in the numbered run.
        verify(!Top.isPlace("special:console"));
    }

    function test_clock_and_date() {
        // Minutes, no seconds; the weekday and the month in words.
        const at = new Date(2026, 10, 28, 21, 14, 37);
        compare(Qt.formatDateTime(at, Top.clockFormat), "21:14");
        compare(Qt.formatDateTime(at, Top.dateFormat), "Saturday 28 November");
    }

    function test_weather_line() {
        compare(Top.temperature(sampleText), "14°");
        compare(Top.condition(sampleForecast), "Clear");
        compare(Top.range(sampleForecast), "17° / 9°");
        compare(Top.temperature("🌧 -3°"), "-3°");
    }

    function test_weather_absent() {
        // No reading yet, or a wttrbar error: nothing is shown, never a
        // placeholder.
        compare(Top.temperature(""), "");
        compare(Top.temperature("wttr.in unavailable"), "");
        compare(Top.condition(""), "");
        compare(Top.range(""), "");
        compare(Top.range("Clear 14°"), "");
    }

    function test_weather_marks() {
        compare(Top.weatherMark("Clear"), "sun");
        compare(Top.weatherMark("Sunny"), "sun");
        compare(Top.weatherMark("Partly cloudy"), "cloud");
        compare(Top.weatherMark("Overcast"), "cloud");
        compare(Top.weatherMark("Light rain shower"), "rain");
        compare(Top.weatherMark("Patchy light snow"), "snow");
        // An unknown condition draws no mark rather than a wrong one.
        compare(Top.weatherMark("Volcanic ash"), "");
        compare(Top.weatherMark(""), "");
    }

    function test_volume_mark() {
        compare(Top.volumeMark(false), "speaker");
        compare(Top.volumeMark(true), "speaker-muted");
    }

    // The top bar's controls (TBC1): one day/night control steps the variant
    // toward the other polarity and shows the polarity now; the theme control
    // and the bell open their panels through the panel command.
    function test_day_night() {
        compare(Top.polarityMark("dark"), "moon");
        compare(Top.polarityMark("light"), "sun");
        compare(Top.polarityStep("dark"), "lighter");
        compare(Top.polarityStep("light"), "darker");
    }

    function test_panels() {
        compare(Top.themePanel, "control");
        compare(Top.bellPanel, "notifications");
    }

    // The type-size control (TSZ2): a click steps up and wraps; a scroll
    // steps either way and stops at the ends.
    function test_type_size_control() {
        compare(Top.nextTypeStep(0), 1);
        compare(Top.nextTypeStep(2), -2);
        compare(Top.scrolledTypeStep(0, 1), 1);
        compare(Top.scrolledTypeStep(2, 1), 2);
        compare(Top.scrolledTypeStep(-2, -1), -2);
        compare(Top.scrolledTypeStep(1, -1), 0);
    }
}
