import QtQuick
import QtTest
import "../../desktop/Services/lib/status.js" as Status

TestCase {
    name: "Status"

    function test_names_every_held_sampler() {
        compare(Status.line({}), "none", "STATUS-NONE nothing held isn't none");
        compare(Status.line({ cpu: true, fans: false }), "cpu", "STATUS-NAMES an unheld sampler named");
        compare(Status.line({ power: true }), "power", "STATUS-NAMES the power supply isn't named");
        compare(Status.line({ gpuTemperature: true, memoryTemperature: true }), "gpuTemperature,memoryTemperature", "STATUS-NAMES the part temperatures aren't named");
    }
}
