# The plugin registry (V2 §2): desktop.json lists every enabled plugin with
# its store path, and evaluation refuses what the registry cannot honour.
#
# - The first-party plugins under desktop/plugins/ are enabled by default and
#   each is listed with a /nix/store path, its id `vogix.<name>`, its layout
#   name and its bar entry point.
# - A plugin turned off is left out of the document, and a bar that still
#   places it fails evaluation (P1C).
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
  refused = !(evaluates { plugins."vogix.nope".enable = true; });
  # A bar placing a plugin that is off fails at evaluation, before any
  # build (P1C). `vogix desktop check` refusing such a document made
  # outside these options is the Rust test
  # plugins_listed_in_the_document_place_their_layout_names.
  placedOffRefused = !(evaluates { plugins."vogix.clock".enable = false; });
  # placement is typed (P1C): a section outside start/center/end fails;
  # a section and a group name pass.
  placementTyped = !(evaluates { plugins."vogix.clock".placement.section = "middle"; })
    && evaluates { plugins."vogix.clock".placement = { section = "end"; group = "sky"; }; };
  # A plugin with variants places only by a variant's name: a bar naming
  # bare `spectrum` fails evaluation (P1b1, architect rider 3).
  bareVariantRefused = !(evaluates { bars.top.layout.end = [ "spectrum" ]; })
    && evaluates { bars.bottom.layout.start = [ "spectrum-left" ]; };
in
assert refused || throw "an unknown plugin id evaluated";
assert placedOffRefused || throw "a bar layout naming a disabled plugin evaluated (P1C: it must fail at evaluation)";
assert placementTyped || throw "placement is not typed: section = \"middle\" evaluated, or { section = \"end\"; group = \"sky\"; } did not (P1C)";
assert bareVariantRefused || throw "a bar placing bare spectrum evaluated, or spectrum-left did not (P1b1)";
pkgs.runCommand "vogix-plugin-registry" { nativeBuildInputs = [ pkgs.jq ]; } ''
  set -euo pipefail
  for id in vogix.clock vogix.workspaces vogix.audio; do
    jq -e --arg id "$id" --arg store "${builtins.storeDir}/" '
      [.plugins[] | select(.id == $id)] | length == 1 and (.[0] |
        (.path | startswith($store)) and .layout == ($id | ltrimstr("vogix."))
        and (.entry.barWidget | type == "string") and .trust == "first-party"
        and .kinds == ["bar-widget"])
    ' ${document { }} >/dev/null \
      || { echo "desktop.json does not list $id with a store path, its layout name, a bar entry point and first-party trust"; exit 1; }
    test -f "$(jq -r --arg id "$id" '.plugins[] | select(.id == $id) | .path + "/" + .entry.barWidget' ${document { }})" \
      || { echo "$id: the listed path and entry point name no file"; exit 1; }
  done
  # spectrum-left is listed as a variant of vogix.spectrum with channel left (P1b1).
  jq -e '[.plugins[] | select(.id == "vogix.spectrum")] | length == 1 and .[0].variants["spectrum-left"] == { channel: "left" }' ${document { }} >/dev/null \
    || { echo "desktop.json does not list spectrum-left as a variant of vogix.spectrum with channel left"; exit 1; }
  if jq -e '.plugins[] | select(.id == "vogix.clock")' ${clockOff} >/dev/null; then
    echo "a disabled plugin is still listed in desktop.json"; exit 1
  fi
  touch $out
''
