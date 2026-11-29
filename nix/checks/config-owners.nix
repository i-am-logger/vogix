# Every file vogix links at activation has one owner (HX2): a profile with Home
# Manager's helix (and its settings) enabled evaluates with no failed assertion.
# It throws at instantiation, like starship-config-owner.nix.
{ pkgs
, home-manager
, self
}:
let
  inherit (pkgs) lib;
  inherit ((home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      self.homeManagerModules.default
      {
        home = {
          username = "owner";
          homeDirectory = "/home/owner";
          stateVersion = "26.05";
        };
        programs.vogix = {
          enable = true;
          appearance = {
            theme = "yoga";
            variant = "night";
            prebuiltThemes = [ "yoga" ];
          };
          enableDaemon = false;
        };
        programs.helix = {
          enable = true;
          settings.editor.line-number = "relative";
        };
      }
    ];
  })) config;
  failed = map (a: a.message) (builtins.filter (a: !a.assertion) config.assertions);
in
if failed != [ ] then throw "config-owners: ${lib.concatStringsSep "; " failed}"
else
  assert config.programs.helix.settings.theme == "vogix";
  pkgs.runCommand "vogix-config-owners" { } ''
    echo "one owner per linked file; Home Manager's helix config names theme vogix" > $out
  ''
