# The apps vogix ships (FV5), read at evaluation like plugins.nix reads the
# plugins. Each app is a folder desktop/apps/<id>/ holding manifest.json:
#
#   { "id": "<id>", "views": [ "window", "docked-side", "docked-bar", "popup" ] }
#
# `id` equals the folder's name; `views` is a non-empty subset of the four
# placements (desktop/AppKind/Place.js), the views the app offers. No other
# key. Trust is not a manifest key: every app read here is first-party because
# it is in vogix's own tree. No folder means no apps, which is valid.
{ root ? ../../../desktop/apps }:
let
  inherit (builtins) all attrNames filter fromJSON isList isString length listToAttrs pathExists readDir readFile elem;
  placements = [ "window" "docked-side" "docked-bar" "popup" ];
  folders = if pathExists root then filter (n: (readDir root).${n} == "directory") (attrNames (readDir root)) else [ ];
  read = id:
    let
      at = "desktop/apps/${id}/manifest.json";
      file = root + "/${id}/manifest.json";
      m = if pathExists file then fromJSON (readFile file) else throw "${at}: missing";
      fail = why: throw "${at}: ${why}";
      extra = filter (k: !(elem k [ "id" "views" ])) (attrNames m);
    in
    if extra != [ ] then fail "unknown key ${builtins.head extra}"
    else if (m.id or null) != id then fail "id is not the folder's name ${id}"
    else if !(isList (m.views or null)) || length m.views == 0 then fail "views is not a non-empty list"
    else if !(all (v: isString v && elem v placements) m.views) then fail "views holds a view outside ${toString placements}"
    else { inherit (m) id views; };
in
rec {
  manifests = listToAttrs (map (id: { name = id; value = read id; }) folders);
  # The apps the user enabled (programs.vogix.desktop.apps), in his order:
  # exactly those, and an id with no manifest fails here.
  enabled = ids: map (id: manifests.${id} or (throw "programs.vogix.desktop.apps: no app with id ${id} (vogix ships: ${toString (attrNames manifests)})")) ids;

  # The unit that runs one app (FV9, FV11): vogix-app@<id> runs app.qml, the one
  # entry at the desktop QML's root (quickshell resolves qs. against the
  # entry's folder), which loads apps/<id>/App.qml for VOGIX_APP_ID; an
  # instance with no App.qml is not started. It follows the
  # session, not the shell, so a shell restart leaves apps alive; a clean exit
  # is not restarted. Hardening as vogix-auth: its umask, nothing more.
  unit = { desktopEnv, qs, qml }:
    let entry = "${qml}/app.qml"; in
    {
      Unit = {
        Description = "Vogix app %i";
        After = [ "graphical-session.target" "vogix-desktop.service" ];
        PartOf = [ "graphical-session.target" ];
        ConditionPathExists = "${qml}/apps/%i/App.qml";
        StartLimitIntervalSec = 60;
        StartLimitBurst = 5;
      };
      Service = {
        Type = "simple";
        ExecStart = "${desktopEnv} ${qs} -n -p ${entry}";
        Restart = "on-failure";
        RestartSec = 2;
        UMask = "0077";
        Environment = [ "VOGIX_APP_ID=%i" "QS_DISABLE_FILE_WATCHER=1" "QS_NO_RELOAD_POPUP=1" ];
      };
    };
}
