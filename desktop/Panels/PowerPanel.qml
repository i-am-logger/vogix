pragma ComponentBehavior: Bound
// Battery detail, power profile switching (powerprofilesctl) and a line of
// system info. Each row reports only what its daemon confirmed: no UPower
// means battery state unknown, and the profile row appears once
// power-profiles-daemon has answered, highlighting the profile it reports.
import QtQuick
import QtQuick.Layouts
import qs.Panels
import qs.Services
import qs.Vogix

ColumnLayout {
    id: root

    spacing: Metrics.px(10)

    PanelLabel {
        text: "Power"
        font.bold: true
        color: Tokens.color("popup", "accent")
    }

    PanelLabel {
        visible: Battery.available && Battery.present
        text: {
            const pct = Math.round(Battery.percentage * 100);
            const dev = Battery.device;
            const mins = Math.round(((Battery.charging ? dev?.timeToFull : dev?.timeToEmpty) ?? 0) / 60);
            const eta = mins > 0
                ? "  ·  " + Math.floor(mins / 60) + "h" + (mins % 60) + "m "
                    + (Battery.charging ? "to full" : "left")
                : "";
            return "󰁹 " + pct + "%  ·  " + (Battery.charging ? "charging" : "discharging") + eta;
        }
    }

    PanelLabel {
        visible: Battery.available && !Battery.present
        text: "On mains power"
        color: Tokens.color("popup", "muted")
    }

    PanelLabel {
        Layout.fillWidth: true
        visible: !Battery.available
        text: "Battery status unknown: UPower is not running"
        color: Tokens.color("popup", "muted")
        wrapMode: Text.Wrap
    }

    RowLayout {
        Layout.fillWidth: true
        visible: PowerProfile.profilesAvailable
        spacing: Metrics.px(10)

        Repeater {
            model: PowerProfile.profiles

            PanelLabel {
                id: profRow

                required property string modelData

                text: profRow.modelData
                color: PowerProfile.profile === profRow.modelData
                    ? Tokens.color("popup", "accent")
                    : Tokens.color("popup", "muted")

                MouseArea {
                    anchors.fill: parent
                    enabled: !PowerProfile.setting
                    onClicked: PowerProfile.set(profRow.modelData)
                }
            }
        }
    }

    PanelLabel {
        Layout.fillWidth: true
        visible: !PowerProfile.profilesAvailable
        text: "Power profiles unavailable: power-profiles-daemon is not running"
        color: Tokens.color("popup", "muted")
        wrapMode: Text.Wrap
    }

    PanelLabel {
        Layout.fillWidth: true
        text: PowerProfile.uname
        color: Tokens.color("popup", "muted")
        wrapMode: Text.Wrap
    }

}
