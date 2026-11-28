pragma ComponentBehavior: Bound
// AI-agent usage: one row per Claude Code account (the fleet's account
// layout — ~/.claude is the default, ~/.claude-accounts/<alias> the rest),
// with today's session count and output tokens summed from each account's
// projects/*.jsonl transcripts, from the Agents service (it loads; this binds).
import QtQuick
import QtQuick.Layouts
import qs.Services
import qs.Panels
import qs.Vogix

ColumnLayout {
    id: root

    spacing: Metrics.px(10)

    PanelLabel {
        text: "Agents"
        font.bold: true
        color: Tokens.color("popup", "accent")
    }

    PanelLabel {
        visible: Agents.rows.length === 0
        text: "no Claude accounts found"
        color: Tokens.color("popup", "muted")
    }

    Repeater {
        model: Agents.rows

        RowLayout {
            id: row

            required property var modelData

            Layout.fillWidth: true

            PanelLabel {
                Layout.fillWidth: true
                text: "󱚝 " + row.modelData.name
            }

            PanelLabel {
                text: row.modelData.sessions + " today"
                color: Tokens.color("popup", "muted")
            }

            PanelLabel {
                text: row.modelData.tokens + " tok"
                color: Tokens.color("popup", "accent")
            }
        }
    }

}
