pragma Singleton
// The installed apps (FV5, FV15), over Config.apps as PluginRegistry is over
// Config.plugins: Nix generates the list from the manifests, and nothing here
// scans a directory. It lives in AppKind, beside its one reader PlaceWriter,
// so vogix-auth's tree, which ships Vogix and must load nothing from config,
// does not carry it. The logic is lib/apps.js.
import QtQuick
import qs.Vogix
import "../Vogix/lib/apps.js" as Lib

QtObject {
    // "" when the installed app `id` offers `view`, else why it is refused.
    function refusal(id: string, view: string): string {
        const apps = [];
        for (const a of Config.apps)
            apps.push({ id: a.id, views: [...a.views] });
        return Lib.refusal(apps, id, view);
    }

    function offers(id: string, view: string): bool {
        return refusal(id, view) === "";
    }
}
