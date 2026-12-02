pragma Singleton

// The accounts app's one reader (ACC1): $XDG_RUNTIME_DIR/vogix/accounts.json,
// written only by vogix-accountsd. One record per account in `rows`; ids are
// shown as the document gives them, never parsed here.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property ListModel rows: ListModel {}

    function load(text: string): void {
        let document;
        try {
            document = JSON.parse(text);
        } catch (e) {
            return;
        }
        root.rows.clear();
        for (const row of document.accounts ?? [])
            root.rows.append({ account: row.id, used: row.week.used, savedAt: row.saved_at });
    }

    FileView {
        path: (Quickshell.env("XDG_RUNTIME_DIR") ?? "") + "/vogix/accounts.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.load(text())
    }
}
