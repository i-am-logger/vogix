# The installed apps (FV5): only the ids the user enables are installed. A
# folder present and not enabled is absent from desktop.json's `apps`, so the
# place handler refuses it; an enabled id with no manifest fails at evaluation.
# Fixtures: tests/desktop/apps-fixture (media and notes).
{ pkgs ? import <nixpkgs> { }
, lib ? pkgs.lib
}:
let
  apps = import ./apps.nix { root = ../../../tests/desktop/apps-fixture; };
  check = name: cond: if cond then { inherit name; passed = true; } else throw "FAILED: ${name}";
  unit = apps.unit { desktopEnv = "/env"; qs = "/bin/qs"; qml = "/qml"; };
  ids = enabled: map (a: a.id) (apps.enabled enabled);
  results = [
    (check "FV5: nothing enabled installs nothing" (ids [ ] == [ ]))
    (check "FV5: only the enabled app is installed" (ids [ "media" ] == [ "media" ]))
    (check "FV5: an enabled app keeps its views" ((builtins.head (apps.enabled [ "media" ])).views == [ "window" "docked-side" ]))
    (check "FV5: an enabled id with no manifest fails" (!(builtins.tryEval (builtins.deepSeq (apps.enabled [ "ghost" ]) true)).success))
    (check "FV11: the app unit runs the one entry at the QML root" (lib.hasSuffix "qs -n -p /qml/app.qml" unit.Service.ExecStart))
    (check "FV9: the app unit names its app" (lib.elem "VOGIX_APP_ID=%i" unit.Service.Environment))
    (check "FV11: an instance with no App.qml is not started" (unit.Unit.ConditionPathExists == "/qml/apps/%i/App.qml"))
    (check "FV9: the app unit follows the session, not the shell" (unit.Unit.PartOf == [ "graphical-session.target" ] && lib.elem "vogix-desktop.service" unit.Unit.After))
    (check "FV9: the app unit restarts on failure, 5 in 60 s" (unit.Service.Restart == "on-failure" && unit.Service.RestartSec == 2 && unit.Unit.StartLimitBurst == 5 && unit.Unit.StartLimitIntervalSec == 60))
  ];
in
{
  # Forced, so a failing check throws (a list's length alone evaluates none).
  passed = builtins.deepSeq results (lib.length results);
}
