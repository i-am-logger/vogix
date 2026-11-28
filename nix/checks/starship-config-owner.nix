# starship.toml has exactly one owner (#15E), checked at evaluation like
# gtk-css-owner.nix: it throws while the check is instantiated, so
# `nix flake check --no-build` runs it (VM tests are built only on demand).
#
# vogix links its merged file (the user's programs.starship.settings plus
# `palette = "vogix"`) at ~/.config/starship/starship.toml from its
# activation step. Home Manager sets STARSHIP_CONFIG = programs.starship.configPath
# and writes home.file.<configPath> when the settings are non-empty
# (home-manager modules/programs/starship.nix). For every way a profile can
# set them:
#
# - STARSHIP_CONFIG is vogix's file;
# - no enabled home.file entry targets it (a second owner);
# - no "can't theme starship" warning, except when the user set configPath,
#   where the warning must show.
{ pkgs
, home-manager
, self
}:

let
  inherit (pkgs) lib;

  homeDirectory = "/home/starship";
  vogixTarget = ".config/starship/starship.toml";
  vogixFile = "${homeDirectory}/${vogixTarget}";
  warning = "vogix can't theme starship";

  cases = {
    noSettings = { programs.starship.enable = true; };
    withSettings = { programs.starship = { enable = true; settings.add_newline = false; }; };
    userConfigPath = {
      programs.starship = { enable = true; configPath = "${homeDirectory}/.config/own-starship.toml"; };
    };
  };

  profile = starshipSettings: (home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      self.homeManagerModules.default
      starshipSettings
      {
        home = {
          username = "starship";
          inherit homeDirectory;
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
      }
    ];
  }).config;

  failuresOf = name: config:
    let
      warned = lib.any (lib.hasInfix warning) config.warnings;
      owners = builtins.filter (file: file.enable && file.target == vogixTarget)
        (builtins.attrValues config.home.file);
    in
    if name == "userConfigPath" then
      lib.optional (!warned) "${name}: no \"${warning}\" warning"
    else
      lib.optional ((config.home.sessionVariables.STARSHIP_CONFIG or "") != vogixFile)
        "${name}: STARSHIP_CONFIG is ${config.home.sessionVariables.STARSHIP_CONFIG or "unset"}, not vogix's file"
      ++ lib.optional (owners != [ ])
        "${name}: ${toString (builtins.length owners)} home.file entries also own ${vogixTarget}"
      ++ lib.optional warned "${name}: an unexpected \"${warning}\" warning";

  failures = lib.concatLists (lib.mapAttrsToList (name: settings: failuresOf name (profile settings)) cases);
  caseCount = toString (builtins.length (builtins.attrNames cases));
in
assert failures == [ ]
  || throw "starship.toml one owner: ${toString (builtins.length failures)} of ${caseCount} failed:\n${lib.concatStringsSep "\n" failures}";
pkgs.runCommand "vogix-starship-config-owner" { } ''
  echo "starship.toml has one owner in all ${caseCount} cases"
  touch $out
''
