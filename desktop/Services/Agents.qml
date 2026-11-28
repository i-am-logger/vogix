pragma Singleton
// AI-agent usage: one row per Claude Code account (the fleet's account
// layout — ~/.claude is the default, ~/.claude-accounts/<alias> the rest),
// with today's session count and output tokens summed from each account's
// projects/*.jsonl transcripts. Read-only. Refreshed from startup and every
// five minutes, on this service's own lifecycle; the Agents panel only binds
// to `rows` (QG3: a panel never loads on show).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var rows: []

    // Timer (poll): a usage summary over every account's transcripts, read every 5 minutes
    Timer {
        interval: 300000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: proc.running = true
    }

    Process {
        id: proc
        // One subprocess per refresh: for each account dir, count today's
        // transcript files and sum their output tokens. NUL-delimited file
        // handling throughout (whitespace/newline/leading-dash-proof), with
        // `--` so no path is ever read as an option. Tab-separated rows.
        command: ["sh", "-c", `
            for dir in "$HOME/.claude" "$HOME"/.claude-accounts/*/; do
              [ -d "$dir/projects" ] || continue
              name=$(basename "$dir")
              [ "$name" = ".claude" ] && name=default
              sessions=$(find "$dir/projects" -name '*.jsonl' -newermt "today" -printf '.' 2>/dev/null | wc -c)
              tokens=$(find "$dir/projects" -name '*.jsonl' -newermt "today" -print0 2>/dev/null \\
                | xargs -0 -r grep -ho -- '"output_tokens":[0-9]*' 2>/dev/null \\
                | cut -d: -f2 | awk '{s+=$1} END{print s+0}')
              printf '%s\\t%s\\t%s\\n' "$name" "$sessions" "\${tokens:-0}"
            done
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                root.rows = text.split("\n").filter(l => l !== "").map(l => {
                    const p = l.split("\t");
                    return { name: p[0], sessions: p[1] ?? "0", tokens: p[2] ?? "0" };
                });
            }
        }
    }
}
