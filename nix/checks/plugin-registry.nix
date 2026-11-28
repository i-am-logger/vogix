# The plugin registry (V2 §2): desktop.json lists every enabled plugin with
# its store path, and evaluation refuses what the registry cannot honour.
#
# - The first-party plugins under desktop/plugins/ are enabled by default and
#   each is listed with a /nix/store path, its id `vogix.<name>`, its layout
#   name and its bar entry point.
# - A plugin turned off is left out of the document, and a bar that still
#   places it fails the build.
# - A plugin id vogix ships no manifest for fails evaluation.
{ pkgs, home-manager, hmModule }:

let
  conf = desktop: home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      hmModule
      {
        home = {
          username = "t";
          homeDirectory = "/home/t";
          stateVersion = "24.11";
        };
        programs.vogix = {
          enable = true;
          appearance = {
            theme = "yoga";
            variant = "night";
            prebuiltThemes = [ "yoga" ];
          };
          desktop = { enable = true; } // desktop;
          enableDaemon = false;
        };
      }
    ];
  };
  document = desktop: (conf desktop).config.home.file.".local/state/vogix/desktop.json".source;
  # An evaluation error (not a failed build) is what tryEval can catch.
  evaluates = desktop: (builtins.tryEval (builtins.deepSeq (conf desktop).config.programs.vogix.desktop true)).success
    && (builtins.tryEval (builtins.seq (document desktop).drvPath true)).success;

  # The default top bar places the clock: off, it leaves that bar too.
  clockOff = document { plugins."vogix.clock".enable = false; bars.top.layout.end = [ "theme" ]; };
  # A bar still placing a plugin that is off fails `vogix desktop check`,
  # and with it the build of desktop.json.
  placedOff = pkgs.testers.testBuildFailure (document { plugins."vogix.clock".enable = false; });
  refused = !(evaluates { plugins."vogix.nope".enable = true; });
in
assert refused || throw "an unknown plugin id evaluated";
pkgs.runCommand "vogix-plugin-registry" { nativeBuildInputs = [ pkgs.jq ]; } ''
  set -euo pipefail
  for id in vogix.clock vogix.workspaces vogix.audio; do
    jq -e --arg id "$id" --arg store "${builtins.storeDir}/" '
      [.plugins[] | select(.id == $id)] | length == 1 and (.[0] |
        (.path | startswith($store)) and .layout == ($id | ltrimstr("vogix."))
        and (.entry.barWidget | type == "string") and .trust == "first-party")
    ' ${document { }} >/dev/null \
      || { echo "desktop.json does not list $id with a store path, its layout name, a bar entry point and first-party trust"; exit 1; }
    test -f "$(jq -r --arg id "$id" '.plugins[] | select(.id == $id) | .path + "/" + .entry.barWidget' ${document { }})" \
      || { echo "$id: the listed path and entry point name no file"; exit 1; }
  done
  if jq -e '.plugins[] | select(.id == "vogix.clock")' ${clockOff} >/dev/null; then
    echo "a disabled plugin is still listed in desktop.json"; exit 1
  fi
  grep -F "bars.top.layout.end: unknown widget 'clock'" ${placedOff}/testBuildFailure.log \
    || { echo "a bar placing a disabled plugin did not fail the check"; exit 1; }
  touch $out
''
